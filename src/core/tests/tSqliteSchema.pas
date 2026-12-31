(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

{ The SQLite log file schema: it builds, it behaves, and it matches MySQL.

  The parity tests read the MySQL DDL straight out of src/dData.lfm (scCommon,
  scLog, scQSLExport) and compare tables, columns, declared types and indexes
  with what SQLite reports for the built file.  When a schema change lands in
  only one of the two, these fail -- that is their job. }

unit tSqliteSchema;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, sqldb, uSqlDialect, uSqliteSchema,
  uSqliteConnection;

type
  TSqliteSchemaTest = class(TTestCase)
  private
    FFile : String;
    FConn : TCqrSqliteConnection;
    FTr   : TSQLTransaction;
    FQ    : TSQLQuery;
    procedure Exec(const Sql : String);
    procedure ExecAll(const List : TStringArray);
    function  QueryStr(const Sql : String) : String;
    function  QueryInt(const Sql : String) : Int64;
    function  SqliteColumns(const Table : String) : String;
    function  SqliteIndexes(const Table : String) : String;
    procedure BuildFile;
    procedure InsertQso(const Call : String; QslR : String);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure SchemaBuilds;
    procedure ConnectionPragmas;
    procedure MissingFileIsNotCreated;
    procedure VersionRows;
    procedure TablesMatchMySQL;
    procedure ColumnsMatchMySQL;
    procedure IndexesMatchMySQL;
    procedure QslExportMatchesMySQL;
    procedure QslExportScriptRunsTwice;
    procedure ViewsWork;
    procedure ViewsOrderQsosOfOneMinuteById;
    procedure OldViewsAreRebuilt;
    procedure ViewQslrIsNullLikeMySQLConcat;
    procedure OnlineLogTriggers;
    procedure ForeignKeySetNull;
  end;

implementation

{ ---- the MySQL side: DDL out of dData.lfm --------------------------------- }

type
  TMySqlSchema = class
  public
    //table -> 'col TYPE,col TYPE,...' (declaration order, normalized)
    Columns : TStringList;
    //table -> primary key column
    PrimaryKeys : TStringList;
    //'table(cols)' sorted, one per index
    Indexes : TStringList;
    constructor Create;
    destructor Destroy; override;
  end;

constructor TMySqlSchema.Create;
begin
  Columns := TStringList.Create;
  PrimaryKeys := TStringList.Create;
  Indexes := TStringList.Create;
  Indexes.Sorted := True;
  Indexes.Duplicates := dupAccept
end;

destructor TMySqlSchema.Destroy;
begin
  Columns.Free;
  PrimaryKeys.Free;
  Indexes.Free;
  inherited
end;

function LfmPath : String;
begin
  //the runner lives in src/core/tests
  Result := ExpandFileName(ExtractFilePath(ParamStr(0)) + '../../dData.lfm')
end;

{ One quoted LFM value line ('abc''def' #10 'x') to its text. }
function UnquoteLfmLine(const Line : String) : String;
var
  i : Integer;
  Code : String;
begin
  Result := '';
  i := 1;
  while i <= Length(Line) do
  begin
    if Line[i] = '''' then
    begin
      Inc(i);
      while i <= Length(Line) do
      begin
        if Line[i] = '''' then
        begin
          if (i < Length(Line)) and (Line[i+1] = '''') then
          begin
            Result := Result + '''';
            Inc(i, 2)
          end
          else begin
            Inc(i);
            Break
          end
        end
        else begin
          Result := Result + Line[i];
          Inc(i)
        end
      end
    end
    else if Line[i] = '#' then
    begin
      Inc(i);
      Code := '';
      while (i <= Length(Line)) and (Line[i] in ['0'..'9']) do
      begin
        Code := Code + Line[i];
        Inc(i)
      end;
      Result := Result + Chr(StrToInt(Code))
    end
    else
      Inc(i)
  end
end;

{ The Script.Strings of one TSQLScript object in dData.lfm, as one text. }
function LfmScript(const ObjectName : String) : String;
var
  Lfm : TStringList;
  i : Integer;
  InObject, InScript : Boolean;
  s : String;
begin
  Result := '';
  Lfm := TStringList.Create;
  try
    Lfm.LoadFromFile(LfmPath);
    InObject := False;
    InScript := False;
    for i := 0 to Lfm.Count-1 do
    begin
      s := Trim(Lfm[i]);
      if not InObject then
        InObject := SameText(s, 'object ' + ObjectName + ': TSQLScript')
      else if not InScript then
        InScript := SameText(s, 'Script.Strings = (')
      else begin
        if s = ')' then
          Exit;
        if (s <> '') and (s[1] = '+') then
          Result := Result + UnquoteLfmLine(Copy(s, 2, MaxInt))
        else
          Result := Result + LineEnding + UnquoteLfmLine(s)
      end
    end
  finally
    Lfm.Free
  end;
  raise Exception.Create(ObjectName + ' not found in ' + LfmPath)
end;

function StripComments(const Sql : String) : String;
var
  a, b : Integer;
begin
  Result := Sql;
  a := Pos('/*', Result);
  while a > 0 do
  begin
    b := Pos('*/', Result, a);
    Delete(Result, a, b - a + 2);
    a := Pos('/*', Result)
  end
end;

{ Splits at commas outside parentheses. }
function SplitTopLevel(const s : String) : TStringArray;
var
  i, Depth, Start : Integer;
begin
  Result := nil;
  Depth := 0;
  Start := 1;
  for i := 1 to Length(s) do
    case s[i] of
      '(' : Inc(Depth);
      ')' : Dec(Depth);
      ',' : if Depth = 0 then
            begin
              SetLength(Result, Length(Result)+1);
              Result[High(Result)] := Trim(Copy(s, Start, i - Start));
              Start := i + 1
            end
    end;
  SetLength(Result, Length(Result)+1);
  Result[High(Result)] := Trim(Copy(s, Start, MaxInt))
end;

function Words(const s : String) : TStringArray;
begin
  Result := Trim(StringReplace(StringReplace(s, #13, ' ', [rfReplaceAll]),
                 #10, ' ', [rfReplaceAll])).Split([' ', #9], TStringSplitOptions.ExcludeEmpty)
end;

{ The declared type as both backends should agree on it.  INT/INTEGER/int(11)
  are one integer to sqldb; LONGTEXT is TEXT on SQLite (see uSqliteSchema). }
function NormalizeType(const T : String) : String;
var
  p : Integer;
begin
  Result := UpperCase(T);
  //'VARCHAR(12)NOT' -- scCommon has no space before NOT NULL there
  p := Pos(')', Result);
  if p > 0 then
    SetLength(Result, p);
  if (Result = 'INTEGER') or (Copy(Result, 1, 4) = 'INT(') then
    Result := 'INT'
  else if Result = 'LONGTEXT' then
    Result := 'TEXT'
end;

{ 'qsodate DESC, time_on' -> 'qsodate,time_on' }
function NormalizeIndexColumns(const Cols : String) : String;
var
  Parts : TStringArray;
  i : Integer;
  w : TStringArray;
begin
  Result := '';
  Parts := SplitTopLevel(Cols);
  for i := 0 to High(Parts) do
  begin
    w := Words(Parts[i]);
    if i > 0 then Result := Result + ',';
    Result := Result + LowerCase(w[0])
  end
end;

function Between(const s : String; out Inner, After : String) : Boolean;
var
  a, b, Depth, i : Integer;
begin
  a := Pos('(', s);
  Result := a > 0;
  if not Result then Exit;
  Depth := 0;
  b := 0;
  for i := a to Length(s) do
  begin
    if s[i] = '(' then Inc(Depth)
    else if s[i] = ')' then
    begin
      Dec(Depth);
      if Depth = 0 then
      begin
        b := i;
        Break
      end
    end
  end;
  Inner := Copy(s, a + 1, b - a - 1);
  After := Copy(s, b + 1, MaxInt)
end;

procedure ParseMySql(const Script : String; const DbVersionAs : String; Schema : TMySqlSchema);
var
  Stmts, Items, w : TStringArray;
  Stmt, Upper, Table, Inner, After, Cols : String;
  i, j : Integer;
begin
  Stmts := StripComments(Script).Split([';']);
  for i := 0 to High(Stmts) do
  begin
    Stmt := Trim(StringReplace(StringReplace(Stmts[i], #13, ' ', [rfReplaceAll]),
                 #10, ' ', [rfReplaceAll]));
    if Stmt = '' then Continue;
    Upper := UpperCase(Stmt);
    w := Words(Stmt);

    if (Pos('CREATE TABLE', Upper) = 1) or (Pos('CREATE TEMPORARY TABLE', Upper) = 1) then
    begin
      //CREATE [TEMPORARY] TABLE [IF NOT EXISTS] name (
      Table := Copy(Stmt, 1, Pos('(', Stmt) - 1);
      w := Words(Table);
      Table := LowerCase(w[High(w)]);
      if Table = 'db_version' then Table := DbVersionAs;
      Between(Stmt, Inner, After);
      Items := SplitTopLevel(Inner);
      Cols := '';
      for j := 0 to High(Items) do
      begin
        w := Words(Items[j]);
        if Length(w) = 0 then Continue;
        case UpperCase(w[0]) of
          'INDEX' :
            begin
              //INDEX [name] (cols); an extra one on the primary key
              //(call_alert): on SQLite that column is the rowid itself, so
              //uSqliteSchema leaves it out on purpose
              Between(Items[j], Inner, After);
              Inner := NormalizeIndexColumns(Inner);
              if Inner <> Schema.PrimaryKeys.Values[Table] then
                Schema.Indexes.Add(Table + '(' + Inner + ')');
              Continue
            end;
          'FOREIGN', 'PRIMARY', 'KEY', 'UNIQUE', 'CONSTRAINT' : Continue
        end;
        if Cols <> '' then Cols := Cols + ',';
        Cols := Cols + LowerCase(w[0]) + ' ' + NormalizeType(w[1]);
        if Pos('PRIMARY KEY', UpperCase(Items[j])) > 0 then
          Schema.PrimaryKeys.Values[Table] := LowerCase(w[0])
      end;
      Schema.Columns.Values[Table] := Cols
    end
    else if Pos('CREATE INDEX', Upper) = 1 then
    begin
      //CREATE INDEX name ON table(cols)
      Table := Copy(Stmt, Pos(' ON ', Upper) + 4, MaxInt);
      Table := LowerCase(Trim(Copy(Table, 1, Pos('(', Table) - 1)));
      Between(Copy(Stmt, Pos(' ON ', Upper), MaxInt), Inner, After);
      Schema.Indexes.Add(Table + '(' + NormalizeIndexColumns(Inner) + ')')
    end
  end
end;

function LoadMySqlSchema(IncludeQslExport : Boolean) : TMySqlSchema;
begin
  Result := TMySqlSchema.Create;
  if IncludeQslExport then
    ParseMySql(LfmScript('scQSLExport'), 'db_version', Result)
  else begin
    ParseMySql(LfmScript('scCommon'), cSqliteCommonVersionTable, Result);
    ParseMySql(LfmScript('scLog'), 'db_version', Result)
  end
end;

{ ---- the SQLite side ------------------------------------------------------ }

procedure TSqliteSchemaTest.SetUp;
begin
  FFile := GetTempFileName(GetTempDir(False), 'cqrschema') + '.cqrlog';
  FConn := TCqrSqliteConnection.Create(nil);
  FConn.DatabaseName := FFile;
  FConn.AllowCreate := True;
  FTr := TSQLTransaction.Create(nil);
  FTr.DataBase := FConn;
  FTr.Action := caNone;
  FConn.Transaction := FTr;
  FQ := TSQLQuery.Create(nil);
  FQ.DataBase := FConn;
  FQ.Transaction := FTr;
  FConn.Connected := True
end;

procedure TSqliteSchemaTest.TearDown;
begin
  if FTr.Active then FTr.Rollback;
  FQ.Free;
  FConn.Connected := False;
  FTr.Free;
  FConn.Free;
  DeleteFile(FFile);
  DeleteFile(FFile + '-wal');
  DeleteFile(FFile + '-shm')
end;

procedure TSqliteSchemaTest.Exec(const Sql : String);
begin
  if not FTr.Active then FTr.StartTransaction;
  FQ.Close;
  FQ.SQL.Text := Sql;
  FQ.ExecSQL
end;

procedure TSqliteSchemaTest.ExecAll(const List : TStringArray);
var
  s : String;
begin
  for s in List do
    Exec(s);
  FTr.Commit
end;

function TSqliteSchemaTest.QueryStr(const Sql : String) : String;
begin
  if not FTr.Active then FTr.StartTransaction;
  FQ.Close;
  FQ.SQL.Text := Sql;
  FQ.Open;
  if FQ.EOF or FQ.Fields[0].IsNull then
    Result := '<null>'
  else
    Result := FQ.Fields[0].AsString;
  FQ.Close
end;

function TSqliteSchemaTest.QueryInt(const Sql : String) : Int64;
begin
  Result := StrToInt64(QueryStr(Sql))
end;

function TSqliteSchemaTest.SqliteColumns(const Table : String) : String;
begin
  Result := '';
  if not FTr.Active then FTr.StartTransaction;
  FQ.Close;
  FQ.SQL.Text := 'SELECT name, type FROM pragma_table_info(' + QuotedStr(Table) + ') ORDER BY cid';
  FQ.Open;
  while not FQ.EOF do
  begin
    if Result <> '' then Result := Result + ',';
    Result := Result + LowerCase(FQ.Fields[0].AsString) + ' ' + NormalizeType(FQ.Fields[1].AsString);
    FQ.Next
  end;
  FQ.Close
end;

{ 'table(cols)' per index created by the schema, sorted, one per line }
function TSqliteSchemaTest.SqliteIndexes(const Table : String) : String;
var
  Names, Cols : TStringList;
  i : Integer;
  c : String;
begin
  Names := TStringList.Create;
  Cols := TStringList.Create;
  Cols.Sorted := True;
  Cols.Duplicates := dupAccept;
  try
    if not FTr.Active then FTr.StartTransaction;
    FQ.Close;
    FQ.SQL.Text := 'SELECT name FROM pragma_index_list(' + QuotedStr(Table) + ') WHERE origin = ''c''';
    FQ.Open;
    while not FQ.EOF do
    begin
      Names.Add(FQ.Fields[0].AsString);
      FQ.Next
    end;
    FQ.Close;
    for i := 0 to Names.Count-1 do
    begin
      FQ.SQL.Text := 'SELECT name FROM pragma_index_info(' + QuotedStr(Names[i]) + ') ORDER BY seqno';
      FQ.Open;
      c := '';
      while not FQ.EOF do
      begin
        if c <> '' then c := c + ',';
        c := c + LowerCase(FQ.Fields[0].AsString);
        FQ.Next
      end;
      FQ.Close;
      Cols.Add(Table + '(' + c + ')')
    end;
    Result := Cols.Text
  finally
    Names.Free;
    Cols.Free
  end
end;

procedure TSqliteSchemaTest.BuildFile;
begin
  ExecAll(SqliteLogFileSql)
end;

procedure TSqliteSchemaTest.InsertQso(const Call : String; QslR : String);
var
  q : String;
begin
  if QslR = '<null>' then q := 'NULL' else q := QuotedStr(QslR);
  Exec('INSERT INTO cqrlog_main (qsodate,time_on,callsign,freq,mode,band,adif,qsl_r) ' +
       'VALUES (''2026-11-27'',''12:00'',' + QuotedStr(Call) + ',14.025,''CW'',''20M'',503,' + q + ')')
end;

{ ---- tests ---------------------------------------------------------------- }

procedure TSqliteSchemaTest.SchemaBuilds;
begin
  BuildFile;
  AssertEquals('one empty config row', 1, QueryInt('SELECT count(*) FROM cqrlog_config'));
  AssertEquals('ok', QueryStr('SELECT integrity_check FROM pragma_integrity_check'))
end;

procedure TSqliteSchemaTest.ConnectionPragmas;
begin
  AssertEquals('wal', LowerCase(QueryStr('SELECT journal_mode FROM pragma_journal_mode')));
  AssertEquals(1, QueryInt('SELECT foreign_keys FROM pragma_foreign_keys'));
  AssertEquals(cSqliteBusyTimeoutMs, QueryInt('SELECT timeout FROM pragma_busy_timeout'));
  AssertEquals('FULL', 2, QueryInt('SELECT synchronous FROM pragma_synchronous'))
end;

procedure TSqliteSchemaTest.MissingFileIsNotCreated;
var
  c : TCqrSqliteConnection;
  Missing : String;
  Failed : Boolean;
begin
  Missing := GetTempFileName(GetTempDir(False), 'cqrmissing') + '.cqrlog';
  DeleteFile(Missing);
  c := TCqrSqliteConnection.Create(nil);
  try
    c.DatabaseName := Missing;
    Failed := False;
    try
      c.Connected := True
    except
      Failed := True
    end;
    AssertTrue('opening a missing log must fail', Failed);
    AssertFalse('and must not leave an empty file behind', FileExists(Missing))
  finally
    c.Free;
    DeleteFile(Missing)
  end
end;

procedure TSqliteSchemaTest.VersionRows;
begin
  BuildFile;
  ExecAll(SqliteVersionSql(21, 8));
  AssertEquals(21, QueryInt('SELECT nr FROM db_version'));
  AssertEquals(8, QueryInt('SELECT nr FROM ' + CommonTableFor(dbSQLite, 'db_version')))
end;

procedure TSqliteSchemaTest.TablesMatchMySQL;
var
  My : TMySqlSchema;
  Expected, Actual : TStringList;
  i : Integer;
begin
  BuildFile;
  My := LoadMySqlSchema(False);
  Expected := TStringList.Create;
  Actual := TStringList.Create;
  try
    for i := 0 to My.Columns.Count-1 do
      Expected.Add(My.Columns.Names[i]);
    Expected.Sort;
    if not FTr.Active then FTr.StartTransaction;
    FQ.SQL.Text := 'SELECT name FROM sqlite_master WHERE type = ''table'' ' +
                   'AND name NOT LIKE ''sqlite_%'' ORDER BY name';
    FQ.Open;
    while not FQ.EOF do
    begin
      Actual.Add(FQ.Fields[0].AsString);
      FQ.Next
    end;
    FQ.Close;
    Actual.Sort;
    AssertEquals(Expected.Text, Actual.Text)
  finally
    My.Free;
    Expected.Free;
    Actual.Free
  end
end;

procedure TSqliteSchemaTest.ColumnsMatchMySQL;
var
  My : TMySqlSchema;
  i : Integer;
  Table : String;
begin
  BuildFile;
  My := LoadMySqlSchema(False);
  try
    AssertTrue('parsed scCommon+scLog', My.Columns.Count > 25);
    for i := 0 to My.Columns.Count-1 do
    begin
      Table := My.Columns.Names[i];
      AssertEquals(Table, My.Columns.ValueFromIndex[i], SqliteColumns(Table))
    end
  finally
    My.Free
  end
end;

procedure TSqliteSchemaTest.IndexesMatchMySQL;
var
  My : TMySqlSchema;
  i : Integer;
  Actual : TStringList;
begin
  BuildFile;
  My := LoadMySqlSchema(False);
  Actual := TStringList.Create;
  Actual.Sorted := True;
  Actual.Duplicates := dupAccept;
  try
    for i := 0 to My.Columns.Count-1 do
      Actual.Text := Actual.Text + SqliteIndexes(My.Columns.Names[i]);
    AssertTrue('parsed indexes', My.Indexes.Count > 40);
    AssertEquals(My.Indexes.Text, Actual.Text)
  finally
    My.Free;
    Actual.Free
  end
end;

procedure TSqliteSchemaTest.QslExportMatchesMySQL;
var
  My : TMySqlSchema;
begin
  BuildFile;
  ExecAll(SqliteQslExportSql);
  My := LoadMySqlSchema(True);
  try
    AssertEquals(My.Columns.Values['qslexport'], SqliteColumns('qslexport'));
    AssertEquals(My.Indexes.Text, SqliteIndexes('qslexport'))
  finally
    My.Free
  end
end;

procedure TSqliteSchemaTest.QslExportScriptRunsTwice;
begin
  BuildFile;
  ExecAll(SqliteQslExportSql);
  ExecAll(SqliteQslExportSql);
  AssertEquals(0, QueryInt('SELECT count(*) FROM qslexport'))
end;

procedure TSqliteSchemaTest.ViewsWork;
begin
  BuildFile;
  Exec('INSERT INTO dxcc_id (adif,dxcc_ref,country) VALUES (503,''OK'',''Czech Republic'')');
  InsertQso('OK2CQR', 'Q');
  Exec('UPDATE cqrlog_main SET lotw_qslr = ''L'', eqsl_qsl_rcvd = ''E''');
  FTr.Commit;
  AssertEquals('Czech Republic', QueryStr('SELECT country FROM view_cqrlog_main_by_qsodate'));
  AssertEquals('OK', QueryStr('SELECT dxcc_ref FROM view_cqrlog_main_by_callsign'));
  AssertEquals('QLE', QueryStr('SELECT qslr FROM view_cqrlog_main_by_qsodate_asc'))
end;

procedure TSqliteSchemaTest.ViewsOrderQsosOfOneMinuteById;
const
  cIds = 'SELECT group_concat(id_cqrlog_main) FROM (SELECT id_cqrlog_main FROM ';
begin
  BuildFile;
  Exec('INSERT INTO dxcc_id (adif,dxcc_ref,country) VALUES (503,''OK'',''Czech Republic'')');
  InsertQso('OK1A', 'Q');
  InsertQso('OK1B', 'Q');
  InsertQso('OK1C', 'Q');
  AssertEquals('3,2,1', QueryStr(cIds + 'view_cqrlog_main_by_qsodate)'));
  AssertEquals('1,2,3', QueryStr(cIds + 'view_cqrlog_main_by_qsodate_asc)'))
end;

procedure TSqliteSchemaTest.OldViewsAreRebuilt;
begin
  BuildFile;
  AssertEquals('new file', 0, QueryInt(SqliteOldViewsSql));
  Exec('DROP VIEW view_cqrlog_main_by_qsodate');
  AssertEquals('missing', 1, QueryInt(SqliteOldViewsSql));
  Exec('CREATE VIEW view_cqrlog_main_by_qsodate AS SELECT * FROM cqrlog_main ORDER BY qsodate DESC, time_on DESC');
  AssertEquals('without the id', 1, QueryInt(SqliteOldViewsSql));
  ExecAll(SqliteRebuildViewsSql);
  AssertEquals('rebuilt', 0, QueryInt(SqliteOldViewsSql))
end;

procedure TSqliteSchemaTest.ViewQslrIsNullLikeMySQLConcat;
begin
  BuildFile;
  Exec('INSERT INTO dxcc_id (adif,dxcc_ref,country) VALUES (503,''OK'',''Czech Republic'')');
  InsertQso('OK1RR', '<null>');
  FTr.Commit;
  AssertEquals('MySQL concat() with a NULL argument is NULL',
               '<null>', QueryStr('SELECT qslr FROM view_cqrlog_main_by_qsodate'))
end;

procedure TSqliteSchemaTest.OnlineLogTriggers;
begin
  BuildFile;
  ExecAll(SqliteOnlineLogTriggersSql);
  InsertQso('OK2CQR', '');
  Exec('UPDATE cqrlog_main SET callsign = ''OK2CQR/P''');
  Exec('DELETE FROM cqrlog_main');
  FTr.Commit;
  AssertEquals('INSERT,UPDATE,DELETE',
               QueryStr('SELECT group_concat(cmd, '','') FROM (SELECT cmd FROM log_changes ORDER BY id)'));
  AssertEquals('OK2CQR/P', QueryStr('SELECT callsign FROM log_changes WHERE cmd = ''UPDATE'''));
  AssertEquals('OK2CQR', QueryStr('SELECT old_callsign FROM log_changes WHERE cmd = ''UPDATE'''));
  AssertEquals('14.025', QueryStr('SELECT old_freq FROM log_changes WHERE cmd = ''DELETE'''))
end;

procedure TSqliteSchemaTest.ForeignKeySetNull;
begin
  BuildFile;
  Exec('INSERT INTO log_changes (id, cmd) VALUES (7, ''INSERT'')');
  Exec('INSERT INTO upload_status (logname, id_log_changes) VALUES (''HamQTH'', 7)');
  Exec('DELETE FROM log_changes WHERE id = 7');
  FTr.Commit;
  AssertEquals('<null>', QueryStr('SELECT id_log_changes FROM upload_status'))
end;

initialization
  RegisterTest(TSqliteSchemaTest);
end.

(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

{ The SQLite side of uSqlDialect, run against a real SQLite file: the text a
  function returns is only right if SQLite executes it and gets the answer
  MySQL would.  Also the regexp function TCqrSqliteConnection registers. }

unit tSqliteDialectSql;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, DateUtils, fpcunit, testregistry, sqldb, uSqlDialect, uSqliteConnection;

type
  TSqliteDialectSqlTest = class(TTestCase)
  private
    FFile : String;
    FCon : TCqrSqliteConnection;
    FTr : TSQLTransaction;
    FQ : TSQLQuery;
    procedure Exec(const Sql : String);
    function Value(const Sql : String) : String;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure MySqlTextUnchanged;
    procedure TruncateEmptiesTable;
    procedure LastInsertIdIsTheNewRow;
    procedure MinutesSinceUtcCountsRecentQsos;
    procedure WriteLimitOneIsValid;
    procedure RegexpMatches;
    procedure RegexpIsCaseSensitive;
    procedure RegexpNullIsNull;
    procedure RegexpBadPatternIsSqlError;
    procedure CallAlertQuery;
    procedure RegexpPosixClasses;
    procedure RegexpErrorIsReported;
    procedure LikeIsCaseSensitive;
    procedure UpperUsesTheProgramsFunction;
    procedure RoundToIntegerOrdersByFreq;
    procedure LastCharCodeIsCode;
    procedure MySqlTextOfNewFunctions;
  end;

implementation

procedure TSqliteDialectSqlTest.SetUp;
begin
  FFile := GetTempFileName(GetTempDir(False), 'cqrdl') + '.cqrlog';
  FCon := TCqrSqliteConnection.Create(nil);
  FCon.DatabaseName := FFile;
  FCon.AllowCreate := True;
  FTr := TSQLTransaction.Create(nil);
  FTr.DataBase := FCon;
  FCon.Transaction := FTr;
  FQ := TSQLQuery.Create(nil);
  FQ.DataBase := FCon;
  FQ.Transaction := FTr;
  FCon.Connected := True;
  Exec('CREATE TABLE t (id INTEGER PRIMARY KEY AUTOINCREMENT, callsign TEXT, ' +
       'qsodate TEXT, time_off TEXT)')
end;

procedure TSqliteDialectSqlTest.TearDown;
begin
  FQ.Free;
  FCon.Connected := False;
  FTr.Free;
  FCon.Free;
  DeleteFile(FFile);
  DeleteFile(FFile + '-wal');
  DeleteFile(FFile + '-shm')
end;

procedure TSqliteDialectSqlTest.Exec(const Sql : String);
begin
  FQ.Close;
  FQ.SQL.Text := Sql;
  FQ.ExecSQL;
  FTr.Commit
end;

function TSqliteDialectSqlTest.Value(const Sql : String) : String;
begin
  FQ.Close;
  FQ.SQL.Text := Sql;
  FQ.Open;
  if FQ.Fields[0].IsNull then
    Result := 'NULL'
  else
    Result := FQ.Fields[0].AsString;
  FQ.Close;
  FTr.Commit
end;

procedure TSqliteDialectSqlTest.MySqlTextUnchanged;
begin
  AssertEquals('TRUNCATE TABLE club1', TruncateTableFor(dbMySQL, 'club1'));
  AssertEquals('select last_insert_id()', LastInsertIdSqlFor(dbMySQL));
  AssertEquals('timestampdiff(minute,x,utc_timestamp())', MinutesSinceUtcFor(dbMySQL, 'x'));
  AssertEquals(' limit 1', WriteLimitOneFor(dbMySQL))
end;

procedure TSqliteDialectSqlTest.TruncateEmptiesTable;
begin
  Exec('INSERT INTO t (callsign) VALUES (''A''), (''B'')');
  Exec(TruncateTableFor(dbSQLite, 't'));
  AssertEquals('0', Value('SELECT count(*) FROM t'))
end;

procedure TSqliteDialectSqlTest.LastInsertIdIsTheNewRow;
begin
  Exec('INSERT INTO t (callsign) VALUES (''A''), (''B'')');
  FQ.Close;
  FQ.SQL.Text := 'INSERT INTO t (callsign) VALUES (''C'')';
  FQ.ExecSQL;
  AssertEquals('3', Value(LastInsertIdSqlFor(dbSQLite)))
end;

procedure TSqliteDialectSqlTest.MinutesSinceUtcCountsRecentQsos;
var
  Utc : TDateTime;
  Expr : String;
begin
  Utc := LocalTimeToUniversal(Now);
  //5 minutes ago and 2 hours ago, the way CQRLOG stores them
  Exec('INSERT INTO t (callsign, qsodate, time_off) VALUES (''A'', ' +
       QuotedStr(FormatDateTime('yyyy"-"mm"-"dd', Utc - 5/1440)) + ', ' +
       QuotedStr(FormatDateTime('hh":"nn', Utc - 5/1440)) + ')');
  Exec('INSERT INTO t (callsign, qsodate, time_off) VALUES (''B'', ' +
       QuotedStr(FormatDateTime('yyyy"-"mm"-"dd', Utc - 2/24)) + ', ' +
       QuotedStr(FormatDateTime('hh":"nn', Utc - 2/24)) + ')');
  Expr := MinutesSinceUtcFor(dbSQLite, 'concat(qsodate,'' '',time_off)');
  AssertEquals('last 10 minutes', '1', Value('SELECT count(*) FROM t WHERE ' + Expr + ' < 10'));
  AssertEquals('last 60 minutes', '1', Value('SELECT count(*) FROM t WHERE ' + Expr + ' < 60'));
  AssertEquals('last 3 hours', '2', Value('SELECT count(*) FROM t WHERE ' + Expr + ' < 180'))
end;

procedure TSqliteDialectSqlTest.WriteLimitOneIsValid;
begin
  Exec('INSERT INTO t (callsign) VALUES (''A''), (''B'')');
  Exec('UPDATE t SET callsign = ''X'' WHERE id = 1' + WriteLimitOneFor(dbSQLite));
  Exec('DELETE FROM t WHERE id = 2' + WriteLimitOneFor(dbSQLite));
  AssertEquals('X', Value('SELECT group_concat(callsign) FROM t'))
end;

procedure TSqliteDialectSqlTest.RegexpMatches;
begin
  AssertEquals('1', Value('SELECT ''OK1ABC'' REGEXP ''^OK1.*'''));
  AssertEquals('0', Value('SELECT ''DL1ABC'' REGEXP ''^OK1.*'''))
end;

procedure TSqliteDialectSqlTest.RegexpIsCaseSensitive;
begin
  AssertEquals('0', Value('SELECT ''ok1abc'' REGEXP ''^OK1'''))
end;

procedure TSqliteDialectSqlTest.RegexpNullIsNull;
begin
  AssertEquals('NULL', Value('SELECT NULL REGEXP ''^OK1'''))
end;

procedure TSqliteDialectSqlTest.RegexpBadPatternIsSqlError;
var
  Raised : Boolean;
begin
  Raised := False;
  try
    Value('SELECT ''OK1ABC'' REGEXP ''(''');
  except
    on E : Exception do
    begin
      Raised := Pos('regexp', E.Message) > 0;
      FQ.Close;
      FTr.Rollback
    end
  end;
  AssertTrue('a bad pattern is an error, not a silent 0', Raised)
end;

procedure TSqliteDialectSqlTest.CallAlertQuery;
begin
  //dmSqlUserData.SqlCallAlertRegExp: the spotted call against stored patterns
  Exec('INSERT INTO t (callsign) VALUES (''^OK1''), (''DL.*''), (''^W[0-9]$'')');
  AssertEquals('2', Value('SELECT count(*) FROM t WHERE ' + QuotedStr('OK1RR') +
                          ' regexp callsign OR ' + QuotedStr('DL1ABC') + ' regexp callsign'));
  AssertEquals('0', Value('SELECT count(*) FROM t WHERE ' + QuotedStr('W1AW') + ' regexp callsign'))
end;

procedure TSqliteDialectSqlTest.RegexpPosixClasses;
begin
  AssertEquals('1', Value('SELECT ''OK1ABC'' REGEXP ''^OK[[:digit:]][[:alpha:]]+$'''));
  AssertEquals('0', Value('SELECT ''OKAABC'' REGEXP ''^OK[[:digit:]]'''));
  AssertEquals('1', Value('SELECT ''A B'' REGEXP ''A[[:space:]]B'''));
  AssertEquals('^OK\d', SqliteRegexpPattern('^OK\d'))
end;

procedure TSqliteDialectSqlTest.RegexpErrorIsReported;
begin
  AssertEquals('', SqliteRegexpError('^OK[[:digit:]]'));
  AssertTrue('unclosed group', SqliteRegexpError('(') <> '')
end;

procedure TSqliteDialectSqlTest.LikeIsCaseSensitive;
begin
  //utf8mb4_bin on MySQL
  AssertEquals('1', Value('SELECT ''JO70AA'' LIKE ''JO70%'''));
  AssertEquals('0', Value('SELECT ''jo70aa'' LIKE ''JO70%'''))
end;

function TestUpper(const S : String) : String;
begin
  Result := StringReplace(UpperCase(S), 'ř', 'Ř', [rfReplaceAll])
end;

procedure TSqliteDialectSqlTest.UpperUsesTheProgramsFunction;
begin
  FCon.Connected := False;
  SqliteUpperText := @TestUpper;
  try
    FCon.Connected := True;
    AssertEquals('PŘÍBRAM', Value('SELECT upper(''přÍbram'')'));
    AssertEquals('1', Value('SELECT upper(NULL) IS NULL'));
    AssertEquals('', Value('SELECT upper('''')'))
  finally
    SqliteUpperText := nil
  end
end;

procedure TSqliteDialectSqlTest.RoundToIntegerOrdersByFreq;
begin
  Exec('CREATE TABLE f (freq NUMERIC(10,4), call TEXT)');
  Exec('INSERT INTO f VALUES (14.025, ''A''), (3.7, ''B''), (7.5, ''C''), (144.3, ''D'')');
  AssertEquals('4', Value('SELECT ' + RoundToIntegerFor(dbSQLite, '3.7')));
  AssertEquals('8', Value('SELECT ' + RoundToIntegerFor(dbSQLite, '7.5')));
  AssertEquals('B', Value('SELECT call FROM f ORDER BY ' + RoundToIntegerFor(dbSQLite, 'freq') + ' LIMIT 1'));
  AssertEquals('D', Value('SELECT call FROM f ORDER BY ' + RoundToIntegerFor(dbSQLite, 'freq') + ' DESC LIMIT 1'))
end;

procedure TSqliteDialectSqlTest.LastCharCodeIsCode;
begin
  Exec('INSERT INTO t (callsign) VALUES (''OK2CQR'')');
  AssertEquals(IntToStr(Ord('R')), Value('SELECT ' + LastCharCodeFor(dbSQLite, 'callsign') + ' FROM t'))
end;

procedure TSqliteDialectSqlTest.MySqlTextOfNewFunctions;
begin
  AssertEquals('convert(freq,signed)', RoundToIntegerFor(dbMySQL, 'freq'));
  AssertEquals('ASCII(MID(callsign,LENGTH(callsign),1))', LastCharCodeFor(dbMySQL, 'callsign'))
end;

initialization
  RegisterTest(TSqliteDialectSqlTest);

end.

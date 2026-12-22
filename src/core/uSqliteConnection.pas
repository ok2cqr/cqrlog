(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

{ An SQLite connection configured the way CQRLOG needs it, on every connect.

  The settings are not tuning, they are requirements measured with
  tools/sqlite-probe (docs/proposals/sqlite-backend-feasibility.md):

    busy_timeout   without it the RBN/band map/upload threads collided 143 758
                   times in 10 s; with it, none
    journal_mode   rollback journal: median write 4.95 s; WAL: under 2 ms
    foreign_keys   off by default in SQLite; upload_status relies on
                   ON DELETE SET NULL

  Transactions behave like on MySQL.  dData keeps more than ten
  TSQLTransaction objects on one connection and leaves some active while
  their dataset is open.  On MySQL they share the session: START TRANSACTION
  commits what the session had pending, COMMIT and ROLLBACK with nothing
  pending do nothing.  SQLite would refuse the second BEGIN; this class
  commits first instead, and ignores COMMIT/ROLLBACK when no transaction is
  open -- the same semantics, so the SQLite backend inherits the program's
  existing behaviour, not a new one.

  The PRAGMAs are applied in DoInternalConnect, so a reconnect (CQRLOG reconnects
  after a lost connection) gets them too.  journal_mode cannot change inside a
  transaction, which is why they go through execsql -- sqlite3_exec directly,
  outside sqldb's transactions.

  SQLite has no REGEXP of its own: "x REGEXP y" calls a function regexp(y, x)
  if the application registers one.  CQRLOG's call alerts use it
  ('OK1ABC' regexp callsign), so every connection gets one, case-sensitive
  like MySQL on the utf8mb4_bin call_alert table.

  One more difference matters: MySQL locks rows, SQLite locks the whole file
  for writing.  A write transaction a connection leaves open is harmless on
  MySQL and stops every other connection's writes on SQLite ("database is
  locked" after busy_timeout).  With TraceSqliteWrites on (--debug=1) every
  connection reports which statement opened a write transaction and when it
  ended, so such a leak shows in the log.

  Snapshots differ too.  A read starts a snapshot that lasts until the
  transaction ends, and dData keeps MainCon's transactions open across user
  actions.  When another connection commits meanwhile (dQTHProfile writes
  through its own), SQLite refuses MainCon's next write in that transaction
  at once with SQLITE_BUSY_SNAPSHOT -- waiting cannot help.  InnoDB writes to
  the current data instead.  So a write that fails that way while the
  transaction has written nothing yet ends the read transaction, starts a new
  one and runs again: nothing is lost, and the write sees current data as on
  MySQL.  (A transaction that has written holds the write lock, so no one
  else can have committed; the case cannot arise with own writes pending.)

  A snapshot also stays while any statement of the connection is still
  running -- a SELECT whose rows were not all fetched.  TSQLQuery.Close calls
  FreeFldBuffers, where the MySQL connector frees the result; sqlite3conn
  does nothing there, so a closed but prepared query kept its statement
  running.  FreeFldBuffers resets it here.  A dataset left open is worse:
  fMain's QSO list fetches 100 rows at a time and stays open, its statement
  running, and with it MainCon's snapshot, through any COMMIT.  So every
  query of the connection reads its whole result at once (PacketRecords
  -1): the statement finishes before the dataset is handed over.  The QSO
  list asks for 500 rows, a local file delivers them in milliseconds, and a
  query that is read to the end anyway costs no more memory than before.

  The library is loaded by its versioned name on Linux: the unversioned
  libsqlite3.so that sqlite3dyn asks for exists only with the -dev package.
  If libsqlite3.so.0 does not load, the unversioned name is tried instead.
  On macOS the copy in the app bundle wins over the system one. }

unit uSqliteConnection;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, DB, sqldb, sqlite3conn;

const
  //concat() and RIGHT JOIN, both used by CQRLOG's SQL, arrived in 3.44 / 3.39
  cMinSqliteVersion       = 3044000;
  cMinSqliteVersionText   = '3.44';
  cSqliteBusyTimeoutMs    = 5000;

type
  ESqliteTooOld = class(Exception);

  TCqrSqliteConnection = class(TSQLite3Connection)
  private
    FAllowCreate : Boolean;
    FTraceName : String;
    FCursorSql : TStringList;
    //cursor -> sqlite3 statement, for FreeFldBuffers
    FCursors, FStmts : TFPList;
    FWriteOpen : Boolean;
    procedure SetAllowCreate(AValue : Boolean);
    function InTransaction : Boolean;
    function TxnState : Integer;
    function WriteTransactionOpen : Boolean;
    procedure TraceWriteEnd;
    procedure TraceRunningStatements;
    procedure TraceState;
  protected
    procedure PrepareStatement(cursor : TSQLCursor; ATransaction : TSQLTransaction;
                               buf : String; AParams : TParams); override;
    procedure UnPrepareStatement(cursor : TSQLCursor); override;
    procedure FreeFldBuffers(cursor : TSQLCursor); override;
    procedure Execute(cursor : TSQLCursor; atransaction : TSQLTransaction; AParams : TParams); override;
    procedure DoInternalConnect; override;
    procedure DoInternalDisconnect; override;
    function StartDBTransaction(trans : TSQLHandle; aParams : String) : Boolean; override;
    function Commit(trans : TSQLHandle) : Boolean; override;
    function RollBack(trans : TSQLHandle) : Boolean; override;
    procedure CommitRetaining(trans : TSQLHandle); override;
    procedure RollBackRetaining(trans : TSQLHandle); override;
  public
    constructor Create(AOwner : TComponent); override;
    destructor Destroy; override;
    { Runs Sql straight through sqlite3_exec, outside sqldb's transactions --
      for the statements SQLite refuses inside one (ATTACH, journal_mode). }
    procedure ExecNoTransaction(const Sql : String);
    { False (the default): connecting to a file that does not exist fails
      instead of silently creating an empty log. }
    property AllowCreate : Boolean read FAllowCreate write SetAllowCreate;
    { How the write trace names this connection (MainCon, LogUploadCon ...). }
    property TraceName : String read FTraceName write FTraceName;
  end;

var
  //report write transactions of every connection on stdout (--debug=1)
  TraceSqliteWrites : Boolean = False;

  //upper case of any UTF-8 text for the SQL function upper(); SQLite itself
  //changes only a-z. Set by the program, this unit does without LazUTF8
  SqliteUpperText : function(const S : String) : String = nil;

{ TRegExpr does not know the POSIX classes ([[:digit:]]) that MySQL takes. }
function SqliteRegexpPattern(const Pattern : String) : String;

{ '' when SQLite can use the pattern, otherwise what is wrong with it. }
function SqliteRegexpError(const Pattern : String) : String;

{ "3.51.0" for messages and the about box; loads the library if needed. }
function SqliteLibraryVersion : String;

{ Points sqlite3dyn at the library name that exists without -dev packages.
  Called by TCqrSqliteConnection.Create; harmless to call again. }
procedure UseInstalledSqliteLibrary;

implementation

uses
  sqlite3dyn, ctypes, dynlibs, RegExpr;

const
  //sqlite3_txn_state (3.34), not in FPC 3.2's sqlite3dyn
  cSqliteTxnRead  = 1;
  cSqliteTxnWrite = 2;
  //SQLITE_BUSY | (2<<8)
  cSqliteBusySnapshot = 517;

type
  TSqliteTxnState = function(db : psqlite3; schema : PAnsiChar) : cint; cdecl;
  TSqliteStmtBusy = function(stmt : psqlite3_stmt) : cint; cdecl;
  TSqliteNextStmt = function(db : psqlite3; stmt : psqlite3_stmt) : psqlite3_stmt; cdecl;
  TSqliteSql = function(stmt : psqlite3_stmt) : PAnsiChar; cdecl;

var
  //loaded here: FPC 3.2.2's sqlite3dyn leaves some of them unloaded (nil)
  SqliteTxnState : TSqliteTxnState = nil;
  SqliteStmtBusy : TSqliteStmtBusy = nil;
  SqliteNextStmt : TSqliteNextStmt = nil;
  SqliteSql      : TSqliteSql = nil;
  SqliteExtraLoaded : Boolean = False;

var
  //every TCqrSqliteConnection, for the trace of a lock error
  AllConnections : TFPList = nil;

procedure TraceAllConnections;
var
  i : Integer;
begin
  if AllConnections <> nil then
    for i := 0 to AllConnections.Count-1 do
      TCqrSqliteConnection(AllConnections[i]).TraceState;
  Flush(Output)
end;

procedure LoadSqliteExtras;
begin
  if SqliteExtraLoaded or (SQLiteLibraryHandle = NilHandle) then
    Exit;
  //sqlite3conn unloads the library when its last connection closes, and
  //loaded again it may get another address: these pointers would then call
  //into nothing. One more reference, never released, keeps it loaded
  InitializeSqlite;
  Pointer(SqliteTxnState) := GetProcedureAddress(SQLiteLibraryHandle, 'sqlite3_txn_state');
  Pointer(SqliteStmtBusy) := GetProcedureAddress(SQLiteLibraryHandle, 'sqlite3_stmt_busy');
  Pointer(SqliteNextStmt) := GetProcedureAddress(SQLiteLibraryHandle, 'sqlite3_next_stmt');
  Pointer(SqliteSql)      := GetProcedureAddress(SQLiteLibraryHandle, 'sqlite3_sql');
  SqliteExtraLoaded := True
end;

function SqliteRegexpPattern(const Pattern : String) : String;
const
  C_CLASSES : array[0..6, 0..1] of String = (('[:digit:]', '0-9'), ('[:alpha:]', 'A-Za-z'),
    ('[:alnum:]', 'A-Za-z0-9'), ('[:upper:]', 'A-Z'), ('[:lower:]', 'a-z'),
    ('[:xdigit:]', '0-9A-Fa-f'), ('[:space:]', '\s'));
var
  i : Integer;
begin
  Result := Pattern;
  if Pos('[:', Pattern) > 0 then
    for i := 0 to High(C_CLASSES) do
      Result := StringReplace(Result, C_CLASSES[i][0], C_CLASSES[i][1], [rfReplaceAll])
end;

function SqliteRegexpError(const Pattern : String) : String;
var
  Re : TRegExpr;
begin
  Result := '';
  Re := TRegExpr.Create(SqliteRegexpPattern(Pattern));
  try
    try
      Re.Compile
    except
      on E : Exception do
        Result := E.Message
    end
  finally
    Re.Free
  end
end;

{ upper(text), see SqliteUpperText.  NULL in, NULL out. }
procedure SqliteUpper(ctx : psqlite3_context; N : cint; V : ppsqlite3_value); cdecl;
var
  S : String;
begin
  if (N <> 1) or (sqlite3_value_type(V[0]) = SQLITE_NULL) then
  begin
    sqlite3_result_null(ctx);
    Exit
  end;
  S := StrPas(sqlite3_value_text(V[0]));
  try
    S := SqliteUpperText(S)
  except
    S := UpperCase(S)
  end;
  sqlite3_result_text(ctx, PAnsiChar(S), Length(S), sqlite3_destructor_type(SQLITE_TRANSIENT))
end;

{ regexp(pattern, subject) for "subject REGEXP pattern".  NULL in, NULL out;
  a bad pattern is an SQL error, as on MySQL.  No exception may leave a
  callback that SQLite calls. }
procedure SqliteRegexp(ctx : psqlite3_context; N : cint; V : ppsqlite3_value); cdecl;
var
  Re : TRegExpr;
  Pattern, Subject, Msg : String;
begin
  if (N <> 2) or (sqlite3_value_type(V[0]) = SQLITE_NULL) or
     (sqlite3_value_type(V[1]) = SQLITE_NULL) then
  begin
    sqlite3_result_null(ctx);
    Exit
  end;
  Pattern := StrPas(sqlite3_value_text(V[0]));
  Subject := StrPas(sqlite3_value_text(V[1]));
  try
    Re := TRegExpr.Create(SqliteRegexpPattern(Pattern));
    try
      Re.ModifierI := False;
      sqlite3_result_int(ctx, Ord(Re.Exec(Subject)))
    finally
      Re.Free
    end
  except
    on E : Exception do
    begin
      //SQLite copies the message
      Msg := 'regexp: ' + E.Message;
      sqlite3_result_error(ctx, PAnsiChar(Msg), -1)
    end
  end
end;

procedure UseInstalledSqliteLibrary;
{$IFDEF LINUX}
var
  h : TLibHandle;
{$ENDIF}
{$IF DEFINED(DARWIN) or DEFINED(WINDOWS)}
var
  Bundled : String;
{$ENDIF}
begin
  {$IFDEF LINUX}
  //libsqlite3.so.0 has been the soname since SQLite 3.0, on every distro;
  //only a system where it does not load keeps the unversioned name (-dev)
  if SQLiteDefaultLibrary = 'libsqlite3.so' then
  begin
    h := LoadLibrary('libsqlite3.so.0');
    if h <> NilHandle then
    begin
      UnloadLibrary(h);
      SQLiteDefaultLibrary := 'libsqlite3.so.0'
    end
  end
  {$ENDIF}
  {$IFDEF DARWIN}
  //the DMG carries its own copy, like libmariadb: the system library is older
  //than cMinSqliteVersion on some macOS versions
  Bundled := ExtractFilePath(ParamStr(0)) + '../Frameworks/libsqlite3.0.dylib';
  if (SQLiteDefaultLibrary = 'libsqlite3.dylib') and FileExists(Bundled) then
    SQLiteDefaultLibrary := Bundled
  {$ENDIF}
  {$IFDEF WINDOWS}
  //the installer puts sqlite3.dll next to cqrlog.exe; the full path keeps a
  //different copy found on PATH (an older one) from loading instead
  Bundled := ExtractFilePath(ParamStr(0)) + 'sqlite3.dll';
  if (SQLiteDefaultLibrary = 'sqlite3.dll') and FileExists(Bundled) then
    SQLiteDefaultLibrary := Bundled
  {$ENDIF}
end;

function SqliteLibraryVersion : String;
begin
  UseInstalledSqliteLibrary;
  InitializeSqlite(UnicodeString(SQLiteDefaultLibrary));
  try
    Result := StrPas(sqlite3_libversion())
  finally
    ReleaseSqlite
  end
end;

{ TCqrSqliteConnection }

constructor TCqrSqliteConnection.Create(AOwner : TComponent);
begin
  UseInstalledSqliteLibrary;
  inherited Create(AOwner);
  FCursorSql := TStringList.Create;
  FCursors := TFPList.Create;
  FStmts := TFPList.Create;
  SetAllowCreate(False);
  if AllConnections = nil then
    AllConnections := TFPList.Create;
  AllConnections.Add(Self)
end;

destructor TCqrSqliteConnection.Destroy;
begin
  if AllConnections <> nil then
    AllConnections.Remove(Self);
  inherited Destroy;
  FCursorSql.Free;
  FCursors.Free;
  FStmts.Free
end;

procedure TCqrSqliteConnection.TraceState;
begin
  if not Connected then
    Exit;
  Writeln('[SQLite ', FTraceName, '] transaction state ', TxnState);
  TraceRunningStatements
end;

procedure TCqrSqliteConnection.TraceRunningStatements;
var
  St : psqlite3_stmt;
begin
  LoadSqliteExtras;
  if not (Assigned(SqliteStmtBusy) and Assigned(SqliteNextStmt) and Assigned(SqliteSql)) then
    Exit;
  St := SqliteNextStmt(Handle, nil);
  while St <> nil do
  begin
    if SqliteStmtBusy(St) <> 0 then
      Writeln('[SQLite ', FTraceName, '] still running: ', Trim(StrPas(SqliteSql(St))));
    St := SqliteNextStmt(Handle, St)
  end
end;

function TCqrSqliteConnection.TxnState : Integer;
begin
  LoadSqliteExtras;
  if Assigned(SqliteTxnState) and (Handle <> nil) then
    Result := SqliteTxnState(Handle, 'main')
  else
    Result := -1
end;

function TCqrSqliteConnection.WriteTransactionOpen : Boolean;
begin
  Result := TxnState = cSqliteTxnWrite
end;

procedure TCqrSqliteConnection.TraceWriteEnd;
begin
  if FWriteOpen and not WriteTransactionOpen then
  begin
    FWriteOpen := False;
    Writeln('[SQLite ', FTraceName, '] write transaction ended')
  end
end;

procedure TCqrSqliteConnection.PrepareStatement(cursor : TSQLCursor; ATransaction : TSQLTransaction;
                                                buf : String; AParams : TParams);
var
  St : psqlite3_stmt;
  i : Integer;
begin
  //read every result to the end (see the unit header): PacketRecords is used
  //only when rows are fetched, after this
  for i := 0 to DataSetCount-1 do
    if (DataSets[i] is TSQLQuery) and not TSQLQuery(DataSets[i]).UniDirectional then
      TSQLQuery(DataSets[i]).PacketRecords := -1;
  inherited PrepareStatement(cursor, ATransaction, buf, AParams);
  //SQLite keeps a connection's statements newest first
  LoadSqliteExtras;
  if Assigned(SqliteNextStmt) and Assigned(SqliteSql) then
    St := SqliteNextStmt(Handle, nil)
  else
    St := nil;
  //the head is the statement just prepared (its text may differ from buf:
  //sqlite3conn turns :params into ?)
  if (St <> nil) and (FStmts.IndexOf(St) < 0) then
  begin
    FCursors.Add(cursor);
    FStmts.Add(St)
  end;
  if TraceSqliteWrites then
    FCursorSql.AddObject(buf, cursor)
end;

procedure TCqrSqliteConnection.UnPrepareStatement(cursor : TSQLCursor);
var
  i : Integer;
begin
  i := FCursorSql.IndexOfObject(cursor);
  if i >= 0 then
    FCursorSql.Delete(i);
  i := FCursors.IndexOf(cursor);
  if i >= 0 then
  begin
    FCursors.Delete(i);
    FStmts.Delete(i)
  end;
  inherited UnPrepareStatement(cursor)
end;

procedure TCqrSqliteConnection.FreeFldBuffers(cursor : TSQLCursor);
var
  i : Integer;
begin
  inherited FreeFldBuffers(cursor);
  //the dataset is closed: stop its statement, which may still hold rows
  //and with them the read snapshot
  i := FCursors.IndexOf(cursor);
  if i >= 0 then
    sqlite3_reset(psqlite3_stmt(FStmts[i]))
end;

procedure TCqrSqliteConnection.Execute(cursor : TSQLCursor; atransaction : TSQLTransaction;
                                       AParams : TParams);
var
  i : Integer;
begin
  try
    inherited Execute(cursor, atransaction, AParams)
  except
    on E : ESQLDatabaseError do
    begin
      if TraceSqliteWrites then
      begin
        Writeln('[SQLite ', FTraceName, '] error ', E.ErrorCode, ' in transaction state ',
                TxnState, ': ', E.Message);
        TraceAllConnections
      end;
      //a write on a stale read snapshot, nothing of ours to lose: renew it
      if (E.ErrorCode <> cSqliteBusySnapshot) or (TxnState <> cSqliteTxnRead) then
        raise;
      if TraceSqliteWrites then
        Writeln('[SQLite ', FTraceName, '] read snapshot renewed for a write');
      execsql('COMMIT');
      execsql('BEGIN');
      try
        inherited Execute(cursor, atransaction, AParams)
      except
        //a running SELECT keeps the old snapshot through the COMMIT
        if TraceSqliteWrites then
          TraceAllConnections;
        raise
      end
    end
  end;
  if TraceSqliteWrites and (not FWriteOpen) and WriteTransactionOpen then
  begin
    FWriteOpen := True;
    i := FCursorSql.IndexOfObject(cursor);
    if i >= 0 then
      Writeln('[SQLite ', FTraceName, '] write transaction started by: ', Trim(FCursorSql[i]))
    else
      Writeln('[SQLite ', FTraceName, '] write transaction started')
  end
end;

procedure TCqrSqliteConnection.ExecNoTransaction(const Sql : String);
begin
  execsql(Sql)
end;

procedure TCqrSqliteConnection.SetAllowCreate(AValue : Boolean);
begin
  FAllowCreate := AValue;
  if AValue then
    OpenFlags := OpenFlags + [sofCreate]
  else
    OpenFlags := OpenFlags - [sofCreate]
end;

function TCqrSqliteConnection.InTransaction : Boolean;
begin
  Result := sqlite3_get_autocommit(Handle) = 0
end;

function TCqrSqliteConnection.StartDBTransaction(trans : TSQLHandle; aParams : String) : Boolean;
begin
  //MySQL: START TRANSACTION commits what the session had pending
  if InTransaction then
  begin
    execsql('COMMIT');
    TraceWriteEnd
  end;
  Result := inherited StartDBTransaction(trans, aParams)
end;

function TCqrSqliteConnection.Commit(trans : TSQLHandle) : Boolean;
begin
  //already committed by a later StartTransaction on the same connection
  if not InTransaction then
    Exit(True);
  Result := inherited Commit(trans);
  TraceWriteEnd
end;

function TCqrSqliteConnection.RollBack(trans : TSQLHandle) : Boolean;
begin
  if not InTransaction then
    Exit(True);
  Result := inherited RollBack(trans);
  TraceWriteEnd
end;

procedure TCqrSqliteConnection.CommitRetaining(trans : TSQLHandle);
begin
  Commit(trans);
  execsql('BEGIN')
end;

procedure TCqrSqliteConnection.RollBackRetaining(trans : TSQLHandle);
begin
  RollBack(trans);
  execsql('BEGIN')
end;

//sqldb unprepares the statements registered with the connection, then
//forgets them all (TSQLConnection.DoInternalDisconnect clears the list, and
//only setting a dataset's DataBase registers it again).  From the second
//disconnect on -- switching logs a second time -- the datasets' prepared
//statements stayed and sqlite3_close refused to close ("unfinalized
//statements"); MySQL closes regardless.  So every dataset of the connection
//is unprepared here, through sqldb, as the first disconnect does
procedure TCqrSqliteConnection.DoInternalDisconnect;
var
  i : Integer;
begin
  for i := 0 to DataSetCount-1 do
    if DataSets[i] is TCustomSQLQuery then
      TCustomSQLQuery(DataSets[i]).UnPrepare;
  inherited DoInternalDisconnect
end;

procedure TCqrSqliteConnection.DoInternalConnect;
begin
  inherited DoInternalConnect;

  //sqlite3conn prepares with the legacy sqlite3_prepare. A statement prepared
  //that way is not re-prepared when another connection changes the schema
  //(opening a log recreates the views on MainCon): the first query of every
  //other connection then fails with "database schema has changed", and a
  //query kept prepared fails for good, as "not an error" from the second
  //run on. sqlite3_prepare_v2 has the same signature and re-prepares by
  //itself. The library sets the pointer again whenever it is loaded, so it
  //is redirected on every connect, before any statement of this connection
  Pointer(sqlite3_prepare) := Pointer(sqlite3_prepare_v2);

  if sqlite3_libversion_number() < cMinSqliteVersion then
  begin
    DoInternalDisconnect;
    raise ESqliteTooOld.CreateFmt(
      'CQRLOG needs SQLite %s or newer, this system has %s.',
      [cMinSqliteVersionText, StrPas(sqlite3_libversion())])
  end;

  //busy_timeout first: WAL itself takes an exclusive lock for a moment
  execsql('PRAGMA busy_timeout=' + IntToStr(cSqliteBusyTimeoutMs));
  execsql('PRAGMA journal_mode=WAL');
  //FULL, not NORMAL: in WAL mode NORMAL may lose the last commits on a power
  //cut, and a logger writes far too rarely for the fsync to matter
  execsql('PRAGMA synchronous=FULL');
  execsql('PRAGMA foreign_keys=ON');
  //as the utf8mb4_bin columns on MySQL
  execsql('PRAGMA case_sensitive_like=ON');

  if sqlite3_create_function(Handle, 'regexp', 2, SQLITE_UTF8 or SQLITE_DETERMINISTIC,
                             nil, @SqliteRegexp, nil, nil) <> SQLITE_OK then
    raise EDatabaseError.Create('Cannot register the SQLite regexp function');
  if Assigned(SqliteUpperText) and
     (sqlite3_create_function(Handle, 'upper', 1, SQLITE_UTF8 or SQLITE_DETERMINISTIC,
                              nil, @SqliteUpper, nil, nil) <> SQLITE_OK) then
    raise EDatabaseError.Create('Cannot register the SQLite upper function')
end;

end.

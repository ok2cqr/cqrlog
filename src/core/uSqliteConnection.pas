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

  The library is loaded by its versioned name on Linux: the unversioned
  libsqlite3.so that sqlite3dyn asks for exists only with the -dev package. }

unit uSqliteConnection;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, sqldb, sqlite3conn;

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
    procedure SetAllowCreate(AValue : Boolean);
    function InTransaction : Boolean;
  protected
    procedure DoInternalConnect; override;
    function StartDBTransaction(trans : TSQLHandle; aParams : String) : Boolean; override;
    function Commit(trans : TSQLHandle) : Boolean; override;
    function RollBack(trans : TSQLHandle) : Boolean; override;
    procedure CommitRetaining(trans : TSQLHandle); override;
    procedure RollBackRetaining(trans : TSQLHandle); override;
  public
    constructor Create(AOwner : TComponent); override;
    { Runs Sql straight through sqlite3_exec, outside sqldb's transactions --
      for the statements SQLite refuses inside one (ATTACH, journal_mode). }
    procedure ExecNoTransaction(const Sql : String);
    { False (the default): connecting to a file that does not exist fails
      instead of silently creating an empty log. }
    property AllowCreate : Boolean read FAllowCreate write SetAllowCreate;
  end;

{ "3.51.0" for messages and the about box; loads the library if needed. }
function SqliteLibraryVersion : String;

{ Points sqlite3dyn at the library name that exists without -dev packages.
  Called by TCqrSqliteConnection.Create; harmless to call again. }
procedure UseInstalledSqliteLibrary;

implementation

uses
  sqlite3dyn;

procedure UseInstalledSqliteLibrary;
begin
  {$IFDEF LINUX}
  if SQLiteDefaultLibrary = 'libsqlite3.so' then
    SQLiteDefaultLibrary := 'libsqlite3.so.0'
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
  SetAllowCreate(False)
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
    execsql('COMMIT');
  Result := inherited StartDBTransaction(trans, aParams)
end;

function TCqrSqliteConnection.Commit(trans : TSQLHandle) : Boolean;
begin
  //already committed by a later StartTransaction on the same connection
  if not InTransaction then
    Exit(True);
  Result := inherited Commit(trans)
end;

function TCqrSqliteConnection.RollBack(trans : TSQLHandle) : Boolean;
begin
  if not InTransaction then
    Exit(True);
  Result := inherited RollBack(trans)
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

procedure TCqrSqliteConnection.DoInternalConnect;
begin
  inherited DoInternalConnect;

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
  execsql('PRAGMA foreign_keys=ON')
end;

end.

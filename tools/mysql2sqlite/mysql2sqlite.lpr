(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

{ Copies one CQRLOG log from MySQL/MariaDB into an SQLite log file.

  A development tool for the SQLite backend: it makes a file with exactly the
  data of a real log, so the two backends can be compared (ADIF export,
  statistics).  The MySQL databases are only read.  The program itself will
  get the same copy (src/core/uSqliteLogFile) behind a dialog.

  Usage:
    mysql2sqlite --log=17 --out=~/log17.cqrlog
        server, port, user and password from ~/.config/cqrlog/cqrlog_login.cfg
        (works when CQRLOG saves the password)
    mysql2sqlite --host=H --port=P --user=U --password=X --log=N --out=FILE
    --mysql-lib=PATH   the client library, if it is not found
    --list             list the logs and exit }

program mysql2sqlite;

{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  Classes, SysUtils, IniFiles, sqldb, mysql57conn, mysql57dyn,
  uDbCopy, uSqliteLogFile, uSqliteConnection;

const
  //same as dData: TLS optional without certificate check, forced only when
  //the server demands it
  cSSLNoVerify = 'MYSQL_OPT_SSL_VERIFY_SERVER_CERT=0';
  cSSLForceTLS = 'MYSQL_OPT_SSL_ENFORCE=1';
  cErrSecureTransportRequired = 3159;

type
  TReporter = class
    procedure Progress(const Table : String; Rows : Int64);
  end;

var
  Host, Port, User, Pass, OutFile, MySqlLib : String;
  LogNr : Integer;
  ListOnly : Boolean;

procedure TReporter.Progress(const Table : String; Rows : Int64);
begin
  Write(#13'  ', Table, ': ', Rows, '          ')
end;

function Option(const Name : String; const Default : String = '') : String;
var
  i : Integer;
  p : String;
begin
  Result := Default;
  p := '--' + Name + '=';
  for i := 1 to ParamCount do
    if Copy(ParamStr(i), 1, Length(p)) = p then
      Exit(Copy(ParamStr(i), Length(p) + 1, MaxInt))
end;

function HasFlag(const Name : String) : Boolean;
var
  i : Integer;
begin
  for i := 1 to ParamCount do
    if ParamStr(i) = '--' + Name then
      Exit(True);
  Result := False
end;

function ExpandHome(const Path : String) : String;
begin
  if Copy(Path, 1, 2) = '~/' then
    Result := GetUserDir + Copy(Path, 3, MaxInt)
  else
    Result := Path;
  Result := ExpandFileName(Result)
end;

procedure ReadArguments;
var
  ini : TIniFile;
begin
  ini := TIniFile.Create(GetUserDir + '.config/cqrlog/cqrlog_login.cfg');
  try
    //what fDBConnect.LoadLogin uses: the server CQRLOG starts itself, or the
    //saved remote login
    if ini.ReadBool('Login', 'SaveToLocal', True) then
    begin
      Host := Option('host', '127.0.0.1');
      Port := Option('port', '64000');
      User := Option('user', 'cqrlog');
      Pass := Option('password', 'cqrlog')
    end
    else begin
      Host := Option('host', ini.ReadString('Login', 'Server', '127.0.0.1'));
      Port := Option('port', ini.ReadString('Login', 'Port', '3306'));
      User := Option('user', ini.ReadString('Login', 'User', 'cqrlog'));
      Pass := Option('password', ini.ReadString('Login', 'Pass', ''))
    end
  finally
    ini.Free
  end;
  LogNr := StrToIntDef(Option('log'), 0);
  OutFile := Option('out');
  if OutFile <> '' then
    OutFile := ExpandHome(OutFile);
  MySqlLib := Option('mysql-lib');
  ListOnly := HasFlag('list');
  if (not ListOnly) and ((LogNr <= 0) or (OutFile = '')) then
  begin
    Writeln('usage: mysql2sqlite --log=N --out=FILE [--host= --port= --user= --password=] [--mysql-lib=PATH]');
    Writeln('       mysql2sqlite --list');
    Halt(2)
  end
end;

procedure LoadMySqlLibrary;
var
  Lib : String;
begin
  Lib := MySqlLib;
  {$IFDEF DARWIN}
  if Lib = '' then
    if FileExists('/opt/homebrew/lib/libmariadb.3.dylib') then
      Lib := '/opt/homebrew/lib/libmariadb.3.dylib'
    else if FileExists('/opt/homebrew/lib/libmysqlclient.dylib') then
      Lib := '/opt/homebrew/lib/libmysqlclient.dylib'
    else if FileExists('/usr/local/lib/libmysqlclient.dylib') then
      Lib := '/usr/local/lib/libmysqlclient.dylib';
  {$ENDIF}
  if Lib <> '' then
    InitialiseMysql(Lib)
end;

function Connect : TMySQL57Connection;

  procedure Configure(C : TMySQL57Connection; const Ssl : String);
  begin
    C.SkipLibraryVersionCheck := True;
    C.CharSet := 'utf8mb4';
    C.HostName := Host;
    C.Params.Text := 'Port=' + Port + LineEnding + Ssl;
    C.UserName := User;
    C.Password := Pass;
    C.DatabaseName := 'information_schema'
  end;

begin
  Result := TMySQL57Connection.Create(nil);
  Configure(Result, cSSLNoVerify);
  try
    Result.Connected := True
  except
    on E : ESQLDatabaseError do
    begin
      if E.ErrorCode <> cErrSecureTransportRequired then
        raise;
      Result.Connected := False;
      Configure(Result, cSSLNoVerify + LineEnding + cSSLForceTLS);
      Result.Connected := True
    end
  end
end;

function QueryText(Con : TSQLConnection; const Sql : String) : String;
var
  Tr : TSQLTransaction;
  Q : TSQLQuery;
begin
  Tr := TSQLTransaction.Create(nil);
  Q := TSQLQuery.Create(nil);
  try
    Tr.DataBase := Con;
    Q.DataBase := Con;
    Q.Transaction := Tr;
    Q.SQL.Text := Sql;
    Q.Open;
    Result := '';
    while not Q.EOF do
    begin
      if Result <> '' then Result := Result + LineEnding;
      Result := Result + Q.Fields[0].AsString;
      Q.Next
    end;
    Q.Close;
    Tr.Rollback
  finally
    Q.Free;
    Tr.Free
  end
end;

function SqliteCount(const FileName, Table : String) : String;
var
  C : TCqrSqliteConnection;
begin
  C := TCqrSqliteConnection.Create(nil);
  try
    C.DatabaseName := FileName;
    C.Connected := True;
    Result := QueryText(C, 'SELECT count(*) FROM ' + Table);
    C.Connected := False
  finally
    C.Free
  end
end;

var
  Con : TMySQL57Connection;
  Reporter : TReporter;
  Results : TTableCopyResults;
  r : TTableCopyResult;
  LogDb, MySqlQsos : String;
  Triggers, Problems : Boolean;
begin
  ReadArguments;
  LoadMySqlLibrary;
  Writeln('SQLite library ', SqliteLibraryVersion);

  Con := Connect;
  Reporter := TReporter.Create;
  try
    if ListOnly then
    begin
      Writeln(QueryText(Con, 'SELECT concat(log_nr, ''  '', log_name) FROM cqrlog_common.log_list ORDER BY log_nr'));
      Exit
    end;

    LogDb := MySqlLogDbName(LogNr);
    if QueryText(Con, 'SELECT count(*) FROM schemata WHERE schema_name = ' + QuotedStr(LogDb)) = '0' then
    begin
      Writeln('There is no database ', LogDb, ' on ', Host, '.');
      Halt(1)
    end;
    Triggers := QueryText(Con, 'SELECT count(*) FROM triggers WHERE trigger_schema = ' +
                               QuotedStr(LogDb)) <> '0';
    MySqlQsos := QueryText(Con, 'SELECT count(*) FROM ' + LogDb + '.cqrlog_main');

    Writeln('Copying ', LogDb, ' from ', Host, ' to ', OutFile);
    Results := CopyLogToSqliteFile(Con, 'cqrlog_common', LogDb, LogNr, OutFile,
                                   Triggers, @Reporter.Progress);
    Writeln(#13, StringOfChar(' ', 60));

    Problems := False;
    for r in Results do
    begin
      Writeln(Format('  %-20s %8d', [r.Table, r.Rows]));
      if r.ZeroDates > 0 then
        Writeln('      zero dates stored as NULL: ', r.ZeroDates);
      if r.LostColumns <> '' then
      begin
        Writeln('      NOT COPIED, no such column in the SQLite schema: ', r.LostColumns);
        Problems := True
      end;
      if r.DefaultedColumns <> '' then
        Writeln('      not in MySQL, left at default: ', r.DefaultedColumns)
    end;
    if Triggers then
      Writeln('  online log triggers re-created');

    Writeln;
    Writeln('QSOs in MySQL:  ', MySqlQsos);
    Writeln('QSOs in SQLite: ', SqliteCount(OutFile, 'cqrlog_main'));
    if Problems then
      Writeln('Some data was not copied, see above.')
  finally
    Reporter.Free;
    Con.Free
  end
end.

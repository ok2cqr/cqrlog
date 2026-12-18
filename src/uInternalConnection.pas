(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

unit uInternalConnection;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, sqldb, mysql57dyn, mysql57conn, uConnectionInfo,
  uSqlDialect, uSqliteConnection, uMySqlClient;

type
  TinternalConnection = class
  private
    _ConnectionInfo : TConnectionInfo;
    Connection : TSQLConnection;
    TC : TSQLTransaction;

    function  getNewMySQLConnectionObject() : TConnectionName;
    function  getNewMySQLConnection: TConnectionName;
    function  getNewSqliteConnection : TSQLConnection;

    procedure init();
  public
    Q : TSQLQuery;
    //second query sharing the same connection and transaction T - useful when one
    //prepared query (Q) must stay open/prepared while another statement is executed (Q2)
    Q2 : TSQLQuery;
    T : TSQLTransaction;

    constructor Create(ConnectionInfo : TConnectionInfo);
    destructor  Destroy; override;
    //for code that brings its own queries and transactions (copying a log)
    property SqlConnection : TSQLConnection read Connection;
  end;

implementation

constructor TInternalConnection.Create(ConnectionInfo : TConnectionInfo);
begin
  _ConnectionInfo := ConnectionInfo;
  Q := TSQLQuery.Create(nil);
  Q2 := TSQLQuery.Create(nil);
  T := TSQLTransaction.Create(nil);
  TC := TSQLTransaction.Create(nil);

  init();
end;

procedure TinternalConnection.init();
begin
  if DbBackend = dbSQLite then
    Connection := getNewSqliteConnection()
  else
    Connection := getNewMySQLConnection();
  T.DataBase := Connection;
  Q.DataBase := Connection;
  Q.Transaction := T;
  Q2.DataBase := Connection;
  Q2.Transaction := T;
  T.Action := caNone;
end;

function TInternalConnection.getNewMySQLConnectionObject() : TConnectionName;
var
  Conn : TMySQL57Connection;
begin
  Conn := TMySQL57Connection.Create(nil);
  Conn.SkipLibraryVersionCheck := True;
  Conn.KeepConnection := True;

  Result := Conn;
end;

function TInternalConnection.getNewMySQLConnection : TConnectionName;
const
  //MYSQL_OPT_SSL_VERIFY_SERVER_CERT=0 lets mariadb-connector-c >= 3.4 connect
  //to a no-TLS server (plain MYSQL_OPT_SSL_ENFORCE=0 is NOT enough). Force TLS
  //only on retry if the server mandates it. (Mirrors dData.OpenConnections.)
  cSSLNoVerify = 'MYSQL_OPT_SSL_VERIFY_SERVER_CERT=0';  //TLS optional, no cert check
  cSSLForceTLS = 'MYSQL_OPT_SSL_ENFORCE=1';             //require TLS (retry only)
  cErrSecureTransportRequired = 3159;                   //ER_SECURE_TRANSPORT_REQUIRED
var
  Conn : TConnectionName;

  procedure Configure(const sslParam : String);
  begin
    Conn.CharSet      := 'utf8mb4'; //as dData.OpenConnections: emoji need 4 bytes
    Conn.HostName     := _ConnectionInfo.HostName;
    Conn.Params.Text  := 'Port=' + _ConnectionInfo.Port + LineEnding + sslParam + MySqlPluginDirParam;
    Conn.UserName     := _ConnectionInfo.UserName;
    Conn.Password     := _ConnectionInfo.Password;
    Conn.DatabaseName := 'information_schema';
  end;

begin
  Conn := getNewMySQLConnectionObject();
  try
  Conn.Transaction := TC;

  // This connects to the SAME server as the main app. Prefer plaintext;
  // mariadb-connector-c >= 3.4 enforces TLS by default and would break the
  // common no-TLS server with "SSL is required". If the server instead
  // mandates TLS (require_secure_transport=ON) it rejects plaintext with
  // errno 3159, so retry once with TLS enforced. (Mirrors dData.OpenConnections.)
  Configure(cSSLNoVerify);
  try
    Conn.Connected := true;
  except
    on E : ESQLDatabaseError do
    begin
      if E.ErrorCode <> cErrSecureTransportRequired then
        raise;
      Conn.Connected := false;
      Configure(cSSLNoVerify + LineEnding + cSSLForceTLS);
      Conn.Connected := true;
    end;
  end;

  UseStandardEscaping;
  Conn.ExecuteDirect(
    //as cDBSessionSetupSql in dData: a backslash in a value is not an escape
    'SET SESSION sql_mode=(SELECT CONCAT(REPLACE(@@sql_mode,'+QuotedStr('ONLY_FULL_GROUP_BY')+','+QuotedStr('')+'),'+QuotedStr(',NO_BACKSLASH_ESCAPES')+'));'
  );

  //no log opened yet (File -> Open log at start): the server only
  if _ConnectionInfo.DatabaseName <> '' then
    Conn.ExecuteDirect('use ' + _ConnectionInfo.DatabaseName);
  except
    Conn.Free;
    raise
  end;

  Result := Conn;
end;

//SQLite: ConnectionInfo.DatabaseName is the log file; there is no server,
//no login and no `use`, the one file holds the shared tables too
function TInternalConnection.getNewSqliteConnection : TSQLConnection;
var
  Conn : TCqrSqliteConnection;
begin
  Conn := TCqrSqliteConnection.Create(nil);
  try
    Conn.TraceName    := 'InternalConnection';
    Conn.Transaction  := TC;
    Conn.DatabaseName := _ConnectionInfo.DatabaseName;
    Conn.Connected    := True
  except
    Conn.Free;
    raise
  end;
  Result := Conn
end;

destructor TInternalConnection.Destroy;
begin
  inherited;

  //also runs when Create failed to connect: Connection is nil then, and an
  //AV here used to replace the real error
  if Assigned(Q) then Q.Close;
  if Assigned(Q2) then Q2.Close;
  if Assigned(Connection) then
    Connection.Close(True);
  FreeAndNil(Q);
  FreeAndNil(Q2);
  FreeAndNil(T);
  FreeAndNil(Connection);
  FreeAndNil(TC);
end;

end.


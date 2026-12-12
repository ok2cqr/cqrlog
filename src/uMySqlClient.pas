(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

{ The MySQL/MariaDB client library that comes with CQRLOG on Windows.

  The installer puts MariaDB Connector/C (libmariadb.dll) next to cqrlog.exe
  and its authentication plugins (caching_sha2_password for MySQL 8,
  client_ed25519 and parsec for MariaDB, ...) into ..\lib\plugin.
  FPC looks for libmysql.dll, so the bundled library is loaded first under
  its own name; every later connection then uses it.

  The plugin directory goes to each connection as the MYSQL_PLUGIN_DIR
  option. The MARIADB_PLUGIN_DIR environment variable would not do: the
  C runtime copies the environment when it is first used, and OpenSSL uses
  it before any connection is made.

  On other systems both do nothing: the client library and its plugins come
  from the system. }

unit uMySqlClient;

{$mode objfpc}{$H+}

interface

//loads the bundled client library; returns its path, or '' when there is
//none (the system one is used then)
function LoadBundledMySqlClient : String;

//'' or a line for TSQLConnection.Params, with the LineEnding before it
function MySqlPluginDirParam : String;

implementation

uses
  SysUtils, mysql57dyn;

function LoadBundledMySqlClient : String;
{$IFDEF WINDOWS}
var
  lib : String;
{$ENDIF}
begin
  Result := '';
  {$IFDEF WINDOWS}
  lib := ExtractFilePath(ParamStr(0)) + 'libmariadb.dll';
  if FileExists(lib) then
  begin
    InitialiseMysql(lib);
    Result := lib
  end
  {$ENDIF}
end;

function MySqlPluginDirParam : String;
{$IFDEF WINDOWS}
var
  dir : String;
{$ENDIF}
begin
  Result := '';
  {$IFDEF WINDOWS}
  dir := ExpandFileName(ExtractFilePath(ParamStr(0)) + '..\lib\plugin');
  if DirectoryExists(dir) then
    Result := LineEnding + 'MYSQL_PLUGIN_DIR=' + dir
  {$ENDIF}
end;

end.

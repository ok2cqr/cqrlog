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
  from the system.

  UseStandardEscaping is for all systems. CQRLOG's sessions run with
  NO_BACKSLASH_ESCAPES, and there mysql_real_escape_string of the MySQL client
  (libmysqlclient 5.7.6 and newer: the AppImage, Homebrew) refuses to work. FPC
  does not see the error and every text parameter of a query would be saved
  as ''. The MariaDB client has no such problem. }

unit uMySqlClient;

{$mode objfpc}{$H+}

interface

//loads the bundled client library; returns its path, or '' when there is
//none (the system one is used then)
function LoadBundledMySqlClient : String;

//'' or a line for TSQLConnection.Params, with the LineEnding before it
function MySqlPluginDirParam : String;

//FPC escapes query parameters by doubling apostrophes, whatever the client
//library does; call it when NO_BACKSLASH_ESCAPES is set for a connection
procedure UseStandardEscaping;

implementation

uses
  SysUtils, ctypes, mysql57dyn, uSqlDialect;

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

//in place of mysql_real_escape_string, so its parameters
function EscapeParam(mysql : PMYSQL; fto, from : PChar; length : culong) : culong; cdecl;
begin
  Result := EscapeApostrophes(fto, from, length)
end;

procedure UseStandardEscaping;
begin
  if Pointer(mysql_real_escape_string) = Pointer(@EscapeParam) then
    exit;
  //one more reference: without it the library would be unloaded with the last
  //connection, and loading it again would bring its own function back
  InitialiseMysql;
  Pointer(mysql_real_escape_string) := Pointer(@EscapeParam)
end;

end.

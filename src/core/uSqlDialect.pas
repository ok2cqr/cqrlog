(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

{ The places where CQRLOG's SQL differs between MySQL/MariaDB and SQLite.

  MySQL keeps one shared database (cqrlog_common) plus one database per log.
  SQLite keeps everything of one log in ONE file -- the shared tables are
  copied into every log file, so a user never has to know about two files.
  That is why a reference to a shared table goes through CommonTable: on MySQL
  it stays qualified (cqrlog_common.bands), on SQLite it is the bare name.

  The only table name both halves use is db_version; in an SQLite log file the
  shared one is called common_db_version.

  DbBackend is the backend of the running program.  dData sets it once, before
  any connection is made; the MySQL default keeps every existing installation
  behaving exactly as before. }

unit uSqlDialect;

{$mode objfpc}{$H+}

interface

type
  TDbBackend = (dbMySQL, dbSQLite);

var
  DbBackend : TDbBackend = dbMySQL;

const
  //the name of the shared database on MySQL; on SQLite it does not exist
  cCommonDb = 'cqrlog_common';
  //the shared db_version table inside an SQLite log file
  cSqliteCommonVersionTable = 'common_db_version';

{ A shared table as the current backend spells it in SQL. }
function CommonTable(const TableName : String) : String;
function CommonTableFor(Backend : TDbBackend; const TableName : String) : String;

{ The name of an index on Table.  MySQL scopes index names to the table and the
  existing logs carry the short names, so they stay; SQLite scopes them to the
  whole file, where scLog alone would create `adif` twice. }
function IndexName(const Table, Name : String) : String;
function IndexNameFor(Backend : TDbBackend; const Table, Name : String) : String;

{ The value stored in cqrlog_login.cfg ([Login] Backend). Anything unknown,
  including a missing key, is MySQL. }
function BackendToConfig(Backend : TDbBackend) : String;
function BackendFromConfig(const Value : String) : TDbBackend;

implementation

uses
  SysUtils;

function CommonTableFor(Backend : TDbBackend; const TableName : String) : String;
begin
  case Backend of
    dbMySQL  : Result := cCommonDb + '.' + TableName;
    dbSQLite :
      if SameText(TableName, 'db_version') then
        Result := cSqliteCommonVersionTable
      else
        Result := TableName
  end
end;

function CommonTable(const TableName : String) : String;
begin
  Result := CommonTableFor(DbBackend, TableName)
end;

function IndexNameFor(Backend : TDbBackend; const Table, Name : String) : String;
begin
  case Backend of
    dbMySQL  : Result := Name;
    dbSQLite : Result := Table + '_' + Name
  end
end;

function IndexName(const Table, Name : String) : String;
begin
  Result := IndexNameFor(DbBackend, Table, Name)
end;

function BackendToConfig(Backend : TDbBackend) : String;
begin
  case Backend of
    dbMySQL  : Result := 'mysql';
    dbSQLite : Result := 'sqlite'
  end
end;

function BackendFromConfig(const Value : String) : TDbBackend;
begin
  if SameText(Trim(Value), 'sqlite') then
    Result := dbSQLite
  else
    Result := dbMySQL
end;

end.

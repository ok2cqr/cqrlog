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

{ Copies Len bytes of Src to Dst with every apostrophe doubled, the escaping
  of the SQL standard, and ends Dst with #0.  Dst needs 2*Len+1 bytes; returns
  the length without the #0.  Right for MySQL only with NO_BACKSLASH_ESCAPES. }
function EscapeApostrophes(Dst, Src : PChar; Len : SizeUInt) : SizeUInt;

{ The name of an index on Table.  MySQL scopes index names to the table and the
  existing logs carry the short names, so they stay; SQLite scopes them to the
  whole file, where scLog alone would create `adif` twice. }
function IndexName(const Table, Name : String) : String;
function IndexNameFor(Backend : TDbBackend; const Table, Name : String) : String;

{ The value stored in cqrlog_login.cfg ([Login] Backend). Anything unknown,
  including a missing key, is MySQL. }
function BackendToConfig(Backend : TDbBackend) : String;
function BackendFromConfig(const Value : String) : TDbBackend;

{ Empties a table.  SQLite has no TRUNCATE; DELETE without WHERE is its
  equivalent (and also fast). }
function TruncateTable(const Table : String) : String;
function TruncateTableFor(Backend : TDbBackend; const Table : String) : String;

{ The id the last INSERT on this connection generated. }
function LastInsertIdSql : String;
function LastInsertIdSqlFor(Backend : TDbBackend) : String;

{ Whole minutes from the text date-time expression Expr ('YYYY-MM-DD HH:MM')
  to now in UTC -- MySQL timestampdiff(minute, Expr, utc_timestamp()). }
function MinutesSinceUtc(const Expr : String) : String;
function MinutesSinceUtcFor(Backend : TDbBackend; const Expr : String) : String;

{ ' limit 1' after an UPDATE/DELETE on MySQL.  SQLite only knows it when
  compiled with SQLITE_ENABLE_UPDATE_DELETE_LIMIT, which distributions leave
  out, so there the statement must not need it (the WHERE has to be unique). }
function WriteLimitOne : String;
function WriteLimitOneFor(Backend : TDbBackend) : String;

{ Expr (a number) rounded to a whole number, for ORDER BY -- MySQL
  convert(Expr,signed). }
function RoundToInteger(const Expr : String) : String;
function RoundToIntegerFor(Backend : TDbBackend; const Expr : String) : String;

{ The character code of the last character of the text Expr -- MySQL
  ASCII(MID(Expr,LENGTH(Expr),1)); SQLite has neither ASCII nor MID. }
function LastCharCode(const Expr : String) : String;
function LastCharCodeFor(Backend : TDbBackend; const Expr : String) : String;

implementation

uses
  SysUtils;

function EscapeApostrophes(Dst, Src : PChar; Len : SizeUInt) : SizeUInt;
var
  Start : PChar;
begin
  Start := Dst;
  while Len > 0 do
  begin
    if Src^ = '''' then
    begin
      Dst^ := '''';
      inc(Dst)
    end;
    Dst^ := Src^;
    inc(Dst);
    inc(Src);
    dec(Len)
  end;
  Dst^ := #0;
  Result := Dst - Start
end;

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

function TruncateTableFor(Backend : TDbBackend; const Table : String) : String;
begin
  case Backend of
    dbMySQL  : Result := 'TRUNCATE TABLE ' + Table;
    dbSQLite : Result := 'DELETE FROM ' + Table
  end
end;

function TruncateTable(const Table : String) : String;
begin
  Result := TruncateTableFor(DbBackend, Table)
end;

function LastInsertIdSqlFor(Backend : TDbBackend) : String;
begin
  case Backend of
    dbMySQL  : Result := 'select last_insert_id()';
    dbSQLite : Result := 'select last_insert_rowid()'
  end
end;

function LastInsertIdSql : String;
begin
  Result := LastInsertIdSqlFor(DbBackend)
end;

function MinutesSinceUtcFor(Backend : TDbBackend; const Expr : String) : String;
begin
  case Backend of
    dbMySQL  : Result := 'timestampdiff(minute,' + Expr + ',utc_timestamp())';
    //julianday('now') is UTC; cast truncates toward zero like timestampdiff
    dbSQLite : Result := 'cast((julianday(''now'')-julianday(' + Expr + '))*1440 as integer)'
  end
end;

function MinutesSinceUtc(const Expr : String) : String;
begin
  Result := MinutesSinceUtcFor(DbBackend, Expr)
end;

function WriteLimitOneFor(Backend : TDbBackend) : String;
begin
  case Backend of
    dbMySQL  : Result := ' limit 1';
    dbSQLite : Result := ''
  end
end;

function WriteLimitOne : String;
begin
  Result := WriteLimitOneFor(DbBackend)
end;

function RoundToIntegerFor(Backend : TDbBackend; const Expr : String) : String;
begin
  case Backend of
    dbMySQL  : Result := 'convert(' + Expr + ',signed)';
    //round() returns a real; MySQL rounds half away from zero, so does round()
    dbSQLite : Result := 'cast(round(' + Expr + ') as integer)'
  end
end;

function RoundToInteger(const Expr : String) : String;
begin
  Result := RoundToIntegerFor(DbBackend, Expr)
end;

function LastCharCodeFor(Backend : TDbBackend; const Expr : String) : String;
begin
  case Backend of
    dbMySQL  : Result := 'ASCII(MID(' + Expr + ',LENGTH(' + Expr + '),1))';
    dbSQLite : Result := 'unicode(substr(' + Expr + ',-1))'
  end
end;

function LastCharCode(const Expr : String) : String;
begin
  Result := LastCharCodeFor(DbBackend, Expr)
end;

end.

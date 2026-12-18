(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

{ The MySQL spellings must stay exactly what the SQL had before uSqlDialect
  existed -- existing logs and tools/sql-inventory depend on them. }

unit tSqlDialect;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, uSqlDialect;

type
  TSqlDialectTest = class(TTestCase)
  private
    FSaved : TDbBackend;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure DefaultIsMySQL;
    procedure CommonTableMySQLIsQualified;
    procedure CommonTableSQLiteIsBare;
    procedure CommonDbVersionIsRenamedOnSQLite;
    procedure CommonTableFollowsGlobalBackend;
    procedure IndexNameMySQLUnchanged;
    procedure IndexNameSQLitePrefixed;
    procedure ConfigRoundTrip;
    procedure EscapeDoublesApostrophesOnly;
    procedure ConfigUnknownIsMySQL;
  end;

implementation

procedure TSqlDialectTest.SetUp;
begin
  FSaved := DbBackend
end;

procedure TSqlDialectTest.TearDown;
begin
  DbBackend := FSaved
end;

procedure TSqlDialectTest.EscapeDoublesApostrophesOnly;

  function Esc(const s : String) : String;
  begin
    SetLength(Result, 2*Length(s)+1);
    SetLength(Result, EscapeApostrophes(PChar(Result), PChar(s), Length(s)))
  end;

begin
  AssertEquals('', Esc(''));
  AssertEquals('2019-07-01', Esc('2019-07-01'));
  AssertEquals('O''''Brien', Esc('O''Brien'));
  AssertEquals('''''''''', Esc(''''''));
  AssertEquals('AC\DC\', Esc('AC\DC\'));
  AssertEquals('#0 is data, not the end', 'a'#0'''''b', Esc('a'#0'''b'))
end;

procedure TSqlDialectTest.DefaultIsMySQL;
begin
  AssertTrue('existing installations must stay on MySQL', FSaved = dbMySQL)
end;

procedure TSqlDialectTest.CommonTableMySQLIsQualified;
begin
  AssertEquals('cqrlog_common.dxcc_ref', CommonTableFor(dbMySQL, 'dxcc_ref'));
  AssertEquals('cqrlog_common.db_version', CommonTableFor(dbMySQL, 'db_version'))
end;

procedure TSqlDialectTest.CommonTableSQLiteIsBare;
begin
  AssertEquals('dxcc_ref', CommonTableFor(dbSQLite, 'dxcc_ref'));
  AssertEquals('bands', CommonTableFor(dbSQLite, 'bands'))
end;

procedure TSqlDialectTest.CommonDbVersionIsRenamedOnSQLite;
begin
  AssertEquals('common_db_version', CommonTableFor(dbSQLite, 'db_version'))
end;

procedure TSqlDialectTest.CommonTableFollowsGlobalBackend;
begin
  DbBackend := dbMySQL;
  AssertEquals('cqrlog_common.bands', CommonTable('bands'));
  DbBackend := dbSQLite;
  AssertEquals('bands', CommonTable('bands'))
end;

procedure TSqlDialectTest.IndexNameMySQLUnchanged;
begin
  AssertEquals('callsign', IndexNameFor(dbMySQL, 'cqrlog_main', 'callsign'))
end;

procedure TSqlDialectTest.IndexNameSQLitePrefixed;
begin
  AssertEquals('cqrlog_main_adif', IndexNameFor(dbSQLite, 'cqrlog_main', 'adif'));
  AssertEquals('dxcc_id_adif', IndexNameFor(dbSQLite, 'dxcc_id', 'adif'))
end;

procedure TSqlDialectTest.ConfigRoundTrip;
begin
  AssertTrue(BackendFromConfig(BackendToConfig(dbSQLite)) = dbSQLite);
  AssertTrue(BackendFromConfig(BackendToConfig(dbMySQL)) = dbMySQL);
  AssertTrue(BackendFromConfig(' SQLite ') = dbSQLite)
end;

procedure TSqlDialectTest.ConfigUnknownIsMySQL;
begin
  AssertTrue(BackendFromConfig('') = dbMySQL);
  AssertTrue(BackendFromConfig('postgres') = dbMySQL)
end;

initialization
  RegisterTest(TSqlDialectTest);
end.

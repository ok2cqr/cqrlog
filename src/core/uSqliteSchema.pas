(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

{ CQRLOG's schema for an SQLite log file.

  One log = one file: the shared tables (scCommon in dData.lfm) and the log
  tables (scLog) live side by side.  The MySQL DDL in dData.lfm stays the
  master copy for MySQL; this unit is its SQLite translation and the test
  tSqliteSchema compares the two column by column, so a migration that adds a
  column to only one of them fails `make test`.

  What the translation changes, and why:

    INT AUTO_INCREMENT PRIMARY KEY -> INTEGER PRIMARY KEY AUTOINCREMENT
        The only spelling SQLite accepts for a rowid alias.
    LONGTEXT                       -> TEXT
        sqldb maps declared types by prefix; TEXT is ftMemo like LONGTEXT on
        MySQL, LONGTEXT itself is unknown to sqlite3conn.
    COLLATE 'utf8mb4_bin', ENGINE  -> dropped
        BINARY, SQLite's default, is what utf8mb4_bin means.
    ALTER TABLE x ADD INDEX        -> CREATE INDEX
    index names                    -> IndexNameFor(dbSQLite, ...), table_name
        MySQL scopes an index name to its table, SQLite to the whole file.
    shared db_version              -> common_db_version
        The only table name scCommon and scLog share.
    concat(a,b,c) in the views     -> a || b || c
        Not about old SQLite versions: MySQL's concat() is NULL when any
        argument is NULL, SQLite's concat() skips NULLs; || behaves like
        MySQL's concat().
    triggers                       -> body wrapped in BEGIN ... END, one
                                      statement per array element

  Other declared types (VARCHAR(n), NUMERIC(10,4), SMALLINT, DATE, int(11))
  are left exactly as on MySQL, so sqldb creates the same field types and
  sizes on both backends.  NUMERIC(10,4) is not enforced by SQLite -- what that
  does to frequency comparisons is measured in tools/sqlite-probe. }

unit uSqliteSchema;

{$mode objfpc}{$H+}

interface

uses
  SysUtils;

{ Everything a new, empty log file needs: shared tables, log tables, indexes,
  views and the empty cqrlog_config row.  Version rows are separate
  (SqliteVersionSql), the reference data (DXCC, IOTA, QSL managers, bands) is
  loaded by the program as for MySQL. }
function SqliteLogFileSql : TStringArray;

{ Drops the three QSO views and creates them again. }
function SqliteRebuildViewsSql : TStringArray;

{ Count of the QSO views by date that are missing or were created before the id
  was a part of their order. }
function SqliteOldViewsSql : String;

const
  { The database versions of this CQRLOG, MySQL and SQLite alike. }
  cLogDbVersion = 21;
  cCommonDbVersion = 8;
  { SQLite log files exist since these versions. }
  cFirstSqliteLogVersion = 21;
  cFirstSqliteCommonVersion = 8;

{ The statements that bring an SQLite log file from version Version-1 to
  Version, the counterpart of TdmData.UpgradeMainDatabase and
  UpgradeCommonDatabase on MySQL.  Who raises a version above adds its step
  here as well; tLogRestore fails without it. }
function SqliteLogUpgradeSql(Version : Integer) : TStringArray;
function SqliteCommonUpgradeSql(Version : Integer) : TStringArray;

{ The rows of db_version and common_db_version for a fresh file. }
function SqliteVersionSql(MainVersion, CommonVersion : Integer) : TStringArray;

{ The three online-log triggers (scOnlineLogTriggers), one per element. }
function SqliteOnlineLogTriggersSql : TStringArray;

{ The temporary qslexport table and its indexes (scQSLExport). }
function SqliteQslExportSql : TStringArray;

implementation

uses
  uSqlDialect, uSqlText;

function Idx(const Table, Name, Columns : String) : String;
begin
  Result := 'CREATE INDEX ' + IndexNameFor(dbSQLite, Table, Name) +
            ' ON ' + Table + '(' + Columns + ')'
end;

procedure Add(var List : TStringArray; const Sql : String);
begin
  SetLength(List, Length(List) + 1);
  List[High(List)] := Sql
end;

procedure AddClubTable(var List : TStringArray; const Table : String);
begin
  Add(List,
    'CREATE TABLE ' + Table + ' (' +
    ' id_' + Table + ' INTEGER PRIMARY KEY AUTOINCREMENT,' +
    ' club_nr VARCHAR(100) DEFAULT '''',' +
    ' clubcall VARCHAR(100) DEFAULT '''',' +
    ' fromdate DATE,' +
    ' todate DATE)');
  Add(List, Idx(Table, 'club_nr', 'club_nr'));
  Add(List, Idx(Table, 'fromdate', 'fromdate'));
  Add(List, Idx(Table, 'todate', 'todate'));
  Add(List, Idx(Table, 'clubcall', 'clubcall'))
end;

procedure AddZipTable(var List : TStringArray; const Table : String);
begin
  Add(List,
    'CREATE TABLE ' + Table + ' (' +
    ' id_' + Table + ' INTEGER PRIMARY KEY AUTOINCREMENT,' +
    ' zip VARCHAR(20) DEFAULT '''',' +
    ' county VARCHAR(100) DEFAULT '''')');
  Add(List, Idx(Table, 'zip', 'zip'))
end;

procedure AddCommonTables(var List : TStringArray);
begin
  Add(List,
    'CREATE TABLE bands (' +
    ' id_bands INTEGER PRIMARY KEY AUTOINCREMENT,' +
    ' band VARCHAR(10) DEFAULT '''',' +
    ' b_begin NUMERIC(10,4),' +
    ' b_end NUMERIC(10,4),' +
    ' cw NUMERIC(10,4),' +
    ' rtty NUMERIC(10,4),' +
    ' ssb NUMERIC(10,4),' +
    ' rx_offset numeric(10,4) default 0,' +
    ' tx_offset numeric(10,4) default 0)');
  Add(List, Idx('bands', 'band', 'band'));

  Add(List,
    'CREATE TABLE dxclusters (' +
    ' id_dxclusters INTEGER PRIMARY KEY AUTOINCREMENT,' +
    ' description VARCHAR(100) DEFAULT '''',' +
    ' address VARCHAR(100) DEFAULT '''',' +
    ' port VARCHAR(10) DEFAULT '''',' +
    ' dxcuser VARCHAR(12) DEFAULT '''',' +
    ' dxcpass VARCHAR(20) DEFAULT '''')');
  Add(List, Idx('dxclusters', 'description', 'description'));

  Add(List,
    'CREATE TABLE rbn_sources (' +
    ' id_rbn_sources INTEGER PRIMARY KEY AUTOINCREMENT,' +
    ' description VARCHAR(100) DEFAULT '''',' +
    ' address VARCHAR(100) DEFAULT '''',' +
    ' port INT DEFAULT 7000,' +
    ' username VARCHAR(20) DEFAULT '''')');

  Add(List,
    'CREATE TABLE iota_list (' +
    ' id_iota_list INTEGER PRIMARY KEY AUTOINCREMENT,' +
    ' iota_nr VARCHAR(6) DEFAULT '''',' +
    ' island_name VARCHAR(250) DEFAULT '''',' +
    ' dxcc_ref VARCHAR(15) DEFAULT '''',' +
    ' pref VARCHAR(15) DEFAULT '''')');
  Add(List, Idx('iota_list', 'iota_nr', 'iota_nr'));
  Add(List, Idx('iota_list', 'pref', 'pref'));

  Add(List,
    'CREATE TABLE dxcc_ref (' +
    ' id_dxcc_ref INTEGER PRIMARY KEY AUTOINCREMENT,' +
    ' pref VARCHAR(20) NOT NULL,' +
    ' name VARCHAR(100) NOT NULL,' +
    ' cont VARCHAR(6) NOT NULL,' +
    ' utc VARCHAR(12) NOT NULL,' +
    ' lat VARCHAR(10) NOT NULL,' +
    ' longit VARCHAR(10) NOT NULL,' +
    ' itu VARCHAR(20) NOT NULL,' +
    ' waz VARCHAR(20) NOT NULL,' +
    ' adif SMALLINT NOT NULL DEFAULT 0,' +
    ' deleted SMALLINT NOT NULL DEFAULT 0)');
  Add(List, Idx('dxcc_ref', 'pref', 'pref'));
  Add(List, Idx('dxcc_ref', 'adif', 'adif'));

  Add(List,
    'CREATE TABLE qslmgr (' +
    ' id_qslmgr INTEGER PRIMARY KEY AUTOINCREMENT,' +
    ' callsign VARCHAR(20),' +
    ' qsl_via VARCHAR(20),' +
    ' fromdate DATE)');
  Add(List, Idx('qslmgr', 'callsign', 'callsign'));
  Add(List, Idx('qslmgr', 'fromdate', 'fromdate'));

  Add(List,
    'CREATE TABLE log_list (' +
    ' id_log_list INTEGER PRIMARY KEY AUTOINCREMENT,' +
    ' log_nr SMALLINT NOT NULL,' +
    ' log_name VARCHAR(50) DEFAULT '''',' +
    ' auto_open SMALLINT NOT NULL DEFAULT 0)');
  Add(List, Idx('log_list', 'log_nr', 'log_nr'));

  Add(List,
    'CREATE TABLE ' + cSqliteCommonVersionTable + ' (' +
    ' nr SMALLINT NOT NULL)')
end;

procedure AddLogTables(var List : TStringArray);
begin
  Add(List,
    'CREATE TABLE cqrlog_main (' +
    ' id_cqrlog_main INTEGER PRIMARY KEY AUTOINCREMENT,' +
    ' qsodate DATE NOT NULL,' +
    ' time_on VARCHAR(5) NOT NULL,' +
    ' time_off VARCHAR(5) DEFAULT '''',' +
    ' callsign VARCHAR(20) NOT NULL,' +
    ' freq NUMERIC(10,4) NOT NULL,' +
    ' mode VARCHAR(12) NOT NULL,' +
    ' rst_s VARCHAR(20) DEFAULT '''',' +
    ' rst_r VARCHAR(20) DEFAULT '''',' +
    ' name VARCHAR(40) DEFAULT '''',' +
    ' qth VARCHAR(60) DEFAULT '''',' +
    ' qsl_s VARCHAR(4) DEFAULT '''',' +
    ' qsl_r VARCHAR(3) DEFAULT '''',' +
    ' qsl_via VARCHAR(30) DEFAULT '''',' +
    ' iota VARCHAR(6) DEFAULT '''',' +
    ' pwr VARCHAR(10) DEFAULT '''',' +
    ' itu INT DEFAULT 0,' +
    ' waz INT DEFAULT 0,' +
    ' loc VARCHAR(10) DEFAULT '''',' +
    ' my_loc VARCHAR(10) DEFAULT '''',' +
    ' county VARCHAR(30) DEFAULT '''',' +
    ' award VARCHAR(50) DEFAULT '''',' +
    ' remarks VARCHAR(200) DEFAULT '''',' +
    ' adif INTEGER DEFAULT 0,' +
    ' band VARCHAR(6) DEFAULT '''',' +
    ' qso_dxcc INT DEFAULT 0,' +
    ' profile INT DEFAULT 0,' +
    ' idcall VARCHAR(20) DEFAULT '''',' +
    ' state VARCHAR(4) DEFAULT '''',' +
    ' lotw_qslsdate DATE,' +
    ' lotw_qslrdate DATE,' +
    ' lotw_qsls VARCHAR(3) DEFAULT '''' NOT NULL,' +
    ' lotw_qslr VARCHAR(3) DEFAULT '''' NOT NULL,' +
    ' cont VARCHAR(3) DEFAULT '''',' +
    ' qsls_date VARCHAR(10),' +
    ' qslr_date VARCHAR(10),' +
    ' club_nr1 VARCHAR(100) DEFAULT '''',' +
    ' club_nr2 VARCHAR(100) DEFAULT '''',' +
    ' club_nr3 VARCHAR(100) DEFAULT '''',' +
    ' club_nr4 VARCHAR(100) DEFAULT '''',' +
    ' club_nr5 VARCHAR(100) DEFAULT '''',' +
    ' eqsl_qsl_sent varchar(1) DEFAULT '''' NOT NULL,' +
    ' eqsl_qslsdate date DEFAULT NULL,' +
    ' eqsl_qsl_rcvd varchar(1) DEFAULT '''' NOT NULL,' +
    ' eqsl_qslrdate date DEFAULT NULL,' +
    ' rxfreq NUMERIC(10,4) NULL,' +
    ' satellite VARCHAR(30) DEFAULT '''',' +
    ' prop_mode VARCHAR(30) DEFAULT '''',' +
    ' contestname VARCHAR(40) NULL,' +
    ' stx VARCHAR(6) NULL,' +
    ' srx VARCHAR(6) NULL,' +
    ' stx_string VARCHAR(50) NULL,' +
    ' srx_string VARCHAR(50) NULL,' +
    ' dok VARCHAR(12) NULL,' +
    ' operator varchar(20) NULL)');
  Add(List, Idx('cqrlog_main', 'main_index', 'qsodate,time_on'));
  Add(List, Idx('cqrlog_main', 'callsign', 'callsign'));
  Add(List, Idx('cqrlog_main', 'name', 'name'));
  Add(List, Idx('cqrlog_main', 'qth', 'qth'));
  Add(List, Idx('cqrlog_main', 'adif', 'adif'));
  Add(List, Idx('cqrlog_main', 'idcall', 'idcall'));
  Add(List, Idx('cqrlog_main', 'band', 'band'));
  Add(List, Idx('cqrlog_main', 'club_nr1', 'club_nr1'));
  Add(List, Idx('cqrlog_main', 'club_nr2', 'club_nr2'));
  Add(List, Idx('cqrlog_main', 'club_nr3', 'club_nr3'));
  Add(List, Idx('cqrlog_main', 'club_nr4', 'club_nr4'));
  Add(List, Idx('cqrlog_main', 'club_nr5', 'club_nr5'));
  Add(List, Idx('cqrlog_main', 'callsign_qsodate_band', 'callsign,qsodate,band'));
  Add(List, Idx('cqrlog_main', 'adif_band_mode', 'adif,band,mode'));
  Add(List, Idx('cqrlog_main', 'contestname', 'contestname'));

  Add(List,
    'CREATE TABLE notes (' +
    ' id_notes INTEGER PRIMARY KEY AUTOINCREMENT,' +
    ' callsign VARCHAR(20) DEFAULT '''',' +
    ' longremarks VARCHAR(256) DEFAULT '''')');
  Add(List, Idx('notes', 'callsign', 'callsign'));

  Add(List,
    'CREATE TABLE profiles (' +
    ' id_profiles INTEGER PRIMARY KEY AUTOINCREMENT,' +
    ' nr INT NOT NULL,' +
    ' locator VARCHAR(6) DEFAULT '''',' +
    ' qth VARCHAR(250) DEFAULT '''',' +
    ' rig VARCHAR(250) DEFAULT '''',' +
    ' remarks VARCHAR(250) DEFAULT '''',' +
    ' visible INT DEFAULT 1)');
  Add(List, Idx('profiles', 'nr', 'nr'));

  Add(List,
    'CREATE TABLE long_note (' +
    ' id_long_note INTEGER PRIMARY KEY AUTOINCREMENT,' +
    ' note TEXT)');

  Add(List,
    'CREATE TABLE version (' +
    ' major INTEGER DEFAULT 0,' +
    ' minor INTEGER DEFAULT 9,' +
    ' releas INTEGER DEFAULT 4)');

  AddClubTable(List, 'club1');
  AddClubTable(List, 'club2');
  AddClubTable(List, 'club3');
  AddClubTable(List, 'club4');
  AddClubTable(List, 'club5');

  AddZipTable(List, 'zipcode1');
  AddZipTable(List, 'zipcode2');
  AddZipTable(List, 'zipcode3');

  Add(List,
    'CREATE TABLE cqrlog_config (' +
    ' id_cqrlog__config INTEGER PRIMARY KEY AUTOINCREMENT,' +
    ' config_file TEXT)');
  Add(List, 'INSERT INTO cqrlog_config (config_file) VALUES ('''')');

  Add(List,
    'CREATE TABLE dxcc_id (' +
    ' id_dxcc INTEGER PRIMARY KEY AUTOINCREMENT,' +
    ' adif INT DEFAULT 0,' +
    ' dxcc_ref VARCHAR(16) NOT NULL,' +
    ' country VARCHAR(100) NOT NULL)');
  Add(List, Idx('dxcc_id', 'adif', 'adif'));

  Add(List,
    'CREATE TABLE db_version (' +
    ' nr SMALLINT NOT NULL)');

  Add(List,
    'CREATE TABLE log_changes (' +
    ' id INTEGER PRIMARY KEY AUTOINCREMENT,' +
    ' id_cqrlog_main int(11) NULL,' +
    ' cmd varchar(20) NOT NULL,' +
    ' qsodate date NULL,' +
    ' time_on varchar(5) NULL,' +
    ' callsign varchar(20) NULL,' +
    ' mode varchar(12) NULL,' +
    ' band varchar(6) NULL,' +
    ' freq numeric(10,4) NULL,' +
    ' old_qsodate date NULL,' +
    ' old_time_on varchar(5) NULL,' +
    ' old_callsign varchar(20) NULL,' +
    ' old_mode varchar(12) NULL,' +
    ' old_band varchar(6) NULL,' +
    ' old_freq numeric(10,4) NULL,' +
    ' upddeleted int(1) DEFAULT 1)');
  Add(List, Idx('log_changes', 'id_cqrlog_main', 'id_cqrlog_main'));

  Add(List,
    'CREATE TABLE upload_status (' +
    ' id INTEGER PRIMARY KEY AUTOINCREMENT,' +
    ' logname varchar(30) NOT NULL,' +
    ' id_log_changes int(11) NULL,' +
    ' FOREIGN KEY (id_log_changes) REFERENCES log_changes (id) ON DELETE SET NULL)');

  Add(List,
    'CREATE TABLE call_alert (' +
    ' id INTEGER PRIMARY KEY AUTOINCREMENT,' +
    ' callsign varchar(20) NOT NULL,' +
    ' band varchar(6) NULL,' +
    ' mode varchar(12) NULL)');
  //MySQL has a second index on the primary key here; on SQLite id is the
  //rowid itself, an index on it would only cost writes
  Add(List, Idx('call_alert', 'callsign', 'callsign'));

  Add(List,
    'CREATE TABLE freqmem (' +
    ' id INTEGER PRIMARY KEY AUTOINCREMENT,' +
    ' freq numeric(10,4) NOT NULL,' +
    ' mode varchar(12) NOT NULL,' +
    ' bandwidth int NOT NULL,' +
    ' info varchar(25) NULL)')
end;

const
  //the column list scViews repeats three times, concat() spelled as ||
  cViewColumns =
    'id_cqrlog_main,qsodate,time_on,time_off,callsign,freq,mode,rst_s,rst_r,' +
    'name,qth,qsl_s,qsl_r,qsl_via,iota,pwr,itu,waz,loc,my_loc,county,award,' +
    'remarks,band,dxcc_id.dxcc_ref AS dxcc_ref,qso_dxcc,profile,idcall,state,' +
    'lotw_qslsdate,lotw_qslrdate,lotw_qsls,lotw_qslr,cont,qsls_date,qslr_date,' +
    'club_nr1,club_nr2,club_nr3,club_nr4,club_nr5,eqsl_qsl_sent,eqsl_qslsdate,' +
    'eqsl_qsl_rcvd,eqsl_qslrdate,qsl_r || lotw_qslr || eqsl_qsl_rcvd AS qslr,' +
    'dxcc_id.country,rxfreq,satellite,prop_mode,srx,stx,srx_string,stx_string,' +
    'contestname,dok,operator';
  cViewFrom = ' FROM cqrlog_main JOIN dxcc_id ON dxcc_id.adif = cqrlog_main.adif';

procedure AddViews(var List : TStringArray);
begin
  Add(List, 'CREATE VIEW view_cqrlog_main_by_qsodate AS SELECT ' + cViewColumns +
            cViewFrom + cOrderNewestFirst);
  Add(List, 'CREATE VIEW view_cqrlog_main_by_qsodate_asc AS SELECT ' + cViewColumns +
            cViewFrom + cOrderOldestFirst);
  Add(List, 'CREATE VIEW view_cqrlog_main_by_callsign AS SELECT ' + cViewColumns +
            cViewFrom + ' ORDER BY callsign')
end;

function SqliteLogFileSql : TStringArray;
begin
  Result := nil;
  AddCommonTables(Result);
  AddLogTables(Result);
  AddViews(Result)
end;

function SqliteRebuildViewsSql : TStringArray;
begin
  Result := nil;
  Add(Result, 'DROP VIEW IF EXISTS view_cqrlog_main_by_qsodate');
  Add(Result, 'DROP VIEW IF EXISTS view_cqrlog_main_by_qsodate_asc');
  Add(Result, 'DROP VIEW IF EXISTS view_cqrlog_main_by_callsign');
  AddViews(Result)
end;

function SqliteOldViewsSql : String;
begin
  Result := 'SELECT 2 - count(*) FROM sqlite_master WHERE type = ''view'' AND ' +
            '((name = ''view_cqrlog_main_by_qsodate'' AND sql LIKE ''%' + cOrderNewestFirst + ''') OR ' +
            '(name = ''view_cqrlog_main_by_qsodate_asc'' AND sql LIKE ''%' + cOrderOldestFirst + '''))'
end;

function SqliteLogUpgradeSql(Version : Integer) : TStringArray;
begin
  Result := nil;
  case Version of
    cFirstSqliteLogVersion : ; //nothing older exists
  end
end;

function SqliteCommonUpgradeSql(Version : Integer) : TStringArray;
begin
  Result := nil;
  case Version of
    cFirstSqliteCommonVersion : ;
  end
end;

function SqliteVersionSql(MainVersion, CommonVersion : Integer) : TStringArray;
begin
  Result := nil;
  Add(Result, 'INSERT INTO db_version (nr) VALUES (' + IntToStr(MainVersion) + ')');
  Add(Result, 'INSERT INTO ' + cSqliteCommonVersionTable + ' (nr) VALUES (' +
              IntToStr(CommonVersion) + ')')
end;

function SqliteOnlineLogTriggersSql : TStringArray;
begin
  Result := nil;
  Add(Result,
    'CREATE TRIGGER cqrlog_main_ai AFTER INSERT ON cqrlog_main FOR EACH ROW BEGIN ' +
    'insert into log_changes(id_cqrlog_main,cmd,qsodate,time_on,callsign,mode,freq,band) values ' +
    '(NEW.id_cqrlog_main,''INSERT'',NEW.qsodate,NEW.time_on,NEW.callsign,NEW.mode,NEW.freq,NEW.band); ' +
    'END');
  Add(Result,
    'CREATE TRIGGER cqrlog_main_bd BEFORE DELETE ON cqrlog_main FOR EACH ROW BEGIN ' +
    'insert into log_changes(id_cqrlog_main,cmd,old_qsodate,old_time_on,old_callsign,old_mode,old_band,old_freq) ' +
    'values (OLD.id_cqrlog_main,''DELETE'',OLD.qsodate,OLD.time_on,OLD.callsign,OLD.mode,OLD.band,OLD.freq); ' +
    'END');
  Add(Result,
    'CREATE TRIGGER cqrlog_main_bu BEFORE UPDATE ON cqrlog_main FOR EACH ROW BEGIN ' +
    'insert into log_changes(id_cqrlog_main,cmd,old_qsodate,old_time_on,old_callsign,old_mode,old_band,old_freq,' +
    'qsodate,time_on,callsign,mode,band,freq) ' +
    'values (OLD.id_cqrlog_main,''UPDATE'',OLD.qsodate,OLD.time_on,OLD.callsign,OLD.mode,OLD.band,OLD.freq,' +
    'NEW.qsodate,NEW.time_on,NEW.callsign,NEW.mode,NEW.band,NEW.freq); ' +
    'END')
end;

function SqliteQslExportSql : TStringArray;
begin
  Result := nil;
  Add(Result,
    'CREATE TEMPORARY TABLE IF NOT EXISTS qslexport (' +
    ' id_qslexport INTEGER PRIMARY KEY AUTOINCREMENT,' +
    ' idcall VARCHAR(20) DEFAULT '''',' +
    ' id_cqrlog_main INT NOT NULL,' +
    ' dxcc VARCHAR(20) DEFAULT '''',' +
    ' qsodate DATE NOT NULL,' +
    ' time_on VARCHAR(5) NOT NULL,' +
    ' time_off VARCHAR(5) DEFAULT '''',' +
    ' callsign VARCHAR(20) NOT NULL,' +
    ' freq NUMERIC(10,4) NOT NULL,' +
    ' mode VARCHAR(12) NOT NULL,' +
    ' rst_s VARCHAR(20) DEFAULT '''',' +
    ' rst_r VARCHAR(20) DEFAULT '''',' +
    ' name VARCHAR(40) DEFAULT '''',' +
    ' qth VARCHAR(60) DEFAULT '''',' +
    ' qsl_s VARCHAR(4) DEFAULT '''',' +
    ' qsl_r VARCHAR(3) DEFAULT '''',' +
    ' qsl_via VARCHAR(30) DEFAULT '''',' +
    ' iota VARCHAR(6) DEFAULT '''',' +
    ' pwr VARCHAR(10) DEFAULT '''',' +
    ' loc VARCHAR(10) DEFAULT '''',' +
    ' my_loc VARCHAR(10) DEFAULT '''',' +
    ' award VARCHAR(50) DEFAULT '''',' +
    ' remarks VARCHAR(200) DEFAULT '''',' +
    ' band VARCHAR(6) DEFAULT '''',' +
    ' qslmsg VARCHAR(20) DEFAULT '''',' +
    ' prop_mode VARCHAR(30) DEFAULT '''',' +
    ' satellite VARCHAR(30) DEFAULT '''',' +
    ' contestname VARCHAR(40) DEFAULT '''',' +
    ' stx VARCHAR(6) DEFAULT '''',' +
    ' stx_string VARCHAR(50) DEFAULT '''',' +
    ' srx VARCHAR(6) DEFAULT '''',' +
    ' srx_string VARCHAR(50) DEFAULT '''')');
  //IF NOT EXISTS like the table: the script runs again for every export in
  //the same session, and the temporary table (with its indexes) survives
  Add(Result, 'CREATE INDEX IF NOT EXISTS ' + IndexNameFor(dbSQLite, 'qslexport', 'idcall') +
              ' ON qslexport(idcall)');
  Add(Result, 'CREATE INDEX IF NOT EXISTS ' + IndexNameFor(dbSQLite, 'qslexport', 'dxcc') +
              ' ON qslexport(dxcc)')
end;

end.

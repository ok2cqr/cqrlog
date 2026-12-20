(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

{ Copying a log into an SQLite file.

  The source is two SQLite databases attached under the MySQL names
  (cqrlog_common, cqrlog001), so the copy runs with exactly the qualified
  names it uses against MySQL.  What MySQL itself returns (ftBCD for
  NUMERIC, ftDate for DATE) is the same field types sqldb gives here, because
  the declared types are the same. }

unit tSqliteLogFile;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, sqldb, uSqliteConnection,
  uSqliteSchema, uSqliteLogFile, uDbCopy;

type
  TSqliteLogFileTest = class(TTestCase)
  private
    FDir : String;
    FSrc : TCqrSqliteConnection;
    FResults : TTableCopyResults;
    function NewFile(const Name : String) : String;
    procedure Exec(Con : TSQLConnection; const List : TStringArray);
    function Query(Con : TSQLConnection; const Sql : String) : String;
    function Dst(const Sql : String) : String;
    procedure BuildSource;
    procedure CopyIt(WithTriggers : Boolean);
    procedure LogQsoElsewhere(const Table : String; Rows : Int64);
    function Backup(const Name : String; Compress : Boolean) : String;
    function ResultFor(const Table : String) : TTableCopyResult;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure CreateRefusesExistingFile;
    procedure QsoValuesSurvive;
    procedure DatesAreText;
    procedure FrequencyIsNumber;
    procedure NullStaysNull;
    procedure Utf8AndEmoji;
    procedure SharedTablesCopied;
    procedure LogListIsThisLogOnly;
    procedure VersionsCopied;
    procedure ConfigIsTheLogsOwn;
    procedure UploadStatusKeepsLink;
    procedure UploadStatusWithoutItsChange;
    procedure QsoWithZeroDate;
    procedure ForkColumnReportedAsLost;
    procedure TriggersOnlyAfterCopy;
    procedure NoTriggersWhenNotAsked;
    procedure FailedCopyLeavesNoFile;
    procedure CopyReadsOneSnapshot;
    procedure BackupIsCompleteLog;
    procedure BackupReportsLostColumns;
    procedure BackupReportsReplacedDates;
    procedure CompressedBackupLeavesNoTempFiles;
    procedure FailedBackupKeepsOldOne;
    procedure SecondCopyReplacesOlder;
  end;

implementation

function TSqliteLogFileTest.NewFile(const Name : String) : String;
begin
  Result := FDir + Name
end;

procedure TSqliteLogFileTest.Exec(Con : TSQLConnection; const List : TStringArray);
var
  Tr : TSQLTransaction;
  Q : TSQLQuery;
  s : String;
begin
  Tr := TSQLTransaction.Create(nil);
  Q := TSQLQuery.Create(nil);
  try
    Tr.DataBase := Con;
    Q.DataBase := Con;
    Q.Transaction := Tr;
    Tr.StartTransaction;
    for s in List do
    begin
      Q.SQL.Text := s;
      Q.ExecSQL
    end;
    Tr.Commit
  finally
    Q.Free;
    Tr.Free
  end
end;

function TSqliteLogFileTest.Query(Con : TSQLConnection; const Sql : String) : String;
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
    if Q.EOF or Q.Fields[0].IsNull then
      Result := '<null>'
    else
      Result := Q.Fields[0].AsString;
    Q.Close;
    Tr.Rollback
  finally
    Q.Free;
    Tr.Free
  end
end;

function TSqliteLogFileTest.Dst(const Sql : String) : String;
var
  c : TCqrSqliteConnection;
begin
  c := TCqrSqliteConnection.Create(nil);
  try
    c.DatabaseName := NewFile('out.cqrlog');
    c.Connected := True;
    Result := Query(c, Sql);
    c.Connected := False
  finally
    c.Free
  end
end;

procedure TSqliteLogFileTest.SetUp;
begin
  FDir := IncludeTrailingPathDelimiter(GetTempFileName(GetTempDir(False), 'cqrcopy'));
  ForceDirectories(FDir);
  FSrc := nil;
  FResults := nil
end;

procedure TSqliteLogFileTest.TearDown;
var
  sr : TSearchRec;
begin
  if Assigned(FSrc) then
  begin
    FSrc.Connected := False;
    FSrc.Free
  end;
  if FindFirst(FDir + '*', faAnyFile, sr) = 0 then
  begin
    repeat
      if (sr.Attr and faDirectory) = 0 then
        DeleteFile(FDir + sr.Name)
    until FindNext(sr) <> 0;
    FindClose(sr)
  end;
  RemoveDir(FDir)
end;

{ Two source "databases" with the full schema each; only the tables MySQL
  would have in them are filled. }
procedure TSqliteLogFileTest.BuildSource;
var
  c : TCqrSqliteConnection;
  f : String;
begin
  for f in ['common.db', 'log.db'] do
  begin
    c := TCqrSqliteConnection.Create(nil);
    try
      c.DatabaseName := NewFile(f);
      c.AllowCreate := True;
      c.Connected := True;
      Exec(c, SqliteLogFileSql);
      if f = 'common.db' then
        Exec(c, [
          'INSERT INTO db_version (nr) VALUES (8)',
          'INSERT INTO bands (band,b_begin,b_end,cw,rtty,ssb) VALUES (''20M'',14.0,14.35,14.07,14.07,14.1)',
          'INSERT INTO dxclusters (description,address,port) VALUES (''HamQTH'',''hamqth.com'',''7300'')',
          'INSERT INTO rbn_sources (description,address,port) VALUES (''RBN'',''telnet.reversebeacon.net'',7000)',
          'INSERT INTO iota_list (iota_nr,island_name,dxcc_ref) VALUES (''EU-001'',''Island'',''SV'')',
          'INSERT INTO dxcc_ref (pref,name,cont,utc,lat,longit,itu,waz,adif) VALUES (''OK'',''Czech Republic'',''EU'',''-1'',''50'',''-15'',''28'',''15'',503)',
          'INSERT INTO qslmgr (callsign,qsl_via,fromdate) VALUES (''3B8XX'',''OK2CQR'',''2001-02-03'')',
          'INSERT INTO log_list (log_nr,log_name,auto_open) VALUES (1,''Home'',1)',
          'INSERT INTO log_list (log_nr,log_name,auto_open) VALUES (2,''Contest'',0)'])
      else
        Exec(c, [
          'ALTER TABLE cqrlog_main ADD COLUMN fork_extra VARCHAR(10)',
          'INSERT INTO db_version (nr) VALUES (21)',
          'UPDATE cqrlog_config SET config_file = ''[Program]'' || char(10) || ''offset=0''',
          'INSERT INTO cqrlog_main (qsodate,time_on,callsign,freq,mode,band,name,adif,rst_s,lotw_qslsdate,rxfreq) ' +
            'VALUES (''2026-11-27'',''12:34'',''OK1RR'',14.025,''CW'',''20M'',''Petr Hložek 😀'',503,''599'',''2026-12-01'',NULL)',
          'INSERT INTO cqrlog_main (qsodate,time_on,callsign,freq,mode,band,adif) ' +
            'VALUES (''2026-11-28'',''00:01'',''OK2CQR'',7.0123,''SSB'',''40M'',503)',
          'INSERT INTO log_changes (id,cmd,callsign) VALUES (41,''INSERT'',''OK1RR'')',
          'INSERT INTO upload_status (logname,id_log_changes) VALUES (''HamQTH'',41)'])
    finally
      c.Free
    end
  end;

  FSrc := TCqrSqliteConnection.Create(nil);
  FSrc.DatabaseName := NewFile('src.db');
  FSrc.AllowCreate := True;
  FSrc.Connected := True;
  FSrc.ExecNoTransaction('ATTACH ' + QuotedStr(NewFile('common.db')) + ' AS cqrlog_common');
  FSrc.ExecNoTransaction('ATTACH ' + QuotedStr(NewFile('log.db')) + ' AS cqrlog001')
end;

procedure TSqliteLogFileTest.CopyIt(WithTriggers : Boolean);
begin
  BuildSource;
  FResults := CopyLogToSqliteFile(FSrc, 'cqrlog_common', MySqlLogDbName(1), 1,
                                  NewFile('out.cqrlog'), WithTriggers)
end;

function TSqliteLogFileTest.ResultFor(const Table : String) : TTableCopyResult;
var
  r : TTableCopyResult;
begin
  for r in FResults do
    if r.Table = Table then
      Exit(r);
  Fail('no result for ' + Table)
end;

procedure TSqliteLogFileTest.CreateRefusesExistingFile;
var
  Failed : Boolean = False;
begin
  CreateSqliteLogFile(NewFile('a.cqrlog'));
  try
    CreateSqliteLogFile(NewFile('a.cqrlog'))
  except
    Failed := True
  end;
  AssertTrue(Failed)
end;

procedure TSqliteLogFileTest.QsoValuesSurvive;
begin
  CopyIt(False);
  AssertEquals(2, ResultFor('cqrlog_main').Rows);
  AssertEquals('OK1RR|12:34|CW|20M|599|503',
               Dst('SELECT callsign||''|''||time_on||''|''||mode||''|''||band||''|''||rst_s||''|''||adif ' +
                   'FROM cqrlog_main WHERE callsign = ''OK1RR'''))
end;

procedure TSqliteLogFileTest.DatesAreText;
begin
  CopyIt(False);
  AssertEquals('text|2026-11-27', Dst('SELECT typeof(qsodate)||''|''||qsodate FROM cqrlog_main WHERE callsign = ''OK1RR'''));
  //||'' reads the stored text; the DATE field itself would come back as a
  //TDateTime formatted by the locale
  AssertEquals('2026-12-01', Dst('SELECT lotw_qslsdate||'''' FROM cqrlog_main WHERE callsign = ''OK1RR'''));
  AssertEquals('2001-02-03', Dst('SELECT fromdate||'''' FROM qslmgr'));
  //what the program does with them: string comparison
  AssertEquals('1', Dst('SELECT count(*) FROM cqrlog_main WHERE qsodate > ''2026-11-27'''))
end;

procedure TSqliteLogFileTest.FrequencyIsNumber;
begin
  CopyIt(False);
  AssertEquals('real', Dst('SELECT typeof(freq) FROM cqrlog_main WHERE callsign = ''OK1RR'''));
  AssertEquals('1', Dst('SELECT count(*) FROM cqrlog_main WHERE freq = 14.025'));
  AssertEquals('1', Dst('SELECT count(*) FROM cqrlog_main WHERE freq = 7.0123'))
end;

procedure TSqliteLogFileTest.NullStaysNull;
begin
  CopyIt(False);
  AssertEquals('null', Dst('SELECT typeof(rxfreq) FROM cqrlog_main WHERE callsign = ''OK1RR'''))
end;

procedure TSqliteLogFileTest.Utf8AndEmoji;
begin
  CopyIt(False);
  AssertEquals('source bytes', '5065747220486C6FC5BE656B20F09F9880',
               Query(FSrc, 'SELECT hex(name) FROM cqrlog001.cqrlog_main WHERE callsign = ''OK1RR'''));
  AssertEquals('copied bytes', '5065747220486C6FC5BE656B20F09F9880',
               Dst('SELECT hex(name) FROM cqrlog_main WHERE callsign = ''OK1RR'''))
end;

procedure TSqliteLogFileTest.SharedTablesCopied;
begin
  CopyIt(False);
  AssertEquals('Czech Republic', Dst('SELECT name FROM dxcc_ref WHERE adif = 503'));
  AssertEquals('14.35', Dst('SELECT b_end FROM bands WHERE band = ''20M'''));
  AssertEquals('hamqth.com', Dst('SELECT address FROM dxclusters'));
  AssertEquals('7000', Dst('SELECT port FROM rbn_sources'));
  AssertEquals('Island', Dst('SELECT island_name FROM iota_list'));
  AssertEquals('OK2CQR', Dst('SELECT qsl_via FROM qslmgr'))
end;

procedure TSqliteLogFileTest.LogListIsThisLogOnly;
begin
  CopyIt(False);
  AssertEquals('1', Dst('SELECT count(*) FROM log_list'));
  AssertEquals('1|Home|0', Dst('SELECT log_nr||''|''||log_name||''|''||auto_open FROM log_list'))
end;

procedure TSqliteLogFileTest.VersionsCopied;
begin
  CopyIt(False);
  AssertEquals('21', Dst('SELECT nr FROM db_version'));
  AssertEquals('8', Dst('SELECT nr FROM common_db_version'))
end;

procedure TSqliteLogFileTest.ConfigIsTheLogsOwn;
begin
  CopyIt(False);
  AssertEquals('1', Dst('SELECT count(*) FROM cqrlog_config'));
  AssertEquals('[Program]'#10'offset=0', Dst('SELECT config_file FROM cqrlog_config'))
end;

procedure TSqliteLogFileTest.UploadStatusKeepsLink;
begin
  CopyIt(False);
  AssertEquals('41', Dst('SELECT id_log_changes FROM upload_status'));
  AssertEquals('OK1RR', Dst('SELECT callsign FROM log_changes WHERE id = 41'))
end;

procedure TSqliteLogFileTest.UploadStatusWithoutItsChange;
begin
  BuildSource;
  FSrc.ExecNoTransaction('PRAGMA foreign_keys = OFF');
  Exec(FSrc, ['UPDATE cqrlog001.upload_status SET id_log_changes = 99',
              'INSERT INTO cqrlog001.upload_status (logname,id_log_changes) VALUES (''HRDLog'',7)']);
  FResults := CopyLogToSqliteFile(FSrc, 'cqrlog_common', MySqlLogDbName(1), 1, NewFile('out.cqrlog'), False);
  AssertEquals('41', Dst('SELECT id_log_changes FROM upload_status WHERE logname = ''HamQTH'''));
  AssertEquals('1', Dst('SELECT id_log_changes IS NULL FROM upload_status WHERE logname = ''HRDLog'''))
end;

procedure TSqliteLogFileTest.QsoWithZeroDate;
begin
  BuildSource;
  Exec(FSrc, ['UPDATE cqrlog001.cqrlog_main SET qsodate = '''' WHERE callsign = ''OK2CQR''']);
  FResults := CopyLogToSqliteFile(FSrc, 'cqrlog_common', MySqlLogDbName(1), 1, NewFile('out.cqrlog'), False);
  AssertEquals('2', Dst('SELECT count(*) FROM cqrlog_main'));
  AssertEquals(cReplacedDate, Dst('SELECT qsodate || '''' FROM cqrlog_main WHERE callsign = ''OK2CQR'''));
  AssertEquals(1, ResultFor('cqrlog_main').ReplacedDates);
  AssertEquals('OK2CQR', ResultFor('cqrlog_main').ReplacedDateCalls)
end;

procedure TSqliteLogFileTest.ForkColumnReportedAsLost;
begin
  CopyIt(False);
  AssertEquals('fork_extra', ResultFor('cqrlog_main').LostColumns);
  AssertEquals('', ResultFor('cqrlog_main').DefaultedColumns)
end;

procedure TSqliteLogFileTest.TriggersOnlyAfterCopy;
begin
  CopyIt(True);
  AssertEquals('the copy itself is no change', '1', Dst('SELECT count(*) FROM log_changes'));
  AssertEquals('3', Dst('SELECT count(*) FROM sqlite_master WHERE type = ''trigger'''))
end;

procedure TSqliteLogFileTest.NoTriggersWhenNotAsked;
begin
  CopyIt(False);
  AssertEquals('0', Dst('SELECT count(*) FROM sqlite_master WHERE type = ''trigger'''))
end;

procedure TSqliteLogFileTest.FailedCopyLeavesNoFile;
var
  Failed : Boolean = False;
begin
  BuildSource;
  try
    //cqrlog002 does not exist
    CopyLogToSqliteFile(FSrc, 'cqrlog_common', MySqlLogDbName(2), 2,
                        NewFile('out.cqrlog'), False)
  except
    Failed := True
  end;
  AssertTrue(Failed);
  AssertFalse(FileExists(NewFile('out.cqrlog')))
end;

//another computer logs a QSO while the shared tables are being copied
procedure TSqliteLogFileTest.LogQsoElsewhere(const Table : String; Rows : Int64);
var
  c : TCqrSqliteConnection;
begin
  if Table <> 'bands' then
    exit;
  c := TCqrSqliteConnection.Create(nil);
  try
    c.DatabaseName := NewFile('log.db');
    c.Connected := True;
    Exec(c, ['INSERT INTO cqrlog_main (qsodate,time_on,callsign,freq,mode,band,adif) ' +
             'VALUES (''2026-11-29'',''10:00'',''DL1ABC'',7.01,''CW'',''40M'',230)'])
  finally
    c.Free
  end
end;

procedure TSqliteLogFileTest.CopyReadsOneSnapshot;
var
  Tr : TSQLTransaction;
  Q : TSQLQuery;
  c : TCqrSqliteConnection;
begin
  BuildSource;
  CreateSqliteLogFile(NewFile('out.cqrlog'));
  Tr := TSQLTransaction.Create(nil);
  Q := TSQLQuery.Create(nil);
  c := TCqrSqliteConnection.Create(nil);
  try
    c.DatabaseName := NewFile('out.cqrlog');
    c.Connected := True;
    Tr.DataBase := FSrc;
    Q.DataBase := FSrc;
    Q.Transaction := Tr;
    //SQLite takes the snapshot per attached file at its first read (MySQL
    //one for all), so the log is touched first
    Q.SQL.Text := 'SELECT count(*) FROM cqrlog001.cqrlog_main';
    Q.Open;
    Q.Close;
    CopyTable(FSrc, 'cqrlog_common.bands', c, 'bands', @LogQsoElsewhere, Tr);
    AssertTrue('the transaction stays open', Tr.Active);
    AssertEquals(2, CopyTable(FSrc, 'cqrlog001.cqrlog_main', c, 'cqrlog_main', nil, Tr).Rows);
    Tr.Rollback
  finally
    Q.Free;
    Tr.Free;
    c.Free
  end;
  AssertEquals('it was logged meanwhile', '3', Query(FSrc, 'SELECT count(*) FROM cqrlog001.cqrlog_main'))
end;

//temporary folders of backups, which must not stay behind
function TempFolders : Integer;
var
  sr : TSearchRec;
begin
  Result := 0;
  if FindFirst(IncludeTrailingPathDelimiter(GetTempDir(False)) + 'cqrlog-backup-*', faAnyFile, sr) = 0 then
    repeat
      Inc(Result)
    until FindNext(sr) <> 0;
  FindClose(sr)
end;

function TSqliteLogFileTest.Backup(const Name : String; Compress : Boolean) : String;
begin
  Result := BackupLogToFile(FSrc, 'cqrlog_common', MySqlLogDbName(1), 1, NewFile(Name), True, Compress)
end;

procedure TSqliteLogFileTest.BackupIsCompleteLog;
begin
  BuildSource;
  Backup('out.cqrlog', False);
  AssertEquals('2', Dst('SELECT count(*) FROM cqrlog_main'));
  AssertEquals('Home', Dst('SELECT log_name FROM log_list'));
  AssertEquals('OK2CQR', Dst('SELECT qsl_via FROM qslmgr'));
  AssertEquals('ok', Dst('PRAGMA integrity_check'))
end;

procedure TSqliteLogFileTest.BackupReportsLostColumns;
begin
  BuildSource;
  AssertTrue(Pos('cqrlog_main: fork_extra', Backup('out.cqrlog', False)) > 0)
end;

procedure TSqliteLogFileTest.BackupReportsReplacedDates;
begin
  BuildSource;
  Exec(FSrc, ['UPDATE cqrlog001.cqrlog_main SET qsodate = '''' WHERE callsign = ''OK2CQR''']);
  AssertTrue(Pos('OK2CQR', Backup('out.cqrlog', False)) > 0)
end;

procedure TSqliteLogFileTest.CompressedBackupLeavesNoTempFiles;
var
  Before : Integer;
begin
  BuildSource;
  Before := TempFolders;
  Backup('out.cqrlog.gz', True);
  AssertTrue(FileExists(NewFile('out.cqrlog.gz')));
  AssertEquals('temporary folder', Before, TempFolders);
  AssertFalse('part', FileExists(NewFile('out.cqrlog.gz.part')))
end;

procedure TSqliteLogFileTest.FailedBackupKeepsOldOne;
var
  Failed : Boolean = False;
  Before : Integer;
begin
  BuildSource;
  Before := TempFolders;
  Backup('out.cqrlog', False);
  FSrc.ExecNoTransaction('DROP TABLE cqrlog001.notes');
  try
    Backup('out.cqrlog', False)
  except
    Failed := True
  end;
  AssertTrue(Failed);
  AssertEquals('2', Dst('SELECT count(*) FROM cqrlog_main'));
  AssertEquals('temporary folder', Before, TempFolders);
  AssertFalse(FileExists(NewFile('out.cqrlog.part')))
end;

procedure TSqliteLogFileTest.SecondCopyReplacesOlder;
begin
  BuildSource;
  CreateSqliteLogFile(NewFile('out.cqrlog'));
  Backup('first.cqrlog', False);
  CopyBackupFile(NewFile('first.cqrlog'), NewFile('out.cqrlog'));
  AssertEquals('2', Dst('SELECT count(*) FROM cqrlog_main'));
  AssertFalse(FileExists(NewFile('out.cqrlog.part')))
end;

initialization
  RegisterTest(TSqliteLogFileTest);
end.

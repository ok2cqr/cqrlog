(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

{ Reading complete log backups back.  The "server" is an SQLite connection with
  the new log attached as cqrlog018, as in tSqliteLogFile. }

unit tLogRestore;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, sqldb, zstream, uSqliteConnection,
  uSqliteSchema, uSqliteLogFile, uLogRestore;

type
  TLogRestoreTest = class(TTestCase)
  private
    FDir : String;
    function F(const Name : String) : String;
    function Query(const Name, Sql : String) : String;
    procedure Exec(const Name : String; const List : TStringArray);
    procedure BuildLog(const Name : String; MainVersion, CommonVersion : Integer);
    procedure Truncate(const Source, Dest : String; Size : Int64);
    function ErrorOfUnpack(const Name : String) : String;
    function ErrorOfUpgrade(MainVersion, CommonVersion : Integer) : String;
    procedure RestoreToServer;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure UnpacksGzipAndPlain;
    procedure RefusesOtherFiles;
    procedure RefusesTruncatedBackup;
    procedure InfoSaysWhatIsInside;
    procedure CurrentVersionNeedsNoUpgrade;
    procedure NewerBackupRefused;
    procedure OlderBackupWithoutStepRefused;
    procedure EveryVersionHasItsStep;
    procedure RestoredFileHasNewNameAndNumber;
    procedure RestoreNeverReplacesALog;
    procedure EmptyLogReplaced;
    procedure LogInUseIsNotReplaced;
    procedure FailedReplaceKeepsTheLog;
    procedure ServerGetsEveryValue;
    procedure ServerKeepsUploadQueue;
    procedure ServerDefaultRowsReplaced;
    procedure FailedRestoreChangesNothing;
  end;

implementation

function TLogRestoreTest.F(const Name : String) : String;
begin
  Result := FDir + Name
end;

procedure TLogRestoreTest.SetUp;
begin
  FDir := IncludeTrailingPathDelimiter(GetTempFileName(GetTempDir(False), 'cqrrest'));
  ForceDirectories(FDir)
end;

procedure TLogRestoreTest.TearDown;
var
  sr : TSearchRec;
begin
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

function TLogRestoreTest.Query(const Name, Sql : String) : String;
var
  c : TCqrSqliteConnection;
begin
  c := OpenLogFile(F(Name));
  try
    Result := QueryText(c, Sql)
  finally
    CloseLogFile(c)
  end
end;

procedure TLogRestoreTest.Exec(const Name : String; const List : TStringArray);
var
  c : TCqrSqliteConnection;
begin
  c := OpenLogFile(F(Name));
  try
    ExecList(c, List)
  finally
    CloseLogFile(c)
  end
end;

procedure TLogRestoreTest.BuildLog(const Name : String; MainVersion, CommonVersion : Integer);
begin
  CreateSqliteLogFile(F(Name));
  Exec(Name, SqliteVersionSql(MainVersion, CommonVersion));
  Exec(Name, [
    'INSERT INTO log_list (log_nr,log_name,auto_open) VALUES (3,''Home'',0)',
    'UPDATE cqrlog_config SET config_file = ''[Program]'' || char(10) || ''path=C:\x''',
    'INSERT INTO cqrlog_main (id_cqrlog_main,qsodate,time_on,callsign,freq,mode,band,name,adif,remarks,lotw_qslsdate,rxfreq) ' +
      'VALUES (7,''2026-11-27'',''12:34'',''OK1RR'',14.0253,''CW'',''20M'',''Petr Hložek 😀'',503,''O''''Neil :x a\b\'',''2026-12-01'',NULL)',
    'INSERT INTO cqrlog_main (qsodate,time_on,callsign,freq,mode,band,adif) ' +
      'SELECT ''2026-11-28'',''00:01'',''OK2CQR'',7.0123,''SSB'',''40M'',503 FROM pragma_table_info(''cqrlog_main'') a, ' +
      'pragma_table_info(''cqrlog_main'') b LIMIT 1200',
    'INSERT INTO log_changes (id,id_cqrlog_main,cmd,callsign) VALUES (41,7,''INSERT'',''OK1RR'')',
    'INSERT INTO upload_status (logname,id_log_changes) VALUES (''HamQTH'',41)',
    'INSERT INTO qslmgr (callsign,qsl_via,fromdate) VALUES (''3B8XX'',''OK2CQR'',''2001-02-03'')'])
end;

procedure TLogRestoreTest.Truncate(const Source, Dest : String; Size : Int64);
var
  a, b : TFileStream;
begin
  a := TFileStream.Create(F(Source), fmOpenRead);
  b := TFileStream.Create(F(Dest), fmCreate);
  try
    if Size < 0 then
      Size := a.Size + Size;
    b.CopyFrom(a, Size)
  finally
    a.Free;
    b.Free
  end
end;

//'' when the file was unpacked and is a good log
function TLogRestoreTest.ErrorOfUnpack(const Name : String) : String;
begin
  Result := '';
  try
    UnpackBackup(F(Name), F('work.cqrlog'));
    ReadBackupInfo(F('work.cqrlog'))
  except
    on E : Exception do
      Result := E.Message
  end
end;

procedure TLogRestoreTest.UnpacksGzipAndPlain;
begin
  BuildLog('log.cqrlog', 21, 8);
  BackupSqliteLogFile(F('log.cqrlog'), F('a.cqrlog.gz'), True);
  BackupSqliteLogFile(F('log.cqrlog'), F('b.cqrlog'), False);
  AssertEquals('', ErrorOfUnpack('a.cqrlog.gz'));
  AssertEquals('1201', Query('work.cqrlog', 'SELECT count(*) FROM cqrlog_main'));
  AssertEquals('', ErrorOfUnpack('b.cqrlog'));
  AssertEquals('1201', Query('work.cqrlog', 'SELECT count(*) FROM cqrlog_main'))
end;

procedure TLogRestoreTest.RefusesOtherFiles;
var
  l : TStringList;
  c : TCqrSqliteConnection;
begin
  l := TStringList.Create;
  try
    l.SaveToFile(F('empty.cqrlog'));
    l.Text := 'ADIF export from CQRLOG <EOH>';
    l.SaveToFile(F('text.cqrlog'))
  finally
    l.Free
  end;
  AssertTrue('empty', ErrorOfUnpack('empty.cqrlog') <> '');
  AssertTrue('text', ErrorOfUnpack('text.cqrlog') <> '');
  AssertFalse('nothing left', FileExists(F('work.cqrlog')));

  c := TCqrSqliteConnection.Create(nil);
  try
    c.DatabaseName := F('other.db');
    c.AllowCreate := True;
    c.Connected := True;
    ExecList(c, ['CREATE TABLE x (a INT)'])
  finally
    c.Free
  end;
  AssertEquals('The file is not a CQRLOG log', ErrorOfUnpack('other.db'))
end;

procedure TLogRestoreTest.RefusesTruncatedBackup;
begin
  BuildLog('log.cqrlog', 21, 8);
  BackupSqliteLogFile(F('log.cqrlog'), F('a.cqrlog.gz'), True);
  BackupSqliteLogFile(F('log.cqrlog'), F('b.cqrlog'), False);
  Truncate('a.cqrlog.gz', 'c.cqrlog.gz', -5000);
  Truncate('b.cqrlog', 'd.cqrlog', -20000);
  AssertTrue('gzip', ErrorOfUnpack('c.cqrlog.gz') <> '');
  AssertTrue('plain', ErrorOfUnpack('d.cqrlog') <> '')
end;

procedure TLogRestoreTest.InfoSaysWhatIsInside;
var
  i : TBackupInfo;
begin
  BuildLog('log.cqrlog', 21, 8);
  i := ReadBackupInfo(F('log.cqrlog'));
  AssertEquals('Home', i.LogName);
  AssertEquals(21, i.MainVersion);
  AssertEquals(8, i.CommonVersion);
  AssertEquals(1201, i.Qsos);
  AssertEquals('2026-11-28', i.LastQso);
  AssertEquals('QSOs, config, version, queue, status', 1205, i.Rows);
  AssertFalse(i.Triggers);
  Exec('log.cqrlog', SqliteOnlineLogTriggersSql);
  AssertTrue(ReadBackupInfo(F('log.cqrlog')).Triggers)
end;

function TLogRestoreTest.ErrorOfUpgrade(MainVersion, CommonVersion : Integer) : String;
begin
  Result := '';
  try
    UpgradeSqliteLogFile(F('log.cqrlog'), MainVersion, CommonVersion)
  except
    on E : Exception do
      Result := E.Message
  end
end;

procedure TLogRestoreTest.CurrentVersionNeedsNoUpgrade;
begin
  BuildLog('log.cqrlog', cLogDbVersion, cCommonDbVersion);
  AssertEquals('', ErrorOfUpgrade(cLogDbVersion, cCommonDbVersion))
end;

procedure TLogRestoreTest.NewerBackupRefused;
begin
  BuildLog('log.cqrlog', 22, 8);
  AssertTrue(Pos('newer CQRLOG', ErrorOfUpgrade(21, 8)) > 0);
  AssertEquals('22', Query('log.cqrlog', 'SELECT nr FROM db_version'))
end;

procedure TLogRestoreTest.OlderBackupWithoutStepRefused;
begin
  BuildLog('log.cqrlog', 21, 8);
  AssertTrue(Pos('can not upgrade', ErrorOfUpgrade(9999, 8)) > 0);
  AssertEquals('21', Query('log.cqrlog', 'SELECT nr FROM db_version'))
end;

//raising a database version without a step for SQLite would leave SQLite
//logs and all backups behind
procedure TLogRestoreTest.EveryVersionHasItsStep;
var
  v : Integer;
begin
  for v := cFirstSqliteLogVersion + 1 to cLogDbVersion do
    AssertTrue('log version ' + IntToStr(v), Length(SqliteLogUpgradeSql(v)) > 0);
  for v := cFirstSqliteCommonVersion + 1 to cCommonDbVersion do
    AssertTrue('common version ' + IntToStr(v), Length(SqliteCommonUpgradeSql(v)) > 0)
end;

procedure TLogRestoreTest.RestoredFileHasNewNameAndNumber;
begin
  BuildLog('work.cqrlog', 21, 8);
  RestoreToSqliteFile(F('work.cqrlog'), F('Back.cqrlog'), 'Back', 9);
  AssertEquals('9|Back', Query('Back.cqrlog', 'SELECT log_nr||''|''||log_name FROM log_list'));
  AssertEquals('1201', Query('Back.cqrlog', 'SELECT count(*) FROM cqrlog_main'));
  AssertEquals('OK2CQR', Query('Back.cqrlog', 'SELECT qsl_via FROM qslmgr'))
end;

procedure TLogRestoreTest.RestoreNeverReplacesALog;
var
  Failed : Boolean = False;
begin
  BuildLog('work.cqrlog', 21, 8);
  CreateSqliteLogFile(F('Back.cqrlog'));
  try
    RestoreToSqliteFile(F('work.cqrlog'), F('Back.cqrlog'), 'Back', 9)
  except
    Failed := True
  end;
  AssertTrue(Failed);
  AssertEquals('0', Query('Back.cqrlog', 'SELECT count(*) FROM cqrlog_main'))
end;

procedure TLogRestoreTest.EmptyLogReplaced;
begin
  BuildLog('work.cqrlog', 21, 8);
  CreateSqliteLogFile(F('Log 001.cqrlog'));
  Exec('Log 001.cqrlog', ['INSERT INTO notes (callsign,longremarks) VALUES (''OLD'',''old'')']);
  ReplaceSqliteLogFile(F('work.cqrlog'), F('Log 001.cqrlog'), 'Log 001', 1);
  AssertEquals('1|Log 001', Query('Log 001.cqrlog', 'SELECT log_nr||''|''||log_name FROM log_list'));
  AssertEquals('1201', Query('Log 001.cqrlog', 'SELECT count(*) FROM cqrlog_main'));
  AssertEquals('0', Query('Log 001.cqrlog', 'SELECT count(*) FROM notes'));
  AssertFalse('new file is gone', FileExists(F('Log 001.cqrlog.restored')));
  AssertFalse('old file is gone', FileExists(F('Log 001.cqrlog.before')))
end;

//another program has it open, its writes would go to a file nobody sees
procedure TLogRestoreTest.LogInUseIsNotReplaced;
var
  c : TCqrSqliteConnection;
  Failed : Boolean = False;
begin
  BuildLog('work.cqrlog', 21, 8);
  CreateSqliteLogFile(F('Log 001.cqrlog'));
  c := OpenLogFile(F('Log 001.cqrlog'));
  try
    QueryText(c, 'SELECT count(*) FROM cqrlog_main');
    try
      ReplaceSqliteLogFile(F('work.cqrlog'), F('Log 001.cqrlog'), 'Log 001', 1)
    except
      Failed := True
    end;
    AssertTrue(Failed);
    ExecList(c, ['INSERT INTO notes (callsign,longremarks) VALUES (''OK1RR'',''x'')'])
  finally
    CloseLogFile(c)
  end;
  AssertEquals('1', Query('Log 001.cqrlog', 'SELECT count(*) FROM notes'));
  AssertEquals('0', Query('Log 001.cqrlog', 'SELECT count(*) FROM cqrlog_main'));
  AssertFalse(FileExists(F('Log 001.cqrlog.restored')))
end;

procedure TLogRestoreTest.FailedReplaceKeepsTheLog;
var
  Failed : Boolean = False;
begin
  CreateSqliteLogFile(F('Log 001.cqrlog'));
  Exec('Log 001.cqrlog', ['INSERT INTO notes (callsign,longremarks) VALUES (''OLD'',''old'')']);
  try
    ReplaceSqliteLogFile(F('missing.cqrlog'), F('Log 001.cqrlog'), 'Log 001', 1)
  except
    Failed := True
  end;
  AssertTrue(Failed);
  AssertEquals('1', Query('Log 001.cqrlog', 'SELECT count(*) FROM notes'))
end;

//new.db is what CreateDatabase leaves on the server: default rows in it
procedure TLogRestoreTest.RestoreToServer;
var
  c : TCqrSqliteConnection;
begin
  if not FileExists(F('new.db')) then
  begin
    CreateSqliteLogFile(F('new.db'));
    Exec('new.db', ['INSERT INTO db_version (nr) VALUES (21)',
                    'INSERT INTO log_changes (id,cmd) VALUES (1,''ALLDONE'')',
                    'INSERT INTO upload_status (logname,id_log_changes) VALUES (''ClubLog'',1)'])
  end;
  c := TCqrSqliteConnection.Create(nil);
  try
    c.DatabaseName := F('server.db');
    c.AllowCreate := True;
    c.Connected := True;
    c.ExecNoTransaction('ATTACH ' + QuotedStr(F('new.db')) + ' AS cqrlog018');
    RestoreLogTables(F('work.cqrlog'), c, 'cqrlog018')
  finally
    c.Free
  end
end;

procedure TLogRestoreTest.ServerGetsEveryValue;
const
  cAll = 'SELECT group_concat(quote(id_cqrlog_main)||quote(qsodate)||quote(time_on)||quote(callsign)||quote(freq)||' +
         'quote(name)||quote(adif)||quote(remarks)||quote(lotw_qslsdate)||quote(rxfreq)||quote(dok)) ' +
         'FROM (SELECT * FROM cqrlog_main ORDER BY id_cqrlog_main LIMIT 5)';
begin
  BuildLog('work.cqrlog', 21, 8);
  RestoreToServer;
  AssertEquals('1201', Query('new.db', 'SELECT count(*) FROM cqrlog_main'));
  AssertEquals(Query('work.cqrlog', cAll), Query('new.db', cAll));
  AssertEquals(Query('work.cqrlog', 'SELECT hex(name||remarks) FROM cqrlog_main WHERE id_cqrlog_main = 7'),
               Query('new.db', 'SELECT hex(name||remarks) FROM cqrlog_main WHERE id_cqrlog_main = 7'));
  AssertEquals(Query('work.cqrlog', 'SELECT hex(config_file) FROM cqrlog_config'),
               Query('new.db', 'SELECT hex(config_file) FROM cqrlog_config'))
end;

procedure TLogRestoreTest.ServerKeepsUploadQueue;
begin
  BuildLog('work.cqrlog', 21, 8);
  RestoreToServer;
  AssertEquals('HamQTH|41|OK1RR', Query('new.db',
    'SELECT s.logname||''|''||c.id||''|''||c.callsign FROM upload_status s JOIN log_changes c ON c.id = s.id_log_changes'))
end;

procedure TLogRestoreTest.ServerDefaultRowsReplaced;
begin
  BuildLog('work.cqrlog', 21, 8);
  RestoreToServer;
  AssertEquals('1', Query('new.db', 'SELECT count(*) FROM cqrlog_config'));
  AssertEquals('1', Query('new.db', 'SELECT count(*) FROM log_changes'));
  AssertEquals('1', Query('new.db', 'SELECT count(*) FROM upload_status'));
  AssertEquals('1', Query('new.db', 'SELECT count(*) FROM db_version'))
end;

procedure TLogRestoreTest.FailedRestoreChangesNothing;
var
  Msg : String = '';
begin
  BuildLog('work.cqrlog', 21, 8);
  CreateSqliteLogFile(F('new.db'));
  Exec('new.db', ['INSERT INTO profiles (nr) VALUES (5)', 'DROP TABLE freqmem', 'CREATE TABLE freqmem (other INT)']);
  Exec('work.cqrlog', ['INSERT INTO freqmem (freq,mode,bandwidth) VALUES (14,''CW'',0)']);
  try
    RestoreToServer
  except
    on E : Exception do
      Msg := E.Message
  end;
  AssertTrue(Msg, Pos('Table freqmem', Msg) = 1);
  AssertEquals('0', Query('new.db', 'SELECT count(*) FROM cqrlog_main'));
  AssertEquals('1', Query('new.db', 'SELECT count(*) FROM profiles'))
end;

initialization
  RegisterTest(TLogRestoreTest)
end.

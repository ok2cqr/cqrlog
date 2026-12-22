(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

{ SQLite logs as files: the list of logs is the log directory, a new log is
  a new file with the shared tables of the open one, renaming and deleting
  take the -wal and -shm companions along. }

unit tSqliteLogList;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, sqldb, sqlite3dyn, zstream, uSqliteConnection,
  uSqliteSchema, uSqliteLogFile, uSqlDialect;

type
  TSqliteLogListTest = class(TTestCase)
  private
    FDir : String;
    function F(const Name : String) : String;
    procedure Touch(const Name : String);
    procedure Exec(const FileName : String; const List : TStringArray);
    function Query(const FileName, Sql : String) : String;
    procedure BuildOpenLog;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure ListIsSortedByName;
    procedure ListSkipsOtherFiles;
    procedure ListAddsFileFromElsewhere;
    procedure ListDoesNotRepeatOpenFile;
    procedure ListOfMissingDirIsEmpty;
    procedure NameIsFileName;
    procedure BadNamesRefused;
    procedure GoodNamesAccepted;
    procedure NewLogHasSharedTablesOfOpenLog;
    procedure NewLogHasNoQsos;
    procedure FirstLogHasEmptySharedTables;
    procedure NewLogListsItself;
    procedure NewLogVersions;
    procedure NewLogConfigEmptyOrCopied;
    procedure NewLogSeeded;
    procedure FailedNewLogLeavesNoFile;
    procedure ClearEmptiesLogKeepsShared;
    procedure RenameMovesCompanionsAndName;
    procedure RenameRefusesExistingFile;
    procedure DeleteTakesCompanions;
    procedure NameFromMySqlLogName;
    procedure FreeFileNeverOverwrites;
    procedure BackupOfOpenLogHasCommittedRows;
    procedure BackupReplacesOlderCopy;
    procedure CompressedBackupIsGzip;
    procedure BackupOfMissingFileLeavesNothing;
    procedure BackupOverItselfRefused;
    procedure DropLogFileNeverRaises;
    procedure NewLogKeepsItsNumber;
    procedure LogsListedByNumberNotName;
    procedure NewLogDoesNotMoveOthers;
    procedure FilesWithOneNumberRenumbered;
    procedure FileWithoutNumberGetsNext;
    procedure OpenLogKeepsSharedNumber;
    procedure LibraryStaysLoadedAfterLastConnection;
  end;

implementation

function TSqliteLogListTest.F(const Name : String) : String;
begin
  Result := FDir + Name
end;

procedure TSqliteLogListTest.Touch(const Name : String);
var
  s : TFileStream;
begin
  s := TFileStream.Create(F(Name), fmCreate);
  s.Free
end;

procedure TSqliteLogListTest.Exec(const FileName : String; const List : TStringArray);
var
  c : TCqrSqliteConnection;
  Tr : TSQLTransaction;
  Q : TSQLQuery;
  s : String;
begin
  c := TCqrSqliteConnection.Create(nil);
  Tr := TSQLTransaction.Create(nil);
  Q := TSQLQuery.Create(nil);
  try
    c.DatabaseName := FileName;
    c.Connected := True;
    Tr.DataBase := c;
    Q.DataBase := c;
    Q.Transaction := Tr;
    Tr.StartTransaction;
    for s in List do
    begin
      Q.SQL.Text := s;
      Q.ExecSQL
    end;
    Tr.Commit;
    c.Connected := False
  finally
    Q.Free;
    Tr.Free;
    c.Free
  end
end;

function TSqliteLogListTest.Query(const FileName, Sql : String) : String;
var
  c : TCqrSqliteConnection;
  Tr : TSQLTransaction;
  Q : TSQLQuery;
begin
  c := TCqrSqliteConnection.Create(nil);
  Tr := TSQLTransaction.Create(nil);
  Q := TSQLQuery.Create(nil);
  try
    c.DatabaseName := FileName;
    c.Connected := True;
    Tr.DataBase := c;
    Q.DataBase := c;
    Q.Transaction := Tr;
    Q.SQL.Text := Sql;
    Q.Open;
    if Q.EOF or Q.Fields[0].IsNull then
      Result := '<null>'
    else
      Result := Q.Fields[0].AsString;
    Q.Close;
    Tr.Rollback;
    c.Connected := False
  finally
    Q.Free;
    Tr.Free;
    c.Free
  end
end;

//the log that is open while a new one is created: shared tables filled,
//a QSO and its own config
procedure TSqliteLogListTest.BuildOpenLog;
begin
  CreateSqliteLogFile(F('open.cqrlog'));
  Exec(F('open.cqrlog'), [
    'INSERT INTO bands (band, b_begin, b_end, cw, rtty, ssb, rx_offset, tx_offset) ' +
      'VALUES (''20M'', 14.0, 14.35, 14.07, 14.1, 14.35, 0, 0)',
    'INSERT INTO dxclusters (description, address, port) VALUES (''HamQTH'', ''hamqth.com'', ''7300'')',
    'INSERT INTO rbn_sources (description, address, port) VALUES (''RBN'', ''telnet.reversebeacon.net'', 7000)',
    'INSERT INTO iota_list (iota_nr, island_name, dxcc_ref) VALUES (''EU-001'', ''Isle'', ''SV'')',
    'INSERT INTO dxcc_ref (pref, name, cont, utc, lat, longit, itu, waz, adif, deleted) ' +
      'VALUES (''OK'', ''Czech Republic'', ''EU'', ''-1'', ''50N'', ''15E'', ''28'', ''15'', 503, 0)',
    'INSERT INTO qslmgr (callsign, qsl_via, fromdate) VALUES (''XX1X'', ''OK2CQR'', ''2020-01-01'')',
    'INSERT INTO cqrlog_main (qsodate, time_on, callsign, freq, mode, band) ' +
      'VALUES (''2026-11-28'', ''10:00'', ''OK1RR'', 14.025, ''CW'', ''20M'')',
    'UPDATE cqrlog_config SET config_file = ''[Station]'' || char(10) || ''Call=OK2CQR'''
  ])
end;

procedure TSqliteLogListTest.SetUp;
begin
  FDir := IncludeTrailingPathDelimiter(GetTempFileName(GetTempDir(False), 'cqrlogs'));
  ForceDirectories(FDir)
end;

procedure TSqliteLogListTest.TearDown;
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

procedure TSqliteLogListTest.ListIsSortedByName;
var
  l : TStringArray;
begin
  Touch('contest.cqrlog');
  Touch('Base.cqrlog');
  Touch('archive.cqrlog');
  l := ListSqliteLogFiles(FDir, '');
  AssertEquals(3, Length(l));
  AssertEquals(F('archive.cqrlog'), l[0]);
  AssertEquals(F('Base.cqrlog'), l[1]);
  AssertEquals(F('contest.cqrlog'), l[2])
end;

procedure TSqliteLogListTest.ListSkipsOtherFiles;
var
  l : TStringArray;
begin
  Touch('log.cqrlog');
  Touch('log.cqrlog-wal');
  Touch('log.cqrlog-shm');
  Touch('notes.txt');
  ForceDirectories(F('dir.cqrlog'));
  try
    l := ListSqliteLogFiles(FDir, '');
    AssertEquals(1, Length(l));
    AssertEquals(F('log.cqrlog'), l[0])
  finally
    RemoveDir(F('dir.cqrlog'))
  end
end;

procedure TSqliteLogListTest.ListAddsFileFromElsewhere;
var
  l : TStringArray;
  Other : String;
begin
  Touch('b.cqrlog');
  ForceDirectories(F('elsewhere'));
  Other := F('elsewhere') + PathDelim + 'a.cqrlog';
  AssertEquals('a missing file is no log', 1, Length(ListSqliteLogFiles(FDir, Other)));
  Touch('elsewhere' + PathDelim + 'a.cqrlog');
  try
    l := ListSqliteLogFiles(FDir, Other);
    AssertEquals(2, Length(l));
    AssertEquals(Other, l[0]);
    AssertEquals(F('b.cqrlog'), l[1])
  finally
    DeleteFile(Other);
    RemoveDir(F('elsewhere'))
  end
end;

procedure TSqliteLogListTest.ListDoesNotRepeatOpenFile;
var
  l : TStringArray;
begin
  Touch('a.cqrlog');
  l := ListSqliteLogFiles(FDir, F('a.cqrlog'));
  AssertEquals(1, Length(l))
end;

procedure TSqliteLogListTest.ListOfMissingDirIsEmpty;
begin
  AssertEquals(0, Length(ListSqliteLogFiles(F('nothere'), '')))
end;

procedure TSqliteLogListTest.NameIsFileName;
begin
  AssertEquals('Contest 2026', SqliteLogNameOf('/x/y/Contest 2026.cqrlog'));
  AssertEquals(F('Contest 2026.cqrlog'), SqliteLogFileFor(FDir, 'Contest 2026'));
  AssertEquals(F('a.cqrlog'), SqliteLogFileFor(ExcludeTrailingPathDelimiter(FDir), 'a'))
end;

procedure TSqliteLogListTest.BadNamesRefused;
const
  Bad : array[0..14] of String = ('', '   ', ' lead', 'trail ', '.hidden', 'a/b', 'a\b', 'a:b', 'a*b',
            'a?b', 'a"b', 'a<b', 'a>b', 'a|b', 'tab'#9'x');
var
  s : String;
begin
  for s in Bad do
    AssertTrue('refused: "' + s + '"', SqliteLogNameProblem(s) <> '');
  AssertTrue('too long', SqliteLogNameProblem(StringOfChar('x', 101)) <> '');
  AssertEquals('long enough', '', SqliteLogNameProblem(StringOfChar('x', 100)))
end;

procedure TSqliteLogListTest.GoodNamesAccepted;
var
  s : String;
begin
  for s in ['OK2CQR', 'Contest 2026', 'Expedice Šumava', 'log-1_a.b'] do
    AssertEquals('accepted: "' + s + '"', '', SqliteLogNameProblem(s))
end;

procedure TSqliteLogListTest.NewLogHasSharedTablesOfOpenLog;
var
  t : String;
begin
  BuildOpenLog;
  CreateSqliteLogFromFile(F('new.cqrlog'), 'new', 1, F('open.cqrlog'), '', 21, 8, []);
  for t in cSharedTables do
    AssertEquals(t, '1', Query(F('new.cqrlog'), 'SELECT count(*) FROM ' + t));
  AssertEquals('Czech Republic', Query(F('new.cqrlog'), 'SELECT name FROM dxcc_ref'))
end;

procedure TSqliteLogListTest.NewLogHasNoQsos;
begin
  BuildOpenLog;
  CreateSqliteLogFromFile(F('new.cqrlog'), 'new', 1, F('open.cqrlog'), '', 21, 8, []);
  AssertEquals('0', Query(F('new.cqrlog'), 'SELECT count(*) FROM cqrlog_main'))
end;

procedure TSqliteLogListTest.FirstLogHasEmptySharedTables;
var
  t : String;
begin
  CreateSqliteLogFromFile(F('first.cqrlog'), 'Log 001', 1, '', '', 21, 8, []);
  for t in cSharedTables do
    AssertEquals(t, '0', Query(F('first.cqrlog'), 'SELECT count(*) FROM ' + t));
  AssertEquals('Log 001', Query(F('first.cqrlog'), 'SELECT log_name FROM log_list'));
  AssertEquals('21', Query(F('first.cqrlog'), 'SELECT nr FROM db_version'))
end;

procedure TSqliteLogListTest.NewLogListsItself;
begin
  BuildOpenLog;
  CreateSqliteLogFromFile(F('new.cqrlog'), 'Contest 2026', 1, F('open.cqrlog'), '', 21, 8, []);
  AssertEquals('1', Query(F('new.cqrlog'), 'SELECT count(*) FROM log_list'));
  AssertEquals('Contest 2026', Query(F('new.cqrlog'), 'SELECT log_name FROM log_list WHERE log_nr = 1'))
end;

procedure TSqliteLogListTest.NewLogVersions;
begin
  BuildOpenLog;
  CreateSqliteLogFromFile(F('new.cqrlog'), 'new', 1, F('open.cqrlog'), '', 21, 8, []);
  AssertEquals('21', Query(F('new.cqrlog'), 'SELECT nr FROM db_version'));
  AssertEquals('8', Query(F('new.cqrlog'), 'SELECT nr FROM ' + cSqliteCommonVersionTable))
end;

procedure TSqliteLogListTest.NewLogConfigEmptyOrCopied;
begin
  BuildOpenLog;
  CreateSqliteLogFromFile(F('empty.cqrlog'), 'empty', 1, F('open.cqrlog'), '', 21, 8, []);
  AssertEquals('1', Query(F('empty.cqrlog'), 'SELECT count(*) FROM cqrlog_config'));
  AssertEquals('', Query(F('empty.cqrlog'), 'SELECT config_file FROM cqrlog_config'));

  CreateSqliteLogFromFile(F('copy.cqrlog'), 'copy', 1, F('open.cqrlog'), F('open.cqrlog'), 21, 8, []);
  AssertEquals('1', Query(F('copy.cqrlog'), 'SELECT count(*) FROM cqrlog_config'));
  AssertEquals('[Station]'#10'Call=OK2CQR', Query(F('copy.cqrlog'), 'SELECT config_file FROM cqrlog_config'))
end;

procedure TSqliteLogListTest.NewLogSeeded;
begin
  BuildOpenLog;
  CreateSqliteLogFromFile(F('new.cqrlog'), 'new', 1, F('open.cqrlog'), '', 21, 8,
    ['INSERT INTO log_changes (id, cmd) VALUES (1, ''ALLDONE'')',
     'INSERT INTO upload_status (logname, id_log_changes) VALUES (''HamQTH'', 1)']);
  AssertEquals('1', Query(F('new.cqrlog'), 'SELECT id_log_changes FROM upload_status'))
end;

procedure TSqliteLogListTest.FailedNewLogLeavesNoFile;
var
  Failed : Boolean = False;
begin
  BuildOpenLog;
  try
    CreateSqliteLogFromFile(F('new.cqrlog'), 'new', 1, F('open.cqrlog'), '', 21, 8,
                            ['INSERT INTO no_such_table VALUES (1)'])
  except
    Failed := True
  end;
  AssertTrue(Failed);
  AssertFalse(FileExists(F('new.cqrlog')));
  AssertFalse(FileExists(F('new.cqrlog-wal')))
end;

procedure TSqliteLogListTest.ClearEmptiesLogKeepsShared;
var
  t : String;
begin
  BuildOpenLog;
  Exec(F('open.cqrlog'), ['INSERT INTO notes (callsign, longremarks) VALUES (''OK1RR'', ''x'')']);
  ClearSqliteLogFile(F('open.cqrlog'),
    ['INSERT INTO log_changes (id, cmd) VALUES (1, ''ALLDONE'')',
     'INSERT INTO upload_status (logname, id_log_changes) VALUES (''HamQTH'', 1)']);
  AssertEquals('0', Query(F('open.cqrlog'), 'SELECT count(*) FROM cqrlog_main'));
  AssertEquals('0', Query(F('open.cqrlog'), 'SELECT count(*) FROM notes'));
  AssertEquals('', Query(F('open.cqrlog'), 'SELECT config_file FROM cqrlog_config'));
  AssertEquals('1', Query(F('open.cqrlog'), 'SELECT count(*) FROM cqrlog_config'));
  AssertEquals('1', Query(F('open.cqrlog'), 'SELECT id_log_changes FROM upload_status'));
  AssertEquals('1', Query(F('open.cqrlog'), 'SELECT count(*) FROM log_changes'));
  for t in cSharedTables do
    AssertEquals(t, '1', Query(F('open.cqrlog'), 'SELECT count(*) FROM ' + t))
end;

procedure TSqliteLogListTest.RenameMovesCompanionsAndName;
begin
  BuildOpenLog;
  CreateSqliteLogFromFile(F('old.cqrlog'), 'old', 1, F('open.cqrlog'), '', 21, 8, []);
  Touch('old.cqrlog-shm');
  RenameSqliteLogFile(F('old.cqrlog'), F('Renamed log.cqrlog'), 'Renamed log');
  AssertFalse(FileExists(F('old.cqrlog')));
  AssertFalse(FileExists(F('old.cqrlog-shm')));
  AssertTrue(FileExists(F('Renamed log.cqrlog')));
  AssertEquals('Renamed log', Query(F('Renamed log.cqrlog'), 'SELECT log_name FROM log_list'))
end;

procedure TSqliteLogListTest.RenameRefusesExistingFile;
var
  Failed : Boolean = False;
begin
  Touch('a.cqrlog');
  Touch('b.cqrlog');
  try
    RenameSqliteLogFile(F('a.cqrlog'), F('b.cqrlog'), 'b')
  except
    Failed := True
  end;
  AssertTrue(Failed);
  AssertTrue(FileExists(F('a.cqrlog')))
end;

procedure TSqliteLogListTest.DeleteTakesCompanions;
begin
  Touch('a.cqrlog');
  Touch('a.cqrlog-wal');
  Touch('a.cqrlog-shm');
  DeleteSqliteLogFile(F('a.cqrlog'));
  AssertEquals(0, Length(ListSqliteLogFiles(FDir, '')));
  AssertFalse(FileExists(F('a.cqrlog-wal')));
  AssertFalse(FileExists(F('a.cqrlog-shm')))
end;

procedure TSqliteLogListTest.NameFromMySqlLogName;
var
  Long, Name : String;
begin
  AssertEquals('OK2CQR_P', SqliteLogNameFrom('OK2CQR/P'));
  AssertEquals('Home station', SqliteLogNameFrom('Home station'));
  AssertEquals('Expedice Šumava', SqliteLogNameFrom('Expedice Šumava'));
  AssertEquals('a_b_c_d', SqliteLogNameFrom('a:b*c?d'));
  AssertEquals('hidden', SqliteLogNameFrom('..hidden'));
  AssertEquals('log', SqliteLogNameFrom(''));
  AssertEquals('log', SqliteLogNameFrom('  '));
  AssertEquals('trimmed', SqliteLogNameFrom('  trimmed  '));
  //99 x and a two-byte letter across the limit: the letter goes as a whole
  Long := StringOfChar('x', 99) + 'Š' + 'tail';
  Name := SqliteLogNameFrom(Long);
  AssertEquals(StringOfChar('x', 99), Name);
  AssertEquals('', SqliteLogNameProblem(Name));
  AssertEquals('', SqliteLogNameProblem(SqliteLogNameFrom('a/b\c:d*e?f"g<h>i|j'#9)))
end;

procedure TSqliteLogListTest.FreeFileNeverOverwrites;
begin
  AssertEquals(F('Home.cqrlog'), FreeSqliteLogFile(FDir, 'Home'));
  Touch('Home.cqrlog');
  AssertEquals(F('Home (2).cqrlog'), FreeSqliteLogFile(FDir, 'Home'));
  Touch('Home (2).cqrlog');
  AssertEquals(F('Home (3).cqrlog'), FreeSqliteLogFile(FDir, 'Home'))
end;

const
  cOneQso = 'INSERT INTO cqrlog_main (qsodate, time_on, callsign, freq, mode, band) ' +
            'VALUES (''2026-11-30'', ''11:00'', ''OK1ABC'', 7.025, ''CW'', ''40M'')';

//CQRLOG keeps the log open while it backs up; the rows a connection has
//committed are still in the -wal file, not in the log file itself
procedure TSqliteLogListTest.BackupOfOpenLogHasCommittedRows;
var
  c : TCqrSqliteConnection;
  Tr : TSQLTransaction;
  Q : TSQLQuery;
begin
  BuildOpenLog;
  c := TCqrSqliteConnection.Create(nil);
  Tr := TSQLTransaction.Create(nil);
  Q := TSQLQuery.Create(nil);
  try
    c.DatabaseName := F('open.cqrlog');
    c.Connected := True;
    Tr.DataBase := c;
    Q.DataBase := c;
    Q.Transaction := Tr;
    Tr.StartTransaction;
    Q.SQL.Text := cOneQso;
    Q.ExecSQL;
    Tr.Commit;
    AssertTrue('the row waits in the wal', FileExists(F('open.cqrlog-wal')));

    BackupSqliteLogFile(F('open.cqrlog'), F('backup.cqrlog'), False);

    AssertFalse('the copy needs no wal', FileExists(F('backup.cqrlog-wal')));
    AssertEquals('2', Query(F('backup.cqrlog'), 'SELECT count(*) FROM cqrlog_main'));
    AssertEquals('1', Query(F('backup.cqrlog'), 'SELECT count(*) FROM qslmgr'))
  finally
    Q.Free;
    Tr.Free;
    c.Free
  end
end;

procedure TSqliteLogListTest.BackupReplacesOlderCopy;
begin
  BuildOpenLog;
  BackupSqliteLogFile(F('open.cqrlog'), F('backup.cqrlog'), False);
  Exec(F('open.cqrlog'), [cOneQso]);
  BackupSqliteLogFile(F('open.cqrlog'), F('backup.cqrlog'), False);
  AssertEquals('2', Query(F('backup.cqrlog'), 'SELECT count(*) FROM cqrlog_main'));
  AssertFalse(FileExists(F('backup.cqrlog.part')))
end;

procedure TSqliteLogListTest.CompressedBackupIsGzip;
var
  Gz : TGZFileStream;
  Dst : TFileStream;
  Buf : array[0..65535] of Byte;
  n : Integer;
  Head : array[0..1] of Byte;
begin
  BuildOpenLog;
  BackupSqliteLogFile(F('open.cqrlog'), F('backup.cqrlog.gz'), True);

  Dst := TFileStream.Create(F('backup.cqrlog.gz'), fmOpenRead);
  try
    Dst.ReadBuffer(Head, 2)
  finally
    Dst.Free
  end;
  AssertEquals('gzip magic', $1F, Head[0]);
  AssertEquals('gzip magic', $8B, Head[1]);

  Gz := TGZFileStream.Create(F('backup.cqrlog.gz'), gzOpenRead);
  Dst := TFileStream.Create(F('restored.cqrlog'), fmCreate);
  try
    repeat
      n := Gz.Read(Buf, SizeOf(Buf));
      if n > 0 then
        Dst.WriteBuffer(Buf, n)
    until n <= 0
  finally
    Dst.Free;
    Gz.Free
  end;
  AssertEquals('1', Query(F('restored.cqrlog'), 'SELECT count(*) FROM cqrlog_main'))
end;

procedure TSqliteLogListTest.BackupOfMissingFileLeavesNothing;
var
  Raised : Boolean;
begin
  Raised := False;
  try
    BackupSqliteLogFile(F('none.cqrlog'), F('backup.cqrlog'), False)
  except
    Raised := True
  end;
  AssertTrue(Raised);
  AssertFalse(FileExists(F('none.cqrlog')));
  AssertFalse(FileExists(F('backup.cqrlog')))
end;

procedure TSqliteLogListTest.BackupOverItselfRefused;
var
  Raised : Boolean = False;
begin
  BuildOpenLog;
  try
    BackupSqliteLogFile(F('open.cqrlog'), F('open.cqrlog'), False)
  except
    Raised := True
  end;
  AssertTrue(Raised);
  AssertEquals('1', Query(F('open.cqrlog'), 'SELECT count(*) FROM cqrlog_main'))
end;

//a statement left behind makes sqlite3_close fail; after an error that must
//not replace the message of the error itself
procedure TSqliteLogListTest.DropLogFileNeverRaises;
var
  c : TCqrSqliteConnection;
  Db : psqlite3;
  St : psqlite3_stmt;
  Raised : Boolean = False;
begin
  BuildOpenLog;
  c := OpenLogFile(F('open.cqrlog'));
  Db := c.Handle;
  St := nil;
  AssertEquals(SQLITE_OK, sqlite3_prepare_v2(Db, 'SELECT 1', -1, @St, nil));
  try
    CloseLogFile(c)
  except
    Raised := True
  end;
  AssertTrue('a normal close reports it', Raised);
  DropLogFile(c);
  AssertTrue(c = nil);
  sqlite3_finalize(St);
  sqlite3_close(Db)
end;

procedure TSqliteLogListTest.NewLogKeepsItsNumber;
begin
  BuildOpenLog;
  CreateSqliteLogFromFile(F('new.cqrlog'), 'new', 7, F('open.cqrlog'), '', 21, 8, []);
  AssertEquals(7, SqliteLogNrOf(F('new.cqrlog')))
end;

procedure TSqliteLogListTest.LogsListedByNumberNotName;
var
  l : TSqliteLogs;
begin
  CreateSqliteLogFromFile(F('Zulu.cqrlog'), 'Zulu', 1, '', '', 21, 8, []);
  CreateSqliteLogFromFile(F('Alpha.cqrlog'), 'Alpha', 2, '', '', 21, 8, []);
  l := ListSqliteLogs(FDir, '', False);
  AssertEquals(2, Length(l));
  AssertEquals('Zulu', SqliteLogNameOf(l[0].FileName));
  AssertEquals(1, l[0].Nr);
  AssertEquals('Alpha', SqliteLogNameOf(l[1].FileName));
  AssertEquals(2, l[1].Nr);
  AssertEquals(3, NextSqliteLogNr(l))
end;

//what the New log dialog offers is what the log gets, and nothing moves
procedure TSqliteLogListTest.NewLogDoesNotMoveOthers;
var
  l : TSqliteLogs;
  Nr : Integer;
begin
  CreateSqliteLogFromFile(F('Log 001.cqrlog'), 'Log 001', 1, '', '', 21, 8, []);
  CreateSqliteLogFromFile(F('test.cqrlog'), 'test', 2, '', '', 21, 8, []);
  Nr := NextSqliteLogNr(ListSqliteLogs(FDir, '', False));
  AssertEquals(3, Nr);
  CreateSqliteLogFromFile(F('neco dalsiho.cqrlog'), 'neco dalsiho', Nr, '', '', 21, 8, []);
  l := ListSqliteLogs(FDir, '', False);
  AssertEquals('Log 001', SqliteLogNameOf(l[0].FileName));
  AssertEquals('test', SqliteLogNameOf(l[1].FileName));
  AssertEquals('neco dalsiho', SqliteLogNameOf(l[2].FileName));
  AssertEquals(3, l[2].Nr)
end;

//files made before the numbers were kept all say 1
procedure TSqliteLogListTest.FilesWithOneNumberRenumbered;
var
  l : TSqliteLogs;
begin
  CreateSqliteLogFromFile(F('b.cqrlog'), 'b', 1, '', '', 21, 8, []);
  CreateSqliteLogFromFile(F('a.cqrlog'), 'a', 1, '', '', 21, 8, []);
  CreateSqliteLogFromFile(F('c.cqrlog'), 'c', 1, '', '', 21, 8, []);
  l := ListSqliteLogs(FDir, '', True);
  AssertEquals('a', SqliteLogNameOf(l[0].FileName));
  AssertEquals(1, l[0].Nr);
  AssertEquals(2, l[1].Nr);
  AssertEquals(3, l[2].Nr);
  //written into the files: the next listing is the same without renumbering
  AssertEquals(2, SqliteLogNrOf(F('b.cqrlog')));
  AssertEquals(3, SqliteLogNrOf(F('c.cqrlog')));
  l := ListSqliteLogs(FDir, '', False);
  AssertEquals('b', SqliteLogNameOf(l[1].FileName));
  AssertEquals('c', SqliteLogNameOf(l[2].FileName))
end;

procedure TSqliteLogListTest.FileWithoutNumberGetsNext;
var
  l : TSqliteLogs;
begin
  CreateSqliteLogFromFile(F('a.cqrlog'), 'a', 5, '', '', 21, 8, []);
  CreateSqliteLogFromFile(F('b.cqrlog'), 'b', 1, '', '', 21, 8, []);
  Exec(F('b.cqrlog'), ['DELETE FROM log_list']);
  Touch('junk.cqrlog');
  l := ListSqliteLogs(FDir, '', True);
  AssertEquals(3, Length(l));
  AssertEquals(5, l[0].Nr);
  AssertEquals('b', SqliteLogNameOf(l[1].FileName));
  AssertEquals(6, l[1].Nr);
  AssertEquals(6, SqliteLogNrOf(F('b.cqrlog')));
  AssertEquals('b', Query(F('b.cqrlog'), 'SELECT log_name FROM log_list'));
  AssertEquals(7, l[2].Nr)
end;

procedure TSqliteLogListTest.OpenLogKeepsSharedNumber;
var
  l : TSqliteLogs;
begin
  CreateSqliteLogFromFile(F('Log 001.cqrlog'), 'Log 001', 1, '', '', 21, 8, []);
  CreateSqliteLogFromFile(F('dalsi log.cqrlog'), 'dalsi log', 1, '', '', 21, 8, []);
  l := ListSqliteLogs(FDir, F('Log 001.cqrlog'), True);
  AssertEquals('Log 001', SqliteLogNameOf(l[0].FileName));
  AssertEquals(1, l[0].Nr);
  AssertEquals('dalsi log', SqliteLogNameOf(l[1].FileName));
  AssertEquals(2, l[1].Nr)
end;

//sqlite3conn unloads the library when its last connection closes; loaded
//again, it may get another address, and the functions uSqliteConnection
//looked up in it (sqlite3_next_stmt for every prepared statement) then
//jumped into nothing: a new log made with no log open crashed
procedure TSqliteLogListTest.LibraryStaysLoadedAfterLastConnection;
begin
  CreateSqliteLogFile(F('pin.cqrlog'));
  Exec(F('pin.cqrlog'), ['INSERT INTO log_list (log_nr, log_name) VALUES (1, ''pin'')']);
  CheckTrue(SQLiteLibraryHandle <> NilHandle, 'library unloaded with the last connection');
  CheckEquals('1', Query(F('pin.cqrlog'), 'SELECT count(*) FROM log_list'))
end;

initialization
  RegisterTest(TSqliteLogListTest);
end.

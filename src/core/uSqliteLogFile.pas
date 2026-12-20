(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

{ Creating an SQLite log file, empty or as a copy of a MySQL log.

  A MySQL log is two databases: cqrlog_common (shared by all logs) and
  cqrlogNNN.  The SQLite file gets both: the shared tables are copied into it
  next to the log tables, the shared db_version as common_db_version, and the
  shared log list shrinks to one row -- this log, number 1.

  The MySQL data is only read.  The source names are parameters so the copy
  can be tested on SQLite databases attached under the MySQL names. }

unit uSqliteLogFile;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, sqldb, uDbCopy, uSqliteConnection;

type
  TTableCopyResults = array of TTableCopyResult;

{ Creates FileName with the full schema and no data except the empty
  cqrlog_config row.  Fails if the file exists. }
procedure CreateSqliteLogFile(const FileName : String);

{ Copies log LogNr from Src into a new SQLite file.  SrcCommonDb and SrcLogDb
  are how the source names the two databases (cqrlog_common, cqrlog017).
  WithOnlineLogTriggers re-creates the online log triggers after the copy --
  before it they would log every copied QSO as a change. }
function CopyLogToSqliteFile(Src : TSQLConnection; const SrcCommonDb, SrcLogDb : String;
                             LogNr : Integer; const FileName : String;
                             WithOnlineLogTriggers : Boolean;
                             OnProgress : TCopyProgressEvent = nil) : TTableCopyResults;

{ For the user: how many dates were replaced by cReplacedDate, and whose. }
function ReplacedDatesText(const R : TTableCopyResult) : String;

{ Deletes the file with its -wal and -shm companions. }
procedure DeleteSqliteLogFile(const FileName : String);

{ The MySQL name of log Nr: cqrlog001 ... }
function MySqlLogDbName(Nr : Integer) : String;

const
  cSqliteLogExt = '.cqrlog';

{ Why LogName can not name a log file, '' when it can.  The name is the file
  name, so it has to be one on every system CQRLOG runs on. }
function SqliteLogNameProblem(const LogName : String) : String;

{ A log name that can be a file name, made from a MySQL log name: the
  characters SqliteLogNameProblem refuses become _, OK2CQR/P is OK2CQR_P. }
function SqliteLogNameFrom(const LogName : String) : String;

{ The file for log Name in Dir that does not exist yet: Name.cqrlog, or
  Name (2).cqrlog, Name (3).cqrlog, ... }
function FreeSqliteLogFile(const Dir, Name : String) : String;

{ Dir + LogName + .cqrlog }
function SqliteLogFileFor(const Dir, LogName : String) : String;

{ The log name a file stands for: its name without the extension. }
function SqliteLogNameOf(const FileName : String) : String;

{ The log files in Dir sorted by log name, and Extra (the open file, which
  may live elsewhere) when it exists and is not one of them. }
function ListSqliteLogFiles(const Dir, Extra : String) : TStringArray;

type
  TSqliteLog = record
    FileName : String;
    Nr : Integer;
  end;
  TSqliteLogs = array of TSqliteLog;

{ The logs of ListSqliteLogFiles by their number.  Each file keeps its
  number in its log_list (log_nr), as MySQL keeps it in
  cqrlog_common.log_list, so a new log does not move the others.  A file
  without a number, or with one another file has, gets the next free
  number -- written into the file when Renumber, so it stays.  Of files
  sharing a number Extra (the open log) keeps it, then the first by name. }
function ListSqliteLogs(const Dir, Extra : String; Renumber : Boolean) : TSqliteLogs;

{ The number a log file keeps; 0 when it has none or can not be read. }
function SqliteLogNrOf(const FileName : String) : Integer;
procedure SetSqliteLogNr(const FileName : String; Nr : Integer);

{ The number for a new log: one above the highest. }
function NextSqliteLogNr(const Logs : TSqliteLogs) : Integer;

{ Creates a new, empty log FileName named LogName.  The shared tables are
  copied from the log file SharedFrom (a MySQL log shares them with every
  other log, an SQLite log carries its own copy); SharedFrom '' leaves them
  empty for the program to fill (first log of a new installation).  The
  config comes from the log file ConfigFrom ('' = empty config).  Seed runs last, in the new file.  A
  failure leaves no file behind. }
procedure CreateSqliteLogFromFile(const FileName, LogName : String; LogNr : Integer;
                                  const SharedFrom, ConfigFrom : String;
                                  MainVersion, CommonVersion : Integer;
                                  const Seed : TStringArray);

{ Empties the log FileName as "Clear log" does on MySQL: the QSOs, notes,
  profiles, club and zip code tables, the config (one empty row stays) and
  the upload queue.  The shared tables, the versions and the log's name and
  number stay.  Seed runs last, in the same transaction. }
procedure ClearSqliteLogFile(const FileName : String; const Seed : TStringArray);

{ Renames a closed log file, its -wal and -shm companions with it, and
  the name the file keeps in its log list. }
procedure RenameSqliteLogFile(const OldFile, NewFile, LogName : String);

{ Writes a copy of a log file to DestFile, gzip compressed if Compress.
  The log may be open and other connections may keep writing: VACUUM INTO
  copies one consistent snapshot, compacted and without the -wal file, so
  the copy is a complete log on its own.  An existing DestFile is replaced
  only after the new copy is complete. }
procedure BackupSqliteLogFile(const FileName, DestFile : String; Compress : Boolean);

{ The same for a log on a MySQL server: CopyLogToSqliteFile into DestFile,
  with the number of rows of every table checked.  Returns what the user has
  to know about the copy, '' when nothing: the columns an SQLite log has no
  place for (forks add their own) and the QSOs without a valid date. }
function BackupLogToFile(Src : TSQLConnection; const SrcCommonDb, SrcLogDb : String;
                         LogNr : Integer; const DestFile : String;
                         WithOnlineLogTriggers, Compress : Boolean;
                         OnProgress : TCopyProgressEvent = nil) : String;

{ Copies a finished backup to DestFile, replacing it only after the copy is
  complete. }
procedure CopyBackupFile(const Source, DestFile : String);

{ For uLogRestore. }
function  OpenLogFile(const FileName : String) : TCqrSqliteConnection;
procedure CloseLogFile(var Con : TCqrSqliteConnection);
{ Closes the file after an error, without raising: a connection that can not
  be closed (a statement cut off by a failing disk) would replace the error
  that explains what happened.  Such a connection is left behind. }
procedure DropLogFile(var Con : TCqrSqliteConnection);
//the first column of the first row, '' when there is none
function  QueryText(Con : TSQLConnection; const Sql : String) : String;
//all in one transaction
procedure ExecList(Con : TSQLConnection; const List : TStringArray);
//the tables of the log itself, without the shared ones
function  LogTables(Con : TSQLConnection) : TStringArray;

const
  //the shared tables copied into every log file, in the MySQL spelling
  cSharedTables : array[0..5] of String =
    ('bands', 'dxclusters', 'rbn_sources', 'iota_list', 'dxcc_ref', 'qslmgr');

implementation

uses
  {$IFDEF UNIX}BaseUnix,{$ENDIF} zstream, uSqlDialect, uSqliteSchema;

function MySqlLogDbName(Nr : Integer) : String;
begin
  Result := 'cqrlog' + Format('%.3d', [Nr])
end;

function ReplacedDatesText(const R : TTableCopyResult) : String;
begin
  Result := Format('%s: rows without a valid date, %s was stored instead: %d', [R.Table, cReplacedDate, R.ReplacedDates]);
  if R.ReplacedDateCalls <> '' then
    Result := Result + ' (' + R.ReplacedDateCalls + ')'
end;

procedure DeleteSqliteLogFile(const FileName : String);
begin
  DeleteFile(FileName);
  DeleteFile(FileName + '-wal');
  DeleteFile(FileName + '-shm')
end;

function SqliteLogNameProblem(const LogName : String) : String;
var
  c : Char;
begin
  Result := '';
  if Trim(LogName) = '' then
    Exit('The log name is empty');
  if Trim(LogName) <> LogName then
    Exit('The log name starts or ends with a space');
  if LogName[1] = '.' then
    Exit('The log name starts with a dot');
  if Length(LogName) > 100 then
    Exit('The log name is longer than 100 characters');
  for c in LogName do
    if (c < ' ') or (Pos(c, '/\:*?"<>|') > 0) then
      Exit('The log name contains a character not allowed in a file name: / \ : * ? " < > |')
end;

function SqliteLogNameFrom(const LogName : String) : String;
var
  i : Integer;
begin
  Result := LogName;
  for i := 1 to Length(Result) do
    if (Result[i] < ' ') or (Pos(Result[i], '/\:*?"<>|') > 0) then
      Result[i] := '_';
  Result := Trim(Result);
  while (Result <> '') and (Result[1] = '.') do
    Delete(Result, 1, 1);
  //never in the middle of a UTF-8 sequence
  if Length(Result) > 100 then
  begin
    i := 101;
    while (i > 1) and ((Ord(Result[i]) and $C0) = $80) do
      Dec(i);
    Result := TrimRight(Copy(Result, 1, i - 1))
  end;
  if Result = '' then
    Result := 'log'
end;

function FreeSqliteLogFile(const Dir, Name : String) : String;
var
  n : Integer;
begin
  Result := SqliteLogFileFor(Dir, Name);
  n := 1;
  while FileExists(Result) do
  begin
    Inc(n);
    Result := SqliteLogFileFor(Dir, Name + ' (' + IntToStr(n) + ')')
  end
end;

function SqliteLogFileFor(const Dir, LogName : String) : String;
begin
  Result := IncludeTrailingPathDelimiter(Dir) + LogName + cSqliteLogExt
end;

function SqliteLogNameOf(const FileName : String) : String;
begin
  Result := ChangeFileExt(ExtractFileName(FileName), '')
end;

function CompareLogFiles(List : TStringList; i, j : Integer) : Integer;
begin
  Result := AnsiCompareText(SqliteLogNameOf(List[i]), SqliteLogNameOf(List[j]));
  if Result = 0 then
    Result := AnsiCompareStr(List[i], List[j])
end;

function ListSqliteLogFiles(const Dir, Extra : String) : TStringArray;
var
  l : TStringList;
  sr : TSearchRec;
  d, f : String;
  Found : Boolean;
begin
  l := TStringList.Create;
  try
    if Dir <> '' then
    begin
      d := IncludeTrailingPathDelimiter(ExpandFileName(Dir));
      if FindFirst(d + '*' + cSqliteLogExt, faAnyFile, sr) = 0 then
      try
        repeat
          //*.cqrlog matches .cqrlog-wal on some systems
          if ((sr.Attr and faDirectory) = 0) and SameText(ExtractFileExt(sr.Name), cSqliteLogExt) then
            l.Add(d + sr.Name)
        until FindNext(sr) <> 0
      finally
        FindClose(sr)
      end
    end;
    if (Extra <> '') and FileExists(Extra) then
    begin
      Found := False;
      for f in l do
        if SameFileName(f, ExpandFileName(Extra)) then
          Found := True;
      if not Found then
        l.Add(ExpandFileName(Extra))
    end;
    l.CustomSort(@CompareLogFiles);
    Result := l.ToStringArray
  finally
    l.Free
  end
end;

procedure ExecList(Con : TSQLConnection; const List : TStringArray);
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
    if Tr.Active then Tr.Rollback;
    Q.Free;
    Tr.Free
  end
end;

function QueryText(Con : TSQLConnection; const Sql : String) : String;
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
    if Q.EOF then
      Result := ''
    else
      Result := Q.Fields[0].AsString;
    Q.Close;
    Tr.Rollback
  finally
    Q.Free;
    Tr.Free
  end
end;

procedure CreateSqliteLogFile(const FileName : String);
var
  Con : TCqrSqliteConnection;
begin
  if FileExists(FileName) then
    raise Exception.Create('File ' + FileName + ' already exists');
  Con := TCqrSqliteConnection.Create(nil);
  try
    Con.DatabaseName := FileName;
    Con.AllowCreate := True;
    Con.Connected := True;
    ExecList(Con, SqliteLogFileSql);
    Con.Connected := False
  finally
    Con.Free
  end
end;

{ The log tables of the file in creation order, i.e. everything that is not
  shared: log_changes comes before upload_status, which refers to it. }
function LogTables(Con : TSQLConnection) : TStringArray;
var
  Tr : TSQLTransaction;
  Q : TSQLQuery;
  s : String;
  Shared : Boolean;
begin
  Result := nil;
  Tr := TSQLTransaction.Create(nil);
  Q := TSQLQuery.Create(nil);
  try
    Tr.DataBase := Con;
    Q.DataBase := Con;
    Q.Transaction := Tr;
    Q.SQL.Text := 'SELECT name FROM sqlite_master WHERE type = ''table'' ' +
                  'AND name NOT LIKE ''sqlite\_%'' ESCAPE ''\'' ORDER BY rowid';
    Q.Open;
    while not Q.EOF do
    begin
      Shared := (Q.Fields[0].AsString = 'log_list') or
                (Q.Fields[0].AsString = cSqliteCommonVersionTable);
      for s in cSharedTables do
        if Q.Fields[0].AsString = s then
          Shared := True;
      if not Shared then
      begin
        SetLength(Result, Length(Result) + 1);
        Result[High(Result)] := Q.Fields[0].AsString
      end;
      Q.Next
    end;
    Q.Close;
    Tr.Rollback
  finally
    Q.Free;
    Tr.Free
  end
end;

procedure AddResult(var Results : TTableCopyResults; const R : TTableCopyResult);
begin
  SetLength(Results, Length(Results) + 1);
  Results[High(Results)] := R
end;

function OpenLogFile(const FileName : String) : TCqrSqliteConnection;
begin
  Result := TCqrSqliteConnection.Create(nil);
  try
    Result.DatabaseName := FileName;
    Result.Connected := True
  except
    Result.Free;
    raise
  end
end;

procedure CloseLogFile(var Con : TCqrSqliteConnection);
begin
  if Con = nil then exit;
  Con.Connected := False;
  FreeAndNil(Con)
end;

procedure DropLogFile(var Con : TCqrSqliteConnection);
begin
  try
    CloseLogFile(Con)
  except
    Con := nil
  end
end;

procedure CreateSqliteLogFromFile(const FileName, LogName : String; LogNr : Integer;
                                  const SharedFrom, ConfigFrom : String;
                                  MainVersion, CommonVersion : Integer;
                                  const Seed : TStringArray);
var
  Src, Dst : TCqrSqliteConnection;
  t : String;
begin
  Src := nil;
  Dst := nil;
  CreateSqliteLogFile(FileName);
  try try
    Dst := OpenLogFile(FileName);

    if SharedFrom <> '' then
    begin
      Src := OpenLogFile(SharedFrom);
      for t in cSharedTables do
        CopyTable(Src, t, Dst, t);
      CloseLogFile(Src)
    end;

    if ConfigFrom <> '' then
    begin
      ExecList(Dst, ['DELETE FROM cqrlog_config']);
      Src := OpenLogFile(ConfigFrom);
      CopyTable(Src, 'cqrlog_config', Dst, 'cqrlog_config');
      CloseLogFile(Src)
    end;

    ExecList(Dst, SqliteVersionSql(MainVersion, CommonVersion));
    ExecList(Dst, ['INSERT INTO log_list (log_nr, log_name, auto_open) VALUES (' +
                   IntToStr(LogNr) + ', ' + QuotedStr(LogName) + ', 0)']);
    ExecList(Dst, Seed);
    CloseLogFile(Dst)
  except
    CloseLogFile(Src);
    CloseLogFile(Dst);
    DeleteSqliteLogFile(FileName);
    raise
  end
  finally
    Src.Free;
    Dst.Free
  end
end;

procedure ClearSqliteLogFile(const FileName : String; const Seed : TStringArray);
const
  //the tables TdmData.TruncateTables empties in a MySQL log
  cLogTables : array[0..16] of String = (
    'club1', 'club2', 'club3', 'club4', 'club5', 'cqrlog_config', 'cqrlog_main',
    'upload_status', 'log_changes', 'dxcc_id', 'long_note', 'notes', 'profiles',
    'version', 'zipcode1', 'zipcode2', 'zipcode3');
var
  Con : TCqrSqliteConnection;
  List : TStringArray;
  t : String;
  i : Integer;
begin
  if not FileExists(FileName) then
    raise Exception.Create('Log file ' + FileName + ' does not exist');
  List := nil;
  for t in cLogTables do
  begin
    SetLength(List, Length(List) + 1);
    List[High(List)] := TruncateTableFor(dbSQLite, t)
  end;
  //#527: importing a config right after clearing needs the row
  SetLength(List, Length(List) + 1 + Length(Seed));
  List[Length(cLogTables)] := 'INSERT INTO cqrlog_config (config_file) VALUES ('''')';
  for i := 0 to High(Seed) do
    List[Length(cLogTables) + 1 + i] := Seed[i];
  Con := OpenLogFile(FileName);
  try
    ExecList(Con, List)
  finally
    CloseLogFile(Con)
  end
end;

procedure RenameSqliteLogFile(const OldFile, NewFile, LogName : String);
var
  Con : TCqrSqliteConnection;
  Ext : String;
begin
  if FileExists(NewFile) then
    raise Exception.Create('File ' + NewFile + ' already exists');
  if not RenameFile(OldFile, NewFile) then
    raise Exception.Create('Can not rename ' + OldFile + ' to ' + NewFile);
  //left behind by a crash; SQLite finds them by the file name
  for Ext in ['-wal', '-shm'] do
    if FileExists(OldFile + Ext) then
      RenameFile(OldFile + Ext, NewFile + Ext);
  Con := OpenLogFile(NewFile);
  try
    ExecList(Con, ['UPDATE log_list SET log_name = ' + QuotedStr(LogName)])
  finally
    CloseLogFile(Con)
  end
end;

procedure GzipFile(const Source, Dest : String);
var
  Src : TFileStream;
  Gz : TGZFileStream;
begin
  Src := TFileStream.Create(Source, fmOpenRead or fmShareDenyWrite);
  try
    Gz := TGZFileStream.Create(Dest, gzOpenWrite);
    try
      Gz.CopyFrom(Src, 0)
    finally
      Gz.Free
    end
  finally
    Src.Free
  end
end;

procedure ReplaceFile(const Part, DestFile : String);
begin
  if FileExists(DestFile) and not DeleteFile(DestFile) then
    raise Exception.Create('Can not replace ' + DestFile);
  if not RenameFile(Part, DestFile) then
    raise Exception.Create('Can not rename ' + Part + ' to ' + DestFile)
end;

procedure CopyFileTo(const Source, Dest : String);
var
  Src, Dst : TFileStream;
begin
  Src := TFileStream.Create(Source, fmOpenRead or fmShareDenyWrite);
  try
    Dst := TFileStream.Create(Dest, fmCreate);
    try
      Dst.CopyFrom(Src, 0)
    finally
      Dst.Free
    end
  finally
    Src.Free
  end
end;

//The database is written in a temporary folder and only the finished file goes
//to the backup folder: that one may be on a network or USB disk, where SQLite
//can not keep a WAL database, or which may go away in the middle.
//The folder is for the user only, the log holds passwords
procedure BackupTempFiles(const DestFile : String; out Snapshot, Part : String);
var
  Id : TGuid;
  Dir : String;
  Created : Boolean;
begin
  if CreateGUID(Id) <> 0 then
    raise Exception.Create('Can not create a name for a temporary folder');
  Dir := IncludeTrailingPathDelimiter(GetTempDir(False)) + 'cqrlog-backup-' +
         Copy(GUIDToString(Id), 2, 36);
  {$IFDEF UNIX}
  Created := FpMkdir(Dir, &700) = 0;
  {$ELSE}
  Created := CreateDir(Dir);
  {$ENDIF}
  if not Created then
    raise Exception.Create('Can not create the temporary folder ' + Dir);
  Snapshot := Dir + PathDelim + 'log' + cSqliteLogExt;
  Part := DestFile + '.part'
end;

procedure RemoveBackupTemp(const Snapshot : String);
begin
  DeleteSqliteLogFile(Snapshot);
  DeleteFile(Snapshot + '.gz');
  RemoveDir(ExtractFileDir(Snapshot))
end;

//Snapshot is a complete, closed log file; it becomes DestFile
procedure FinishBackup(const Snapshot, Part, DestFile : String; Compress : Boolean);
var
  Wal : TSearchRec;
  WalSize : Int64 = 0;
begin
  //closing moves the -wal into the file; Apple's SQLite leaves the empty
  //-wal and the -shm behind, others delete them
  if FindFirst(Snapshot + '-wal', faAnyFile, Wal) = 0 then
    WalSize := Wal.Size;
  FindClose(Wal);
  if WalSize > 0 then
    raise Exception.Create('The backup was not written completely: ' + Snapshot);
  if Compress then
  begin
    //not straight to the backup folder: the gzip stream does not report a
    //write that fails when it is closed, the plain copy does
    GzipFile(Snapshot, Snapshot + '.gz');
    CopyFileTo(Snapshot + '.gz', Part)
  end
  else
    CopyFileTo(Snapshot, Part);
  ReplaceFile(Part, DestFile)
end;

procedure BackupSqliteLogFile(const FileName, DestFile : String; Compress : Boolean);
var
  Con : TCqrSqliteConnection;
  Snapshot, Part : String;
begin
  if not FileExists(FileName) then
    raise Exception.Create('There is no log file ' + FileName);
  if SameFileName(ExpandFileName(FileName), ExpandFileName(DestFile)) then
    raise Exception.Create('The backup can not replace the log itself: ' + DestFile);
  BackupTempFiles(DestFile, Snapshot, Part);
  try try
    Con := OpenLogFile(FileName);
    try
      Con.ExecNoTransaction('VACUUM INTO ' + QuotedStr(Snapshot));
      CloseLogFile(Con)
    except
      DropLogFile(Con);
      raise
    end;
    FinishBackup(Snapshot, Part, DestFile, Compress)
  except
    DeleteFile(Part);
    raise
  end
  finally
    RemoveBackupTemp(Snapshot)
  end
end;

function BackupLogToFile(Src : TSQLConnection; const SrcCommonDb, SrcLogDb : String;
                         LogNr : Integer; const DestFile : String;
                         WithOnlineLogTriggers, Compress : Boolean;
                         OnProgress : TCopyProgressEvent) : String;
var
  Con : TCqrSqliteConnection;
  Results : TTableCopyResults;
  r : TTableCopyResult;
  Snapshot, Part, Rows : String;
begin
  Result := '';
  BackupTempFiles(DestFile, Snapshot, Part);
  try try
    Results := CopyLogToSqliteFile(Src, SrcCommonDb, SrcLogDb, LogNr, Snapshot,
                                   WithOnlineLogTriggers, OnProgress);
    Con := OpenLogFile(Snapshot);
    try
      for r in Results do
      begin
        Rows := QueryText(Con, 'SELECT count(*) FROM ' + r.Table);
        if Rows <> IntToStr(r.Rows) then
          raise Exception.CreateFmt('Table %s: %d rows read, %s in the backup', [r.Table, r.Rows, Rows]);
        if r.LostColumns <> '' then
        begin
          Result := Result + 'Columns that are not part of CQRLOG were left out, ' +
                    r.Table + ': ' + r.LostColumns + LineEnding
        end;
        if r.ReplacedDates > 0 then
          Result := Result + ReplacedDatesText(r) + LineEnding
      end;
      CloseLogFile(Con)
    except
      DropLogFile(Con);
      raise
    end;
    FinishBackup(Snapshot, Part, DestFile, Compress)
  except
    DeleteFile(Part);
    raise
  end
  finally
    RemoveBackupTemp(Snapshot)
  end
end;

procedure CopyBackupFile(const Source, DestFile : String);
var
  Part : String;
begin
  if SameFileName(ExpandFileName(Source), ExpandFileName(DestFile)) then
    exit;
  Part := DestFile + '.part';
  try
    CopyFileTo(Source, Part);
    ReplaceFile(Part, DestFile)
  except
    DeleteFile(Part);
    raise
  end
end;

function CopyLogToSqliteFile(Src : TSQLConnection; const SrcCommonDb, SrcLogDb : String;
                             LogNr : Integer; const FileName : String;
                             WithOnlineLogTriggers : Boolean;
                             OnProgress : TCopyProgressEvent) : TTableCopyResults;
var
  Dst : TCqrSqliteConnection;
  SrcTr : TSQLTransaction;
  LogName, t : String;
begin
  Result := nil;
  LogName := QueryText(Src, 'SELECT log_name FROM ' + SrcCommonDb +
                            '.log_list WHERE log_nr = ' + IntToStr(LogNr));

  CreateSqliteLogFile(FileName);
  Dst := TCqrSqliteConnection.Create(nil);
  //one transaction for all tables: on MySQL (REPEATABLE READ) its first read
  //takes the snapshot, another computer may go on logging meanwhile
  SrcTr := TSQLTransaction.Create(nil);
  try try
    SrcTr.DataBase := Src;
    Dst.DatabaseName := FileName;
    Dst.Connected := True;

    //an upload_status row can point to a change that is not there (see below);
    //it is the only foreign key of a log
    Dst.ExecNoTransaction('PRAGMA foreign_keys = OFF');

    //the copy brings the log's own config row
    ExecList(Dst, ['DELETE FROM cqrlog_config']);

    for t in cSharedTables do
      AddResult(Result, CopyTable(Src, SrcCommonDb + '.' + t, Dst, t, OnProgress, SrcTr));
    AddResult(Result, CopyTable(Src, SrcCommonDb + '.db_version', Dst,
                                cSqliteCommonVersionTable, OnProgress, SrcTr));

    //the MySQL number goes along; ListSqliteLogs renumbers a clash
    ExecList(Dst, ['INSERT INTO log_list (log_nr, log_name, auto_open) VALUES (' +
                   IntToStr(LogNr) + ', ' + QuotedStr(LogName) + ', 0)']);

    for t in LogTables(Dst) do
      AddResult(Result, CopyTable(Src, SrcLogDb + '.' + t, Dst, t, OnProgress, SrcTr));
    if SrcTr.Active then
      SrcTr.Rollback;

    //old MyISAM logs and restored dumps can have the last uploaded change
    //deleted: everything up to its number was uploaded
    ExecList(Dst, ['UPDATE upload_status SET id_log_changes = ' +
                   '(SELECT max(c.id) FROM log_changes c WHERE c.id <= upload_status.id_log_changes) ' +
                   'WHERE id_log_changes NOT IN (SELECT id FROM log_changes)']);

    if WithOnlineLogTriggers then
      ExecList(Dst, SqliteOnlineLogTriggersSql);

    Dst.Connected := False
  except
    //a half-copied log must not look like a usable one
    DropLogFile(Dst);
    DeleteSqliteLogFile(FileName);
    raise
  end
  finally
    if SrcTr.Active then
      SrcTr.Rollback;
    SrcTr.Free;
    Dst.Free
  end
end;

function SqliteLogNrOf(const FileName : String) : Integer;
var
  Con : TCqrSqliteConnection;
begin
  Result := 0;
  Con := nil;
  try
    Con := OpenLogFile(FileName);
    Result := StrToIntDef(QueryText(Con, 'SELECT min(log_nr) FROM log_list'), 0)
  except
    //not a log, or another CQRLOG holds it locked: listed with a new number
  end;
  CloseLogFile(Con)
end;

procedure SetSqliteLogNr(const FileName : String; Nr : Integer);
var
  Con : TCqrSqliteConnection;
begin
  Con := OpenLogFile(FileName);
  try
    if QueryText(Con, 'SELECT count(*) FROM log_list') = '0' then
      ExecList(Con, ['INSERT INTO log_list (log_nr, log_name, auto_open) VALUES (' +
                     IntToStr(Nr) + ', ' + QuotedStr(SqliteLogNameOf(FileName)) + ', 0)'])
    else
      ExecList(Con, ['UPDATE log_list SET log_nr = ' + IntToStr(Nr)])
  finally
    CloseLogFile(Con)
  end
end;

function NextSqliteLogNr(const Logs : TSqliteLogs) : Integer;
var
  l : TSqliteLog;
begin
  Result := 1;
  for l in Logs do
    if l.Nr >= Result then
      Result := l.Nr + 1
end;

function ListSqliteLogs(const Dir, Extra : String; Renumber : Boolean) : TSqliteLogs;
var
  Files : TStringArray;
  i, j, Max, First : Integer;
  Taken : Boolean;
  t : TSqliteLog;
begin
  Files := ListSqliteLogFiles(Dir, Extra);
  Result := nil;
  SetLength(Result, Length(Files));
  Max := 0;
  First := 0;
  for i := 0 to High(Files) do
  begin
    Result[i].FileName := Files[i];
    Result[i].Nr := SqliteLogNrOf(Files[i]);
    if Result[i].Nr > Max then
      Max := Result[i].Nr;
    if (Extra <> '') and SameFileName(Files[i], ExpandFileName(Extra)) then
      First := i
  end;
  //of two files with one number the open log (Extra) keeps it, then the
  //first by name: files from before the numbers were kept all say 1
  if First > 0 then
  begin
    t := Result[First];
    for i := First downto 1 do
      Result[i] := Result[i-1];
    Result[0] := t
  end;
  for i := 0 to High(Result) do
  begin
    Taken := Result[i].Nr <= 0;
    for j := 0 to i-1 do
      if Result[j].Nr = Result[i].Nr then
        Taken := True;
    if Taken then
    begin
      Inc(Max);
      Result[i].Nr := Max;
      if Renumber then
      try
        SetSqliteLogNr(Result[i].FileName, Max)
      except
        //read only or locked: the number holds for this listing
      end
    end
  end;
  //by number; a handful of files
  for i := 1 to High(Result) do
  begin
    t := Result[i];
    j := i - 1;
    while (j >= 0) and (Result[j].Nr > t.Nr) do
    begin
      Result[j+1] := Result[j];
      Dec(j)
    end;
    Result[j+1] := t
  end
end;

end.

(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

{ Reading a complete log backup (.cqrlog, .cqrlog.gz) back.

  A backup is never opened itself: UnpackBackup makes a working copy, which
  is checked, upgraded when it comes from an older CQRLOG, and then either
  becomes a log file (RestoreToSqliteFile) or is copied table by table into
  an empty log on a MySQL server (RestoreLogTables). }

unit uLogRestore;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, DB, sqldb, uDbCopy;

type
  TBackupInfo = record
    LogName : String;
    MainVersion : Integer;
    CommonVersion : Integer;
    Qsos : Int64;
    LastQso : String;        //YYYY-MM-DD, '' in an empty log
    Rows : Int64;            //in all tables of the log, for a progress bar
    Triggers : Boolean;      //online log upload was on
  end;

{ Copies BackupFile, unpacked when it is gzip, to WorkFile.  Raises when it is
  not an SQLite file. }
procedure UnpackBackup(const BackupFile, WorkFile : String);

{ Checks the whole file and says what is in it.  Raises when it is damaged
  or not a CQRLOG log. }
function ReadBackupInfo(const FileName : String) : TBackupInfo;

{ Brings a log file to the given versions.  Raises, and leaves the file as it
  was, when it is newer or a step is missing. }
procedure UpgradeSqliteLogFile(const FileName : String; MainVersion, CommonVersion : Integer);

{ WorkFile becomes the log DestFile, which must not exist, with a new name and
  number. }
procedure RestoreToSqliteFile(const WorkFile, DestFile, LogName : String; LogNr : Integer);

{ WorkFile takes the place of the existing log LogFile, whose content is lost.
  Nobody may have LogFile open, that raises.  After any error the old log is
  where it was. }
procedure ReplaceSqliteLogFile(const WorkFile, LogFile, LogName : String; LogNr : Integer);

{ Replaces everything in the log database DstDb (cqrlog018, just created, no
  triggers) with the tables of WorkFile, in one transaction, and checks the
  number of rows.  Values go as literals, many rows in one statement (one by
  one it would take a round trip to the server each), so the session must
  have NO_BACKSLASH_ESCAPES, as all CQRLOG connections do. }
procedure RestoreLogTables(const WorkFile : String; Dst : TSQLConnection; const DstDb : String;
                           OnProgress : TCopyProgressEvent = nil);

implementation

uses
  zstream, uSqlDialect, uSqliteConnection, uSqliteSchema, uSqliteLogFile, uBatchInsert;

const
  cProgressEvery = 500;

procedure UnpackBackup(const BackupFile, WorkFile : String);
const
  cSqliteMagic : String = 'SQLite format 3';
var
  Src : TFileStream;
  Gz : TGZFileStream;
  Dst : TFileStream;
  Buf : array[0..65535] of Byte;
  Head : String;
  n : Integer;
begin
  DeleteSqliteLogFile(WorkFile);
  SetLength(Head, Length(cSqliteMagic));
  Src := TFileStream.Create(BackupFile, fmOpenRead or fmShareDenyWrite);
  try
    n := Src.Read(Head[1], Length(Head))
  finally
    Src.Free
  end;
  try
    if (n >= 2) and (Head[1] = #$1F) and (Head[2] = #$8B) then
    begin
      Gz := TGZFileStream.Create(BackupFile, gzOpenRead);
      try
        Dst := TFileStream.Create(WorkFile, fmCreate);
        try
          repeat
            n := Gz.Read(Buf, SizeOf(Buf));
            if n > 0 then
              Dst.WriteBuffer(Buf, n)
          until n <= 0;
          Dst.Position := 0;
          n := Dst.Read(Head[1], Length(Head))
        finally
          Dst.Free
        end
      finally
        Gz.Free
      end
    end
    else
      CopyBackupFile(BackupFile, WorkFile);
    if (n < Length(Head)) or (Head <> cSqliteMagic) then
      raise Exception.Create('This is not a CQRLOG log backup: ' + BackupFile)
  except
    DeleteSqliteLogFile(WorkFile);
    raise
  end
end;

function ReadBackupInfo(const FileName : String) : TBackupInfo;
var
  Con : TCqrSqliteConnection;
  Check, t : String;
begin
  Result := Default(TBackupInfo);
  Con := OpenLogFile(FileName);
  try
    Check := QueryText(Con, 'PRAGMA integrity_check');
    if Check <> 'ok' then
      raise Exception.Create('The backup is damaged: ' + Check);
    if QueryText(Con, 'SELECT count(*) FROM sqlite_master WHERE type = ''table'' AND name IN ' +
                      '(''cqrlog_main'', ''cqrlog_config'', ''log_list'', ''db_version'', ''' +
                      cSqliteCommonVersionTable + ''')') <> '5' then
      raise Exception.Create('The file is not a CQRLOG log');
    Result.LogName := QueryText(Con, 'SELECT log_name FROM log_list');
    Result.MainVersion := StrToIntDef(QueryText(Con, 'SELECT nr FROM db_version'), 0);
    Result.CommonVersion := StrToIntDef(QueryText(Con, 'SELECT nr FROM ' + cSqliteCommonVersionTable), 0);
    Result.Qsos := StrToInt64Def(QueryText(Con, 'SELECT count(*) FROM cqrlog_main'), 0);
    //||'' : the text as stored, not a TDateTime in the local format
    Result.LastQso := QueryText(Con, 'SELECT max(qsodate)||'''' FROM cqrlog_main');
    Result.Triggers := QueryText(Con, 'SELECT count(*) FROM sqlite_master WHERE type = ''trigger''') <> '0';
    for t in LogTables(Con) do
      Result.Rows := Result.Rows + StrToInt64Def(QueryText(Con, 'SELECT count(*) FROM ' + t), 0)
  finally
    CloseLogFile(Con)
  end
end;

procedure Append(var List : TStringArray; const Items : TStringArray);
var
  s : String;
begin
  for s in Items do
  begin
    SetLength(List, Length(List) + 1);
    List[High(List)] := s
  end
end;

procedure UpgradeSqliteLogFile(const FileName : String; MainVersion, CommonVersion : Integer);
var
  Con : TCqrSqliteConnection;
  Main, Common, v : Integer;
  Step, List : TStringArray;

  procedure AddStep;
  begin
    if Length(Step) = 0 then
      raise Exception.CreateFmt('The log has database version %d/%d and this CQRLOG can not upgrade it to %d/%d.',
                                [Main, Common, MainVersion, CommonVersion]);
    Append(List, Step)
  end;

begin
  List := nil;
  Con := OpenLogFile(FileName);
  try
    Main := StrToIntDef(QueryText(Con, 'SELECT nr FROM db_version'), 0);
    Common := StrToIntDef(QueryText(Con, 'SELECT nr FROM ' + cSqliteCommonVersionTable), 0);
    if (Main > MainVersion) or (Common > CommonVersion) then
      raise Exception.CreateFmt('The log comes from a newer CQRLOG (database version %d/%d, this one has %d/%d). ' +
                                'Update CQRLOG first.', [Main, Common, MainVersion, CommonVersion]);
    for v := Main + 1 to MainVersion do
    begin
      Step := SqliteLogUpgradeSql(v);
      AddStep
    end;
    for v := Common + 1 to CommonVersion do
    begin
      Step := SqliteCommonUpgradeSql(v);
      AddStep
    end;
    if Length(List) = 0 then
      exit;
    Append(List, ['UPDATE db_version SET nr = ' + IntToStr(MainVersion),
                  'UPDATE ' + cSqliteCommonVersionTable + ' SET nr = ' + IntToStr(CommonVersion)]);
    ExecList(Con, List)
  finally
    CloseLogFile(Con)
  end
end;

procedure RestoreToSqliteFile(const WorkFile, DestFile, LogName : String; LogNr : Integer);
var
  Con : TCqrSqliteConnection;
begin
  if FileExists(DestFile) then
    raise Exception.Create('File ' + DestFile + ' already exists');
  Con := OpenLogFile(WorkFile);
  try
    ExecList(Con, ['DELETE FROM log_list',
                   'INSERT INTO log_list (log_nr, log_name, auto_open) VALUES (' +
                   IntToStr(LogNr) + ', ' + QuotedStr(LogName) + ', 0)'])
  finally
    CloseLogFile(Con)
  end;
  CopyBackupFile(WorkFile, DestFile)
end;

procedure ReplaceSqliteLogFile(const WorkFile, LogFile, LogName : String; LogNr : Integer);
var
  Con : TCqrSqliteConnection;
  NewFile, OldFile : String;
begin
  //not *.cqrlog, the list of logs would show them
  NewFile := LogFile + '.restored';
  OldFile := LogFile + '.before';
  DeleteSqliteLogFile(NewFile);
  DeleteSqliteLogFile(OldFile);
  try
    RestoreToSqliteFile(WorkFile, NewFile, LogName, LogNr);

    //writes the -wal file into the log and removes it: SQLite would apply it
    //to the new file. Fails when somebody else has the log open.
    Con := OpenLogFile(LogFile);
    try
      Con.ExecNoTransaction('PRAGMA journal_mode=DELETE');
      CloseLogFile(Con)
    except
      DropLogFile(Con);
      raise
    end;
    if FileExists(LogFile + '-wal') then
      raise Exception.Create('The log is used by another program: ' + LogFile);

    if not RenameFile(LogFile, OldFile) then
      raise Exception.Create('Can not replace the file ' + LogFile);
    DeleteFile(LogFile + '-shm');
    if not RenameFile(NewFile, LogFile) then
    begin
      RenameFile(OldFile, LogFile);
      raise Exception.Create('Can not replace the file ' + LogFile)
    end
  except
    DeleteSqliteLogFile(NewFile);
    raise
  end;
  DeleteSqliteLogFile(OldFile)
end;

procedure RestoreTable(Src : TSQLConnection; const Table : String;
                       Dst : TSQLConnection; DstTr : TSQLTransaction; const DstTable : String;
                       OnProgress : TCopyProgressEvent);
var
  SrcTr : TSQLTransaction;
  SrcQ, DstQ : TSQLQuery;
  Batch : TBatchInsert = nil;
  Columns, Row, Count : String;
  i : Integer;
  Rows : Int64 = 0;
begin
  SrcTr := TSQLTransaction.Create(nil);
  SrcQ := TSQLQuery.Create(nil);
  DstQ := TSQLQuery.Create(nil);
  try
    SrcTr.DataBase := Src;
    SrcQ.DataBase := Src;
    SrcQ.Transaction := SrcTr;
    SrcQ.UniDirectional := True;
    SrcQ.SQL.Text := 'SELECT * FROM ' + Table;
    SrcQ.Open;

    Columns := '';
    for i := 0 to SrcQ.Fields.Count-1 do
    begin
      if i > 0 then
        Columns := Columns + ',';
      Columns := Columns + SrcQ.Fields[i].FieldName
    end;
    Batch := TBatchInsert.Create(Dst, DstTr, DstTable, Columns);

    while not SrcQ.EOF do
    begin
      Row := '';
      for i := 0 to SrcQ.Fields.Count-1 do
      begin
        if i > 0 then
          Row := Row + ',';
        Row := Row + FieldLiteral(SrcQ.Fields[i])
      end;
      Batch.Add(Row);
      Inc(Rows);
      if Assigned(OnProgress) and (Rows mod cProgressEvery = 0) then
        OnProgress(Table, Rows);
      SrcQ.Next
    end;
    Batch.Flush;
    if Assigned(OnProgress) then
      OnProgress(Table, Rows);
    SrcQ.Close;

    DstQ.DataBase := Dst;
    DstQ.Transaction := DstTr;
    DstQ.SQL.Text := 'SELECT count(*) FROM ' + DstTable;
    DstQ.Open;
    Count := DstQ.Fields[0].AsString;
    DstQ.Close;
    if Count <> IntToStr(Rows) then
      raise Exception.CreateFmt('%d rows in the backup, %s restored', [Rows, Count])
  finally
    Batch.Free;
    SrcQ.Free;
    DstQ.Free;
    SrcTr.Free
  end
end;

procedure RestoreLogTables(const WorkFile : String; Dst : TSQLConnection; const DstDb : String;
                           OnProgress : TCopyProgressEvent);
var
  Src : TCqrSqliteConnection;
  DstTr : TSQLTransaction;
  Tables : TStringArray;
  i : Integer;
begin
  Src := OpenLogFile(WorkFile);
  DstTr := TSQLTransaction.Create(nil);
  try
    DstTr.DataBase := Dst;
    Tables := LogTables(Src);
    DstTr.StartTransaction;
    //a new log has some rows already; upload_status refers to log_changes,
    //which is older, so the last table goes first
    for i := High(Tables) downto 0 do
      Dst.ExecuteDirect('DELETE FROM ' + DstDb + '.' + Tables[i], DstTr);
    for i := 0 to High(Tables) do
    try
      RestoreTable(Src, Tables[i], Dst, DstTr, DstDb + '.' + Tables[i], OnProgress)
    except
      on E : Exception do
        raise Exception.Create('Table ' + Tables[i] + ': ' + E.Message)
    end;
    DstTr.Commit
  finally
    if DstTr.Active then
      DstTr.Rollback;
    DstTr.Free;
    CloseLogFile(Src)
  end
end;

end.

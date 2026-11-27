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
  Classes, SysUtils, sqldb, uDbCopy;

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

{ Deletes the file with its -wal and -shm companions. }
procedure DeleteSqliteLogFile(const FileName : String);

{ The MySQL name of log Nr: cqrlog001 ... }
function MySqlLogDbName(Nr : Integer) : String;

const
  //the shared tables copied into every log file, in the MySQL spelling
  cSharedTables : array[0..5] of String =
    ('bands', 'dxclusters', 'rbn_sources', 'iota_list', 'dxcc_ref', 'qslmgr');

implementation

uses
  uSqlDialect, uSqliteSchema, uSqliteConnection;

function MySqlLogDbName(Nr : Integer) : String;
begin
  Result := 'cqrlog' + Format('%.3d', [Nr])
end;

procedure DeleteSqliteLogFile(const FileName : String);
begin
  DeleteFile(FileName);
  DeleteFile(FileName + '-wal');
  DeleteFile(FileName + '-shm')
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

function CopyLogToSqliteFile(Src : TSQLConnection; const SrcCommonDb, SrcLogDb : String;
                             LogNr : Integer; const FileName : String;
                             WithOnlineLogTriggers : Boolean;
                             OnProgress : TCopyProgressEvent) : TTableCopyResults;
var
  Dst : TCqrSqliteConnection;
  LogName, t : String;
begin
  Result := nil;
  LogName := QueryText(Src, 'SELECT log_name FROM ' + SrcCommonDb +
                            '.log_list WHERE log_nr = ' + IntToStr(LogNr));

  CreateSqliteLogFile(FileName);
  Dst := TCqrSqliteConnection.Create(nil);
  try try
    Dst.DatabaseName := FileName;
    Dst.Connected := True;

    //the copy brings the log's own config row
    ExecList(Dst, ['DELETE FROM cqrlog_config']);

    for t in cSharedTables do
      AddResult(Result, CopyTable(Src, SrcCommonDb + '.' + t, Dst, t, OnProgress));
    AddResult(Result, CopyTable(Src, SrcCommonDb + '.db_version', Dst,
                                cSqliteCommonVersionTable, OnProgress));

    ExecList(Dst, ['INSERT INTO log_list (log_nr, log_name, auto_open) VALUES (1, ' +
                   QuotedStr(LogName) + ', 0)']);

    for t in LogTables(Dst) do
      AddResult(Result, CopyTable(Src, SrcLogDb + '.' + t, Dst, t, OnProgress));

    if WithOnlineLogTriggers then
      ExecList(Dst, SqliteOnlineLogTriggersSql);

    Dst.Connected := False
  except
    //a half-copied log must not look like a usable one
    Dst.Connected := False;
    DeleteSqliteLogFile(FileName);
    raise
  end
  finally
    Dst.Free
  end
end;

end.

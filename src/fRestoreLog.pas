(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

{ Restores a complete log backup (.cqrlog, .cqrlog.gz) into a new log
  (File -> Open log -> Utils).  Existing logs are never overwritten. }

unit fRestoreLog;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, Dialogs, StdCtrls, ExtCtrls,
  ComCtrls, uLogRestore;

type

  { TfrmRestoreLog }

  TfrmRestoreLog = class(TForm)
    btnBrowse: TButton;
    btnClose: TButton;
    btnRestore: TButton;
    dlgOpen: TOpenDialog;
    edtFile: TEdit;
    edtLogName: TEdit;
    lblFile: TLabel;
    lblInfo: TLabel;
    lblLogName: TLabel;
    mmoReport: TMemo;
    pbProgress: TProgressBar;
    pnlButtons: TPanel;
    procedure btnBrowseClick(Sender: TObject);
    procedure btnRestoreClick(Sender: TObject);
    procedure FormCloseQuery(Sender: TObject; var CanClose: Boolean);
    procedure FormDestroy(Sender: TObject);
    procedure FormShow(Sender: TObject);
  private
    FWorkFile : String;
    FInfo : TBackupInfo;
    FRunning : Boolean;
    FLastRepaint : QWord;
    //rows of the tables before FTable
    FRowsBefore : Int64;
    FTable : String;
    FTableRows : Int64;
    procedure LoadBackup(const FileName : String);
    procedure Progress(const Table : String; Rows : Int64);
    function  NameProblem : String;
  public
    OpenAfter : Boolean;    //set before ShowModal: the caller opens the restored log
    //set before ShowModal: Restore only closes the window with mrOK, the caller
    //puts WorkFile into the open log and deletes it
    IntoOpenLog : Boolean;
    RestoredLog : Integer;  //number of the new log, 0 when nothing was restored
    property WorkFile : String read FWorkFile;
    property Info : TBackupInfo read FInfo;
  end;

implementation

{$R *.lfm}

uses
  LCLType, dData, dUtils, uSqlDialect, uSqliteLogFile;

{ TfrmRestoreLog }

procedure TfrmRestoreLog.FormShow(Sender: TObject);
begin
  if OpenAfter then
  begin
    dmUtils.LoadFontSettings(self);  //stays centered over the caller
    dlgOpen.InitialDir := dmData.UsrHomeDir
  end
  else begin
    dmUtils.LoadWindowPosFitted(self);
    dlgOpen.InitialDir := dmData.HomeDir
  end;
  ForceDirectories(dmData.HomeDir + 'tmp');
  FWorkFile := dmData.HomeDir + 'tmp' + PathDelim + 'restore.cqrlog';
  lblLogName.Visible := not IntoOpenLog;
  edtLogName.Visible := not IntoOpenLog;
  btnRestore.Enabled := False
end;

procedure TfrmRestoreLog.FormDestroy(Sender: TObject);
begin
  if (FWorkFile <> '') and not (IntoOpenLog and (ModalResult = mrOK)) then
    DeleteSqliteLogFile(FWorkFile)
end;

procedure TfrmRestoreLog.FormCloseQuery(Sender: TObject; var CanClose: Boolean);
begin
  CanClose := not FRunning;
  if CanClose and (not OpenAfter) then
    dmUtils.SaveWindowPos(self)
end;

procedure TfrmRestoreLog.btnBrowseClick(Sender: TObject);
begin
  if dlgOpen.Execute then
    LoadBackup(dlgOpen.FileName)
end;

procedure TfrmRestoreLog.LoadBackup(const FileName : String);
begin
  btnRestore.Enabled := False;
  edtFile.Text := FileName;
  edtLogName.Text := '';
  lblInfo.Caption := 'Checking the backup ...';
  mmoReport.Clear;
  pbProgress.Position := 0;
  Application.ProcessMessages;
  Screen.Cursor := crHourGlass;
  try try
    UnpackBackup(FileName, FWorkFile);
    FInfo := ReadBackupInfo(FWorkFile);
    UpgradeSqliteLogFile(FWorkFile, cDB_MAIN_VER, cDB_COMN_VER);
    lblInfo.Caption := Format('Log "%s", %d QSOs', [FInfo.LogName, FInfo.Qsos]);
    if FInfo.LastQso <> '' then
      lblInfo.Caption := lblInfo.Caption + ', the last one on ' + FInfo.LastQso;
    if not IntoOpenLog then
      edtLogName.Text := dmData.FreeLogName(FInfo.LogName);
    btnRestore.Enabled := True
  except
    on E : Exception do
    begin
      lblInfo.Caption := 'This file can not be restored.';
      mmoReport.Lines.Add(E.Message)
    end
  end
  finally
    Screen.Cursor := crDefault
  end
end;

function TfrmRestoreLog.NameProblem : String;
begin
  Result := '';
  if Trim(edtLogName.Text) = '' then
    Result := 'Please enter the name of the new log.'
  else if DbBackend = dbSQLite then
  begin
    Result := SqliteLogNameProblem(edtLogName.Text);
    if (Result = '') and FileExists(SqliteLogFileFor(dmData.SqliteLogDir, edtLogName.Text)) then
      Result := 'A log named ' + edtLogName.Text + ' already exists!'
  end
  else if Length(UnicodeString(edtLogName.Text)) > 50 then
    Result := 'The log name is longer than 50 characters.'
end;

procedure TfrmRestoreLog.Progress(const Table : String; Rows : Int64);
begin
  if Table <> FTable then
  begin
    FRowsBefore := FRowsBefore + FTableRows;
    FTable := Table
  end;
  FTableRows := Rows;
  if GetTickCount64 - FLastRepaint < 100 then
    exit;
  FLastRepaint := GetTickCount64;
  if FInfo.Rows > 0 then
    pbProgress.Position := 100 * (FRowsBefore + Rows) div FInfo.Rows;
  Application.ProcessMessages
end;

procedure TfrmRestoreLog.btnRestoreClick(Sender: TObject);
var
  Problem : String;
  nr : Integer;
begin
  if IntoOpenLog then
  begin
    ModalResult := mrOK;
    exit
  end;

  Problem := NameProblem;
  if Problem <> '' then
  begin
    Application.MessageBox(PChar(Problem), 'Info ...', mb_ok + mb_IconInformation);
    edtLogName.SetFocus;
    exit
  end;

  FRowsBefore := 0;
  FTable := '';
  FTableRows := 0;
  mmoReport.Lines.Add('Restoring ' + edtLogName.Text + ' ...');
  FRunning := True;
  btnRestore.Enabled := False;
  btnBrowse.Enabled := False;
  btnClose.Enabled := False;
  edtLogName.Enabled := False;
  Screen.Cursor := crHourGlass;
  try try
    nr := dmData.RestoreLog(FWorkFile, edtLogName.Text, FInfo.Triggers, @Progress);
    RestoredLog := nr;
    pbProgress.Position := 100;
    mmoReport.Lines.Add(Format('Done: log %d %s, %d QSOs.', [nr, edtLogName.Text, FInfo.Qsos]));
    if OpenAfter then
      mmoReport.Lines.Add('Close this window, the log will be opened.')
    else
      mmoReport.Lines.Add('Close this window and open it from the list of logs.')
    //Restore stays disabled, a second click would make another log
  except
    on E : Exception do
    begin
      pbProgress.Position := 0;
      mmoReport.Lines.Add('FAILED: ' + E.Message);
      mmoReport.Lines.Add('The other logs were not changed.');
      btnRestore.Enabled := True
    end
  end
  finally
    Screen.Cursor := crDefault;
    FRunning := False;
    btnBrowse.Enabled := True;
    btnClose.Enabled := True;
    edtLogName.Enabled := True
  end
end;

end.

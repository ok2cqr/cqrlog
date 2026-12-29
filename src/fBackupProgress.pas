(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

{ Runs a complete log backup in a modal window, so that nothing else in the
  program can be used under it. }

unit fBackupProgress;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, Dialogs, StdCtrls, ComCtrls;

type

  { TfrmBackupProgress }

  TfrmBackupProgress = class(TForm)
    lblInfo: TLabel;
    pbProgress: TProgressBar;
    procedure FormCloseQuery(Sender: TObject; var CanClose: Boolean);
    procedure FormDestroy(Sender: TObject);
    procedure FormShow(Sender: TObject);
  private
    FLogNr : Integer;
    FDestFile : String;
    FSecondFile : String;
    FCompress : Boolean;
    FRunning : Boolean;
    FError : String;
    FWarning : String;
    FLastRepaint : QWord;
    procedure Run(Data : PtrInt);
    procedure Progress(const Table : String; Rows : Int64);
  end;

{ Saves log LogNr to DestFile and a copy to SecondFile ('' = none). Problems
  are shown to the user; True when every file was written. }
function BackupLogWithProgress(LogNr : Integer; const DestFile, SecondFile : String;
                               Compress : Boolean) : Boolean;

implementation

{$R *.lfm}

uses
  uFormFit, LCLType, dData, uSqliteLogFile, uDebugLog;

function BackupLogWithProgress(LogNr : Integer; const DestFile, SecondFile : String;
                               Compress : Boolean) : Boolean;
var
  f : TfrmBackupProgress;
begin
  f := TfrmBackupProgress.Create(nil);
  try
    f.FLogNr := LogNr;
    f.FDestFile := DestFile;
    f.FSecondFile := SecondFile;
    f.FCompress := Compress;
    f.FRunning := True;
    f.ShowModal;
    Result := f.FError = '';
    if not Result then
      Application.MessageBox(PChar('The complete log backup failed:' + LineEnding + f.FError),
                             'Error ...', mb_ok + mb_IconError);
    if f.FWarning <> '' then
      Application.MessageBox(PChar('The log was backed up, but:' + LineEnding + LineEnding + f.FWarning), 'Warning ...', mb_ok + mb_IconWarning)
  finally
    f.Free
  end
end;

{ TfrmBackupProgress }

procedure TfrmBackupProgress.FormShow(Sender: TObject);
begin
  FitFormToFont(Self);
  //once the window is on the screen
  Application.QueueAsyncCall(@Run, 0)
end;

procedure TfrmBackupProgress.FormDestroy(Sender: TObject);
begin
  Application.RemoveAsyncCalls(self)
end;

procedure TfrmBackupProgress.FormCloseQuery(Sender: TObject; var CanClose: Boolean);
begin
  CanClose := not FRunning
end;

procedure TfrmBackupProgress.Run(Data : PtrInt);
begin
  //an SQLite log is copied in one step without progress
  Application.ProcessMessages;
  try try
    FWarning := dmData.BackupLog(FLogNr, FDestFile, FCompress, @Progress);
    if FSecondFile <> '' then
      CopyBackupFile(FDestFile, FSecondFile)
  except
    on E : Exception do
    begin
      DbgLogException('Backup', 'complete backup to ' + FDestFile, E);
      FError := E.Message
    end
  end
  finally
    FRunning := False;
    ModalResult := mrOK
  end
end;

procedure TfrmBackupProgress.Progress(const Table : String; Rows : Int64);
begin
  if GetTickCount64 - FLastRepaint < 100 then
    exit;
  FLastRepaint := GetTickCount64;
  lblInfo.Caption := Format('Saving a complete copy of the log ... %s: %d', [Table, Rows]);
  Application.ProcessMessages
end;

end.

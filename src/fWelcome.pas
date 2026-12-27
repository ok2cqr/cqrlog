(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

// Shown for a log without a station callsign (a new one): asks for the
// callsign and the locator and offers the ADIF import, which new users did
// not find in the menu of the QSO list, and the restore of a complete backup,
// which is hidden in the window with the list of logs.
//
// The station is saved before the import starts: the import takes the own
// locator from it when the ADIF file has none.

unit fWelcome;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, Dialogs, StdCtrls, LCLType;

type

  { TfrmWelcome }

  TfrmWelcome = class(TForm)
    btnImport   : TButton;
    btnEmptyLog : TButton;
    btnRestore  : TButton;
    edtCall     : TEdit;
    edtLoc      : TEdit;
    lblCall     : TLabel;
    lblLoc      : TLabel;
    lblSettings : TLabel;
    lblTitle    : TLabel;
    procedure btnEmptyLogClick(Sender: TObject);
    procedure btnImportClick(Sender: TObject);
    procedure btnRestoreClick(Sender: TObject);
    procedure edtCallChange(Sender: TObject);
    procedure edtLocChange(Sender: TObject);
    procedure FormCreate(Sender: TObject);
    procedure FormKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
  private
    function SaveStation : Boolean;
  public
    Imported : Boolean;     //some QSOs were imported
    //a backup to put into the open log: the caller does it and deletes the file
    RestoreFile : String;
    RestoreTriggers : Boolean;
    RestoredLog : Integer;  //backup restored to a new log, the caller opens it; 0 = none
  end;

implementation

{$R *.lfm}

uses
  dData, dUtils, fMain, fNewQSO, fRestoreLog, uMyIni;

procedure TfrmWelcome.FormCreate(Sender: TObject);
begin
  Imported := False;
  RestoredLog := 0;
  dmUtils.LoadFontSettings(self);
  lblTitle.Font.Style := [fsBold];   // after LoadFontSettings, which resets child fonts
  edtLoc.Text := cqrini.ReadString('Station', 'LOC', '');
  edtCallChange(nil)
end;

procedure TfrmWelcome.FormKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if Key = VK_ESCAPE then
  begin
    Key := 0;
    ModalResult := mrCancel
  end
end;

procedure TfrmWelcome.edtCallChange(Sender: TObject);
begin
  btnImport.Enabled   := Trim(edtCall.Text) <> '';
  btnEmptyLog.Enabled := btnImport.Enabled
end;

procedure TfrmWelcome.edtLocChange(Sender: TObject);
begin
  edtLoc.Text := dmUtils.StdFormatLocator(edtLoc.Text);
  edtLoc.SelStart := Length(edtLoc.Text)
end;

//False: the locator is wrong and nothing was saved. No locator is fine.
function TfrmWelcome.SaveStation : Boolean;
var
  Loc : String;
begin
  Loc := Trim(edtLoc.Text);
  Result := (Loc = '') or dmUtils.IsLocOK(Loc);
  if not Result then
  begin
    Application.MessageBox('The locator is not correct. Enter it like JN79 or JN79IX, or leave it empty.',
                           'Error', mb_OK + mb_IconError);
    edtLoc.SetFocus;
    exit
  end;

  cqrini.WriteString('Station', 'Call', UpperCase(Trim(edtCall.Text)));
  cqrini.WriteString('Station', 'LOC', Loc);
  dmData.SaveConfigFile;
  frmNewQSO.CurrentMyLoc := Loc;
  frmNewQSO.sbNewQSO.Panels[0].Text := cMyLoc + Loc
end;

procedure TfrmWelcome.btnImportClick(Sender: TObject);
begin
  if not SaveStation then
    exit;
  //the window stays open when no file was chosen or nothing was imported
  Imported := frmMain.ImportAdif(dmData.UsrHomeDir);
  if Imported then
    ModalResult := mrOK
end;

//no callsign needed, the backup has the settings of its log
procedure TfrmWelcome.btnRestoreClick(Sender: TObject);
var
  Frm : TfrmRestoreLog;
begin
  Frm := TfrmRestoreLog.Create(self);
  try
    Frm.OpenAfter := True;
    //a log with some data (no callsign, but QSOs) is never overwritten
    Frm.IntoOpenLog := dmData.OpenLogIsEmpty;
    Frm.Position := poOwnerFormCenter;
    if (Frm.ShowModal = mrOK) and Frm.IntoOpenLog then
    begin
      RestoreFile     := Frm.WorkFile;
      RestoreTriggers := Frm.Info.Triggers
    end;
    RestoredLog := Frm.RestoredLog
  finally
    Frm.Free
  end;
  if (RestoredLog > 0) or (RestoreFile <> '') then
    ModalResult := mrOK
end;

procedure TfrmWelcome.btnEmptyLogClick(Sender: TObject);
begin
  if SaveStation then
    ModalResult := mrOK
end;

end.

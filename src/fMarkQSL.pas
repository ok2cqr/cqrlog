(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)


unit fMarkQSL;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, LResources, Forms, Controls, Graphics, Dialogs, StdCtrls,
  Buttons, ExtCtrls, LCLType;

type

  { TfrmMarkQSL }

  TfrmMarkQSL = class(TForm)
    btnCancel: TButton;
    btnApply: TButton;
    chgQSL: TCheckGroup;
    cmbQSLS: TComboBox;
    cmbType: TComboBox;
    Label1: TLabel;
    lblProg: TLabel;
    procedure FormShow(Sender: TObject);
    procedure btnApplyClick(Sender: TObject);
    procedure cmbTypeChange(Sender: TObject);
  private
    { private declarations }
  public
    { public declarations }
  end; 

var
  frmMarkQSL: TfrmMarkQSL;

implementation
{$R *.lfm}

uses dUtils, dData, dDXCC, UMyIni, dLogUpload, dSqlQsl;

procedure TfrmMarkQSL.FormShow(Sender: TObject);
begin
  dmUtils.InsertQSL_S(cmbQSLS);
  cmbQSLS.Text := 'SB';
end;

procedure TfrmMarkQSL.btnApplyClick(Sender: TObject);
var
  tmp   : String = '';
  mode  : String = '';
  band  : String = '';
  Call  : String = '';
  adif  : Integer = 0;
  filter : String = '';
  id    : Integer = 0;
  nr    : Integer = 0;

  FirstQSO   : String = '';
  FirstBand  : String = '';
  FirstMode  : String = '';
  QSLNeeded  : String = '';
  Paused     : Boolean;
begin
  tmp := UpperCase(dmData.qCQRLOG.SQL.Text);
  if not dmData.IsFilter then
  begin
    Application.MessageBox('First, you must filter QSO which you want to mark!','Info...',mb_ok+mb_IconInformation);
    exit
  end;

  //the exit used to come after the triggers were dropped and left them off
  if Pos('WHERE',tmp) = 0 then exit;
  tmp := copy(tmp,Pos('WHERE',tmp)+5,Length(tmp) - Pos('WHERE',tmp));
  if pos('ORDER',tmp) > 0 then
    tmp := copy(tmp,1,Pos('ORDER',tmp)-1);
  filter := tmp;
  Paused := dmLogUpload.PauseOnlineLog('IgnoreQSL');
  try
  dmData.qCQRLOG.First;
  while not dmData.qCQRLOG.EOF do
  begin
    inc(nr);
    lblProg.Caption := 'Working           ' + IntToStr(nr) + '. QSO(s)';
    lblProg.Update;
    mode := dmData.qCQRLOG.FieldByName('mode').AsString;
    band := dmData.qCQRLOG.FieldByName('band').AsString;
    call := dmData.qCQRLOG.FieldByName('callsign').AsString;
    adif := dmDXCC.AdifFromPfx(dmData.qCQRLOG.FieldByName('dxcc_ref').AsString);
    id   := dmData.qCQRLOG.FieldByName('id_cqrlog_main').AsInteger;

    if dmData.qCQRLOG.FieldByName('QSL_S').AsString <> '' then
    begin
      dmData.qCQRLOG.Next;
      Continue
    end;

    if (cmbType.ItemIndex = 1) and (chgQSL.Checked[3]) then //first band/mode
    begin
      tmp := IntToStr(adif)+'|'+band+'|'+mode+'|Q;';
      if Pos(tmp,QSLNeeded) > 0 then
      begin
        dmData.qCQRLOG.Next;
        Continue
      end;
      if not dmSqlQsl.EarlierQsoExists(eqBandModeQslReceived, False, filter, Call, adif, band, mode) then
      begin
        dmSqlQsl.SetQslS(cmbQSLS.Text, id);
        QSLNeeded := QSLNeeded + tmp;
        dmData.qCQRLOG.Next;
        Continue
      end
    end;

    if chgQSL.Checked[2] then //first band/mode
    begin
      if cmbType.ItemIndex = 0 then
        tmp := call+'|'+band+'|'+mode+';'
      else
        tmp := IntToStr(adif)+'|'+band+'|'+mode+';';
      if Pos(tmp,FirstMode) > 0 then
      begin
        dmData.qCQRLOG.Next;
        Continue
      end;
      if not dmSqlQsl.EarlierQsoExists(eqBandMode, cmbType.ItemIndex = 0, filter, Call, adif, band, mode) then
      begin
        dmSqlQsl.SetQslS(cmbQSLS.Text, id);
        FirstMode := FirstMode + tmp;
        dmData.qCQRLOG.Next;
        Continue
      end
    end;

    if chgQSL.Checked[1] then //first band qso
    begin
      if cmbType.ItemIndex = 0 then
        tmp := call+'|'+band+';'
      else
        tmp := IntToStr(adif)+'|'+band+';';
      if Pos(tmp,FirstBand) > 0 then
      begin
        dmData.qCQRLOG.Next;
        Continue
      end;

      if not dmSqlQsl.EarlierQsoExists(eqBand, cmbType.ItemIndex = 0, filter, Call, adif, band, mode) then
      begin
        dmSqlQsl.SetQslS(cmbQSLS.Text, id);
        FirstBand := FirstBand + tmp;
        dmData.qCQRLOG.Next;
        Continue
      end
    end;

    if chgQSL.Checked[0] then //first
    begin
      if cmbType.ItemIndex = 0 then
        tmp := call+';'
      else
        tmp := IntToStr(adif)+';';
      if Pos(tmp,FirstQSO) > 0 then
      begin
        dmData.qCQRLOG.Next;
        Continue
      end;

      if not dmSqlQsl.EarlierQsoExists(eqAny, cmbType.ItemIndex = 0, filter, Call, adif, band, mode) then
      begin
        dmSqlQsl.SetQslS(cmbQSLS.Text, id);
        FirstQSO := FirstQSO + tmp;
        dmData.qCQRLOG.Next;
        Continue
      end
    end;
    dmData.qCQRLOG.Next
  end
  finally
    dmLogUpload.ResumeOnlineLog(Paused)
  end;
  lblProg.Caption := 'Complete!'
end;

procedure TfrmMarkQSL.cmbTypeChange(Sender: TObject);
begin
  chgQSL.Items.Clear;
  if cmbType.ItemIndex = 0 then
  begin
    chgQSL.Items.Add('First QSO');
    chgQSL.Items.Add('First band QSO');
    chgQSL.Items.Add('First band/mode QSO')
  end
  else begin
    chgQSL.Items.Add('New country');
    chgQSL.Items.Add('New band country');
    chgQSL.Items.Add('New mode country QSO');
    chgQSL.Items.Add('QSL needed');
  end;
  chgQSL.Width := chgQSL.Width+2;
  chgQSL.Width := chgQSL.Width-2
end;

end.


(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)


unit fSearch;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, LResources, Forms, Controls, Graphics, Dialogs, StdCtrls,
  Buttons, ExtCtrls;

type

  { TfrmSearch }

  TfrmSearch = class(TForm)
    btnCancel: TButton;
    btnSearch: TButton;
    chkSortByDate : TCheckBox;
    chkInclude: TCheckBox;
    cmbSearch: TComboBox;
    edtText: TEdit;
    GroupBox1: TGroupBox;
    grbOptions: TGroupBox;
    Label1: TLabel;
    Label2: TLabel;
    mHelp: TMemo;
    Panel1: TPanel;
    procedure FormCloseQuery(Sender : TObject; var CanClose : boolean);
    procedure FormShow(Sender: TObject);
    procedure btnSearchClick(Sender: TObject);
    procedure cmbSearchChange(Sender: TObject);
    procedure edtTextKeyPress(Sender: TObject; var Key: char);
  private
    procedure LoadSettings;
    procedure SaveSettings;
  public
    { public declarations }
  end; 

var
  frmSearch: TfrmSearch;

implementation

{ TfrmSearch }
uses uFormFit, dData, fMain, dUtils, uMyIni, uSqlText;

procedure TfrmSearch.FormShow(Sender: TObject);
begin
  dmUtils.LoadFontSettings(self);
  FitFormToFont(Self);
  cmbSearch.Items.Add('QSO Date');
  cmbSearch.Items.Add('Callsign');
  cmbSearch.Items.Add('Name');
  cmbSearch.Items.Add('QTH');
  if dmData.IsFilter then
    cmbSearch.ItemIndex := 1
  else
    LoadSettings;
  edtText.SetFocus;
  cmbSearchChange(nil);
  if dmData.IsFilter and (not dmData.IsSFilter) then
  begin
    mHelp.Visible := False;
    Height := Height-mHelp.Height;
    grbOptions.Enabled := False
  end
end;

procedure TfrmSearch.FormCloseQuery(Sender : TObject; var CanClose : boolean);
begin
  SaveSettings
end;

procedure TfrmSearch.btnSearchClick(Sender: TObject);
var
  sql : String = '';
begin
  SaveSettings;
  if edtText.Text = '' then
    exit;
  if dmData.SortType = stDate then
    sql := 'select * from view_cqrlog_main_by_qsodate '
  else
    sql := 'select * from view_cqrlog_main_by_callsign ';

  case cmbSearch.ItemIndex of
    0 : begin
          if dmData.IsFilter and (not dmData.IsSFilter) then
          begin
            if  dmData.QueryLocate(dmData.qCQRLOG,'qsodate',edtText.Text,True) then
            begin
              Close;
              exit
            end
            else begin
              //falling through ran the search without the filter on the whole log
              ShowMessage(edtText.Text + ' not found');
              exit
            end
          end
          else begin
            sql := sql + ' where qsodate = '+ QuotedStr(edtText.Text);
            if chkSortByDate.Checked then
              sql := sql + cOrderOldestFirst
          end
        end;
    1 : begin
          if dmData.IsFilter and (not dmData.IsSFilter) then
          begin
            if dmData.QueryLocate(dmData.qCQRLOG,'callsign',edtText.Text,False) then
            begin
              Close;
              exit
            end
            else begin
              //falling through ran the search without the filter on the whole log
              ShowMessage(edtText.Text + ' not found');
              exit
            end
          end
          else begin
            if chkInclude.Checked then
              sql := sql + ' where ' + dmUtils.SqlContains('callsign', edtText.Text)
            else
              sql := sql + ' where callsign = '+ QuotedStr(edtText.Text);
              if chkSortByDate.Checked then
                sql := sql + cOrderOldestFirst
          end
        end;
    2 : begin
          if dmData.IsFilter and (not dmData.IsSFilter) then
          begin
            if dmData.QueryLocate(dmData.qCQRLOG,'name',edtText.Text,False) then
            begin
              Close;
              exit
            end
            else begin
              //falling through ran the search without the filter on the whole log
              ShowMessage(edtText.Text + ' not found');
              exit
            end
          end
          else begin
            if chkInclude.Checked then
              sql := sql + ' where ' + dmUtils.SqlContains('name', edtText.Text)
            else
              sql := sql + ' where name = '+ QuotedStr(edtText.Text);
            if chkSortByDate.Checked then
             sql := sql + cOrderOldestFirst
          end
        end;
    3 : begin
          if dmData.IsFilter and (not dmData.IsSFilter) then
          begin
            if dmData.QueryLocate(dmData.qCQRLOG,'qth',edtText.Text,False) then
            begin
              Close;
              exit
            end
            else begin
              //falling through ran the search without the filter on the whole log
              ShowMessage(edtText.Text + ' not found');
              exit
            end
          end
          else begin
            if chkInclude.Checked then
              sql := sql + ' where ' + dmUtils.SqlContains('qth', edtText.Text)
            else
              sql := sql + ' where qth = '+ QuotedStr(edtText.Text);
            if chkSortByDate.Checked then
              sql := sql + cOrderOldestFirst
          end
        end
  end; //case

  if (not chkSortByDate.Checked) and (dmData.SortType = stDate) then
    sql := sql + cOrderNewestFirst;

  dmData.Q.Close;
  if dmData.trQ.Active then dmData.trQ.Rollback;
  dmData.Q.SQL.Text := sql + ' LIMIT 1';
  dmData.trQ.StartTransaction;
  dmData.Q.Open;
  if dmData.Q.Fields[0].AsInteger = 0 then
    ShowMessage(edtText.Text + ' not found')
  else begin
    dmData.qCQRLOG.DisableControls;
    try
      dmData.qCQRLOG.Close;
      dmData.trCQRLOG.Rollback;
      dmData.qCQRLOG.SQL.Text := sql;
      dmData.trCQRLOG.StartTransaction;
      dmData.qCQRLOG.Open;
      Close
    finally
      dmData.IsFilter  := True;
      dmData.IsSFilter := True;
      frmMain.RefreshQSODXCCCount;
      dmData.qCQRLOG.EnableControls
    end
  end;
  frmMain.CheckAttachment
end;

procedure TfrmSearch.cmbSearchChange(Sender: TObject);
begin
  if cmbSearch.ItemIndex = 1 then
    edtText.CharCase := ecUppercase
  else
    edtText.CharCase := ecNormal;
  if cmbSearch.ItemIndex = 0 then
    grbOptions.Enabled := False
  else
    grbOptions.Enabled := True
end;

procedure TfrmSearch.edtTextKeyPress(Sender: TObject; var Key: char);
begin
  if key = #13 then
  begin
    btnSearch.Click;
    key := #0
  end
end;

procedure TfrmSearch.LoadSettings;
begin
  chkSortByDate.Checked := cqrini.ReadBool('Search','SortByDate',False);
  chkInclude.Checked    := cqrini.ReadBool('Search','Include',False);
  cmbSearch.ItemIndex   := cqrini.ReadInteger('Search','Index',1)
end;

procedure TfrmSearch.SaveSettings;
begin
  cqrini.WriteBool('Search','SortByDate',chkSortByDate.Checked);
  cqrini.WriteBool('Search','Include',chkInclude.Checked);
  cqrini.WriteInteger('Search','Index',cmbSearch.ItemIndex)
end;


initialization
  {$R *.lfm}

end.


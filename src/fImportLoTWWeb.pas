unit fImportLoTWWeb;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, LResources, Forms, Controls, Graphics, Dialogs,
  httpsend, blcksock, StdCtrls, ExtCtrls, inifiles, ssl_openssl, ssl_openssl_lib,
  synacode, DateUtils;

type

  { TfrmImportLoTWWeb }

  TfrmImportLoTWWeb = class(TForm)
    btnClose: TButton;
    btnDownload: TButton;
    btnPreferences: TButton;
    cbImports: TCheckBox;
    chkChangeDate: TCheckBox;
    chkShowNew: TCheckBox;
    edtCall: TEdit;
    edtDateFrom: TEdit;
    gbProgress: TGroupBox;
    gbSettings: TGroupBox;
    lblForCall: TLabel;
    lblReturnQsl: TLabel;
    Label4: TLabel;
    mStat: TMemo;
    pnlSettings: TPanel;
    pnlButtons: TPanel;
    procedure cbImportsChange(Sender: TObject);
    procedure chkChangeDateChange(Sender: TObject);
    procedure FormCloseQuery(Sender: TObject; var CanClose: boolean);
    procedure FormShow(Sender: TObject);
    procedure btnDownloadClick(Sender: TObject);
    procedure btnPreferencesClick(Sender: TObject);
    procedure mStatChange(Sender: TObject);
  private
    { private declarations }
  public
    { public declarations }
  end;

var
  frmImportLoTWWeb: TfrmImportLoTWWeb;

implementation
{$R *.lfm}

uses fPreferences, dUtils, dData, fImportProgress, uMyini, uUrlEncode;

procedure TfrmImportLoTWWeb.btnPreferencesClick(Sender: TObject);
begin
  with TfrmPreferences.Create(self) do
  try
    pgPreferences.ActivePage := tabLoTW;
    ShowModal
  finally
    Free
  end
end;

procedure TfrmImportLoTWWeb.mStatChange(Sender: TObject);
begin
    with mStat do
     begin
      //this does not always scroll to end (why?)
      SelStart := GetTextLen;
      SelLength := 0;
      ScrollBy(0, Lines.Count);
      Refresh;
      //added
      VertScrollBar.Position:=100000;
      end;
end;

procedure TfrmImportLoTWWeb.btnDownloadClick(Sender: TObject);
var
  user : String = '';
  pass : String = '';
  url  : String = '';
  AdifFile : String = '';
  QSOList : TStringList;
  Count : Word = 0;
  Success : Boolean = False;
  ErrMsg  : String = '';
begin
  mStat.Clear;
  Application.ProcessMessages;
  if not dmUtils.IsDateOK(edtDateFrom.Text) then
  begin
    mStat.Lines.Add('Please insert correct date (YYYY-MM-DD)!');
    edtDateFrom.SetFocus;
    exit
  end;

  user := UrlEncode(cqrini.ReadString('LoTW','LoTWName',''));
  pass := UrlEncode(cqrini.ReadString('LoTW','LoTWPass',''));
  if (user = '') or (pass='') then
  begin
    mStat.Lines.Add('User name or password is not set!');
    exit
  end;

  cqrini.WriteString('LoTWImp','Call',edtCall.Text);
  cqrini.WriteString('LoTWImp','DateFrom',edtDateFrom.Text);

  AdifFile := dmData.HomeDir + 'lotw/'+FormatDateTime('yyyy-mm-dd_hh-mm-ss',now)+'.adi';
  url := 'https://LoTW.arrl.org/lotwuser/lotwreport.adi?login='+user+'&password='+pass+'&qso_query=1&qso_qsldetail="yes"'+
         '&qso_qslsince='+edtDateFrom.Text;
  if edtCall.Text <> '' then
    url := url+'&qso_owncall='+UrlEncode(edtCall.Text);

  if dmData.DebugLevel>=1 then
  begin
    Writeln('DLLSSLName:',DLLSSLName);
    Writeln('DLLUtilName:',DLLUtilName);
    Writeln(dmUtils.MaskURLPassword(url))
  end;

  QSOList := TStringList.Create;
  try
    btnClose.Enabled       := False;
    btnDownload.Enabled    := False;
    btnPreferences.Enabled := False;
    edtDateFrom.Enabled    := False;
    edtCall.Enabled        := False;

    mStat.Lines.Add('Downloading from LoTW and importing ...');
    //Download and import run in a background thread inside the progress window,
    //so this (main) thread - and the whole UI - stays responsive.
    with TfrmImportProgress.Create(self) do
    try
      FileName    := AdifFile;
      LoTWUrl     := url;
      ImportType  := imptImportLoTWAdif;
      LoTWShowNew := chkShowNew.Checked;
      LoTWSuccess := False;
      ShowModal;
      Success := LoTWSuccess;
      ErrMsg  := LoTWErrMsg;
      if Success then
      begin
        QSOList.Text := LoTWQSOList.Text;
        Count        := LoTWQSOList.Count
      end
    finally
      Free
    end;

    if Success then
    begin
      mStat.Lines.Add('Import complete ...');
      if chkChangeDate.Checked then
      begin
        edtDateFrom.Caption := FormatDateTime('YYYY-MM-DD', IncDay(Today, -1));
        cqrini.WriteString('LoTWImp','DateFrom',FormatDateTime('YYYY-MM-DD', IncDay(Today, -1)))
      end;
      if chkShowNew.Checked then
      begin
        mStat.Lines.Add('');
        mStat.Lines.Add('New QSOs confirmed by LoTW:');
        mStat.Lines.AddStrings(QSOList);
        mStat.Lines.Add('-----------------------------');
        mStat.Lines.Add('Total: ' + IntToStr(Count) + ' new QSOs')
      end
    end
    else begin
      mStat.Lines.Add('Download/import was not successful.');
      if ErrMsg <> '' then
        mStat.Lines.Add(ErrMsg)
    end
  finally
    QSOList.Free;
    btnClose.Enabled       := True;
    btnDownload.Enabled    := True;
    btnPreferences.Enabled := True;
    edtDateFrom.Enabled    := True;
    edtCall.Enabled        := True
  end
end;

procedure TfrmImportLoTWWeb.FormShow(Sender: TObject);
begin
  dmUtils.LoadWindowPosFitted(self);
  chkShowNew.Checked := cqrini.ReadBool('LoTWImp','ShowNewQSOs',True);
  chkChangeDate.Checked:=cqrini.ReadBool('LoTWImp','ChangeDate',False);
  edtDateFrom.Text   := cqrini.ReadString('LoTWImp','DateFrom','1990-01-01');
  edtCall.Text       := cqrini.ReadString('LoTWImp','Call',
                        cqrini.ReadString('Station','Call',''));
  cbImports.Checked  := cqrini.ReadBool('LoTWImp','Import',True)
end;

procedure TfrmImportLoTWWeb.FormCloseQuery(Sender: TObject;
  var CanClose: boolean);
begin
  dmUtils.SaveWindowPos(self)
end;

procedure TfrmImportLoTWWeb.cbImportsChange(Sender: TObject);
begin
  cqrini.WriteBool('LoTWImp','Import',cbImports.Checked);
end;

procedure TfrmImportLoTWWeb.chkChangeDateChange(Sender: TObject);
begin
  cqrini.WriteBool('LoTWImp','ChangeDate',chkChangeDate.Checked);
end;

end.


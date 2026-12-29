unit fNewCallAlert;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, FileUtil, LResources, Forms, Controls, Graphics, Dialogs,
  StdCtrls,LCLType;

type

  { TfrmNewCallAlert }

  TfrmNewCallAlert = class(TForm)
    Button1: TButton;
    Button2: TButton;
    cmbBand: TComboBox;
    cmbMode: TComboBox;
    edtCall: TEdit;
    Label1: TLabel;
    Label2: TLabel;
    Label3: TLabel;
    Memo1 : TMemo;
    procedure Button1Click(Sender: TObject);
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
  private
    { private declarations }
  public
    CallIsRegExp : Boolean; //the callsign is used as a regular expression
  end;

var
  frmNewCallAlert: TfrmNewCallAlert;

implementation
{$R *.lfm}

uses uFormFit, dUtils, uSqlDialect, uSqliteConnection;

{ TfrmNewCallAlert }

procedure TfrmNewCallAlert.FormCreate(Sender: TObject);
begin
  dmUtils.InsertModes(cmbMode);
  cmbMode.Items.Insert(0,'ALL');
  dmUtils.InsertBands(cmbBand);
  cmbBand.Items.Insert(0,'ALL')
end;

procedure TfrmNewCallAlert.Button1Click(Sender: TObject);
var
  Err : String = '';
begin
  //a wrong pattern would fail with every spot
  if (DbBackend = dbSQLite) and CallIsRegExp then
    Err := SqliteRegexpError(edtCall.Text);

  if Err <> '' then
  begin
    Application.MessageBox(PChar('This is not a correct regular expression:' + LineEnding + Err),'Error ...',mb_OK+mb_IconError);
    edtCall.SetFocus
  end
  else if (edtCall.Text = '') then
  begin
    Application.MessageBox('You have to insert a callsign, here!','Error ...',mb_OK+mb_IconError);
    edtCall.SetFocus
  end
  else
    ModalResult := mrOK
end;

procedure TfrmNewCallAlert.FormShow(Sender: TObject);
begin
  FitFormToFont(Self);
  edtCall.SetFocus
end;

end.


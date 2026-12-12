unit frCWKeys;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, FileUtil, Forms, Controls, StdCtrls,ActnList, LCLType;

type

  { TfraCWKeys }

  TfraCWKeys = class(TFrame)
    acSend : TAction;
    btnF1: TButton;
    btnF10 : TButton;
    btnF2: TButton;
    btnF3: TButton;
    btnF4: TButton;
    btnF5: TButton;
    btnF6: TButton;
    btnF7 : TButton;
    btnF8 : TButton;
    btnF9 : TButton;
    btnPgUp: TButton;
    btnPgDn: TButton;
    lblToShowMouseOverTextCwKeys: TLabel;
    procedure btnMouseEnter(Sender: TObject);
    procedure btnMouseLeave(Sender: TObject);
    procedure FrameResize(Sender: TObject);
    procedure btnClicked(Sender: TObject);
  private
    { private declarations }
  public
    procedure UpdateFKeyLabels;
  end;

implementation

uses dUtils, fNewQSO, uMyIni, dData, fCWType, fContest;

{$R *.lfm}

{ TfraCWKeys }

procedure TfraCWKeys.FrameResize(Sender: TObject);
var
  w, h, l, t: word;
  i: integer;
  c: word;
begin
  h := Round(Height / 2.7 ) - 2;
  w := Round(Width / 6) - 2;
  t := Round(Height / 2.7 );
  c := 0;

  for i := 0 to ComponentCount - 1 do
   begin

    if (Components[i] is TButton) then
     begin
      (Components[i] as TButton).Height := h;
      (Components[i] as TButton).Width := w;

      (Components[i] as TButton).Left := c * w + 5;
      Inc(c);
      if (Components[i] as TButton).TabOrder = 5 then
       c := 0;

      if (Components[i] as TButton).TabOrder > 5 then
        (Components[i] as TButton).Top := t
     end;
      if (Components[i] is TLabel) then
       begin
        (Components[i] as TLabel).Height := h;
        (Components[i] as TLabel).Width := w*5;
       end;
   end
end;

//the message a key sends, with the macros filled in from the New QSO window
procedure TfraCWKeys.btnMouseEnter(Sender: TObject);
var
  cwkey : String;
begin
  cwkey := copy((Sender as TButton).Name,4,4);
  case cwkey of
    'PgUp' : lblToShowMouseOverTextCwKeys.Caption := 'cw keyspeed +2 wpm';
    'PgDn' : lblToShowMouseOverTextCwKeys.Caption := 'cw keyspeed -2 wpm'
    else
      lblToShowMouseOverTextCwKeys.Caption := dmUtils.GetCWMessage(cwkey,frmNewQSO.edtCall.Text,
        frmNewQSO.edtHisRST.Text, frmNewQSO.edtContestSerialSent.Text,frmNewQSO.edtContestExchangeMessageSent.Text,
        frmNewQSO.edtContestSerialReceived.Text,frmNewQSO.edtContestExchangeMessageReceived.Text,
        frmNewQSO.edtName.Text,frmNewQSO.lblGreeting.Caption,'')
  end
end;

procedure TfraCWKeys.btnMouseLeave(Sender: TObject);
begin
  lblToShowMouseOverTextCwKeys.Caption := ''
end;

procedure TfraCWKeys.btnClicked(Sender : TObject);
var
  cwkey : String;
  Key   : Word;
begin
  if Sender is TButton then
  begin
    cwkey := copy((Sender as TButton).Name,4,4);
    case cwkey of
      'F1'  :    Key := VK_F1;
      'F2'  :    Key := VK_F2;
      'F3'  :    Key := VK_F3;
      'F4'  :    Key := VK_F4;
      'F5'  :    Key := VK_F5;
      'F6'  :    Key := VK_F6;
      'F7'  :    Key := VK_F7;
      'F8'  :    Key := VK_F8;
      'F9'  :    Key := VK_F9;
      'F10' :    Key := VK_F10;
      'PgUp':    Key := 33; //PgUp
      'PgDn':    Key := 34; //PgDn
      else
       Key := 0; // in case of failure. Should not happen...
      end;
    //if dmData.DebugLevel >=1 then Writeln('CW keys button: ',cwkey,' Key: ',Key);
    frmNewQSO.FormKeyDown(nil,Key,[]);
    if (cqrini.ReadInteger('CW','EnterFunction',1)>0) then SetFocus;
  end;

end;

procedure TfraCWKeys.UpdateFKeyLabels;
var
  n, i : Integer;
  Default : String;
begin
  if (frmContest.Showing) and ( not (cqrini.ReadBool('CW','S&P',True))) then //if contest and run mode keys are F11-F20
    n := 11
  else
    n := 1;
  for i := 1 to 10 do
  begin
    if i = 1 then
      Default := 'CQ'
    else
      Default := 'F'+IntToStr(i);
    (FindComponent('btnF'+IntToStr(i)) as TButton).Caption := cqrini.ReadString('CW','CapF'+IntToStr(n+i-1),Default)
  end
end;

end.


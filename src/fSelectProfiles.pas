(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

// Choosing of QTH profiles in the statistics.  TProfileFilter fills a combo
// box with an item for all profiles, one that opens TfrmSelectProfiles, where more
// of them can be checked, and the profiles of the log, the visible ones first.

unit fSelectProfiles;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, CheckLst, LCLType, uProfileFilter;

type

  { TfrmSelectProfiles }

  TfrmSelectProfiles = class(TForm)
    btnCancel: TButton;
    btnNone: TButton;
    btnOK: TButton;
    lblInfo: TLabel;
    lstProfiles: TCheckListBox;
    procedure btnNoneClick(Sender: TObject);
    procedure FormClose(Sender: TObject; var CloseAction: TCloseAction);
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
  public
    //True when confirmed
    function Choose(Labels : TStrings; var Numbers : TProfileNumbers) : Boolean;
  end;

  { TProfileFilter }

  TProfileFilter = class(TComponent)
  private
    FCombo    : TComboBox;
    FLabels   : TStringList;
    FNumbers  : TProfileNumbers;
    FOnChange : TNotifyEvent;
    procedure ComboChange(Sender : TObject);
    procedure ComboCloseUp(Sender : TObject);
    procedure ComboKeyDown(Sender : TObject; var Key : Word; Shift : TShiftState);
    function  FirstProfileItem : Integer;
    procedure ChooseSeveral(Data : PtrInt);
    procedure ShowNumbers;
    procedure LoadLabels;
    function  GetText : String;
    function  GetCondition : String;
  public
    //Owner is the form with the combo box; OnChange is called after a choice of the user
    constructor Create(AOwner : TComponent; Combo : TComboBox; OnChange : TNotifyEvent); reintroduce;
    destructor Destroy; override;
    //Reads the profiles of the log and selects those from the settings
    procedure Load(const Text : String);
    property Text : String read GetText;
    property Condition : String read GetCondition;
  end;

implementation

{$R *.lfm}

uses
  dUtils, dSqlUserData, uMyIni;

const
  cAllProfiles     = 'All profiles';
  cSeveralProfiles = 'Several profiles...';
  cSeveralItem     = 1;

{ TfrmSelectProfiles }

function TfrmSelectProfiles.Choose(Labels : TStrings; var Numbers : TProfileNumbers) : Boolean;
var
  i : Integer;
begin
  lstProfiles.Items.Assign(Labels);
  for i := 0 to Labels.Count-1 do
    lstProfiles.Checked[i] := HasProfileNumber(Numbers, ProfileNumberOfLabel(Labels[i]));
  Result := ShowModal = mrOK;
  if not Result then
    exit;
  Numbers := nil;
  for i := 0 to Labels.Count-1 do
    if lstProfiles.Checked[i] then
      AddProfileNumber(Numbers, ProfileNumberOfLabel(Labels[i]))
end;

procedure TfrmSelectProfiles.btnNoneClick(Sender: TObject);
begin
  lstProfiles.CheckAll(cbUnchecked)
end;

procedure TfrmSelectProfiles.FormCreate(Sender: TObject);
begin
  dmUtils.LoadFontSettings(self)
end;

procedure TfrmSelectProfiles.FormShow(Sender: TObject);
begin
  dmUtils.LoadWindowPosFitted(self);
  lstProfiles.SetFocus
end;

procedure TfrmSelectProfiles.FormClose(Sender: TObject; var CloseAction: TCloseAction);
begin
  dmUtils.SaveWindowPos(self)
end;

{ TProfileFilter }

constructor TProfileFilter.Create(AOwner : TComponent; Combo : TComboBox; OnChange : TNotifyEvent);
begin
  inherited Create(AOwner);
  FLabels   := TStringList.Create;
  FCombo    := Combo;
  FOnChange := OnChange;
  FCombo.OnChange  := @ComboChange;
  FCombo.OnCloseUp := @ComboCloseUp;
  FCombo.OnKeyDown := @ComboKeyDown
end;

destructor TProfileFilter.Destroy;
begin
  Application.RemoveAsyncCalls(self);
  FLabels.Free;
  inherited Destroy
end;

function TProfileFilter.GetText : String;
begin
  Result := ProfileNumbersToText(FNumbers)
end;

function TProfileFilter.GetCondition : String;
begin
  Result := ProfileCondition(FNumbers)
end;

procedure TProfileFilter.LoadLabels;
var
  all : TStringList;
  loc, qth, rig : Boolean;
  s   : String;
begin
  loc := cqrini.ReadBool('Profiles','Locator',True);
  qth := cqrini.ReadBool('Profiles','QTH',True);
  rig := cqrini.ReadBool('Profiles','RIG',False);
  FLabels.Clear;
  dmSqlUserData.ListProfiles(FLabels, False, loc, qth, rig);
  all := TStringList.Create;
  try
    dmSqlUserData.ListProfiles(all, True, loc, qth, rig);
    for s in all do
      if FLabels.IndexOf(s) < 0 then
        FLabels.Add(s)
  finally
    all.Free
  end
end;

procedure TProfileFilter.Load(const Text : String);
var
  s     : String;
  saved : TProfileNumbers;
begin
  LoadLabels;
  saved    := TextToProfileNumbers(Text);
  FNumbers := nil;
  //a profile deleted meanwhile would hide all QSOs and could not be seen in the list
  for s in FLabels do
    if HasProfileNumber(saved, ProfileNumberOfLabel(s)) then
      AddProfileNumber(FNumbers, ProfileNumberOfLabel(s));
  ShowNumbers
end;

// The items are: all profiles, several profiles, the number of the chosen ones
// when there is more of them, the profiles
function TProfileFilter.FirstProfileItem : Integer;
begin
  Result := FCombo.Items.Count - FLabels.Count
end;

procedure TProfileFilter.ShowNumbers;
var
  i, sel : Integer;
begin
  sel := 0;
  FCombo.Items.BeginUpdate;
  try
    FCombo.Items.Clear;
    FCombo.Items.Add(cAllProfiles);
    FCombo.Items.Add(cSeveralProfiles);
    if Length(FNumbers) > 1 then
      sel := FCombo.Items.Add(IntToStr(Length(FNumbers))+' profiles');
    FCombo.Items.AddStrings(FLabels)
  finally
    FCombo.Items.EndUpdate
  end;
  if Length(FNumbers) = 1 then
    for i := 0 to FLabels.Count-1 do
      if ProfileNumberOfLabel(FLabels[i]) = FNumbers[0] then
        sel := FirstProfileItem+i;
  FCombo.ItemIndex := sel
end;

procedure TProfileFilter.ComboChange(Sender : TObject);
var
  i : Integer;
begin
  i := FCombo.ItemIndex;
  if i = cSeveralItem then
  begin
    ComboCloseUp(Sender);
    exit
  end;
  if (i < 0) or ((i > 0) and (i < FirstProfileItem)) then
    exit; //the chosen profiles, already used
  FNumbers := nil;
  if i > 0 then
    AddProfileNumber(FNumbers, ProfileNumberOfLabel(FLabels[i-FirstProfileItem]));
  FOnChange(self)
end;

// The window opens after the list of the combo box is closed.  Win32 and Qt
// report a change also while the arrows only pass the item in the open list.
procedure TProfileFilter.ComboCloseUp(Sender : TObject);
begin
  Application.RemoveAsyncCalls(self);
  if FCombo.ItemIndex = cSeveralItem then
    Application.QueueAsyncCall(@ChooseSeveral, 0)
end;

// In a closed combo box the arrows would select the item for several profiles
// on the way to the others; they open the list, as they do on macOS
procedure TProfileFilter.ComboKeyDown(Sender : TObject; var Key : Word; Shift : TShiftState);
begin
  {$IFNDEF DARWIN}
  if (Shift = []) and ((Key = VK_UP) or (Key = VK_DOWN)) and not FCombo.DroppedDown then
  begin
    FCombo.DroppedDown := True;
    Key := 0
  end
  {$ENDIF}
end;

procedure TProfileFilter.ChooseSeveral(Data : PtrInt);
var
  ok : Boolean;
begin
  if FCombo.ItemIndex <> cSeveralItem then
    exit;
  {$IFNDEF DARWIN} //Cocoa: not valid for csDropDownList, and the list is closed already
  if FCombo.DroppedDown then
    exit;
  {$ENDIF}
  with TfrmSelectProfiles.Create(nil) do
  try
    ok := Choose(FLabels, FNumbers)
  finally
    Free
  end;
  ShowNumbers;
  if ok then
    FOnChange(self)
end;

end.

(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)


{ The window shown for an exception nobody caught. The user can write what they
  were doing and save the report to a file or send it.

  InstallExceptionWindow makes it the exception handler of the application. The
  handler only makes a note of the error, the window is shown later from the
  message loop: the LCL ends the whole program when another exception comes
  before the handler returns, and with the window open a timer can easily raise
  one. Such an error is added to the report of the open window.

  The call stack in the report are only addresses, a released binary has no
  symbols. To find the procedures, build the same version for the same platform
  with -Xs- in the custom options and look the addresses up in "nm -n cqrlog";
  when InstallExceptionWindow is at another address there than in the report,
  shift all of them by the difference. }

unit fException;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, Dialogs, StdCtrls, ExtCtrls;

type

  { TfrmException }

  TfrmException = class(TForm)
    btnContinue: TButton;
    btnCopy: TButton;
    btnMail: TButton;
    btnQuit: TButton;
    btnSave: TButton;
    chkMute: TCheckBox;
    dlgSave: TSaveDialog;
    lblInfo: TLabel;
    lblNote: TLabel;
    lblReport: TLabel;
    lblSaved: TLabel;
    lblTitle: TLabel;
    memNote: TMemo;
    memReport: TMemo;
    pnlButtons: TPanel;
    procedure btnCopyClick(Sender: TObject);
    procedure btnMailClick(Sender: TObject);
    procedure btnSaveClick(Sender: TObject);
    procedure FormShow(Sender: TObject);
  private
    fSavedAs : String;
    procedure ShowErrors;
    function  SaveReport : Boolean;
  end;

//to be called once, after Application.Initialize
procedure InstallExceptionWindow;

implementation

{$R *.lfm}

uses
  {$IFDEF UNIX}BaseUnix,{$ENDIF} Clipbrd, LCLIntf, LCLPlatformDef, InterfaceBase,
  uErrorReport, uFormFit, uDebugLog, uUrlEncode, uSqlDialect, uVersion;

const
  cReportAddress = 'petr@ok2cqr.com';
  cLogLines      = 40;

type
  TExceptionCatcher = class(TComponent)
  private
    fReport : TErrorReport;
    fMuted  : TStringList;
    fShown  : TStringList; //the errors in the report, for the mute check box
    fWindow : TfrmException;
    fQueued : Boolean;
    fLogEnd : String;
    procedure ShowWindow(Data : PtrInt);
  public
    constructor Create(AOwner : TComponent); override;
    destructor  Destroy; override;
    procedure HandleException(Sender : TObject; E : Exception);
    function  ReportText(const UserNote : String) : String;
  end;

var
  Catcher : TExceptionCatcher = nil;

procedure InstallExceptionWindow;
begin
  if Catcher <> nil then
    exit;
  Catcher := TExceptionCatcher.Create(Application);
  Application.OnException := @Catcher.HandleException
end;

function FirstLineWith(const FileName, Text : String) : String;
var
  Lines : TStringList;
  i     : Integer;
begin
  Result := '';
  if not FileExists(FileName) then
    exit;
  Lines := TStringList.Create;
  try
    Lines.LoadFromFile(FileName);
    for i := 0 to Lines.Count - 1 do
      if Pos(Text, Lines[i]) > 0 then
      begin
        Result := Trim(Lines[i]);
        //the value is on the next line in a .plist
        if (Pos('<key>', Result) > 0) and (i < Lines.Count - 1) then
          Result := StringReplace(StringReplace(Trim(Lines[i+1]), '<string>', '', []), '</string>', '', []);
        exit
      end
  finally
    Lines.Free
  end
end;

function SystemName : String;
{$IFDEF UNIX}
var
  Info : UtsName;
{$ENDIF}
begin
  Result := '';
  {$IFDEF DARWIN}
  Result := 'macOS ' + FirstLineWith('/System/Library/CoreServices/SystemVersion.plist', '<key>ProductVersion</key>');
  {$ELSE}
  {$IFDEF UNIX}
  //in a flatpak /etc/os-release describes the runtime
  Result := FirstLineWith('/run/host/os-release', 'PRETTY_NAME=');
  if Result = '' then
    Result := FirstLineWith('/etc/os-release', 'PRETTY_NAME=');
  Result := StringReplace(StringReplace(Result, 'PRETTY_NAME=', '', []), '"', '', [rfReplaceAll]);
  {$ENDIF}
  {$ENDIF}
  {$IFDEF WINDOWS}
  Result := Format('Windows %d.%d.%d', [Win32MajorVersion, Win32MinorVersion, Win32BuildNumber]);
  {$ENDIF}
  {$IFDEF UNIX}
  //not Info.nodename, the name of the computer is nobody's business
  if fpUname(Info) = 0 then
    Result := Result + ', ' + String(Info.sysname) + ' ' + String(Info.release) + ' ' + String(Info.machine)
  {$ENDIF}
end;

function PackageName : String;
begin
  if GetEnvironmentVariable('FLATPAK_ID') <> '' then
    Result := 'Flatpak'
  else if GetEnvironmentVariable('SNAP_NAME') <> '' then
    Result := 'Snap'
  else if GetEnvironmentVariable('APPIMAGE') <> '' then
    Result := 'AppImage'
  else
    Result := ''
end;

function SystemText : String;
const
  cBackends : array[TDbBackend] of String = ('MySQL', 'SQLite');
var
  Desktop : String;
begin
  Result := 'Version: ' + cVERSION + ' (' + cBUILD_DATE + '), ' +
            {$I %FPCTARGETOS%} + ' ' + {$I %FPCTARGETCPU%} + LineEnding;
  if PackageName <> '' then
    Result := Result + 'Package: ' + PackageName + LineEnding;
  Result := Result + 'System: ' + SystemName + LineEnding;
  Desktop := Trim(GetEnvironmentVariable('XDG_CURRENT_DESKTOP') + ' ' + GetEnvironmentVariable('XDG_SESSION_TYPE'));
  if Desktop <> '' then
    Result := Result + 'Desktop: ' + Desktop + LineEnding;
  Result := Result + Format('Screen: %dx%d, %d dpi', [Screen.Width, Screen.Height, Screen.PixelsPerInch]) + LineEnding +
            'Database: ' + cBackends[DbBackend] + LineEnding +
            //the program is loaded at a different address every time; the
            //distance from this procedure finds the lines of the call stack in
            //a build with symbols
            'InstallExceptionWindow is at $' + HexStr(CodePointer(@InstallExceptionWindow)) + LineEnding
end;

{ TExceptionCatcher }

constructor TExceptionCatcher.Create(AOwner : TComponent);
begin
  inherited Create(AOwner);
  fReport := TErrorReport.Create;
  fMuted  := TStringList.Create;
  fShown  := TStringList.Create
end;

destructor TExceptionCatcher.Destroy;
begin
  Application.OnException := nil;
  Application.RemoveAsyncCalls(Self);
  Catcher := nil;
  FreeAndNil(fShown);
  FreeAndNil(fMuted);
  FreeAndNil(fReport);
  inherited Destroy
end;

procedure TExceptionCatcher.HandleException(Sender : TObject; E : Exception);
var
  What   : String;
  Where  : String = '';
  Trace  : String;
  Frames : PCodePointer;
  i      : Integer;
begin
  //an exception in here would end the program
  try
    What := E.ClassName + ': ' + E.Message;
    if fMuted.IndexOf(What) >= 0 then
      exit;

    if (Sender is TComponent) and (Sender <> Application) then
      Where := TComponent(Sender).Name + ' (' + Sender.ClassName + ')';
    if (Screen.ActiveCustomForm <> nil) and (Screen.ActiveCustomForm <> fWindow) then
      Where := Trim(Where + ' in window ' + Screen.ActiveCustomForm.Name);

    Trace  := BackTraceStrFunc(ExceptAddr);
    Frames := ExceptFrames;
    for i := 0 to ExceptFrameCount - 1 do
      Trace := Trace + LineEnding + BackTraceStrFunc(Frames[i]);

    //what was in the log before the first error, the errors are in the report
    if fReport.Count = 0 then
      fLogEnd := DbgLogTail(cLogLines);
    if fReport.Add(FormatDateTime('yyyy-mm-dd hh:nn:ss', Now), What, Where, Trace) then
    begin
      DbgLogException('APP', Where, E);
      fShown.Add(What);
      if fWindow <> nil then
        fWindow.ShowErrors
    end;

    if (fWindow = nil) and (not fQueued) and (not Application.Terminated) then
    begin
      fQueued := True;
      Application.QueueAsyncCall(@ShowWindow, 0)
    end
  except
  end
end;

procedure TExceptionCatcher.ShowWindow(Data : PtrInt);
var
  Answer : TModalResult = mrOK;
begin
  fQueued := False;
  if Application.Terminated or (fWindow <> nil) then
    exit;
  //the splash screen would cover it
  Application.RemoveStayOnTop(True);
  try
    fWindow := TfrmException.Create(nil);
    try
      Answer := fWindow.ShowModal;
      if fWindow.chkMute.Checked then
        fMuted.AddStrings(fShown)
    finally
      FreeAndNil(fWindow)
    end
  finally
    Application.RestoreStayOnTop(True);
    fReport.Clear;
    fShown.Clear
  end;
  if Answer = mrAbort then
  begin
    //the usual way out closes the log and makes the backup
    if (Application.MainForm <> nil) and Application.MainForm.Visible then
      Application.MainForm.Close
    else
      Application.Terminate
  end
end;

function TExceptionCatcher.ReportText(const UserNote : String) : String;
begin
  Result := fReport.AsText(UserNote, SystemText, fLogEnd)
end;

{ TfrmException }

procedure TfrmException.FormShow(Sender : TObject);
begin
  FitFormToFont(Self);
  lblSaved.Caption := '';
  ShowErrors;
  memNote.SetFocus
end;

procedure TfrmException.ShowErrors;
begin
  memReport.Text := Catcher.ReportText('')
end;

procedure TfrmException.btnCopyClick(Sender : TObject);
begin
  Clipboard.AsText := Catcher.ReportText(memNote.Text);
  lblSaved.Caption := 'The report is in the clipboard.'
end;

function TfrmException.SaveReport : Boolean;
var
  Report : TStringStream;
begin
  Result := False;
  if dlgSave.FileName = '' then
    dlgSave.FileName := 'cqrlog-error-' + FormatDateTime('yyyymmdd-hhnnss', Now) + '.txt';
  if dlgSave.InitialDir = '' then
    dlgSave.InitialDir := GetUserDir;
  if not dlgSave.Execute then
    exit;
  Report := TStringStream.Create(Catcher.ReportText(memNote.Text));
  try
    try
      Report.SaveToFile(dlgSave.FileName);
      fSavedAs := dlgSave.FileName;
      lblSaved.Caption := 'Saved to ' + fSavedAs;
      Result := True
    except
      on E : Exception do
        MessageDlg('Error', 'The report could not be saved:' + LineEnding + E.Message, mtError, [mbOK], 0)
    end
  finally
    Report.Free
  end
end;

procedure TfrmException.btnSaveClick(Sender : TObject);
begin
  SaveReport
end;

procedure TfrmException.btnMailClick(Sender : TObject);
begin
  //a mailto link can not carry a file, the user has to attach it
  if not SaveReport then
    exit;
  if OpenURL('mailto:' + cReportAddress + '?subject=' + UrlEncode('CQRLOG ' + cVERSION + ' error report') +
             '&body=' + UrlEncode('Please attach the file ' + fSavedAs + #13#10#13#10 + memNote.Text)) then
    lblSaved.Caption := 'Please attach ' + fSavedAs + ' to the e-mail.'
  else
    lblSaved.Caption := 'No mail program was found. Please send ' + fSavedAs + ' to ' + cReportAddress
end;

end.

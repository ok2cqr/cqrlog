(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

{ The text of an error report: what a user can save and send when CQRLOG ends
  up in an exception nobody expected (see fException). }

unit uErrorReport;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils;

type
  TErrorReport = class
  private
    fLastKey : String;
    fRepeats : Integer;
    fCount   : Integer;
    fEntries : TStringList;
    procedure CloseLastEntry;
  public
    constructor Create;
    destructor  Destroy; override;

    //the same error again only raises the counter of the last one; False when
    //there was nothing new to add
    function  Add(const Time, What, Where, BackTrace : String) : Boolean;
    procedure Clear;
    //UserNote is what the user wrote, System the lines about the program and the
    //computer, LogTail the end of the log file
    function  AsText(const UserNote, System, LogTail : String) : String;

    property Count : Integer read fCount;
  end;

//passwords and login tokens are replaced by ***
function WithoutSecrets(const Text : String) : String;

const
  cMaxErrorsInReport = 20;

implementation

const
  //what follows the name in 'name=value', '"name":"value"' or 'name: value'
  cSecretNames : array[0..10] of String = ('password', 'passwd', 'pass', 'pwd', 'token',
    'session_id', 'sessionid', 'session', 'api_key', 'apikey', 'authorization');

constructor TErrorReport.Create;
begin
  inherited Create;
  fEntries := TStringList.Create
end;

destructor TErrorReport.Destroy;
begin
  FreeAndNil(fEntries);
  inherited Destroy
end;

procedure TErrorReport.Clear;
begin
  fEntries.Clear;
  fLastKey := '';
  fRepeats := 0;
  fCount   := 0
end;

procedure TErrorReport.CloseLastEntry;
begin
  if fRepeats > 0 then
    fEntries.Add('The same error came ' + IntToStr(fRepeats) + ' more times');
  fRepeats := 0
end;

function TErrorReport.Add(const Time, What, Where, BackTrace : String) : Boolean;
var
  Key : String;
begin
  Result := False;
  //only the place of the exception, the end of the call stack can be different
  //every time
  Key := What + #0 + Copy(BackTrace, 1, Pos(#10, BackTrace + #10));
  if (fCount > 0) and (Key = fLastKey) then
  begin
    Inc(fRepeats);
    exit
  end;
  if fCount >= cMaxErrorsInReport then
    exit;
  CloseLastEntry;
  fLastKey := Key;
  Inc(fCount);
  if fEntries.Count > 0 then
    fEntries.Add('');
  fEntries.Add('Time:  ' + Time);
  fEntries.Add('Error: ' + What);
  if Where <> '' then
    fEntries.Add('Where: ' + Where);
  if BackTrace <> '' then
    fEntries.Add('Call stack:' + LineEnding + TrimRight(BackTrace));
  Result := True
end;

function TErrorReport.AsText(const UserNote, System, LogTail : String) : String;

  procedure Section(const Caption, Body : String);
  begin
    if Trim(Body) = '' then
      exit;
    if Result <> '' then
      Result := Result + LineEnding;
    Result := Result + '=== ' + Caption + ' ===' + LineEnding + TrimRight(Body) + LineEnding
  end;

var
  Errors : String;
begin
  Result := '';
  Errors := fEntries.Text;
  if fRepeats > 0 then
    Errors := Errors + 'The same error came ' + IntToStr(fRepeats) + ' more times';
  Section('What I was doing', UserNote);
  Section('Error', WithoutSecrets(Errors));
  Section('CQRLOG', System);
  Section('End of the log file', WithoutSecrets(LogTail))
end;

function WithoutSecrets(const Text : String) : String;
var
  Lower : String;
  i, n  : Integer;
  First : Integer;
  Last  : Integer;
  Quote : Char;
  Name  : String;
  Found : Boolean;

  function IsWordChar(c : Char) : Boolean;
  begin
    Result := c in ['a'..'z', '0'..'9', '_']
  end;

begin
  Result := '';
  Lower  := LowerCase(Text);
  i := 1;
  while i <= Length(Text) do
  begin
    Found := False;
    if (i = 1) or not IsWordChar(Lower[i-1]) then
      for n := 0 to High(cSecretNames) do
      begin
        Name := cSecretNames[n];
        if Copy(Lower, i, Length(Name)) <> Name then
          Continue;
        First := i + Length(Name);
        //the closing quote of a JSON name
        if (First <= Length(Text)) and (Text[First] in ['"', '''']) then
          Inc(First);
        while (First <= Length(Text)) and (Text[First] = ' ') do
          Inc(First);
        if (First > Length(Text)) or not (Text[First] in ['=', ':']) then
          Continue;
        Inc(First);
        while (First <= Length(Text)) and (Text[First] = ' ') do
          Inc(First);
        Last := First;
        if (First <= Length(Text)) and (Text[First] in ['"', '''']) then
        begin
          Quote := Text[First];
          Inc(First);
          Last := First;
          while (Last <= Length(Text)) and not (Text[Last] in [Quote, #10, #13]) do
          begin
            if (Text[Last] = '\') and (Last < Length(Text)) then
              Inc(Last);
            Inc(Last)
          end
        end
        else if Name = 'authorization' then //'Bearer xyz'
          while (Last <= Length(Text)) and not (Text[Last] in [#10, #13]) do
            Inc(Last)
        else
          while (Last <= Length(Text)) and not (Text[Last] in [' ', '&', ',', ';', #9, #10, #13]) do
            Inc(Last);
        if Last > First then
        begin
          Result := Result + Copy(Text, i, First - i) + '***';
          i := Last;
          Found := True;
          Break
        end
      end;
    if not Found then
    begin
      Result := Result + Text[i];
      Inc(i)
    end
  end
end;

end.

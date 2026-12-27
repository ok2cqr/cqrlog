(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

{ The QTH profiles chosen as a filter of the statistics.  The settings keep
  their numbers separated by a semicolon (1;4;7), empty means all profiles.

  No LCL, no database; see tests/tProfileFilter.pas. }

unit uProfileFilter;

{$mode objfpc}{$H+}

interface

type
  TProfileNumbers = array of Integer;

//Anything that is not a profile number is left out, a repeated number too
function TextToProfileNumbers(const Text : String) : TProfileNumbers;
function ProfileNumbersToText(const Numbers : TProfileNumbers) : String;
function HasProfileNumber(const Numbers : TProfileNumbers; Nr : Integer) : Boolean;
procedure AddProfileNumber(var Numbers : TProfileNumbers; Nr : Integer);
//The number of a label like 98-JO70GG;Neratovice;, 0 if there is none
function ProfileNumberOfLabel(const ProfileLabel : String) : Integer;
//Condition for the QSO table, empty for all profiles
function ProfileCondition(const Numbers : TProfileNumbers) : String;

implementation

uses
  SysUtils;

function HasProfileNumber(const Numbers : TProfileNumbers; Nr : Integer) : Boolean;
var
  n : Integer;
begin
  Result := False;
  for n in Numbers do
    if n = Nr then
      exit(True)
end;

procedure AddProfileNumber(var Numbers : TProfileNumbers; Nr : Integer);
begin
  if (Nr <= 0) or HasProfileNumber(Numbers, Nr) then
    exit;
  SetLength(Numbers, Length(Numbers)+1);
  Numbers[High(Numbers)] := Nr
end;

function TextToProfileNumbers(const Text : String) : TProfileNumbers;
var
  part : String;
begin
  Result := nil;
  for part in Text.Split([';']) do
    AddProfileNumber(Result, StrToIntDef(Trim(part), 0))
end;

function ProfileNumbersToText(const Numbers : TProfileNumbers) : String;
var
  n : Integer;
begin
  Result := '';
  for n in Numbers do
  begin
    if Result <> '' then
      Result := Result + ';';
    Result := Result + IntToStr(n)
  end
end;

function ProfileNumberOfLabel(const ProfileLabel : String) : Integer;
begin
  Result := StrToIntDef(copy(ProfileLabel, 1, Pos('-', ProfileLabel)-1), 0)
end;

function ProfileCondition(const Numbers : TProfileNumbers) : String;
begin
  Result := '';
  if Length(Numbers) > 0 then
    Result := ' (profile IN ('+StringReplace(ProfileNumbersToText(Numbers), ';', ',', [rfReplaceAll])+')) '
end;

end.

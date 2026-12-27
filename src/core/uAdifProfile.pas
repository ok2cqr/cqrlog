(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

{ The QTH profile of a QSO in ADIF.  It is exported in the tags
  APP_CQRLOG_PROFILE_NR, _GRID, _QTH, _RIG and _REMARKS.  APP_CQRLOG_PROFILE
  with all of it in one text, nr|locator|qth|rig|remarks, is written for older
  versions of CQRLOG and read from their files, where the remarks are empty.
  No LCL, no database; see tests/tAdifProfile.pas. }

unit uAdifProfile;

{$mode objfpc}{$H+}

interface

type
  TQthProfile = record
    Nr      : Integer;
    Locator : String;
    Qth     : String;
    Rig     : String;
    Remarks : String;
  end;
  TQthProfiles = array of TQthProfile;

function QthProfile(Nr : Integer; const Locator, Qth, Rig, Remarks : String) : TQthProfile;
//the value of APP_CQRLOG_PROFILE
function ProfileToText(const P : TQthProfile) : String;
//False without a profile number
function TextToProfile(const Text : String; out P : TQthProfile) : Boolean;
//The number of the profile in List with the same fields as P, 0 if there is
//none. Of more such profiles the one with the number of P wins, then the first.
function FindProfile(const List : TQthProfiles; const P : TQthProfile; IgnoreRemarks : Boolean) : Integer;
//Wanted if no profile in List has it, else the one after the highest
function NewProfileNumber(const List : TQthProfiles; Wanted : Integer) : Integer;

implementation

uses
  SysUtils;

function QthProfile(Nr : Integer; const Locator, Qth, Rig, Remarks : String) : TQthProfile;
begin
  Result.Nr      := Nr;
  Result.Locator := Trim(Locator);
  Result.Qth     := Trim(Qth);
  Result.Rig     := Trim(Rig);
  Result.Remarks := Trim(Remarks)
end;

function OneLine(const S : String) : String;
begin
  Result := StringReplace(S, #13#10, ' ', [rfReplaceAll]);
  Result := StringReplace(Result, #13, ' ', [rfReplaceAll]);
  Result := StringReplace(Result, #10, ' ', [rfReplaceAll])
end;

function ProfileToText(const P : TQthProfile) : String;

  function Field(const S : String) : String;
  begin
    Result := StringReplace(OneLine(S), '|', '/', [rfReplaceAll])
  end;

begin
  Result := IntToStr(P.Nr) + '|' + Field(P.Locator) + '|' + Field(P.Qth) + '|' +
            Field(P.Rig) + '|' + Field(P.Remarks)
end;

function TextToProfile(const Text : String; out P : TQthProfile) : Boolean;
var
  Rest : String;

  function NextField : String;
  var
    i : Integer;
  begin
    i := Pos('|', Rest);
    if i = 0 then
      i := Length(Rest) + 1;
    Result := Copy(Rest, 1, i-1);
    Delete(Rest, 1, i)
  end;

begin
  Rest := Text;
  P := Default(TQthProfile);
  P.Nr      := StrToIntDef(Trim(NextField), 0);
  P.Locator := Trim(NextField);
  P.Qth     := Trim(NextField);
  P.Rig     := Trim(NextField);
  P.Remarks := Trim(NextField);
  Result := P.Nr > 0
end;

function FindProfile(const List : TQthProfiles; const P : TQthProfile; IgnoreRemarks : Boolean) : Integer;
var
  i : Integer;
begin
  Result := 0;
  for i := 0 to High(List) do
    if (List[i].Nr > 0) and (List[i].Locator = P.Locator) and
       (OneLine(List[i].Qth) = OneLine(P.Qth)) and (OneLine(List[i].Rig) = OneLine(P.Rig)) and
       (IgnoreRemarks or (OneLine(List[i].Remarks) = OneLine(P.Remarks))) then
    begin
      if List[i].Nr = P.Nr then
        exit(P.Nr);
      if Result = 0 then
        Result := List[i].Nr
    end
end;

function NewProfileNumber(const List : TQthProfiles; Wanted : Integer) : Integer;
var
  i, Highest : Integer;
  Taken : Boolean;
begin
  Highest := 0;
  Taken := Wanted <= 0;
  for i := 0 to High(List) do
  begin
    if List[i].Nr > Highest then
      Highest := List[i].Nr;
    if List[i].Nr = Wanted then
      Taken := True
  end;
  if Taken then
    Result := Highest + 1
  else
    Result := Wanted
end;

end.

(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

{ The date of a country file set, as ver.dat carries it: YYYY-MM-DD.

  The same file is published beside the archive (the version check), inside
  it and in ctyfiles/ shipped with the program, so the set in
  ~/.config/cqrlog/ctyfiles knows its own date. File timestamps cannot tell
  it: git sets them to the checkout, a package install to the install. }

unit uCtyVersion;

{$mode objfpc}{$H+}

interface

const
  CTY_VERSION_FILE = 'ver.dat';

//True when Text (surrounding white space allowed) is a real YYYY-MM-DD date
function ParseCtyVersion(const Text : String; out Date : TDateTime) : Boolean;

//the date in FileName; False when it is missing or does not hold a date
function ReadCtyVersion(const FileName : String; out Date : TDateTime) : Boolean;

implementation

uses
  Classes, SysUtils;

function ParseCtyVersion(const Text : String; out Date : TDateTime) : Boolean;
var
  s : String;
  i : Integer;
  y, m, d : Word;
begin
  Result := False;
  Date   := 0;
  s := Trim(Text);
  if (Length(s) <> 10) or (s[5] <> '-') or (s[8] <> '-') then
    exit;
  for i := 1 to 10 do
    if not (i in [5,8]) and not (s[i] in ['0'..'9']) then
      exit;
  y := StrToInt(Copy(s,1,4));
  m := StrToInt(Copy(s,6,2));
  d := StrToInt(Copy(s,9,2));
  Result := TryEncodeDate(y,m,d,Date)
end;

function ReadCtyVersion(const FileName : String; out Date : TDateTime) : Boolean;
var
  f : TFileStream;
  s : String = '';
begin
  Result := False;
  Date   := 0;
  if not FileExists(FileName) then
    exit;
  try
    f := TFileStream.Create(FileName,fmOpenRead or fmShareDenyNone);
    try
      //a date and perhaps a line end; anything longer is not a ver.dat
      if f.Size > 64 then
        exit;
      SetLength(s,f.Size);
      if Length(s) > 0 then
        f.ReadBuffer(s[1],Length(s))
    finally
      f.Free
    end
  except
    on EStreamError do
      exit
  end;
  Result := ParseCtyVersion(s,Date)
end;

end.

(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

{ Rules of the ZIP code tracking (Preferences -> ZIP code tracking): which
  stations a ZIP code table is for, and the ZIP code in a text from a callbook.
  Tests in tests/tZipCode.pas. }

unit uZipCode;

{$mode objfpc}{$H+}

interface

type
  TZipPosition = (zpBegin, zpEnd);

{ Countries is the list from Preferences, 'OK;OM;'. Whole prefixes only:
  'K;' is a part of 'OK;'. }
function ZipIsForCountry(const Pfx, Countries : String) : Boolean;

{ The first or the last word of Text, without the part after a dash (US
  ZIP+4). Callbooks return the ZIP code alone, so there can be one word only. }
function ZipFromText(const Text : String; Position : TZipPosition) : String;

implementation

uses
  SysUtils;

function ZipIsForCountry(const Pfx, Countries : String) : Boolean;
begin
  Result := (Pfx <> '') and
            (Pos(';' + Pfx + ';', ';' + StringReplace(Countries, ' ', '', [rfReplaceAll]) + ';') > 0)
end;

function ZipFromText(const Text : String; Position : TZipPosition) : String;
var
  i : Integer;
begin
  Result := Trim(Text);
  if Position = zpBegin then
  begin
    i := Pos(' ', Result);
    if i > 0 then
      Result := Copy(Result, 1, i-1)
  end
  else
    Result := Copy(Result, LastDelimiter(' ', Result) + 1, Length(Result));
  i := Pos('-', Result);
  if i > 0 then
    Result := Copy(Result, 1, i-1)
end;

end.

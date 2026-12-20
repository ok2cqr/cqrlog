(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

{ The only form a date goes into the log in: YYYY-MM-DD.

  MySQL normalises '2024-3-7' or refuses it; SQLite stores whatever text it
  gets, and such a QSO is then missing in every date range and sorted wrong. }

unit uLogDate;

{$mode objfpc}{$H+}

interface

{ True for an existing day written exactly as YYYY-MM-DD. }
function IsLogDate(const s : String) : Boolean;

implementation

uses
  SysUtils;

function IsLogDate(const s : String) : Boolean;
var
  i : Integer;
  d : TDateTime;
begin
  Result := False;
  if (Length(s) <> 10) or (s[5] <> '-') or (s[8] <> '-') then
    exit;
  for i := 1 to 10 do
    if (i <> 5) and (i <> 8) and not (s[i] in ['0'..'9']) then
      exit;
  Result := TryEncodeDate(StrToInt(Copy(s,1,4)), StrToInt(Copy(s,6,2)), StrToInt(Copy(s,9,2)), d)
end;

end.

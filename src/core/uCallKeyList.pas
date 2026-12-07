(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

{ Lookup in a large "CALL=value" list (the FCC call to US state file, about a
  million lines) by binary search instead of TStrings.IndexOfName, which scans
  the whole list.  The list is sorted by the part before '=', byte order, so
  "K1AB" sorts before "K1AB1" even though '1' < '=' in a plain string sort. }

unit uCallKeyList;

{$mode objfpc}{$H+}

interface

uses
  Classes;

//compares the parts of A and B before the first '=' (or the whole string)
function CompareCallKeys(const A, B : String) : Integer;
procedure SortByCallKey(List : TStringList);
//index of the line whose key is Call, -1 if none; List sorted by SortByCallKey
function FindByCallKey(List : TStringList; const Call : String) : Integer;

implementation

function CompareCallKeys(const A, B : String) : Integer;
var
  i, la, lb : Integer;
  ca, cb : Integer;
begin
  la := Length(A);
  lb := Length(B);
  i := 1;
  while True do
  begin
    //-1 marks the end of the key: shorter keys sort first
    if (i > la) or (A[i] = '=') then ca := -1 else ca := Ord(A[i]);
    if (i > lb) or (B[i] = '=') then cb := -1 else cb := Ord(B[i]);
    if ca <> cb then
      exit(ca - cb);
    if ca = -1 then
      exit(0);
    inc(i)
  end
end;

function CompareListItems(List : TStringList; Index1, Index2 : Integer) : Integer;
begin
  Result := CompareCallKeys(List[Index1], List[Index2])
end;

procedure SortByCallKey(List : TStringList);
begin
  List.Sorted := False;
  List.CustomSort(@CompareListItems)
end;

function FindByCallKey(List : TStringList; const Call : String) : Integer;
var
  l, r, m, c : Integer;
begin
  Result := -1;
  if Call = '' then
    exit;
  l := 0;
  r := List.Count-1;
  while l <= r do
  begin
    m := (l + r) div 2;
    c := CompareCallKeys(List[m], Call);
    if c = 0 then
      exit(m);
    if c < 0 then
      l := m+1
    else
      r := m-1
  end
end;

end.

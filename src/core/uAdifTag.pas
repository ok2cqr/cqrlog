(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

{ ADI data specifiers (<TAG:len>data or <TAG>) and the text helpers the ADIF
  import needs.  No LCL, no globals; see tests/tAdifTag.pas.

  TAdifReader walks a whole file: a value may span lines, and the record
  without a final <EOR> is still there.  NextAdifTag is the same scanner for
  one piece of text (LoTW download and New QSO feed it line by line).

  The length of a value: ADIF counts it in bytes for plain tags and in
  characters for *_INTL ones, but UTF-8 files from loggers that count
  characters everywhere are common, and a file converted from a one-byte code
  page to UTF-8 counts characters too.  Where bytes and characters differ,
  the value end after which the next tag (or the end) follows wins. }

unit uAdifTag;

{$mode objfpc}{$H+}

interface

type
  TAdifReader = class
  private
    FText : String;
    FPos  : Integer;
  public
    constructor Create(const Text : String);
    //the next data specifier: Tag without a trailing _INTL, Data its trimmed
    //value ('' for <EOR>, <EOH>). False at the end of the text
    function Next(out Tag, Data : String) : Boolean;
    //index of the first character not read yet
    property Position : Integer read FPos;
    property Text : String read FText;
  end;

//Finds the next tag in Rest. Tag gets its name (without a trailing _INTL),
//Data its trimmed value, Rest what follows the value, '' when no other tag
//follows. False when Rest has no complete tag, Rest is then left as it was.
function NextAdifTag(var Rest, Tag, Data : String) : Boolean;

function IsValidUtf8(const S : RawByteString) : Boolean;
//S without a leading UTF-8 byte order mark
function StripUtf8Bom(const S : RawByteString) : RawByteString;
function Utf8CharCount(const S : String) : Integer;
//the first MaxChars characters of S, never half of a character
function Utf8Truncate(const S : String; MaxChars : Integer) : String;

implementation

uses
  SysUtils;

function IsContinuation(C : Char) : Boolean; inline;
begin
  Result := (Ord(C) and $C0) = $80
end;

function IsValidUtf8(const S : RawByteString) : Boolean;
var
  i, n, Need : Integer;
  b : Byte;
begin
  Result := False;
  i := 1;
  n := Length(S);
  while i <= n do
  begin
    b := Ord(S[i]);
    if b < $80 then
      Need := 0
    else if (b and $E0) = $C0 then
    begin
      if b < $C2 then exit; //overlong
      Need := 1
    end
    else if (b and $F0) = $E0 then
      Need := 2
    else if (b and $F8) = $F0 then
    begin
      if b > $F4 then exit;
      Need := 3
    end
    else
      exit;
    if i + Need > n then
      exit;
    while Need > 0 do
    begin
      inc(i);
      if not IsContinuation(S[i]) then
        exit;
      dec(Need)
    end;
    inc(i)
  end;
  Result := True
end;

function StripUtf8Bom(const S : RawByteString) : RawByteString;
begin
  if (Length(S) >= 3) and (S[1] = #$EF) and (S[2] = #$BB) and (S[3] = #$BF) then
    Result := Copy(S, 4, Length(S))
  else
    Result := S
end;

function Utf8CharCount(const S : String) : Integer;
var
  i : Integer;
begin
  Result := 0;
  for i := 1 to Length(S) do
    if not IsContinuation(S[i]) then
      inc(Result)
end;

//index after Count characters of S from Start (Length(S)+1 at the most)
function SkipChars(const S : String; Start, Count : Integer) : Integer;
var
  n : Integer;
begin
  Result := Start;
  n := 0;
  while (Result <= Length(S)) and (n < Count) do
  begin
    inc(Result);
    while (Result <= Length(S)) and IsContinuation(S[Result]) do
      inc(Result);
    inc(n)
  end
end;

function Utf8Truncate(const S : String; MaxChars : Integer) : String;
begin
  if MaxChars <= 0 then
    exit('');
  Result := Copy(S, 1, SkipChars(S, 1, MaxChars) - 1)
end;

{ the scanner }

//A tag at S[P] = '<': <NAME>, <NAME:len> or <NAME:len:type>, no '<' inside.
//Gt is the index of its '>', Colon of the first ':' (0 without a length).
//When False, Gt is 0 if no '>' follows at all, -1 if another '<' came first.
function TagAt(const S : String; P : Integer; out Gt, Colon : Integer) : Boolean;
var
  i : Integer;
  Name : String;
  HasDigit : Boolean;
begin
  Result := False;
  Gt := 0;
  Colon := 0;
  i := P + 1;
  while (i <= Length(S)) and (S[i] <> '>') do
  begin
    if S[i] = '<' then
    begin
      Gt := -1;
      exit
    end;
    if (S[i] = ':') and (Colon = 0) then
      Colon := i;
    inc(i)
  end;
  if i > Length(S) then
    exit;
  Gt := i;
  if Colon > 0 then
    Name := Trim(Copy(S, P+1, Colon-P-1))
  else
    Name := Trim(Copy(S, P+1, Gt-P-1));
  if Name = '' then
    exit;
  for i := 1 to Length(Name) do
    if not (Name[i] in ['A'..'Z', 'a'..'z', '0'..'9', '_']) then
      exit;
  if Colon > 0 then
  begin
    //digits, then an optional :type letter
    HasDigit := False;
    i := Colon + 1;
    while (i < Gt) and (S[i] in ['0'..'9', ' ']) do
    begin
      if S[i] <> ' ' then
        HasDigit := True;
      inc(i)
    end;
    if not HasDigit then
      exit;
    if (i < Gt) and (S[i] = ':') then
      inc(i);
    while (i < Gt) and (S[i] in ['A'..'Z', 'a'..'z', ' ']) do
      inc(i);
    if i <> Gt then
      exit
  end;
  Result := True
end;

//from P on, only white space up to a tag or the end
function TagOrEndFollows(const S : String; P : Integer) : Boolean;
var
  Gt, Colon : Integer;
begin
  while (P <= Length(S)) and (S[P] in [' ', #9, #10, #13]) do
    inc(P);
  Result := (P > Length(S)) or ((S[P] = '<') and TagAt(S, P, Gt, Colon))
end;

//the first tag inside S[From..UpTo-1], 0 if none
function TagInside(const S : String; From, UpTo : Integer) : Integer;
var
  i, Gt, Colon : Integer;
begin
  Result := 0;
  for i := From to UpTo - 1 do
    if (S[i] = '<') and TagAt(S, i, Gt, Colon) then
      exit(i)
end;

//where the <EOR> that ends S[From..] starts (white space may follow), 0 if none
function EorAtEnd(const S : String; From : Integer) : Integer;
var
  e : Integer;
begin
  Result := 0;
  e := Length(S);
  while (e >= From) and (S[e] in [' ', #9, #10, #13]) do
    dec(e);
  if (e - 4 >= From) and (UpperCase(Copy(S, e - 4, 5)) = '<EOR>') then
    Result := e - 4
end;

function OnlySpaceFollows(const S : String; P : Integer) : Boolean;
begin
  while (P <= Length(S)) and (S[P] in [' ', #9, #10, #13]) do
    inc(P);
  Result := P > Length(S)
end;

//The next specifier in S from Pos; Pos moves past its value. Tags, values
//and text between them are left as they are; S is not copied.
function ScanTag(const S : String; var Pos : Integer; out Tag, Data : String) : Boolean;
var
  p, Gt, Colon, Len, i : Integer;
  ValStart, ByteEnd, CharEnd, ValEnd, Cut : Integer;
  Intl, ByteOk, CharOk : Boolean;
  LenText : String;
  PastEnd : Boolean;
begin
  Result := False;
  Tag := '';
  Data := '';
  p := Pos;
  while True do
  begin
    while (p <= Length(S)) and (S[p] <> '<') do
      inc(p);
    if p > Length(S) then
    begin
      Pos := p;
      exit
    end;
    if TagAt(S, p, Gt, Colon) then
      break;
    if Gt = 0 then
    begin
      //'<' with no '>' after it: an unfinished tag, nothing more to read
      Pos := p;
      exit
    end;
    inc(p) //a '<' that starts no tag ("5W < 10W" with a wrong length)
  end;

  if Colon > 0 then
    Tag := Trim(Copy(S, p+1, Colon-p-1))
  else
    Tag := Trim(Copy(S, p+1, Gt-p-1));
  Intl := (Length(Tag) > 5) and (UpperCase(Copy(Tag, Length(Tag)-4, 5)) = '_INTL');
  if Intl then
    Tag := Copy(Tag, 1, Length(Tag)-5);

  ValStart := Gt + 1;
  if Colon = 0 then
  begin
    Pos := ValStart;
    exit(True)
  end;

  LenText := '';
  for i := Colon+1 to Gt-1 do
  begin
    if S[i] = ':' then break;
    if S[i] in ['0'..'9'] then
      LenText := LenText + S[i]
  end;
  Len := StrToIntDef(LenText, 0);

  PastEnd := Len > Length(S) + 1 - ValStart;
  if PastEnd then
    ByteEnd := Length(S) + 1
  else
    ByteEnd := ValStart + Len;
  CharEnd := SkipChars(S, ValStart, Len);
  if ByteEnd = CharEnd then
    ValEnd := ByteEnd
  else begin
    ByteOk := TagOrEndFollows(S, ByteEnd) and
              not ((ByteEnd <= Length(S)) and IsContinuation(S[ByteEnd]));
    CharOk := TagOrEndFollows(S, CharEnd);
    if ByteOk and not CharOk then
      ValEnd := ByteEnd
    else if CharOk and not ByteOk then
      ValEnd := CharEnd
    else if Intl or ((ByteEnd <= Length(S)) and IsContinuation(S[ByteEnd])) then
      ValEnd := CharEnd
    else
      ValEnd := ByteEnd
  end;

  //a length too long for the data must not swallow the next tag, least of all
  //the <EOR> the callers wait for
  Cut := 0;
  if PastEnd or not TagOrEndFollows(S, ValEnd) then
    Cut := TagInside(S, ValStart, ValEnd)
  else if OnlySpaceFollows(S, ValEnd) then
    Cut := EorAtEnd(S, ValStart);
  if Cut > 0 then
    ValEnd := Cut;

  Data := Trim(Copy(S, ValStart, ValEnd - ValStart));
  Pos := ValEnd;
  Result := True
end;

{ TAdifReader }

constructor TAdifReader.Create(const Text : String);
begin
  inherited Create;
  FText := Text;
  FPos := 1
end;

function TAdifReader.Next(out Tag, Data : String) : Boolean;
begin
  Result := ScanTag(FText, FPos, Tag, Data)
end;

function NextAdifTag(var Rest, Tag, Data : String) : Boolean;
var
  p : Integer;
begin
  p := 1;
  Result := ScanTag(Rest, p, Tag, Data);
  if not Result then
    exit;
  //Rest starts at the next tag, as the callers expect
  while (p <= Length(Rest)) and (Rest[p] <> '<') do
    inc(p);
  Rest := Copy(Rest, p, Length(Rest))
end;

end.

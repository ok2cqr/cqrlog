(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

{ Command lines from the settings (external viewers, browser, tqsl, rig
  buttons) turned into an executable and its arguments.

  A path with spaces must not be split: "C:\Program Files\TrustedQSL\tqsl.exe"
  or /home/Jan Novak/bin/viewer, typed without quotes as users do. Double
  quotes keep a part together; otherwise the shortest leading run of words
  that names an existing program is the executable. No LCL, no globals; see
  tests/tCommandLine.pas. }

unit uCommandLine;

{$mode objfpc}{$H+}

interface

uses
  SysUtils;

type
  //full path of the program Name names, '' if there is none
  TResolveProgram = function(const Name : String) : String;

//words of S; white space separates them, double quotes keep spaces inside
//a word and are removed
function SplitCommandLine(const S : String) : TStringArray;

//Exe is the resolved program, Args the words after it. False when no leading
//run of words names a program (Exe is then the first word).
function ResolveCommandLine(const S : String; Resolve : TResolveProgram;
  out Exe : String; out Args : TStringArray) : Boolean;

//Args with Placeholder replaced by Value inside each word; Value is never split
function SubstituteArg(const Args : TStringArray; const Placeholder, Value : String) : TStringArray;

implementation

function SplitCommandLine(const S : String) : TStringArray;
var
  i : Integer;
  Word : String;
  InQuote, HasWord : Boolean;

  procedure Flush;
  begin
    if HasWord then
    begin
      SetLength(Result, Length(Result)+1);
      Result[High(Result)] := Word
    end;
    Word := '';
    HasWord := False
  end;

begin
  Result := nil;
  Word := '';
  InQuote := False;
  HasWord := False;
  for i := 1 to Length(S) do
  begin
    if S[i] = '"' then
    begin
      InQuote := not InQuote;
      HasWord := True //"" is an empty word
    end
    else if (not InQuote) and (S[i] in [' ', #9, #10, #13]) then
      Flush
    else begin
      Word := Word + S[i];
      HasWord := True
    end
  end;
  Flush
end;

function ResolveCommandLine(const S : String; Resolve : TResolveProgram;
  out Exe : String; out Args : TStringArray) : Boolean;
var
  Words : TStringArray;
  Candidate, Found : String;
  k, i : Integer;
begin
  Result := False;
  Exe := '';
  Args := nil;
  if Trim(S) = '' then
    exit;

  //the whole line is one path with spaces
  if Pos('"', S) = 0 then
  begin
    Found := Resolve(Trim(S));
    if Found <> '' then
    begin
      Exe := Found;
      exit(True)
    end
  end;

  Words := SplitCommandLine(S);
  if Length(Words) = 0 then
    exit;
  Candidate := '';
  for k := 0 to High(Words) do
  begin
    if k = 0 then
      Candidate := Words[0]
    else
      Candidate := Candidate + ' ' + Words[k];
    Found := Resolve(Candidate);
    if Found <> '' then
    begin
      Exe := Found;
      SetLength(Args, High(Words) - k);
      for i := k+1 to High(Words) do
        Args[i-k-1] := Words[i];
      exit(True)
    end
  end;

  Exe := Words[0];
  SetLength(Args, High(Words));
  for i := 1 to High(Words) do
    Args[i-1] := Words[i]
end;

function SubstituteArg(const Args : TStringArray; const Placeholder, Value : String) : TStringArray;
var
  i : Integer;
begin
  Result := nil;
  SetLength(Result, Length(Args));
  for i := 0 to High(Args) do
    Result[i] := StringReplace(Args[i], Placeholder, Value, [rfReplaceAll])
end;

end.

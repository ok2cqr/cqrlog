(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

unit tCommandLine;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, uCommandLine;

type
  TCommandLineTest = class(TTestCase)
  published
    procedure SplitsOnWhiteSpace;
    procedure QuotesKeepSpaces;
    procedure EmptyQuotedWord;
    procedure WholeLineIsPathWithSpaces;
    procedure PathWithSpacesAndArguments;
    procedure ProgramFoundOnPath;
    procedure QuotedProgram;
    procedure ShortestProgramWins;
    procedure UnknownProgram;
    procedure EmptyLine;
    procedure PlaceholderValueNotSplit;
  end;

implementation

//the "file system" of these tests
function FakeResolve(const Name : String) : String;
begin
  if (Name = 'C:\Program Files\TrustedQSL\tqsl.exe') or
     (Name = '/home/Jan Novak/bin/viewer') or
     (Name = '/usr/bin/eog') then
    Result := Name
  else if Name = 'eog' then
    Result := '/usr/bin/eog'
  else if Name = 'firefox' then
    Result := '/usr/bin/firefox'
  else
    Result := ''
end;

procedure AssertWords(const Expected : array of String; const Actual : TStringArray);
var
  i : Integer;
begin
  TAssert.AssertEquals('word count', Length(Expected), Length(Actual));
  for i := 0 to High(Expected) do
    TAssert.AssertEquals('word '+IntToStr(i), Expected[i], Actual[i])
end;

procedure TCommandLineTest.SplitsOnWhiteSpace;
begin
  AssertWords(['eog', '-f', 'a.jpg'], SplitCommandLine('  eog  -f'#9'a.jpg '))
end;

procedure TCommandLineTest.QuotesKeepSpaces;
begin
  AssertWords(['tqsl', '-l', 'my qth', 'C:\My Logs\a.adi'],
    SplitCommandLine('tqsl -l "my qth" "C:\My Logs\a.adi"'));
  AssertWords(['--title=CQRLOG xplanet'], SplitCommandLine('--title="CQRLOG xplanet"'))
end;

procedure TCommandLineTest.EmptyQuotedWord;
begin
  AssertWords(['a', '', 'b'], SplitCommandLine('a "" b'))
end;

procedure TCommandLineTest.WholeLineIsPathWithSpaces;
var
  Exe : String;
  Args : TStringArray;
begin
  AssertTrue(ResolveCommandLine('/home/Jan Novak/bin/viewer', @FakeResolve, Exe, Args));
  AssertEquals('/home/Jan Novak/bin/viewer', Exe);
  AssertEquals(0, Length(Args))
end;

procedure TCommandLineTest.PathWithSpacesAndArguments;
var
  Exe : String;
  Args : TStringArray;
begin
  AssertTrue(ResolveCommandLine('C:\Program Files\TrustedQSL\tqsl.exe -d -l "my qth" %f -x',
    @FakeResolve, Exe, Args));
  AssertEquals('C:\Program Files\TrustedQSL\tqsl.exe', Exe);
  AssertWords(['-d', '-l', 'my qth', '%f', '-x'], Args)
end;

procedure TCommandLineTest.ProgramFoundOnPath;
var
  Exe : String;
  Args : TStringArray;
begin
  AssertTrue(ResolveCommandLine('eog -f', @FakeResolve, Exe, Args));
  AssertEquals('/usr/bin/eog', Exe);
  AssertWords(['-f'], Args)
end;

procedure TCommandLineTest.QuotedProgram;
var
  Exe : String;
  Args : TStringArray;
begin
  AssertTrue(ResolveCommandLine('"C:\Program Files\TrustedQSL\tqsl.exe" -x', @FakeResolve, Exe, Args));
  AssertEquals('C:\Program Files\TrustedQSL\tqsl.exe', Exe);
  AssertWords(['-x'], Args)
end;

procedure TCommandLineTest.ShortestProgramWins;
var
  Exe : String;
  Args : TStringArray;
begin
  //"firefox" is a program, so "firefox eog" is not tried
  AssertTrue(ResolveCommandLine('firefox eog', @FakeResolve, Exe, Args));
  AssertEquals('/usr/bin/firefox', Exe);
  AssertWords(['eog'], Args)
end;

procedure TCommandLineTest.UnknownProgram;
var
  Exe : String;
  Args : TStringArray;
begin
  AssertFalse(ResolveCommandLine('nosuch -a b', @FakeResolve, Exe, Args));
  AssertEquals('nosuch', Exe);
  AssertWords(['-a', 'b'], Args)
end;

procedure TCommandLineTest.EmptyLine;
var
  Exe : String;
  Args : TStringArray;
begin
  AssertFalse(ResolveCommandLine('   ', @FakeResolve, Exe, Args));
  AssertEquals('', Exe);
  AssertEquals(0, Length(Args))
end;

procedure TCommandLineTest.PlaceholderValueNotSplit;
begin
  AssertWords(['-l', 'qth', '/home/Jan Novak/lotw/a b.adi', '-x'],
    SubstituteArg(SplitCommandLine('-l qth %f -x'), '%f', '/home/Jan Novak/lotw/a b.adi'))
end;

initialization
  RegisterTest(TCommandLineTest);

end.

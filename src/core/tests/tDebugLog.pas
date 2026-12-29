(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)


unit tDebugLog;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, uDebugLog;

type
  TDebugLogTest = class(TTestCase)
  private
    fDir  : String;
    fFile : String;
    function  Content(const FileName : String) : String;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure OldFileName;
    procedure AppendsUnderTheLimit;
    procedure RecordOverTheLimitStaysWhole;
    procedure OnlyOneOldFile;
    procedure TailOfOneFile;
    procedure TailContinuesToOldFile;
    procedure TailOfLongFileStartsWithWholeLine;
    procedure TailOfMissingFile;
  end;

implementation

const
  E = LineEnding;

procedure TDebugLogTest.SetUp;
begin
  fDir  := GetTempFileName + '.dir' + PathDelim;
  fFile := fDir + 'my.log'
end;

procedure TDebugLogTest.TearDown;
begin
  DeleteFile(fFile);
  DeleteFile(OldLogFileName(fFile));
  RemoveDir(fDir)
end;

function TDebugLogTest.Content(const FileName : String) : String;
var
  Lines : TStringList;
begin
  Lines := TStringList.Create;
  try
    Lines.LoadFromFile(FileName);
    Result := Lines.Text
  finally
    Lines.Free
  end
end;

procedure TDebugLogTest.OldFileName;
begin
  AssertEquals('cqrlog-debug.old.log', OldLogFileName('cqrlog-debug.log'))
end;

procedure TDebugLogTest.AppendsUnderTheLimit;
begin
  AppendToLog(fFile, 'one', 100);
  AppendToLog(fFile, 'two', 100);
  AssertEquals('one' + E + 'two' + E, Content(fFile));
  AssertFalse(FileExists(OldLogFileName(fFile)))
end;

//an exception with its backtrace is one record of more lines
procedure TDebugLogTest.RecordOverTheLimitStaysWhole;
const
  C = 'EXCEPTION' + E + '    at $01' + E + '    $02';
begin
  AppendToLog(fFile, 'first', 10);
  AppendToLog(fFile, C, 10);
  AssertEquals('first' + E + C + E, Content(fFile));
  AppendToLog(fFile, C, 10);
  AssertEquals('first' + E + C + E, Content(OldLogFileName(fFile)));
  AssertEquals(C + E, Content(fFile))
end;

procedure TDebugLogTest.OnlyOneOldFile;
begin
  AppendToLog(fFile, 'one', 2);
  AppendToLog(fFile, 'two', 2);
  AppendToLog(fFile, 'three', 2);
  AssertEquals('two' + E, Content(OldLogFileName(fFile)));
  AssertEquals('three' + E, Content(fFile))
end;

procedure TDebugLogTest.TailOfOneFile;
begin
  AppendToLog(fFile, 'a' + E + 'b' + E + 'c', 100);
  AssertEquals('b' + E + 'c' + E, LogTail(fFile, 2));
  AssertEquals('a' + E + 'b' + E + 'c' + E, LogTail(fFile, 10))
end;

procedure TDebugLogTest.TailContinuesToOldFile;
begin
  AppendToLog(fFile, 'a' + E + 'b' + E + 'c', 2);
  AppendToLog(fFile, 'd', 2);
  AssertEquals('b' + E + 'c' + E + 'd' + E, LogTail(fFile, 3));
  AssertEquals('d' + E, LogTail(fFile, 1))
end;

procedure TDebugLogTest.TailOfLongFileStartsWithWholeLine;
var
  s : String = '';
  i : Integer;
begin
  for i := 1 to 20000 do
    s := s + 'line ' + IntToStr(i) + E;
  AppendToLog(fFile, s, MaxInt);
  s := LogTail(fFile, 1000000);
  AssertEquals('line ', Copy(s, 1, 5));
  AssertTrue(Pos('line 20000' + E, s) > 0)
end;

procedure TDebugLogTest.TailOfMissingFile;
begin
  AssertEquals('', LogTail(fFile, 10))
end;

initialization
  RegisterTest(TDebugLogTest);
end.

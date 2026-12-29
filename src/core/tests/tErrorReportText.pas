(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

unit tErrorReportText;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, uErrorReport;

type
  TErrorReportTest = class(TTestCase)
  published
    procedure SectionsInOrder;
    procedure EmptySectionsAreLeftOut;
    procedure SameErrorIsCounted;
    procedure SamePlaceWithOtherCallers;
    procedure OtherErrorAfterRepeats;
    procedure NumberOfErrorsIsLimited;
    procedure ClearStartsAgain;
    procedure SecretsAreHidden;
    procedure OtherTextStays;
  end;

implementation

const
  E = LineEnding;

procedure TErrorReportTest.SectionsInOrder;
var
  R : TErrorReport;
begin
  R := TErrorReport.Create;
  try
    AssertTrue(R.Add('10:00', 'EDivByZero: Division by zero', 'frmMain', '  $01'));
    AssertEquals(
      '=== What I was doing ===' + E + 'Saved a QSO' + E + E +
      '=== Error ===' + E + 'Time:  10:00' + E + 'Error: EDivByZero: Division by zero' + E +
      'Where: frmMain' + E + 'Call stack:' + E + '  $01' + E + E +
      '=== CQRLOG ===' + E + '4.0.0' + E + E +
      '=== End of the log file ===' + E + 'line' + E,
      R.AsText('Saved a QSO', '4.0.0', 'line' + E))
  finally
    R.Free
  end
end;

procedure TErrorReportTest.EmptySectionsAreLeftOut;
var
  R : TErrorReport;
begin
  R := TErrorReport.Create;
  try
    R.Add('10:00', 'X', '', '');
    AssertEquals('=== Error ===' + E + 'Time:  10:00' + E + 'Error: X' + E, R.AsText(' ', '', ''))
  finally
    R.Free
  end
end;

procedure TErrorReportTest.SameErrorIsCounted;
var
  R : TErrorReport;
begin
  R := TErrorReport.Create;
  try
    AssertTrue(R.Add('10:00', 'X', '', ''));
    AssertFalse(R.Add('10:01', 'X', '', ''));
    AssertFalse(R.Add('10:02', 'X', '', ''));
    AssertEquals(1, R.Count);
    AssertTrue(Pos('The same error came 2 more times', R.AsText('', '', '')) > 0)
  finally
    R.Free
  end
end;

procedure TErrorReportTest.SamePlaceWithOtherCallers;
var
  R : TErrorReport;
begin
  R := TErrorReport.Create;
  try
    AssertTrue(R.Add('10:00', 'X', '', '$01' + E + '$02'));
    AssertFalse(R.Add('10:01', 'X', 'frmMain', '$01' + E + '$03'));
    AssertTrue(R.Add('10:02', 'X', '', '$04' + E + '$02'))
  finally
    R.Free
  end
end;

procedure TErrorReportTest.OtherErrorAfterRepeats;
var
  R : TErrorReport;
  s : String;
begin
  R := TErrorReport.Create;
  try
    R.Add('10:00', 'X', '', '');
    R.Add('10:01', 'X', '', '');
    AssertTrue(R.Add('10:02', 'Y', '', ''));
    s := R.AsText('', '', '');
    AssertTrue(Pos('came 1 more times', s) > 0);
    AssertTrue(Pos('came 1 more times', s) < Pos('Error: Y', s))
  finally
    R.Free
  end
end;

procedure TErrorReportTest.NumberOfErrorsIsLimited;
var
  R : TErrorReport;
  i : Integer;
begin
  R := TErrorReport.Create;
  try
    for i := 1 to 100 do
      R.Add('10:00', 'X' + IntToStr(i), '', '');
    AssertEquals(cMaxErrorsInReport, R.Count);
    AssertEquals(0, Pos('X21', R.AsText('', '', '')))
  finally
    R.Free
  end
end;

procedure TErrorReportTest.ClearStartsAgain;
var
  R : TErrorReport;
begin
  R := TErrorReport.Create;
  try
    R.Add('10:00', 'X', '', '');
    R.Clear;
    AssertEquals('', R.AsText('', '', ''));
    AssertTrue(R.Add('10:01', 'X', '', ''))
  finally
    R.Free
  end
end;

procedure TErrorReportTest.SecretsAreHidden;
begin
  AssertEquals('{"username":"ok2cqr","password":"***"}', WithoutSecrets('{"username":"ok2cqr","password":"a\"b c"}'));
  AssertEquals('https://x.cz/?u=ok2cqr&password=***&id=1', WithoutSecrets('https://x.cz/?u=ok2cqr&password=tajne&id=1'));
  AssertEquals('Password: ***' + E + 'next', WithoutSecrets('Password: tajne' + E + 'next'));
  AssertEquals('Authorization: ***', WithoutSecrets('Authorization: Bearer abc'));
  AssertEquals('session_id=***', WithoutSecrets('session_id=123abc'))
end;

procedure TErrorReportTest.OtherTextStays;
const
  C : array[0..3] of String = ('user name or password is empty (Preferences)', 'bypass=1',
    'token', 'spot=OK2CQR 14025.0');
var
  s : String;
begin
  for s in C do
    AssertEquals(s, WithoutSecrets(s))
end;

initialization
  RegisterTest(TErrorReportTest);
end.

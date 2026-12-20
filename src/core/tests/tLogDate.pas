(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

unit tLogDate;

{$mode objfpc}{$H+}

interface

uses
  fpcunit, testregistry, uLogDate;

type
  TLogDateTest = class(TTestCase)
  published
    procedure WholeDate;
    procedure OtherForms;
    procedure DaysThatDoNotExist;
  end;

implementation

procedure TLogDateTest.WholeDate;
begin
  AssertTrue(IsLogDate('2024-03-07'));
  AssertTrue(IsLogDate('2024-02-29'))
end;

procedure TLogDateTest.OtherForms;
const
  cWrong : array[1..10] of String = ('', '2024-03-7', '2024-3-07', '2024-03- 7', '2024-03-7 ',
    '24  -03-07', '20240307', '2024/03/07', '230-0010-20', '2024-03-07 ');
var
  s : String;
begin
  for s in cWrong do
    AssertFalse('"' + s + '"', IsLogDate(s))
end;

procedure TLogDateTest.DaysThatDoNotExist;
begin
  AssertFalse(IsLogDate('2023-02-29'));
  AssertFalse(IsLogDate('2024-00-10'));
  AssertFalse(IsLogDate('2024-13-01'));
  AssertFalse(IsLogDate('0000-00-00'))
end;

initialization
  RegisterTest(TLogDateTest);
end.

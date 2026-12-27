(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

unit tProfileFilter;

{$mode objfpc}{$H+}

interface

uses
  fpcunit, testregistry, uProfileFilter;

type
  TProfileFilterTest = class(TTestCase)
  published
    procedure SavedText;
    procedure WrongText;
    procedure NumberOfLabel;
    procedure Condition;
  end;

implementation

procedure TProfileFilterTest.SavedText;
begin
  AssertEquals('', ProfileNumbersToText(TextToProfileNumbers('')));
  AssertEquals('101', ProfileNumbersToText(TextToProfileNumbers('101')));
  AssertEquals('1;4;7', ProfileNumbersToText(TextToProfileNumbers('1;4;7')))
end;

//the numbers used to be typed by hand
procedure TProfileFilterTest.WrongText;
begin
  AssertEquals('1;4', ProfileNumbersToText(TextToProfileNumbers('1;4;')));
  AssertEquals('1;4', ProfileNumbersToText(TextToProfileNumbers(' 1 ;; 4;1')));
  AssertEquals('', ProfileNumbersToText(TextToProfileNumbers('abc;0;-3;1,2')))
end;

procedure TProfileFilterTest.NumberOfLabel;
begin
  AssertEquals(98, ProfileNumberOfLabel('98-JO70GG;Neratovice;KX-3;'));
  AssertEquals(5, ProfileNumberOfLabel('5-'));
  AssertEquals(0, ProfileNumberOfLabel('All profiles'));
  AssertEquals(0, ProfileNumberOfLabel(''))
end;

procedure TProfileFilterTest.Condition;
begin
  AssertEquals('', ProfileCondition(nil));
  AssertEquals(' (profile IN (101)) ', ProfileCondition(TextToProfileNumbers('101')));
  AssertEquals(' (profile IN (1,4,7)) ', ProfileCondition(TextToProfileNumbers('1;4;7')))
end;

initialization
  RegisterTest(TProfileFilterTest);

end.

(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

unit tZipCode;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry;

type
  TZipCodeTest = class(TTestCase)
  published
    procedure OnlyListedCountries;
    procedure PrefixIsNotMatchedInsideAnother;
    procedure SpacesInTheListDoNotMatter;
    procedure NoCountryNoTable;
    procedure ZipAtTheBegin;
    procedure ZipAtTheEnd;
    procedure ZipAlone;
    procedure ZipPlusFour;
  end;

implementation

uses
  uZipCode;

procedure TZipCodeTest.OnlyListedCountries;
begin
  AssertTrue(ZipIsForCountry('OK', 'OK;OM;'));
  AssertTrue(ZipIsForCountry('OM', 'OK;OM'));
  AssertFalse(ZipIsForCountry('DL', 'OK;OM;'))
end;

procedure TZipCodeTest.PrefixIsNotMatchedInsideAnother;
begin
  AssertFalse(ZipIsForCountry('K', 'OK;'));
  AssertTrue(ZipIsForCountry('K', 'OK;K;'))
end;

procedure TZipCodeTest.SpacesInTheListDoNotMatter;
begin
  AssertTrue(ZipIsForCountry('OK', 'OM; OK'))
end;

procedure TZipCodeTest.NoCountryNoTable;
begin
  AssertFalse(ZipIsForCountry('', 'OK;'));
  AssertFalse(ZipIsForCountry('', ';'));
  AssertFalse(ZipIsForCountry('OK', ';'))
end;

procedure TZipCodeTest.ZipAtTheBegin;
begin
  AssertEquals('02049', ZipFromText('02049 Rieti', zpBegin));
  AssertEquals('02049', ZipFromText(' 02049 Rieti', zpBegin))
end;

procedure TZipCodeTest.ZipAtTheEnd;
begin
  AssertEquals('01520', ZipFromText('Holden, MA 01520', zpEnd));
  AssertEquals('01520', ZipFromText('Holden, MA 01520 ', zpEnd))
end;

procedure TZipCodeTest.ZipAlone;
begin
  AssertEquals('01520', ZipFromText('01520', zpBegin));
  AssertEquals('01520', ZipFromText('01520', zpEnd));
  AssertEquals('', ZipFromText('', zpBegin));
  AssertEquals('', ZipFromText('', zpEnd))
end;

procedure TZipCodeTest.ZipPlusFour;
begin
  AssertEquals('01520', ZipFromText('01520-1234', zpBegin));
  AssertEquals('01520', ZipFromText('Holden, MA 01520-1234', zpEnd))
end;

initialization
  RegisterTest(TZipCodeTest);
end.

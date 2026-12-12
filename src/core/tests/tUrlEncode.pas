(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

unit tUrlEncode;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, uUrlEncode;

type
  TUrlEncodeTest = class(TTestCase)
  published
    procedure UnreservedStay;
    procedure QueryCharactersAreEncoded;
    procedure SpaceIsPercent20;
    procedure CallsignWithSlash;
    procedure Utf8ByteByByte;
    procedure EmptyStaysEmpty;
  end;

implementation

procedure TUrlEncodeTest.UnreservedStay;
begin
  AssertEquals('OK2CQR-test_1.0~', UrlEncode('OK2CQR-test_1.0~'))
end;

//what broke a QRZCQ login with such a password
procedure TUrlEncodeTest.QueryCharactersAreEncoded;
begin
  AssertEquals('a%26b%2Bc%23d%25e%3Df%3Fg', UrlEncode('a&b+c#d%e=f?g'))
end;

procedure TUrlEncodeTest.SpaceIsPercent20;
begin
  AssertEquals('my%20home', UrlEncode('my home'))
end;

procedure TUrlEncodeTest.CallsignWithSlash;
begin
  AssertEquals('OK2CQR%2FP', UrlEncode('OK2CQR/P'))
end;

procedure TUrlEncodeTest.Utf8ByteByByte;
begin
  AssertEquals('Slan%C3%BD', UrlEncode('Slaný'))
end;

procedure TUrlEncodeTest.EmptyStaysEmpty;
begin
  AssertEquals('', UrlEncode(''))
end;

initialization
  RegisterTest(TUrlEncodeTest);
end.

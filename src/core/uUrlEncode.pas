(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

{ Percent-encoding of one value in a URL query (RFC 3986): everything but the
  unreserved characters becomes %XX of its bytes, so a UTF-8 string is encoded
  byte by byte and a space is %20. A password with & + # % or = then reaches
  the server as typed.

  The one encoder for the callbook APIs (uQRZApi, uHamQTHApi) and the URLs
  built in the forms (LoTW, eQSL, QRZCQ); there used to be three copies. }

unit uUrlEncode;

{$mode objfpc}{$H+}

interface

function UrlEncode(const s : String) : String;

implementation

uses
  SysUtils;

function UrlEncode(const s : String) : String;
var
  c : Char;
begin
  Result := '';
  for c in s do
    if c in ['A'..'Z', 'a'..'z', '0'..'9', '-', '_', '.', '~'] then
      Result := Result + c
    else
      Result := Result + '%' + IntToHex(Ord(c), 2)
end;

end.

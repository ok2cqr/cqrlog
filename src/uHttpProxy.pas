(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

{ The proxy from Preferences -> Program, set on a Synapse THTTPSend before a
  request. One place instead of the four lines copied to every download. }

unit uHttpProxy;

{$mode objfpc}{$H+}

interface

uses
  httpsend;

procedure ApplyProxySettings(http : THTTPSend);

implementation

uses
  uMyIni;

procedure ApplyProxySettings(http : THTTPSend);
begin
  http.ProxyHost := cqrini.ReadString('Program', 'Proxy', '');
  http.ProxyPort := cqrini.ReadString('Program', 'Port', '');
  http.ProxyUser := cqrini.ReadString('Program', 'User', '');
  http.ProxyPass := cqrini.ReadString('Program', 'Passwd', '')
end;

end.

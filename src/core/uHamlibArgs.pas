(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

{ Command line arguments of rigctld and rotctld from the TRXn / ROTn
  preferences. Both daemons take the same options, so one function builds
  them; dmUtils reads the settings and passes them in. The text is the same,
  spaces included, as the two copies in TdmUtils produced. No LCL; see
  tests/tHamlibArgs.pas. }

unit uHamlibArgs;

{$mode objfpc}{$H+}

interface

type
  THamlibCtldSettings = record
    Model, Device, Port, ExtraArgs : String;
    //item indexes of the preference combo boxes, 0 = the daemon's default
    SerialSpeed, DataBits, StopBits, Parity, HandShake, DTR, RTS : Integer;
    //-T 127.0.0.1: on macOS the bundled daemons bind IPv6 only, lNet connects over IPv4
    BindIPv4Loopback : Boolean;
  end;

//'' when no model is set
function HamlibCtldArgs(const S : THamlibCtldSettings) : String;

implementation

uses
  SysUtils;

const
  cSpeeds    : array[1..9] of String = ('1200', '2400', '4800', '9600', '14400', '19200',
                                        '38400', '57600', '115200');
  cDataBits  : array[1..5] of String = ('5', '6', '7', '8', '9');
  cParity    : array[1..5] of String = ('None', 'Odd', 'Even', 'Mark', 'Space');
  cHandShake : array[1..3] of String = ('None', 'XONXOFF', 'Hardware');
  cLineState : array[1..3] of String = ('Unset', 'ON', 'OFF');

function HamlibCtldArgs(const S : THamlibCtldSettings) : String;
var
  conf : String = '';

  procedure AddConf(const Item : String);
  begin
    if conf <> '' then
      conf := conf + ',';
    conf := conf + Item
  end;

begin
  if S.Model = '' then
    exit('');

  //an empty value leaves its option out
  Result := '-m ' + S.Model + ' ';
  if Trim(S.Device) <> '' then
    Result := Result + '-r ' + S.Device + ' ';
  if Trim(S.Port) <> '' then
    Result := Result + '-t ' + S.Port + ' ';
  if S.BindIPv4Loopback then
    Result := Result + '-T 127.0.0.1 ';
  Result := Result + S.ExtraArgs + ' ';

  if S.SerialSpeed in [Low(cSpeeds)..High(cSpeeds)] then
    Result := Result + '-s ' + cSpeeds[S.SerialSpeed] + ' ';

  if S.DataBits in [Low(cDataBits)..High(cDataBits)] then
    AddConf('data_bits=' + cDataBits[S.DataBits]);
  if S.StopBits > 0 then
    AddConf('stop_bits=' + IntToStr(S.StopBits - 1));
  if S.Parity in [Low(cParity)..High(cParity)] then
    AddConf('serial_parity=' + cParity[S.Parity]);
  if S.HandShake in [Low(cHandShake)..High(cHandShake)] then
    AddConf('serial_handshake=' + cHandShake[S.HandShake]);
  if S.DTR in [Low(cLineState)..High(cLineState)] then
    AddConf('dtr_state=' + cLineState[S.DTR]);
  if S.RTS in [Low(cLineState)..High(cLineState)] then
    AddConf('rts_state=' + cLineState[S.RTS]);

  if conf <> '' then
    Result := Result + ' --set-conf=' + conf
end;

end.

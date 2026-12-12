(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

{ The expected strings are what TdmUtils.GetRadioRigCtldCommandLine and
  GetRotorRotCtldCommandLine produced for the same settings, double spaces
  included. }

unit tHamlibArgs;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, uHamlibArgs;

type
  THamlibArgsTest = class(TTestCase)
  private
    function Base : THamlibCtldSettings;
  published
    procedure NoModelGivesNothing;
    procedure ModelOnly;
    procedure DeviceAndPort;
    procedure BlankDeviceLeftOut;
    procedure IPv4LoopbackAndExtraArgs;
    procedure SerialSettings;
    procedure StopBitsOnly;
    procedure OutOfRangeIndexesIgnored;
  end;

implementation

function THamlibArgsTest.Base : THamlibCtldSettings;
begin
  Result := Default(THamlibCtldSettings);
  Result.Model := '2'
end;

procedure THamlibArgsTest.NoModelGivesNothing;
var
  S : THamlibCtldSettings;
begin
  S := Base;
  S.Model := '';
  S.Device := '/dev/ttyUSB0';
  AssertEquals('', HamlibCtldArgs(S))
end;

procedure THamlibArgsTest.ModelOnly;
begin
  AssertEquals('-m 2  ', HamlibCtldArgs(Base))
end;

procedure THamlibArgsTest.DeviceAndPort;
var
  S : THamlibCtldSettings;
begin
  S := Base;
  S.Device := '/dev/ttyUSB0';
  S.Port := '4532';
  AssertEquals('-m 2 -r /dev/ttyUSB0 -t 4532  ', HamlibCtldArgs(S))
end;

procedure THamlibArgsTest.BlankDeviceLeftOut;
var
  S : THamlibCtldSettings;
begin
  S := Base;
  S.Device := '  ';
  S.Port := ' ';
  AssertEquals('-m 2  ', HamlibCtldArgs(S))
end;

procedure THamlibArgsTest.IPv4LoopbackAndExtraArgs;
var
  S : THamlibCtldSettings;
begin
  S := Base;
  S.Port := '4533';
  S.BindIPv4Loopback := True;
  S.ExtraArgs := '-v';
  AssertEquals('-m 2 -t 4533 -T 127.0.0.1 -v ', HamlibCtldArgs(S))
end;

procedure THamlibArgsTest.SerialSettings;
var
  S : THamlibCtldSettings;
begin
  S := Base;
  S.Device := 'COM3';
  S.SerialSpeed := 4;
  S.DataBits := 4;
  S.StopBits := 2;
  S.Parity := 1;
  S.HandShake := 3;
  S.DTR := 2;
  S.RTS := 3;
  AssertEquals('-m 2 -r COM3  -s 9600  --set-conf=data_bits=8,stop_bits=1,serial_parity=None,' +
               'serial_handshake=Hardware,dtr_state=ON,rts_state=OFF', HamlibCtldArgs(S))
end;

procedure THamlibArgsTest.StopBitsOnly;
var
  S : THamlibCtldSettings;
begin
  S := Base;
  S.SerialSpeed := 9;
  S.StopBits := 1;
  AssertEquals('-m 2  -s 115200  --set-conf=stop_bits=0', HamlibCtldArgs(S))
end;

procedure THamlibArgsTest.OutOfRangeIndexesIgnored;
var
  S : THamlibCtldSettings;
begin
  S := Base;
  S.SerialSpeed := 10;
  S.DataBits := 6;
  S.Parity := -1;
  S.HandShake := 4;
  S.DTR := 4;
  S.RTS := 0;
  AssertEquals('-m 2  ', HamlibCtldArgs(S))
end;

initialization
  RegisterTest(THamlibArgsTest);

end.

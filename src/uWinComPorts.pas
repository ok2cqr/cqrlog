(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

{ The COM ports present now, read where Device Manager lists them
  (HKLM\HARDWARE\DEVICEMAP\SERIALCOMM). Kept apart from dUtils: the Windows
  unit it needs has its own CopyFile, DeleteFile, MessageBox ... }

unit uWinComPorts;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils;

//adds COM1, COM3, COM10, ... in numeric order
procedure ReadWindowsComPorts(Ports : TStrings);

implementation

{$IFDEF WINDOWS}
uses
  Windows, Registry;

function CompareComNumbers(List : TStringList; Index1, Index2 : Integer) : Integer;
begin
  Result := StrToIntDef(Copy(List[Index1], 4, 5), MaxInt) - StrToIntDef(Copy(List[Index2], 4, 5), MaxInt);
  if Result = 0 then
    Result := CompareText(List[Index1], List[Index2])
end;
{$ENDIF}

procedure ReadWindowsComPorts(Ports : TStrings);
{$IFDEF WINDOWS}
var
  Reg   : TRegistry;
  Names, Found : TStringList;
  i     : Integer;
begin
  Reg := TRegistry.Create(KEY_READ);
  Names := TStringList.Create;
  Found := TStringList.Create;
  try
    Reg.RootKey := HKEY_LOCAL_MACHINE;
    if Reg.OpenKeyReadOnly('HARDWARE\DEVICEMAP\SERIALCOMM') then
    begin
      Reg.GetValueNames(Names);
      for i := 0 to Names.Count-1 do
        Found.Add(Reg.ReadString(Names[i]))
    end;
    Found.CustomSort(@CompareComNumbers);
    Ports.AddStrings(Found)
  finally
    Found.Free;
    Names.Free;
    Reg.Free
  end
end;
{$ELSE}
begin
end;
{$ENDIF}

end.

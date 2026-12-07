(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

unit tCallKeyList;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, uCallKeyList;

type
  TCallKeyListTest = class(TTestCase)
  private
    FList : TStringList;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure FindsEveryCall;
    procedure PrefixOfAnotherCall;
    procedure MissingCall;
    procedure EmptyList;
    procedure KeyComparison;
  end;

implementation

procedure TCallKeyListTest.SetUp;
begin
  FList := TStringList.Create;
  //unsorted, with calls that are prefixes of others and digits after them
  FList.Add('W1AW=CT');
  FList.Add('K1AB1=NY');
  FList.Add('K1AB=MA');
  FList.Add('AA0A=CO');
  FList.Add('K1AB/P=VT');
  FList.Add('N0CALL=KS');
  SortByCallKey(FList)
end;

procedure TCallKeyListTest.TearDown;
begin
  FList.Free
end;

procedure TCallKeyListTest.FindsEveryCall;
var
  i : Integer;
  Key : String;
begin
  for i := 0 to FList.Count-1 do
  begin
    Key := Copy(FList[i], 1, Pos('=', FList[i])-1);
    AssertEquals(Key, i, FindByCallKey(FList, Key))
  end
end;

procedure TCallKeyListTest.PrefixOfAnotherCall;
begin
  AssertEquals('MA', FList.ValueFromIndex[FindByCallKey(FList, 'K1AB')]);
  AssertEquals('NY', FList.ValueFromIndex[FindByCallKey(FList, 'K1AB1')]);
  AssertEquals('VT', FList.ValueFromIndex[FindByCallKey(FList, 'K1AB/P')])
end;

procedure TCallKeyListTest.MissingCall;
begin
  AssertEquals(-1, FindByCallKey(FList, 'K1A'));
  AssertEquals(-1, FindByCallKey(FList, 'K1ABC'));
  AssertEquals(-1, FindByCallKey(FList, 'ZZ9ZZ'));
  AssertEquals(-1, FindByCallKey(FList, ''))
end;

procedure TCallKeyListTest.EmptyList;
var
  L : TStringList;
begin
  L := TStringList.Create;
  try
    SortByCallKey(L);
    AssertEquals(-1, FindByCallKey(L, 'W1AW'))
  finally
    L.Free
  end
end;

procedure TCallKeyListTest.KeyComparison;
begin
  AssertEquals(0, CompareCallKeys('K1AB=MA', 'K1AB'));
  AssertTrue(CompareCallKeys('K1AB=MA', 'K1AB1=NY') < 0);
  AssertTrue(CompareCallKeys('K1AB1', 'K1AB=MA') > 0)
end;

initialization
  RegisterTest(TCallKeyListTest);

end.

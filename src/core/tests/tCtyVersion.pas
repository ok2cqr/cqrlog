(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

unit tCtyVersion;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, uCtyVersion;

type
  TCtyVersionTest = class(TTestCase)
  private
    fDir : String;
    function WriteFile(const Content : String) : String;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure PlainDate;
    procedure TrailingLineEnd;
    procedure NotADate;
    procedure ImpossibleDate;
    procedure OtherFormats;
    procedure FileWithDate;
    procedure MissingFile;
    procedure EmptyFile;
    procedure HtmlInsteadOfDate;
  end;

implementation

procedure TCtyVersionTest.SetUp;
begin
  fDir := IncludeTrailingPathDelimiter(GetTempDir(False)) +
          'ctyversion-' + IntToStr(GetProcessID) + PathDelim;
  ForceDirectories(fDir)
end;

procedure TCtyVersionTest.TearDown;
begin
  DeleteFile(fDir + CTY_VERSION_FILE);
  RemoveDir(fDir)
end;

function TCtyVersionTest.WriteFile(const Content : String) : String;
var
  l : TFileStream;
begin
  Result := fDir + CTY_VERSION_FILE;
  l := TFileStream.Create(Result,fmCreate);
  try
    if Content <> '' then
      l.WriteBuffer(Content[1],Length(Content))
  finally
    l.Free
  end
end;

procedure TCtyVersionTest.PlainDate;
var
  d : TDateTime;
begin
  AssertTrue(ParseCtyVersion('2026-12-14',d));
  AssertEquals(EncodeDate(2026,12,14),d)
end;

procedure TCtyVersionTest.TrailingLineEnd;
var
  d : TDateTime;
begin
  AssertTrue(ParseCtyVersion('2019-10-27'#13#10,d));
  AssertEquals(EncodeDate(2019,10,27),d)
end;

procedure TCtyVersionTest.NotADate;
var
  d : TDateTime;
begin
  AssertFalse(ParseCtyVersion('',d));
  AssertFalse(ParseCtyVersion('NOT FOUND',d));
  AssertFalse(ParseCtyVersion('2026-1x-14',d));
  AssertEquals(0,d)
end;

procedure TCtyVersionTest.ImpossibleDate;
var
  d : TDateTime;
begin
  AssertFalse(ParseCtyVersion('2026-02-30',d));
  AssertFalse(ParseCtyVersion('2026-13-01',d))
end;

procedure TCtyVersionTest.OtherFormats;
var
  d : TDateTime;
begin
  AssertFalse(ParseCtyVersion('14.12.2026',d));
  AssertFalse(ParseCtyVersion('2026-12-14 00:00',d));
  AssertFalse(ParseCtyVersion('261214',d))
end;

procedure TCtyVersionTest.FileWithDate;
var
  d : TDateTime;
begin
  AssertTrue(ReadCtyVersion(WriteFile('2026-12-14'),d));
  AssertEquals(EncodeDate(2026,12,14),d)
end;

procedure TCtyVersionTest.MissingFile;
var
  d : TDateTime;
begin
  AssertFalse(ReadCtyVersion(fDir + CTY_VERSION_FILE,d));
  AssertEquals(0,d)
end;

procedure TCtyVersionTest.EmptyFile;
var
  d : TDateTime;
begin
  AssertFalse(ReadCtyVersion(WriteFile(''),d))
end;

procedure TCtyVersionTest.HtmlInsteadOfDate;
var
  d : TDateTime;
begin
  AssertFalse(ReadCtyVersion(WriteFile('<!DOCTYPE html><html><body>404 Not Found</body></html>'),d))
end;

initialization
  RegisterTest(TCtyVersionTest);
end.

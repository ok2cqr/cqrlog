(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

unit tTarGz;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, libtar, zstream, uTarGz;

type
  TTarGzTest = class(TTestCase)
  private
    fDir : String;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure ArchiveHoldsFileUnderBaseName;
    procedure MissingFileRaises;
  end;

implementation

procedure TTarGzTest.SetUp;
begin
  fDir := IncludeTrailingPathDelimiter(GetTempDir(False)) + 'tTarGz' + IntToStr(GetProcessID) +
          PathDelim + 'a b' + PathDelim;
  ForceDirectories(fDir)
end;

procedure TTarGzTest.TearDown;
begin
  DeleteFile(fDir + 'log.adi');
  DeleteFile(fDir + 'log.tar.gz');
  RemoveDir(fDir);
  RemoveDir(ExtractFileDir(ExcludeTrailingPathDelimiter(fDir)))
end;

procedure TTarGzTest.ArchiveHoldsFileUnderBaseName;
const
  cContent = '<CALL:5>OK2CQ<EOR>'#10;
var
  Src : TStringList;
  Gz : TGZFileStream;
  Tar : TMemoryStream;
  Archive : TTarArchive;
  Rec : TTarDirRec;
  Data : TStringStream;
  Buf : array[0..4095] of Byte;
  n : Integer;
begin
  Src := TStringList.Create;
  try
    Src.Text := cContent;
    //byte for byte the content above: on Windows a TStringList writes CRLF
    Src.LineBreak := #10;
    Src.SaveToFile(fDir + 'log.adi')
  finally
    Src.Free
  end;
  WriteTarGz(fDir + 'log.tar.gz', fDir + 'log.adi');

  Tar := TMemoryStream.Create;
  Data := TStringStream.Create('');
  try
    Gz := TGZFileStream.Create(fDir + 'log.tar.gz', gzOpenRead);
    try
      repeat
        n := Gz.Read(Buf, SizeOf(Buf));
        if n > 0 then
          Tar.WriteBuffer(Buf, n)
      until n <= 0
    finally
      Gz.Free
    end;
    Tar.Position := 0;
    Archive := TTarArchive.Create(Tar);
    try
      AssertTrue('one entry', Archive.FindNext(Rec));
      AssertEquals('log.adi', Rec.Name);
      Archive.ReadFile(Data);
      AssertEquals(cContent, Data.DataString);
      AssertFalse('only one entry', Archive.FindNext(Rec))
    finally
      Archive.Free
    end
  finally
    Data.Free;
    Tar.Free
  end
end;

procedure TTarGzTest.MissingFileRaises;
var
  Raised : Boolean = False;
begin
  try
    WriteTarGz(fDir + 'log.tar.gz', fDir + 'nosuch.adi')
  except
    on Exception do
      Raised := True
  end;
  AssertTrue(Raised);
  AssertFalse('no archive', FileExists(fDir + 'log.tar.gz'))
end;

initialization
  RegisterTest(TTarGzTest);

end.

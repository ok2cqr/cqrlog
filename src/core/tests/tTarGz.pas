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
    procedure WriteText(const FileName, Content : String);
    function  ReadText(const FileName : String) : String;
    //Names[i] with Contents[i], gzipped, in fDir + log.tar.gz
    procedure MakeArchive(const Names, Contents : array of String; Date : TDateTime);
    function  ExtractFails : Boolean;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure ArchiveHoldsFileUnderBaseName;
    procedure MissingFileRaises;
    procedure ExtractWritesFilesWithTheirDate;
    procedure ExtractOverwritesOldFile;
    procedure ExtractSkipsPathsOutsideTheDirectory;
    procedure BrokenArchiveLeavesFilesAlone;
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
  DeleteFile(fDir + 'second.txt');
  DeleteFile(fDir + '..' + PathDelim + 'outside.txt');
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

procedure TTarGzTest.WriteText(const FileName, Content : String);
var
  F : TFileStream;
begin
  F := TFileStream.Create(FileName, fmCreate);
  try
    if Content <> '' then
      F.WriteBuffer(Content[1], Length(Content))
  finally
    F.Free
  end
end;

function TTarGzTest.ReadText(const FileName : String) : String;
var
  F : TFileStream;
begin
  F := TFileStream.Create(FileName, fmOpenRead);
  try
    SetLength(Result, F.Size);
    if Result <> '' then
      F.ReadBuffer(Result[1], Length(Result))
  finally
    F.Free
  end
end;

procedure TTarGzTest.MakeArchive(const Names, Contents : array of String; Date : TDateTime);
var
  Tar : TMemoryStream;
  Writer : TTarWriter;
  Gz : TGZFileStream;
  i : Integer;
begin
  Tar := TMemoryStream.Create;
  try
    Writer := TTarWriter.Create(Tar);
    try
      for i := 0 to High(Names) do
        Writer.AddString(Contents[i], Names[i], Date);
      Writer.Finalize
    finally
      Writer.Free
    end;
    Gz := TGZFileStream.Create(fDir + 'log.tar.gz', gzOpenWrite);
    try
      Gz.WriteBuffer(Tar.Memory^, Tar.Size)
    finally
      Gz.Free
    end
  finally
    Tar.Free
  end
end;

function TTarGzTest.ExtractFails : Boolean;
begin
  Result := False;
  try
    ExtractTarGz(fDir + 'log.tar.gz', fDir)
  except
    on Exception do
      Result := True
  end
end;

//the checks for new QSL managers and DOKs compare the date of the file
procedure TTarGzTest.ExtractWritesFilesWithTheirDate;
var
  Age : TDateTime;
begin
  MakeArchive(['./log.adi', 'second.txt'], ['first', ''], EncodeDate(2024, 3, 7) + 0.5);
  ExtractTarGz(fDir + 'log.tar.gz', fDir);
  AssertEquals('first', ReadText(fDir + 'log.adi'));
  AssertEquals('', ReadText(fDir + 'second.txt'));
  AssertTrue(FileAge(fDir + 'log.adi', Age));
  AssertTrue('date ' + DateTimeToStr(Age), Abs(Age - EncodeDate(2024, 3, 7) - 0.5) < 1)
end;

procedure TTarGzTest.ExtractOverwritesOldFile;
begin
  WriteText(fDir + 'log.adi', 'old and longer');
  MakeArchive(['log.adi'], ['new'], Now);
  ExtractTarGz(fDir + 'log.tar.gz', fDir);
  AssertEquals('new', ReadText(fDir + 'log.adi'))
end;

procedure TTarGzTest.ExtractSkipsPathsOutsideTheDirectory;
begin
  MakeArchive(['../outside.txt', 'log.adi'], ['x', 'new'], Now);
  ExtractTarGz(fDir + 'log.tar.gz', fDir);
  AssertFalse(FileExists(fDir + '..' + PathDelim + 'outside.txt'));
  AssertEquals('new', ReadText(fDir + 'log.adi'))
end;

//a web page instead of the archive, or a cut download
procedure TTarGzTest.BrokenArchiveLeavesFilesAlone;
var
  Big, Whole : String;
  i : Integer;
begin
  WriteText(fDir + 'log.adi', 'old');
  WriteText(fDir + 'log.tar.gz', '');
  AssertTrue('empty', ExtractFails);
  WriteText(fDir + 'log.tar.gz', '<html>' + StringOfChar('x', 2000) + '</html>');
  AssertTrue('web page', ExtractFails);
  Big := '';
  RandSeed := 1;
  for i := 1 to 20000 do
    Big := Big + Chr(32 + Random(90));
  MakeArchive(['log.adi', 'second.txt'], ['new', Big], Now);
  Whole := ReadText(fDir + 'log.tar.gz');
  WriteText(fDir + 'log.tar.gz', Copy(Whole, 1, Length(Whole) div 2));
  AssertTrue('cut', ExtractFails);
  Whole[Length(Whole) div 2] := Chr(Ord(Whole[Length(Whole) div 2]) xor $FF);
  WriteText(fDir + 'log.tar.gz', Whole);
  AssertTrue('damaged', ExtractFails);
  AssertEquals('old', ReadText(fDir + 'log.adi'));
  AssertFalse(FileExists(fDir + 'second.txt'))
end;

initialization
  RegisterTest(TTarGzTest);

end.

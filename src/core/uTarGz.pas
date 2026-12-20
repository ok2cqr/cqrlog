(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

{ The .tar.gz of the ADIF auto backup and of the downloaded tables, without
  the tar command (older Windows has none). The archive holds the file under its base
  name, as "tar -czf a.tar.gz a.adi" run in its directory did. No LCL; see
  tests/tTarGz.pas. }

unit uTarGz;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils;

procedure WriteTarGz(const ArchiveFile, SourceFile : String);

//Writes the files of the archive to TargetDir, with their dates. The archives
//are flat: entries with a path are skipped. Raises an exception when the
//archive is damaged or holds no file; nothing is written then.
procedure ExtractTarGz(const ArchiveFile, TargetDir : String);

implementation

uses
  libtar, zstream, DateUtils;

procedure WriteTarGz(const ArchiveFile, SourceFile : String);
var
  Tar : TMemoryStream;
  Writer : TTarWriter;
  Gz : TGZFileStream;
begin
  if not FileExists(SourceFile) then
    raise Exception.Create('There is no file ' + SourceFile);
  Tar := TMemoryStream.Create;
  try
    Writer := TTarWriter.Create(Tar);
    try
      //rw-r--r--, as tar stores a file created with the usual umask
      Writer.Permissions := [tpReadByOwner, tpWriteByOwner, tpReadByGroup, tpReadByOther];
      Writer.AddFile(SourceFile, ExtractFileName(SourceFile));
      Writer.Finalize
    finally
      Writer.Free
    end;
    Gz := TGZFileStream.Create(ArchiveFile, gzOpenWrite);
    try
      Tar.Position := 0;
      Gz.CopyFrom(Tar, Tar.Size)
    finally
      Gz.Free
    end
  finally
    Tar.Free
  end
end;

//base name of a file to extract, '' for anything else
function FlatName(const Rec : TTarDirRec) : String;
begin
  Result := Rec.Name;
  if Copy(Result, 1, 2) = './' then
    Delete(Result, 1, 2);
  if (Rec.FileType <> ftNormal) or (Result = '.') or (Result = '..') or
     (Pos('/', Result) > 0) or (Pos('\', Result) > 0) or (Pos(':', Result) > 0) then
    Result := ''
end;

procedure ExtractTarGz(const ArchiveFile, TargetDir : String);
var
  Tar : TMemoryStream;
  Archive : TTarArchive;

  procedure ReadArchive;
  var
    Gz : TGZFileStream;
    Buf : array[0..32767] of Byte;
    n : Integer;
  begin
    Gz := TGZFileStream.Create(ArchiveFile, gzOpenRead);
    try
      repeat
        n := Gz.Read(Buf, SizeOf(Buf));
        if n < 0 then
          raise Exception.Create('The archive is damaged');
        Tar.WriteBuffer(Buf, n)
      until n = 0
    finally
      Gz.Free
    end;
    Tar.Position := 0
  end;

  //returns the number of files
  function Walk(WriteFiles : Boolean) : Integer;
  var
    Rec : TTarDirRec;
    Data : TMemoryStream;
    Name : String;
    EntryEnd : Int64 = 0;
  begin
    Result := 0;
    Archive.Reset;
    while Archive.FindNext(Rec) do
    begin
      if not Rec.ChecksumOK then
        raise Exception.Create('This is not a tar archive');
      Data := TMemoryStream.Create;
      try
        Archive.ReadFile(Data); //raises when the data are cut
        EntryEnd := Tar.Position;
        Name := FlatName(Rec);
        if Name = '' then
          Continue;
        inc(Result);
        if WriteFiles then
        begin
          Name := IncludeTrailingPathDelimiter(TargetDir) + Name;
          Data.SaveToFile(Name);
          FileSetDate(Name, DateTimeToFileDate(UniversalTimeToLocal(Rec.DateTime)))
        end
      finally
        Data.Free
      end
    end;
    //FindNext says False for the empty block at the end and for missing data
    if Tar.Position <> EntryEnd + 512 then
      raise Exception.Create('The archive is not complete')
  end;

begin
  Tar := TMemoryStream.Create;
  try
    ReadArchive;
    Archive := TTarArchive.Create(Tar);
    try
      if Walk(False) = 0 then
        raise Exception.Create('There is no file in the archive');
      Walk(True)
    finally
      Archive.Free
    end
  finally
    Tar.Free
  end
end;

end.

(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

{ The .tar.gz of the ADIF auto backup, written without the tar command
  (there is none on Windows). The archive holds the file under its base
  name, as "tar -czf a.tar.gz a.adi" run in its directory did. No LCL; see
  tests/tTarGz.pas. }

unit uTarGz;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils;

procedure WriteTarGz(const ArchiveFile, SourceFile : String);

implementation

uses
  libtar, zstream;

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

end.

(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

{ A small always-on log file, for diagnosing failures that only show up in a
  long-running session.

  CQRLOG's existing debug output is Writeln to stdout, which is invisible when
  the program is started from Finder or a desktop launcher rather than from a
  terminal -- exactly the situation where a background thread dying after half
  an hour has to be diagnosed.  This unit appends to

      <config dir>/cqrlog-debug.log

  which is next to cqrlog.cfg, so a user can find and send it.

  Deliberately depends on nothing but the RTL: no dData, no LCL.  Every unit,
  including the data modules, may use it without creating a circular reference.

  The file is opened and closed around every write.  That is slow, and it does
  not matter: this logs thread lifecycle and exceptions, not spot traffic.  The
  point is that nothing is lost if the process dies immediately afterwards.

  A file over cMaxLogSize is renamed to cqrlog-debug.old.log, replacing the
  previous one, before the next record is written.  A record is written whole,
  so an exception and its backtrace never end up in two files. }

unit uDebugLog;

{$mode objfpc}{$H+}

interface

uses
  SysUtils;

{ Appends one line.  Section is a short tag identifying the caller, e.g. 'RBN'
  or 'DXC'.  Never raises: a logger that can take the program down is worse
  than no logger. }
procedure DbgLog(const Section, Message: string);

{ As DbgLog, plus the exception class, its message, and whatever backtrace the
  RTL can still produce.  Call from inside an except block -- it reads
  ExceptAddr/ExceptFrames, which are only valid there.

  Context is whatever input was being processed, and is the most useful part of
  the record: it is what makes the failure reproducible. }
procedure DbgLogException(const Section, Context: string; E: Exception);

{ Full path of the log file, for showing the user where to look. }
function DbgLogFileName: string;

{ The last MaxLines lines, continued to the old file when the current one has
  been started only recently. }
function DbgLogTail(MaxLines: Integer): string;

{ Where the older records are, for a log file of this name. }
function OldLogFileName(const FileName: string): string;

{ What DbgLog does with the file: starts a new one when it is over MaxSize and
  appends the record.  Never raises. }
procedure AppendToLog(const FileName, Text: string; MaxSize: Int64);

{ The last MaxLines lines of a file and, when it has fewer, of its old file. }
function LogTail(const FileName: string; MaxLines: Integer): string;

const
  cMaxLogSize = 1024 * 1024;

implementation

uses
  Classes;

var
  LogLock  : TRTLCriticalSection;
  LogPath  : string = '';
  Ready    : Boolean = False;

function DbgLogFileName: string;
begin
  if LogPath = '' then
    LogPath := GetAppConfigDir(False) + 'cqrlog-debug.log';
  Result := LogPath;
end;

function OldLogFileName(const FileName: string): string;
begin
  Result := ChangeFileExt(FileName, '.old' + ExtractFileExt(FileName));
end;

procedure StartNewFile(const FileName: string; MaxSize: Int64);
var
  Info: TSearchRec;
  Size: Int64 = 0;
begin
  if FindFirst(FileName, faAnyFile, Info) = 0 then
  begin
    Size := Info.Size;
    FindClose(Info);
  end;
  if Size <= MaxSize then
    Exit;
  { Windows does not rename over an existing file. }
  DeleteFile(OldLogFileName(FileName));
  RenameFile(FileName, OldLogFileName(FileName));
end;

procedure AppendToLog(const FileName, Text: string; MaxSize: Int64);
var
  F: TextFile;
begin
  AssignFile(F, FileName);
  try
    //on a first run the config directory may not exist yet, and a Rewrite into
    //a missing directory would fail silently in the handler below
    if not DirectoryExists(ExtractFilePath(FileName)) then
      ForceDirectories(ExtractFilePath(FileName));
    StartNewFile(FileName, MaxSize);
    if FileExists(FileName) then
      Append(F)
    else
      Rewrite(F);
    try
      WriteLn(F, Text);
    finally
      CloseFile(F);
    end;
  except
    { A failed log write must never propagate. }
  end;
end;

{ Only the end is read, a log from an older version can be huge. }
procedure LoadTail(const FileName: string; Lines: TStringList);
const
  cMaxBytes = 64 * 1024;
var
  F: TFileStream;
  Text: string = '';
  Start: Int64;
begin
  if not FileExists(FileName) then
    Exit;
  F := TFileStream.Create(FileName, fmOpenRead or fmShareDenyNone);
  try
    Start := F.Size - cMaxBytes;
    if Start < 0 then
      Start := 0;
    F.Position := Start;
    SetLength(Text, F.Size - Start);
    if Text <> '' then
      SetLength(Text, F.Read(Text[1], Length(Text)));
    if Start > 0 then //in the middle of a line
      Delete(Text, 1, Pos(#10, Text));
  finally
    F.Free;
  end;
  Lines.Text := Text;
end;

function LogTail(const FileName: string; MaxLines: Integer): string;
var
  Lines, Older: TStringList;
begin
  Result := '';
  Lines := TStringList.Create;
  Older := TStringList.Create;
  try
    try
      LoadTail(FileName, Lines);
      if Lines.Count < MaxLines then
      begin
        LoadTail(OldLogFileName(FileName), Older);
        Older.AddStrings(Lines);
        Lines.Assign(Older);
      end;
      while Lines.Count > MaxLines do
        Lines.Delete(0);
      Result := Lines.Text;
    except
      { Whoever asks has to manage without the log. }
    end;
  finally
    Older.Free;
    Lines.Free;
  end;
end;

function DbgLogTail(MaxLines: Integer): string;
begin
  Result := '';
  if not Ready then
    Exit;
  EnterCriticalSection(LogLock);
  try
    Result := LogTail(DbgLogFileName, MaxLines);
  finally
    LeaveCriticalSection(LogLock);
  end;
end;

procedure Emit(const Section, Body: string);
var
  Line: string;
begin
  Line := FormatDateTime('yyyy-mm-dd hh:nn:ss.zzz', Now) +
          ' [' + IntToStr(PtrUInt(GetCurrentThreadId)) + '] ' +
          Section + ': ' + Body;
  if not Ready then
    Exit;
  EnterCriticalSection(LogLock);
  try
    AppendToLog(DbgLogFileName, Line, cMaxLogSize);
  finally
    LeaveCriticalSection(LogLock);
  end;
end;

procedure DbgLog(const Section, Message: string);
begin
  try
    Emit(Section, Message);
  except
  end;
end;

procedure DbgLogException(const Section, Context: string; E: Exception);
var
  Body: string;
  I: Integer;
  Frames: PPointer;
begin
  try
    if E <> nil then
      Body := 'EXCEPTION ' + E.ClassName + ': ' + E.Message
    else
      Body := 'EXCEPTION (no object)';
    if Context <> '' then
      Body := Body + ' | while: ' + Context;

    { Addresses only symbolise in a binary that still has its debug info --
      build with `make debug`, which skips the strip step. }
    Body := Body + LineEnding + '    at ' + BackTraceStrFunc(ExceptAddr);
    Frames := ExceptFrames;
    for I := 0 to ExceptFrameCount - 1 do
      Body := Body + LineEnding + '    ' + BackTraceStrFunc(Frames[I]);

    Emit(Section, Body);
  except
  end;
end;

initialization
  InitCriticalSection(LogLock);
  Ready := True;

finalization
  Ready := False;
  DoneCriticalSection(LogLock);

end.

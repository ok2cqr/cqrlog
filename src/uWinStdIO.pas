(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

{ Standard output of the Windows GUI exe.

  A GUI exe has no console. FPC then leaves Output unopened in every thread,
  so each Writeln fails with "File not open" (I/O error 103). Assigning Output
  in the main thread is not enough: Output is a threadvar and every new thread
  runs SysInitStdIO again, which for a GUI program assigns it to nothing.

  RedirectStdIO makes one handle the process's standard output and error
  (the --debug log, or NUL) and sets IsConsole, so the main thread and every
  thread started later open Output and ErrOutput on that handle. The file is
  opened for appending only, so lines from different threads do not overwrite
  each other. }

unit uWinStdIO;

{$mode objfpc}{$H+}

interface

//LogFile = '' discards the output
procedure RedirectStdIO(const LogFile : String);

implementation

uses
  Windows;

procedure RedirectStdIO(const LogFile : String);
var
  h : THandle;
begin
  h := INVALID_HANDLE_VALUE;
  if LogFile <> '' then
    h := CreateFileW(PWideChar(UnicodeString(LogFile)), FILE_APPEND_DATA,
                     FILE_SHARE_READ or FILE_SHARE_WRITE, nil, CREATE_ALWAYS,
                     FILE_ATTRIBUTE_NORMAL, 0);
  if h = INVALID_HANDLE_VALUE then
    h := CreateFileW('NUL', GENERIC_WRITE, FILE_SHARE_READ or FILE_SHARE_WRITE,
                     nil, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, 0);

  StdOutputHandle := h;
  StdErrorHandle  := h;
  //SysInitStdIO of each new thread now opens Output/ErrOutput on h
  IsConsole := True;

  //the main thread: an empty file name means the standard handle
  Assign(Output, '');
  Rewrite(Output);
  Assign(ErrOutput, '');
  Rewrite(ErrOutput)
end;

end.

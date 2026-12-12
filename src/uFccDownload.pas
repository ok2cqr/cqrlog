(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

{ Download of the FCC amateur licence database (l_amat.zip, ~190 MB) and
  extraction of EN.dat for the US state lookup in the WSJT-X monitor. Runs
  in a thread; the form polls Received/Phase from a timer. Replaces a bash
  script with wget and unzip, which Windows does not have. }

unit uFccDownload;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, httpsend, blcksock, synautil;

type
  TFccPhase = (fpDownload, fpUnzip, fpDone, fpFailed);

  TFccDownload = class(TThread)
  private
    fUrl, fZipFile, fDestDir, fMember : String;
    fProxyHost, fProxyPort, fProxyUser, fProxyPass : String;
    fReceived : Int64;
    fPhase : TFccPhase;
    fError : String;
    fHttp : THTTPSend;
    procedure SockStatus(Sender : TObject; Reason : THookSocketReason; const Value : String);
  protected
    procedure Execute; override;
  public
    //Member (EN.dat) is extracted from the zip into DestDir
    constructor Create(const Url, ZipFile, DestDir, Member : String);
    procedure SetProxy(const Host, Port, User, Pass : String);
    procedure Cancel;
    property Received : Int64 read fReceived;
    property Phase : TFccPhase read fPhase;
    property Error : String read fError;
  end;

implementation

uses
  ssl_openssl, zipper;

constructor TFccDownload.Create(const Url, ZipFile, DestDir, Member : String);
begin
  fUrl := Url;
  fZipFile := ZipFile;
  fDestDir := IncludeTrailingPathDelimiter(DestDir);
  fMember := Member;
  fPhase := fpDownload;
  FreeOnTerminate := False;
  inherited Create(True)
end;

procedure TFccDownload.SetProxy(const Host, Port, User, Pass : String);
begin
  fProxyHost := Host;
  fProxyPort := Port;
  fProxyUser := User;
  fProxyPass := Pass
end;

procedure TFccDownload.Cancel;
begin
  Terminate
end;

procedure TFccDownload.SockStatus(Sender : TObject; Reason : THookSocketReason; const Value : String);
begin
  if Reason = HR_ReadCount then
    Inc(fReceived, StrToInt64Def(Value, 0));
  if Terminated and Assigned(fHttp) then
    fHttp.Sock.StopFlag := True
end;

procedure TFccDownload.Execute;
var
  UnZipper : TUnZipper;
  Members : TStringList;
begin
  try
    fHttp := THTTPSend.Create;
    try
      fHttp.ProxyHost := fProxyHost;
      fHttp.ProxyPort := fProxyPort;
      fHttp.ProxyUser := fProxyUser;
      fHttp.ProxyPass := fProxyPass;
      fHttp.Timeout := 30000;
      fHttp.Sock.OnStatus := @SockStatus;
      if not fHttp.HTTPMethod('GET', fUrl) then
        raise Exception.Create('Download failed: ' + fHttp.Sock.LastErrorDesc);
      if Terminated then
        raise Exception.Create('Cancelled');
      if fHttp.ResultCode <> 200 then
        raise Exception.CreateFmt('Download failed: HTTP %d %s', [fHttp.ResultCode, fHttp.ResultString]);
      fHttp.Document.SaveToFile(fZipFile)
    finally
      FreeAndNil(fHttp)
    end;

    fPhase := fpUnzip;
    UnZipper := TUnZipper.Create;
    Members := TStringList.Create;
    try
      Members.Add(fMember);
      UnZipper.OutputPath := fDestDir;
      UnZipper.UnZipFiles(fZipFile, Members)
    finally
      Members.Free;
      UnZipper.Free
    end;
    if not FileExists(fDestDir + fMember) then
      raise Exception.Create(fMember + ' is not in ' + fZipFile);
    fPhase := fpDone
  except
    on E : Exception do
    begin
      fError := E.Message;
      fPhase := fpFailed
    end
  end
end;

end.

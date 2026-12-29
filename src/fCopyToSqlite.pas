(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

{ Copies MySQL logs into SQLite log files (File -> Open log -> Utils).

  Each log becomes <HomeDir>/logs/<log name>.cqrlog with the shared tables
  (bands, DX clusters, DXCC, ...) in it.  The tables are copied directly,
  not through ADIF, so nothing ADIF does not know is lost.  The MySQL
  databases are only read. }

unit fCopyToSqlite;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, Dialogs, StdCtrls, ExtCtrls,
  CheckLst, IniFiles, LCLType, sqldb, uInternalConnection;

type

  { TfrmCopyToSqlite }

  TfrmCopyToSqlite = class(TForm)
    btnClose: TButton;
    btnCopy: TButton;
    btnSelectAll: TButton;
    btnUnselectAll: TButton;
    chkUseSqlite: TCheckBox;
    clbLogs: TCheckListBox;
    lblInfo: TLabel;
    lblLogs: TLabel;
    mmoReport: TMemo;
    pnlButtons: TPanel;
    procedure btnCopyClick(Sender: TObject);
    procedure btnSelectAllClick(Sender: TObject);
    procedure btnUnselectAllClick(Sender: TObject);
    procedure FormCloseQuery(Sender: TObject; var CanClose: Boolean);
    procedure FormDestroy(Sender: TObject);
    procedure FormShow(Sender: TObject);
  private
    FCon : TInternalConnection;
    FRunning : Boolean;
    FLogNrs : array of Integer;
    FLogNames : TStringArray;
    FLastRepaint : QWord;
    procedure Progress(const Table : String; Rows : Int64);
    procedure Report(const Line : String);
    function  QueryText(const Sql : String) : String;
    procedure LoadLogs;
    function  CopyLog(Nr : Integer; const LogName : String; out FileName : String) : Boolean;
    procedure UseSqliteFromNextStart(const FileName : String);
  end;

var
  frmCopyToSqlite: TfrmCopyToSqlite;

implementation

{$R *.lfm}

uses
  dData, dUtils, uDbUtils, uDbCopy, uSqliteLogFile, uSqliteConnection;

{ TfrmCopyToSqlite }

procedure TfrmCopyToSqlite.Report(const Line : String);
begin
  mmoReport.Lines.Add(Line);
  if dmData.DebugLevel >= 1 then
    Writeln('[CopyToSqlite] ', Line)
end;

//CopyTable reports every few thousand rows; on Cocoa the window is only
//redrawn when the loop lets the run loop in
procedure TfrmCopyToSqlite.Progress(const Table : String; Rows : Int64);
begin
  if GetTickCount64 - FLastRepaint < 200 then
    exit;
  FLastRepaint := GetTickCount64;
  mmoReport.Lines[mmoReport.Lines.Count-1] := Format('  %s: %d', [Table, Rows]);
  Application.ProcessMessages
end;

function TfrmCopyToSqlite.QueryText(const Sql : String) : String;
var
  Tr : TSQLTransaction;
  Q : TSQLQuery;
begin
  Tr := TSQLTransaction.Create(nil);
  Q := TSQLQuery.Create(nil);
  try
    Tr.DataBase := FCon.SqlConnection;
    Q.DataBase := FCon.SqlConnection;
    Q.Transaction := Tr;
    Q.SQL.Text := Sql;
    Q.Open;
    if Q.EOF then
      Result := ''
    else
      Result := Q.Fields[0].AsString;
    Q.Close;
    Tr.Rollback
  finally
    Q.Free;
    Tr.Free
  end
end;

procedure TfrmCopyToSqlite.LoadLogs;
var
  Tr : TSQLTransaction;
  Q : TSQLQuery;
begin
  clbLogs.Items.Clear;
  FLogNrs := nil;
  FLogNames := nil;
  Tr := TSQLTransaction.Create(nil);
  Q := TSQLQuery.Create(nil);
  try
    Tr.DataBase := FCon.SqlConnection;
    Q.DataBase := FCon.SqlConnection;
    Q.Transaction := Tr;
    Q.SQL.Text := 'SELECT log_nr, log_name FROM cqrlog_common.log_list ORDER BY log_nr';
    Q.Open;
    while not Q.EOF do
    begin
      SetLength(FLogNrs, Length(FLogNrs) + 1);
      SetLength(FLogNames, Length(FLogNames) + 1);
      FLogNrs[High(FLogNrs)] := Q.Fields[0].AsInteger;
      FLogNames[High(FLogNames)] := Q.Fields[1].AsString;
      clbLogs.Checked[clbLogs.Items.Add(Format('%d  %s', [Q.Fields[0].AsInteger, Q.Fields[1].AsString]))] := True;
      Q.Next
    end;
    Q.Close;
    Tr.Rollback
  finally
    Q.Free;
    Tr.Free
  end
end;

procedure TfrmCopyToSqlite.FormShow(Sender: TObject);
begin
  dmUtils.LoadWindowPosFitted(self);
  lblInfo.Caption := 'The checked logs are copied into SQLite log files in' + LineEnding +
                     dmData.SqliteLogDir + LineEnding +
                     'The MySQL logs stay as they are.';
  try
    FCon := GetNewInternalConnection();
    LoadLogs
  except
    on E : Exception do
    begin
      Report('Can not read the list of logs: ' + E.Message);
      btnCopy.Enabled := False
    end
  end
end;

procedure TfrmCopyToSqlite.FormDestroy(Sender: TObject);
begin
  FreeAndNil(FCon)
end;

procedure TfrmCopyToSqlite.FormCloseQuery(Sender: TObject; var CanClose: Boolean);
begin
  //the copy runs in this window's handlers; closing it would free the
  //connection under the copy
  CanClose := not FRunning;
  if CanClose then
    dmUtils.SaveWindowPos(self)
end;

function SqliteQsoCount(const FileName : String) : String;
var
  c : TCqrSqliteConnection;
  Tr : TSQLTransaction;
  Q : TSQLQuery;
begin
  c := TCqrSqliteConnection.Create(nil);
  Tr := TSQLTransaction.Create(nil);
  Q := TSQLQuery.Create(nil);
  try
    c.DatabaseName := FileName;
    c.Connected := True;
    Tr.DataBase := c;
    Q.DataBase := c;
    Q.Transaction := Tr;
    Q.SQL.Text := 'SELECT count(*) FROM cqrlog_main';
    Q.Open;
    Result := Q.Fields[0].AsString;
    Q.Close;
    Tr.Rollback;
    c.Connected := False
  finally
    Q.Free;
    Tr.Free;
    c.Free
  end
end;

function TfrmCopyToSqlite.CopyLog(Nr : Integer; const LogName : String; out FileName : String) : Boolean;
var
  Db, MySqlQsos, SqliteQsos : String;
  MainVer, CommonVer : Integer;
  Triggers : Boolean;
  Results : TTableCopyResults;
  r : TTableCopyResult;
begin
  Result := False;
  FileName := '';
  Db := MySqlLogDbName(Nr);
  Report('');
  Report(Format('Log %d %s', [Nr, LogName]));

  if QueryText('SELECT count(*) FROM information_schema.schemata WHERE schema_name = ' +
               QuotedStr(Db)) = '0' then
  begin
    Report('  there is no database ' + Db + ', skipped');
    exit
  end;

  //the SQLite file gets today's schema; data of an older database would
  //miss what the upgrade steps do to it
  MainVer := StrToIntDef(QueryText('SELECT nr FROM ' + Db + '.db_version'), 0);
  CommonVer := StrToIntDef(QueryText('SELECT nr FROM cqrlog_common.db_version'), 0);
  if (MainVer <> cDB_MAIN_VER) or (CommonVer <> cDB_COMN_VER) then
  begin
    Report(Format('  database version %d/%d, this CQRLOG needs %d/%d: open the log once '+
                  'in CQRLOG with MySQL to upgrade it, then copy it. Skipped.',
                  [MainVer, CommonVer, cDB_MAIN_VER, cDB_COMN_VER]));
    exit
  end;

  Triggers := QueryText('SELECT count(*) FROM information_schema.triggers WHERE trigger_schema = ' +
                        QuotedStr(Db)) <> '0';
  MySqlQsos := QueryText('SELECT count(*) FROM ' + Db + '.cqrlog_main');

  ForceDirectories(dmData.SqliteLogDir);
  FileName := FreeSqliteLogFile(dmData.SqliteLogDir, SqliteLogNameFrom(LogName));
  Report('  into ' + FileName);
  Report('');
  try
    Results := CopyLogToSqliteFile(FCon.SqlConnection, 'cqrlog_common', Db, Nr, FileName,
                                   Triggers, @Progress)
  except
    on E : Exception do
    begin
      Report('  FAILED: ' + E.Message);
      FileName := '';
      exit
    end
  end;
  mmoReport.Lines.Delete(mmoReport.Lines.Count-1);

  Result := True;
  for r in Results do
  begin
    if r.LostColumns <> '' then
    begin
      Report(Format('  %s: NOT COPIED, no such column in the SQLite log: %s', [r.Table, r.LostColumns]));
      Result := False
    end;
    if r.ZeroDates > 0 then
      Report(Format('  %s: %d zero dates (0000-00-00) stored as empty', [r.Table, r.ZeroDates]));
    if r.ReplacedDates > 0 then
      Report('  ' + ReplacedDatesText(r))
  end;

  SqliteQsos := SqliteQsoCount(FileName);

  Report(Format('  QSOs: MySQL %s, SQLite %s', [MySqlQsos, SqliteQsos]));
  if MySqlQsos <> SqliteQsos then
    Result := False;
  if Result then
    Report('  done')
  else
    Report('  copied with problems, see above')
end;

//[Login] Backend switches the next start; the MySQL login stays in the
//file, so going back is deleting Backend
procedure TfrmCopyToSqlite.UseSqliteFromNextStart(const FileName : String);
var
  ini : TIniFile;
begin
  ini := TIniFile.Create(GetAppConfigDir(False)+'cqrlog_login.cfg');
  try
    ini.WriteString('Login','Backend','sqlite');
    ini.WriteString('Login','SqliteFile',FileName);
    ini.WriteBool('Login','SqliteAutoOpen',ini.ReadBool('Login','AutoOpen',False))
  finally
    ini.Free
  end
end;

procedure TfrmCopyToSqlite.btnSelectAllClick(Sender: TObject);
begin
  clbLogs.CheckAll(cbChecked, False, False)
end;

procedure TfrmCopyToSqlite.btnUnselectAllClick(Sender: TObject);
begin
  clbLogs.CheckAll(cbUnchecked, False, False)
end;

procedure TfrmCopyToSqlite.btnCopyClick(Sender: TObject);
var
  i, Copied, Failed : Integer;
  FileName, FirstFile : String;
begin
  Copied := 0;
  Failed := 0;
  FirstFile := '';
  mmoReport.Clear;
  FRunning := True;
  btnCopy.Enabled := False;
  btnClose.Enabled := False;
  clbLogs.Enabled := False;
  btnSelectAll.Enabled := False;
  btnUnselectAll.Enabled := False;
  Screen.Cursor := crHourGlass;
  try
    for i := 0 to clbLogs.Items.Count-1 do
    begin
      if not clbLogs.Checked[i] then
        Continue;
      if CopyLog(FLogNrs[i], FLogNames[i], FileName) then
        Inc(Copied)
      else
        Inc(Failed);
      if (FirstFile = '') and (FileName <> '') then
        FirstFile := FileName;
      Application.ProcessMessages
    end
  finally
    Screen.Cursor := crDefault;
    FRunning := False;
    btnCopy.Enabled := True;
    btnClose.Enabled := True;
    clbLogs.Enabled := True;
    btnSelectAll.Enabled := True;
    btnUnselectAll.Enabled := True
  end;

  Report('');
  Report(Format('Copied: %d, with problems or skipped: %d', [Copied, Failed]));

  if chkUseSqlite.Checked and (FirstFile <> '') then
  begin
    UseSqliteFromNextStart(FirstFile);
    Report('CQRLOG will use the SQLite logs from the next start.');
    Application.MessageBox(PChar('CQRLOG will use the SQLite logs after you restart it.' + LineEnding +
                           'The MySQL logs stay where they are.'),
                           'Info ...', mb_ok + mb_IconInformation)
  end
end;

end.

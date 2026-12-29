unit fDBConnect;

{$mode objfpc}

interface

uses
  Classes, SysUtils, FileUtil, LResources, Forms, Controls, Graphics, Dialogs,
  StdCtrls, ExtCtrls, DBGrids, LCLType, Menus, IniFiles, uDbUtils, uConnectionInfo,
  strutils;

type

  { TfrmDBConnect }

  TfrmDBConnect = class(TForm)
    btnConnect: TButton;
    btnDisconnect: TButton;
    btnNewLog: TButton;
    btnEditLog: TButton;
    btnDeleteLog: TButton;
    btnOpenLog: TButton;
    btnCancel: TButton;
    btnUtils: TButton;
    chkAutoOpen: TCheckBox;
    MenuItem6: TMenuItem;
    MenuItem7: TMenuItem;
    mnuBackupLog: TMenuItem;
    mnuRestoreLog: TMenuItem;
    mnuCopyToSqlite: TMenuItem;
    chkSaveToLocal: TCheckBox;
    chkAutoConn: TCheckBox;
    chkSavePass: TCheckBox;
    dbgrdLogs: TDBGrid;
    edtPass: TEdit;
    edtUser: TEdit;
    edtPort: TEdit;
    edtServer: TEdit;
    grbLogin: TGroupBox;
    lblServerName: TLabel;
    lblPort: TLabel;
    lblUserName: TLabel;
    lblPassword: TLabel;
    MenuItem1: TMenuItem;
    MenuItem2: TMenuItem;
    MenuItem3: TMenuItem;
    mnuRepair : TMenuItem;
    MenuItem5 : TMenuItem;
    mnuClearLog: TMenuItem;
    mnuImport: TMenuItem;
    mnuExport: TMenuItem;
    dlgOpen: TOpenDialog;
    Panel1: TPanel;
    Panel2: TPanel;
    Panel3: TPanel;
    Panel4: TPanel;
    popUtils: TPopupMenu;
    dlgSave: TSaveDialog;
    tmrAutoConnect: TTimer;
    procedure btnCancelClick(Sender: TObject);
    procedure btnConnectClick(Sender: TObject);
    procedure btnDeleteLogClick(Sender: TObject);
    procedure btnDisconnectClick(Sender: TObject);
    procedure btnEditLogClick(Sender: TObject);
    procedure btnNewLogClick(Sender: TObject);
    procedure btnOpenLogClick(Sender: TObject);
    procedure btnUtilsClick(Sender: TObject);
    procedure chkSavePassChange(Sender: TObject);
    procedure chkSaveToLocalClick(Sender: TObject);
    procedure FormClose(Sender: TObject; var CloseAction: TCloseAction);
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure mnuBackupLogClick(Sender: TObject);
    procedure mnuClearLogClick(Sender: TObject);
    procedure mnuCopyToSqliteClick(Sender: TObject);
    procedure mnuExportClick(Sender: TObject);
    procedure mnuImportClick(Sender: TObject);
    procedure mnuRepairClick(Sender : TObject);
    procedure mnuRestoreLogClick(Sender: TObject);
    procedure tmrAutoConnectTimer(Sender: TObject);
  private
    RemoteMySQL : Boolean;
    AskForDB    : Boolean;
    procedure SaveLogin;
    procedure LoadLogin;
    procedure UpdateGridFields;
    procedure EnableButtons;
    procedure DisableButtons;
    procedure OpenDefaultLog;
  public
    OpenFromMenu : Boolean;
  end; 

var
  frmDBConnect: TfrmDBConnect;


implementation
{$R *.lfm}

uses uFormFit, dData, dUtils, fNewQSO, fNewLog, fDbSqlSel, dSqlSchema, uSqlDialect, fCopyToSqlite, fBackupProgress, fRestoreLog, uSqliteLogFile;

{ TfrmDBConnect }

procedure TfrmDBConnect.EnableButtons;
begin
  btnOpenLog.Enabled   := True;
  btnNewLog.Enabled    := True;
  btnEditLog.Enabled   := True;
  btnDeleteLog.Enabled := True;
  btnUtils.Enabled     := True
end;

procedure TfrmDBConnect.DisableButtons;
begin
  btnOpenLog.Enabled   := False;
  btnNewLog.Enabled    := False;
  btnEditLog.Enabled   := False;
  btnDeleteLog.Enabled := False;
  btnUtils.Enabled     := False
end;

procedure TfrmDBConnect.UpdateGridFields;
begin
  //dbgrdLogs.Columns[0].Visible     := False;
  dbgrdLogs.Columns[0].Width       := 50;
  dbgrdLogs.Columns[1].Width       := 180;
  //dbgrdLogs.Columns[2].Visible     := False;
  dbgrdLogs.Columns[0].DisplayName := 'Log nr';
  dbgrdLogs.Columns[1].DisplayName := 'Log name'
end;

procedure TfrmDBConnect.SaveLogin;
var
  ini : TIniFile;
begin
  //the MySQL login stays as it was while an SQLite log is open
  if DbBackend = dbSQLite then
    exit;
  ini := TIniFile.Create(GetAppConfigDir(False)+'cqrlog_login.cfg');
  try
    if not chkSaveToLocal.Checked then
    begin
      ini.WriteBool('Login','SaveToLocal',False);
      ini.WriteString('Login','Server',edtServer.Text);
      ini.WriteString('Login','Port',edtPort.Text);
      ini.WriteString('Login','User',edtUser.Text);

      if chkSavePass.Checked then
        ini.WriteString('Login','Pass',edtPass.Text)
      else
        ini.WriteString('Login','Pass','');

      ini.WriteBool('Login','SavePass',chkSavePass.Checked);
      ini.WriteBool('Login','AutoConnect',chkAutoConn.Checked)
    end
    else
      ini.WriteBool('Login','SaveToLocal',True)
  finally
    ini.Free
  end
end;

procedure TfrmDBConnect.LoadLogin;
var
  ini : TIniFile;
begin
  ini := TIniFile.Create(GetAppConfigDir(False)+'cqrlog_login.cfg');
  try
    //Windows: no MySQL in the user folder, only a server to connect to
    if ini.ReadBool('Login','SaveTolocal',{$IFDEF WINDOWS}False{$ELSE}True{$ENDIF}) then
    begin
      edtServer.Text         := '127.0.0.1';
      edtPort.Text           := '64000';
      edtUser.Text           := 'cqrlog';
      edtPass.Text           := 'cqrlog';
      tmrAutoConnect.Enabled := True;
      chkAutoConn.Checked    := True;
      chkSaveToLocal.Checked := True;
      chkSaveToLocalClick(nil);
      RemoteMySQL  := False
    end
    else begin
      chkSaveToLocal.Checked := False;
      grbLogin.Visible     := True;
      edtServer.Text       := ini.ReadString('Login','Server','127.0.0.1');
      edtPort.Text         := ini.ReadString('Login','Port','3306');
      edtUser.Text         := ini.ReadString('Login','User','');
      chkSavePass.Checked  := ini.ReadBool('Login','SavePass',False);

      if chkSavePass.Checked then
        edtPass.Text := ini.ReadString('Login','Pass','')
      else
        edtPass.Text := '';

        chkAutoConn.Checked := ini.ReadBool('Login','AutoConnect',False);
      chkSavePassChange(nil);
      if (chkAutoConn.Checked) and (chkAutoConn.Enabled) then
        tmrAutoConnect.Enabled := True;
      RemoteMySQL  := True
    end;
    chkAutoOpen.Checked := ini.ReadBool('Login','AutoOpen',False);
  finally
    ini.Free
  end
end;

procedure TfrmDBConnect.FormClose(Sender: TObject; var CloseAction: TCloseAction
  );
var
  ini : TIniFile;
begin
  SaveLogin;
  ini := TIniFile.Create(GetAppConfigDir(False)+'cqrlog_login.cfg');
  try
    if WindowState = wsMaximized then
      ini.WriteBool(Name,'Max',True)
    else begin
      ini.WriteInteger(Name,'Height',Height);
      ini.WriteInteger(Name,'Width',Width);
      ini.WriteInteger(Name,'Top',Top);
      ini.WriteInteger(Name,'Left',Left);
      ini.WriteBool(Name,'Max',False)
    end
  finally
    ini.Free
  end
end;

procedure TfrmDBConnect.FormCreate(Sender: TObject);
var
  ini : TIniFile;
begin
  OpenFromMenu := False;
  ini := TIniFile.Create(GetAppConfigDir(False)+'cqrlog_login.cfg');
  try
    AskForDB := not ini.ValueExists('Login','SaveToLocal')
  finally
    ini.Free
  end
end;

procedure TfrmDBConnect.btnConnectClick(Sender: TObject);
begin
  if DbBackend = dbSQLite then
  begin
    //nothing to connect to: the log list is the log directory, opening a
    //log opens its file
    if dmData.DebugLevel>=1 then Writeln('[DBConnect] SQLite connect');
    dmData.CheckForDatabases;
    UpdateGridFields;
    EnableButtons;
    if dmData.LogList.IsEmpty then
      Application.MessageBox(PChar('There is no log in '+dmData.SqliteLogDir+LineEnding+
                             'Create one with New log.'),'Info ...',mb_ok + mb_IconInformation)
    else
      OpenDefaultLog;
    exit
  end;

  SaveLogin;
  if dmData.OpenConnections(edtServer.Text,edtPort.Text,edtUser.Text,edtPass.Text) then
  begin
    UpdateConnectionInfoRecord(edtServer.Text, edtPort.Text, edtUser.Text, edtPass.Text, '');
    dmData.CheckForDatabases;
    UpdateGridFields;
    EnableButtons;
    OpenDefaultLog;
  end
end;

procedure TfrmDBConnect.btnDeleteLogClick(Sender: TObject);
var
  ConnectionInfo : TConnectionInfo;
  ActiveLog : String;
begin
  if DbBackend = dbSQLite then
  begin
    if dmData.LogList.IsEmpty then exit;
    if SameFileName(dmData.SqliteLogFileOf(dmData.LogList.Fields[0].AsInteger), dmData.SqliteFile) then
    begin
      Application.MessageBox('You can not delete current active log!','Info ...',mb_ok + mb_IconInformation);
      exit
    end;
    if Application.MessageBox('Do you really want to delete this log?','Question ...', mb_YesNo + mb_IconQuestion + mb_DefButton2) in [idNo, idCancel] then
      exit;
    if Application.MessageBox(PChar('LOG WILL BE _DELETED_. Are you sure?'+LineEnding+
                              dmData.SqliteLogFileOf(dmData.LogList.Fields[0].AsInteger)),
                              'Question ...', mb_YesNo + mb_IconQuestion + mb_DefButton2) in [idNo, idCancel] then
      exit;
    dmData.DeleteSqliteLog(dmData.LogList.Fields[0].AsInteger);
    UpdateGridFields;
    exit
  end;

  if dmData.LogList.Fields[0].AsInteger = 1 then
  begin
    Application.MessageBox('You can not delete the first log!','Info ...',mb_ok + mb_IconInformation);
    exit
  end;

  ConnectionInfo := GetConnectionInfo();
  ActiveLog := 'cqrlog' + AddChar('0',IntToStr(dmData.LogList.Fields[0].AsInteger), 3);
  if (ConnectionInfo.DatabaseName = ActiveLog) then
  begin
    Application.MessageBox('You can not delete current active log!','Info ...',mb_ok + mb_IconInformation);
    exit;
  end;

  if Application.MessageBox('Do you really want to delete this log?','Question ...', mb_YesNo + mb_IconQuestion + mb_DefButton2) in [idNo, idCancel] then
  begin
    exit;
  end;

  if Application.MessageBox('LOG WILL BE _DELETED_. Are you sure?','Question ...', mb_YesNo + mb_IconQuestion + mb_DefButton2) in [idNo, idCancel] then
  begin
    exit;
  end;

  dmData.DeleteLogDatabase(dmData.LogList.Fields[0].AsInteger);
  UpdateGridFields;
end;

procedure TfrmDBConnect.btnCancelClick(Sender: TObject);
begin
  ModalResult := mrCancel
end;

procedure TfrmDBConnect.btnDisconnectClick(Sender: TObject);
begin
  {if (dmData.MySQLVersion < 5.5) then
  begin
    if dmData.MainCon51.Connected then
      dmData.MainCon51.Connected := False
  end
  else begin
    if dmData.MainCon55.Connected then
      dmData.MainCon55.Connected := False
  end;
  }
  if dmData.MainCon.Connected then
    dmData.MainCon.Connected := False;
  DisableButtons
end;

procedure TfrmDBConnect.btnEditLogClick(Sender: TObject);
begin
  if DbBackend = dbSQLite then
  begin
    if dmData.LogList.IsEmpty then exit;
    //the name is the file name, and the open file can not be renamed
    if SameFileName(dmData.SqliteLogFileOf(dmData.LogList.Fields[0].AsInteger), dmData.SqliteFile) then
    begin
      Application.MessageBox('You can not rename current active log!','Info ...',mb_ok + mb_IconInformation);
      exit
    end
  end;
  frmNewLog := TfrmNewLog.Create(nil);
  try
    frmNewLog.Caption := 'Edit existing log ...';
    frmNewLog.edtLogNR.Text   := dmData.LogList.Fields[0].AsString;
    frmNewLog.edtLogName.Text := dmData.LogList.Fields[1].AsString;
    frmNewLog.edtLogNR.Enabled := False;
    frmNewLog.ShowModal;
    if frmNewLog.ModalResult = mrOK then
    begin
      if DbBackend = dbSQLite then
      begin
        try
          dmData.RenameSqliteLog(StrToInt(frmNewLog.edtLogNR.Text), frmNewLog.edtLogName.Text)
        except
          on E : Exception do
            Application.MessageBox(PChar('The log could not be renamed: '+E.Message),'Error',mb_ok + mb_IconError)
        end
      end
      else
        dmData.EditDatabaseName(StrToInt(frmNewLog.edtLogNR.Text),
                              frmNewLog.edtLogName.Text);
      UpdateGridFields
    end
  finally
    frmNewLog.Free
  end
end;

procedure TfrmDBConnect.btnNewLogClick(Sender: TObject);
var
  db          :string;
  cnr,nr      :integer;
  l           :TStringList;
begin
  frmNewLog := TfrmNewLog.Create(nil);
  try
    frmNewLog.Caption := 'New log ...';
    frmNewLog.ShowModal;
    if (frmNewLog.ModalResult = mrOK) and (DbBackend = dbSQLite) then
    begin
      try
        dmData.CreateSqliteLog(frmNewLog.edtLogName.Text, StrToIntDef(frmNewLog.edtLogCpyNR.Text, 0));
        UpdateGridFields;
        if frmNewLog.edtLogCpyNR.Text <> '' then
          ShowMessage('Config copied successfully')
      except
        on E : Exception do
          Application.MessageBox(PChar('The log could not be created: '+E.Message),'Error',mb_ok + mb_IconError)
      end
    end
    else if frmNewLog.ModalResult = mrOK then
    begin
      try
        dmData.CreateDatabase(StrToInt(frmNewLog.edtLogNR.Text),frmNewLog.edtLogName.Text)
      except
        on E : Exception do
        begin
          Application.MessageBox(PChar('The log could not be created: '+E.Message),'Error',mb_ok + mb_IconError);
          exit
        end
      end;
      UpdateGridFields;
      if frmNewLog.edtLogCpyNR.Text<>'' then
       Begin
          cnr:=StrToInt(frmNewLog.edtLogCpyNR.Text); //this nr log exists and strtoint works: tested in "newlog"
          db := dmData.GetProperDBName(cnr);
          if dmData.DBName<>'' then
            dmData.SaveConfigFile;
          dmData.Q.Close;
          if dmData.trQ.Active then dmData.trQ.Rollback;
          dmData.Q.SQL.Text := dmSqlSchema.SqlConfigFile(db);
          dmData.trQ.StartTransaction;
          l := TStringList.Create;
          try  try
            dmData.Q.Open;
            l.Text := dmData.Q.Fields[0].AsString;
            nr:=StrToInt(frmNewLog.edtLogNR.Text);  //this nr log just created strtoint works: tested in "newlog"
            db := dmData.GetProperDBName(nr);
            dmData.Q.Close;
            if dmData.trQ.Active then dmData.trQ.Rollback;
            dmData.StoreConfigFile(db, l.Text);
            ShowMessage('Config copied successfully')
            except
              on E : Exception do
                ShowMessage('Config could not be copied: ' + E.Message)
            end
            finally
              dmData.Q.Close;
              l.Free
            end;

       end;
      end;
  finally
    frmNewLog.Free
  end;
end;

procedure TfrmDBConnect.btnOpenLogClick(Sender: TObject);
var
  ini : TIniFile;
begin
  if DbBackend = dbSQLite then
  begin
    //the file is the log: no log numbers to remember, no database name
    if dmData.DebugLevel>=1 then
      Writeln('[DBConnect] SQLite open log ', dmData.LogList.Fields[0].AsString, ' ',
              dmData.LogList.Fields[1].AsString);
    //which log is remembered by opening it ([Login] SqliteFile)
    if not dmData.SqliteFileFromCmdLine then
    begin
      ini := TIniFile.Create(GetAppConfigDir(False)+'cqrlog_login.cfg');
      try
        ini.WriteBool('Login','SqliteAutoOpen',chkAutoOpen.Checked)
      finally
        ini.Free
      end
    end;
    if not OpenFromMenu then
    begin
      dmData.LogName := dmData.LogList.Fields[1].AsString;
      dmData.OpenDatabase(dmData.LogList.Fields[0].AsInteger)
    end;
    ModalResult := mrOK;
    exit
  end;

  ini := TIniFile.Create(GetAppConfigDir(False)+'cqrlog_login.cfg');
  try
    ini.WriteBool('Login','AutoOpen',chkAutoOpen.Checked);
    ini.WriteInteger('Login','LastLog',dmData.LogList.Fields[0].AsInteger);
    if chkAutoOpen.Checked then
      ini.WriteInteger('Login','LastLog',dmData.LogList.Fields[0].AsInteger)
    else
      ini.WriteInteger('Login','LastOpenedLog',dmData.LogList.Fields[0].AsInteger)
  finally
    ini.Free
  end;

  UpdateConnectionInfoDatabaseName(dmData.LogList.Fields[0].AsInteger);

  if not OpenFromMenu then
  begin
    dmData.LogName := dmData.LogList.Fields[1].AsString;
    dmData.OpenDatabase(dmData.LogList.Fields[0].AsInteger)
  end;
  ModalResult    := mrOK
end;

procedure TfrmDBConnect.btnUtilsClick(Sender: TObject);
var
  p : TPoint;
  HasLog : Boolean;
begin
  //configuration files, repair and the copy to SQLite work on MySQL databases;
  //a backup can be restored even when there is no log yet
  HasLog := not dmData.LogList.IsEmpty;
  MenuItem1.Enabled       := DbBackend = dbMySQL;
  mnuRepair.Enabled       := DbBackend = dbMySQL;
  mnuCopyToSqlite.Enabled := DbBackend = dbMySQL;
  mnuClearLog.Enabled     := HasLog;
  mnuBackupLog.Enabled    := HasLog;
  p.x := 10;
  p.y := 10;
  p := btnUtils.ClientToScreen(p);
  popUtils.PopUp(p.x, p.y)
end;

procedure TfrmDBConnect.chkSavePassChange(Sender: TObject);
begin
  if chkSavePass.Checked then
    chkAutoConn.Enabled := True
  else
    chkAutoConn.Enabled := False
end;

procedure TfrmDBConnect.chkSaveToLocalClick(Sender: TObject);
begin
  if chkSaveToLocal.Checked then
  begin
    if RemoteMySQL then
    begin
      if Application.MessageBox('Local database is not running. Dou you want to start it?','Question',mb_YesNo+mb_IconQuestion) = idYes then
      begin
        dmData.StartMysqldProcess;
        Sleep(3000);
        btnConnectClick(nil)
      end
      else begin
        chkSaveToLocal.Checked := False;
        grbLogin.Visible       := True;
        exit
      end
    end;
    grbLogin.Visible := False
  end
  else  begin
    grbLogin.Visible := True
  end
end;

procedure TfrmDBConnect.FormShow(Sender: TObject);
var
  ini : TIniFile;
  StartMysql : Boolean;
begin
  FitFormToFont(Self);
  ini := TIniFile.Create(GetAppConfigDir(False)+'cqrlog_login.cfg');
  try
    if ini.ReadBool(Name,'Max',False) then
      WindowState := wsMaximized
    else begin
      Height := ini.ReadInteger(Name,'Height',Height);
      Width  := ini.ReadInteger(Name,'Width',Width);
      KeepFittedSize(Self);
      Top    := ini.ReadInteger(Name,'Top',20);
      Left   := ini.ReadInteger(Name,'Left',20);
    end;
    StartMysql := ini.ReadBool('Login','SaveTolocal',False)
  finally
    ini.Free
  end;
  dbgrdLogs.DataSource := dmData.dsrLogList;

  if DbBackend = dbSQLite then
  begin
    Caption := 'Database connection - ' + dmData.SqliteLogDir;
    grbLogin.Visible       := False;
    chkSaveToLocal.Visible := False;
    ini := TIniFile.Create(GetAppConfigDir(False)+'cqrlog_login.cfg');
    try
      chkAutoOpen.Checked := ini.ReadBool('Login','SqliteAutoOpen',False)
    finally
      ini.Free
    end;
    if OpenFromMenu then
    begin
      UpdateGridFields;
      EnableButtons
    end
    else
      tmrAutoConnect.Enabled := True;
    dlgOpen.InitialDir := dmData.HomeDir;
    dlgSave.InitialDir := dmData.HomeDir;
    exit
  end;

  LoadLogin;
  {$IFDEF WINDOWS}
  chkSaveToLocal.Visible := False;
  {$ENDIF}
  //the first-run answer is taken over in tmrAutoConnectTimer; LoadLogin
  //starts the timer only for the local server (the default on Linux) or
  //with auto connect, a new remote login on Windows has neither
  if AskForDB and not OpenFromMenu then
    tmrAutoConnect.Enabled := True;
  if OpenFromMenu then
  begin
    UpdateGridFields;
    EnableButtons
  end
  else begin
    if StartMysql then
      dmData.StartMysqldProcess
  end;
  dlgOpen.InitialDir := dmData.HomeDir;
  dlgSave.InitialDir := dmData.HomeDir
end;

procedure TfrmDBConnect.mnuCopyToSqliteClick(Sender: TObject);
begin
  with TfrmCopyToSqlite.Create(self) do
  try
    ShowModal
  finally
    Free
  end
end;

//the selected log into one file, whatever Preferences say about backups
procedure TfrmDBConnect.mnuBackupLogClick(Sender: TObject);
var
  dlg : TSaveDialog;
  nr : Integer;
  n : String;
begin
  if dmData.LogList.IsEmpty then
    exit;
  nr := dmData.LogList.Fields[0].AsInteger;
  dlg := TSaveDialog.Create(self);
  try try
    dlg.Title := 'Backup log';
    dlg.Filter := 'Compressed log backup|*.cqrlog.gz|Log backup|*.cqrlog';
    dlg.Options := dlg.Options + [ofOverwritePrompt];
    dlg.InitialDir := dmData.HomeDir;
    dlg.FileName := dmData.LogBackupName(nr) + '_' + FormatDateTime('yyyy-mm-dd_hh-nn-ss', now) +
                    cSqliteLogExt + '.gz';
    if not dlg.Execute then
      exit;
    n := dlg.FileName;
    if (Pos('.gz', LowerCase(ExtractFileExt(n))) = 0) and
       (LowerCase(ExtractFileExt(n)) <> cSqliteLogExt) then
    begin
      n := n + cSqliteLogExt + '.gz';
      if FileExists(n) and
         (MessageDlg('Question ...', 'Replace ' + n + '?', mtConfirmation, [mbYes, mbNo], 0) <> mrYes) then
        exit
    end;
    //the settings are part of the backup; those of the open log are in memory
    if (dmData.DBName <> '') and (nr = dmData.OpenLogNr) then
    begin
      frmNewQSO.SaveWindows;
      dmData.SaveConfigFile
    end;
    if BackupLogWithProgress(nr, n, '', LowerCase(ExtractFileExt(n)) = '.gz') then
      ShowMessage('Log saved to ' + n + LineEnding + LineEnding +
                  'Warning !' + LineEnding + 'The file contains your passwords in plain text')
  except
    on E : Exception do
      Application.MessageBox(PChar('The log could not be backed up: ' + E.Message), 'Error',
                             mb_ok + mb_IconError)
  end
  finally
    dlg.Free
  end
end;

procedure TfrmDBConnect.mnuRestoreLogClick(Sender: TObject);
begin
  with TfrmRestoreLog.Create(self) do
  try
    ShowModal
  finally
    Free
  end;
  UpdateGridFields
end;

procedure TfrmDBConnect.mnuClearLogClick(Sender: TObject);
var
  s : PChar;
begin
  s := 'YOUR ENTIRE LOG WILL BE DELETED!'+LineEnding+LineEnding+
       'Do you want to CANCEL this operation?';
  if Application.MessageBox(s,'Question ...', mb_YesNo + mb_IconQuestion + mb_DefButton1) in [idNo, idCancel] then
  begin
    dmData.TruncateTables(dmData.LogList.Fields[0].AsInteger);
    ShowMessage('Log is empty')
  end
end;

procedure TfrmDBConnect.mnuExportClick(Sender: TObject);
var
  db : String;
  l  : TStringList;
  n  : String;
begin
  if dlgSave.Execute then
  begin
    db := dmData.GetProperDBName(dmData.LogList.Fields[0].AsInteger);
    if dmData.DBName<>'' then
      dmData.SaveConfigFile;
    dmData.Q.Close;
    if dmData.trQ.Active then dmData.trQ.Rollback;
    dmData.Q.SQL.Text := dmSqlSchema.SqlConfigFile(db);
    dmData.trQ.StartTransaction;
    l := TStringList.Create;
    try
      dmData.Q.Open;
      l.Text := dmData.Q.Fields[0].AsString;
      n:= dlgSave.FileName;
      if pos('.INI',UpperCase(n))=0 then
          n:=n+'.ini';
      l.SaveToFile(n);
      ShowMessage('Config file saved to '+n
      +#10+#13+#10+#13+'Warning !'+#10+#13+'File may contain passwords'+#10+#13+'in plain text format')
    finally
      dmData.Q.Close;
      dmData.trQ.Rollback;
      l.Free
    end
  end
end;

procedure TfrmDBConnect.mnuImportClick(Sender: TObject);
var
  db : String;
  l  : TStringList;
begin
  if dlgOpen.Execute then
   begin
     if FileExists(dlgOpen.FileName) then  //with QT5 opendialog user can enter filename that may not exist
      begin
        db := dmData.GetProperDBName(dmData.LogList.Fields[0].AsInteger);
        l := TStringList.Create;
        try try
          l.LoadFromFile(dlgOpen.FileName);
          //inserts the row when the log has none (cleared before 3.3.1, #527);
          //the update alone changed nothing and still reported success
          dmData.StoreConfigFile(db, l.Text);
          ShowMessage('Config file imported successfully')
        except
          on E : Exception do
            ShowMessage('Config file could not be imported: ' + E.Message)
        end
        finally
          l.Free
        end
      end
        else
              ShowMessage('File not found!');
   end
end;

procedure TfrmDBConnect.mnuRepairClick(Sender : TObject);
begin
  dmData.RepairTables(dmData.LogList.Fields[0].AsInteger);
  ShowMessage('Done, tables fixed')
end;

procedure TfrmDBConnect.tmrAutoConnectTimer(Sender: TObject);
var
  Connect : Boolean = True;
begin
  tmrAutoConnect.Enabled := False;

  //the first-run question is about MySQL
  if AskForDB and (DbBackend = dbMySQL) then
  begin
    //a new installation answered it already, before the connections were
    //made (dData.AskForBackend); what needs dmUtils is done now
    if Assigned(frmDbSqlSel) and frmDbSqlSel.Answered then
      frmDbSqlSel.RunMySqlSetup
    else begin
      if (frmDbSqlSel = nil) then  Application.CreateForm(TfrmDbSqlSel, frmDbSqlSel);
      frmDbSqlSel.Show;

      repeat   //wait for user to make selection on other window
       Begin
        sleep(100);
        Application.ProcessMessages;
       end;
        until frmDbSqlSel.rdy;
    end;

      if frmDbSqlSel.loc then
       begin
        dmData.StartMysqldProcess;
        Sleep(3000)
       end
      else
       begin
        Connect     := True;
        RemoteMySQL := True;

        edtUser.Text:=frmDbSqlSel.user;
        edtPass.Text:=frmDbSqlSel.pass;
        edtPort.Text:=frmDbSqlSel.port;
        edtServer.Text:=frmDbSqlSel.ip;
        chkAutoConn.Checked:= frmDbSqlSel.Acon;
        chkSavePass.Checked:= frmDbSqlSel.Rmbr;

        chkSaveToLocal.Checked := False;
        chkSaveToLocalClick(nil);
       end;

      FreeAndNil(frmDbSqlSel);

  end;
  if (not OpenFromMenu) and Connect then
                                        btnConnect.Click;
  if btnOpenLog.Enabled then
                            btnOpenLog.SetFocus
end;

procedure TfrmDBConnect.OpenDefaultLog;
var
  ini    : TIniFile;
  AutoLog  : Integer;
  AutoOpen : Boolean;
  LastLog  : Integer;
begin
  //the last opened log is the current row already (CheckForDatabases);
  //a file given by --sqlite is opened as asked
  if DbBackend = dbSQLite then
  begin
    if OpenFromMenu then exit;
    ini := TIniFile.Create(GetAppConfigDir(False)+'cqrlog_login.cfg');
    try
      AutoOpen := ini.ReadBool('Login','SqliteAutoOpen',False)
    finally
      ini.Free
    end;
    if AutoOpen or dmData.SqliteFileFromCmdLine then
      btnOpenLog.Click;
    exit
  end;
  ini := TIniFile.Create(GetAppConfigDir(False)+'cqrlog_login.cfg');
  try
    AutoOpen := ini.ReadBool('Login','AutoOpen',False);
    AutoLog  := ini.ReadInteger('Login','LastLog',0);
    LastLog  := ini.ReadInteger('Login','LastOpenedLog',0)
  finally
    ini.Free
  end;
  if AutoOpen then
  begin
    if dmData.LogList.Locate('log_nr',AutoLog,[]) then
      btnOpenLog.Click
  end
  else begin
    dmData.LogList.Locate('log_nr',LastLog,[])
  end
end;

end.


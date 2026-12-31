(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)


unit dData;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, LResources, Forms, Controls, Dialogs, DB, FileUtil,
  memds, mysql51conn, sqldb, inifiles, stdctrls, RegExpr,
  dynlibs, lcltype, ExtCtrls, sqlscript, process, mysql51dyn, ssl_openssl_lib,
  mysql55dyn, mysql55conn, CustApp, mysql56dyn, mysql56conn, grids, LazFileUtils,
  mysql57dyn, mysql57conn, uMyFindFile, Graphics, contnrs, uRbnLogCache, uScpIndex,
  uSqlDialect, uSqliteConnection, uSqliteLogFile, uSqliteSchema, uDbCopy, uLogRestore, BufDataset;

const
  cDB_LIMIT = 500;
  //raised in uSqliteSchema, where the upgrade steps of SQLite logs are
  cDB_MAIN_VER = cLogDbVersion;
  cDB_COMN_VER = cCommonDbVersion;
  //a log being restored from a backup
  cUnfinishedLogName = 'Restore not finished';
  cDB_PING_INT = 300;  //ping interval for database connection in seconds
                       //program crashed after long time of inactivity
  //Connection params controlling TLS. mariadb-connector-c >= 3.4 refuses to
  //connect to a server without TLS ("SSL is required") unless cert verification
  //is turned off; MYSQL_OPT_SSL_VERIFY_SERVER_CERT=0 makes it use TLS when
  //available but fall back to plaintext otherwise (and skip cert checks for
  //self-signed certs). FPC's mysqlconn maps a Param named like a mysql_option
  //onto mysql_options(). We connect with that first; only if the server
  //*mandates* TLS (require_secure_transport=ON) and somehow still refuses do we
  //retry with TLS additionally enforced. NB: plain MYSQL_OPT_SSL_ENFORCE=0 is
  //NOT enough on its own - verified empirically against the 3.4.3 connector.
  cDBSSLNoVerify = 'MYSQL_OPT_SSL_VERIFY_SERVER_CERT=0';  //TLS optional, no cert check
  cDBSSLForceTLS = 'MYSQL_OPT_SSL_ENFORCE=1';             //require TLS (retry only)
  //server-side errno when require_secure_transport=ON rejects a plaintext conn.
  //FPC hides the server message ("Server connect failed."), so we match errno.
  cErrSecureTransportRequired = 3159;         //ER_SECURE_TRANSPORT_REQUIRED
  //per-session setup, run on every connection right after it opens (and again
  //when a connection is reopened, see ReopenConnection).
  //lock_wait_timeout: a metadata lock held by a stale connection (a client
  //that died without closing its TCP session, its transaction still open on
  //the server) would otherwise block any DDL for a year, the server default,
  //and the program would just hang. An error after 30 s at least says why
  //NO_BACKSLASH_ESCAPES: QuotedStr doubles only apostrophes, so without it MySQL
  //read a backslash in a value as an escape (AC\DC saved as ACDC, a value
  //ending with \ ran into the next one); docs/proposals/quotedstr-escaping-mysql.md
  cDBSessionSetupSql = 'SET SESSION sql_mode=(SELECT CONCAT(REPLACE(@@sql_mode,''ONLY_FULL_GROUP_BY'',''''),'',NO_BACKSLASH_ESCAPES'')),'+
                       ' lock_wait_timeout=30;';
                       //so now after cDB_PING_INT will be run simple sql query
                       //which refresh connection

  //zero dates of old logs stop ALTER TABLE on MySQL 5.7 and newer. MariaDB has
  //no such check, the statements do no harm there
  cAllowZeroDatesSql = 'SET @cqrlog_sql_mode=@@sql_mode, SESSION sql_mode='+
                       'REPLACE(REPLACE(REPLACE(@@sql_mode,''NO_ZERO_IN_DATE'',''''),''NO_ZERO_DATE'',''''),''TRADITIONAL'','''')';
  cRestoreSqlModeSql = 'SET SESSION sql_mode=@cqrlog_sql_mode';

Type TMode = (tmRun,tmSP);
Type TCurPos = (cpBegin,cpEnd);
type TSortType = (stDate,stCall);
type TLotwCalls = array of String[20];

type
  TZipCode  = record
    Name       : String;
    LongName   : String;
    StoreField : String;
    ZipPos     : Integer;
    DXCC       : String;
  end;

type

  //complete log backup on exit, see FullBackupSettings
  TFullBackupSettings = record
    Enabled  : Boolean;
    Path     : String;
    Path1    : String;
    LastOnly : Boolean;
    Compress : Boolean;
  end;

  { TdmData }

  TdmData = class(TDataModule)
    dsrFreqs: TDataSource;
    dsrSQLConsole: TDatasource;
    dsrLogList: TDatasource;
    dsrmQ: TDatasource;
    mQ: TSQLQuery;
    Q2: TSQLQuery;
    CQ: TSQLQuery;
    qFreqMemGrid: TSQLQuery;
    qFreqs: TSQLQuery;
    trFreqMemGrid: TSQLTransaction;
    trFreqs: TSQLTransaction;
    trQ2: TSQLTransaction;
    qSQLConsole: TSQLQuery;
    scCommon: TSQLScript;
    scLog: TSQLScript;
    qLogList: TSQLQuery;
    qQSLMgr: TSQLQuery;
    qCallBook: TSQLQuery;
    qProfiles: TSQLQuery;
    qIOTAList: TSQLQuery;
    qWorkedContests: TSQLQuery;
    qDXClusters: TSQLQuery;
    qComment: TSQLQuery;
    qException: TSQLQuery;
    qQSOBefore: TSQLQuery;
    Q1: TSQLQuery;
    Q: TSQLQuery;
    qCQRLOG: TSQLQuery;
    scOnlineLogTriggers: TSQLScript;
    scViews: TSQLScript;
    scQSLExport : TSQLScript;
    scMySQLConfig: TSQLScript;
    qBandMapFil: TSQLQuery;
    qRbnMon: TSQLQuery;
    qFreqMem: TSQLQuery;
    trCQ: TSQLTransaction;
    trW: TSQLTransaction;
    trWorkedContests: TSQLTransaction;
    W1: TSQLQuery;
    trW1: TSQLTransaction;
    W: TSQLQuery;
    trFreqMem: TSQLTransaction;
    trRbnMon: TSQLTransaction;
    trBandMapFil: TSQLTransaction;
    tmrDBPing: TTimer;
    trCQRLOG: TSQLTransaction;
    trQ: TSQLTransaction;
    trQ1: TSQLTransaction;
    trQSOBefore: TSQLTransaction;
    trException: TSQLTransaction;
    trComment: TSQLTransaction;
    trDXClusters: TSQLTransaction;
    trIOTAList: TSQLTransaction;
    trProfiles: TSQLTransaction;
    trCallBook: TSQLTransaction;
    trQSLMgr: TSQLTransaction;
    trSQLConsole: TSQLTransaction;
    trLogList: TSQLTransaction;
    trmQ: TSQLTransaction;
    dsrQSLMgr: TDatasource;
    dsrDXCluster: TDatasource;
    dsrProfiles: TDatasource;
    dsrWorkedContests: TDatasource;
    dsrImport: TDatasource;
    dsrQSOBefore: TDatasource;
    dsrMain: TDatasource;
    procedure DataModuleCreate(Sender: TObject);
    procedure DataModuleDestroy(Sender: TObject);
    procedure Q1BeforeOpen(DataSet: TDataSet);
    procedure Q2BeforeOpen(DataSet: TDataSet);
    procedure QBeforeOpen(DataSet: TDataSet);
    procedure mQBeforeOpen(DataSet: TDataSet);
    procedure qCQRLOGBeforeOpen(DataSet: TDataSet);
    procedure qLogListBeforeOpen(DataSet: TDataSet);
    procedure scLogException(Sender: TObject; Statement: TStrings;
      TheException: Exception; var Continue: boolean);
    procedure scViewsException(Sender: TObject; Statement: TStrings;
      TheException: Exception; var Continue: boolean);
    procedure tmrDBPingTimer(Sender: TObject);
    procedure W1BeforeOpen(DataSet: TDataSet);
    procedure WBeforeOpen(DataSet: TDataSet);
  private
    fDBName  : String;
    fSqliteFile : String;
    fSqliteFileFromCmdLine : Boolean; //--sqlite: cqrlog_login.cfg stays as it was
    fSqliteLogs : TSqliteLogs;        //the log files with their numbers
    fSqliteLogList : TBufDataset;     //what the log grid shows on SQLite
    fUtf8mb4Announced : Boolean; //the utf8mb4 conversion dialog was shown while this log was opened
    fHomeDir : String;
    fDataDir : String;
    fMembersDir : String;
    fGlobalMembersDir : String;
    fDebugLevel : Integer;
    fOrderBy : String;
    fVersionString : String;
    fHelpDir  : String;
    fCWStopped : Boolean;
    fZipCodeDir : String;
    fSortType   : TSortType;
    fDLLSSLName  : String;
    fDLLUtilName : String;
    fLogName     : String;
    fUsrHomeDir  : String;
    fShareDir    : String;
    fFirstMemId  : Integer;
    fLastMemId   : Integer;
    fScpIndex : TScpIndex; //MASTER.SCP calls, see LoadMasterSCP
    MySQLProcess : TProcess;
    csPreviousQSO : TRTLCriticalSection;
    csRbnMon      : TRTLCriticalSection;  //qRbnMon: RBN worker and GUI thread
    csLotwUsers   : TRTLCriticalSection;  //CallArray: cluster and RBN threads and GUI
    csEQSLUsers   : TRTLCriticalSection;  //fEQSLUsers: cluster threads and GUI
    fEQSLUsers    : TStringList;          //sorted, upper case
    fMySQLVersion : Currency;
    FreqMemCount  : integer;

    function  FindLib(const Path,LibName : String) : String;
    function  GetMysqldPath : String;
    function  TableExists(TableName : String) : Boolean;
    function  GetDebugLevel : Integer;
    function  FieldExists(TableName, FieldName : String) : Boolean;
    function ConstraintExists(TableName, ConstraintName : String) : Boolean;

    procedure EndThreadQuery(Query : TSQLQuery; Transaction : TSQLTransaction);
    procedure CreateDBConnections;
    procedure CreateViews;
    procedure RebuildViews;
    procedure PrepareBandDatabase;
    procedure PrepareDXClusterDatabase;
    procedure DeleteMySQLPidFile;
    procedure PrepareDirectories;
    procedure PrepareCtyData;
    procedure PrepareDXCCData;
    procedure PrepareXplanetDir;
    procedure PrepareVoice_keyerDir;
    procedure KillMySQL(const OnStart : Boolean = True);
    procedure UpgradeMainDatabase(old_version : Integer);
    procedure UpgradeCommonDatabase(old_version : Integer);
    procedure EnsureForkSafeSchema;
    procedure ConvertDatabaseToUtf8mb4(const Db : String);
    function  Utf8mb3Tables(const Db : String) : TStringList;
    procedure PrepareMysqlConfigFile;
    procedure DeleteOldConfigFiles;
    procedure GetCurrentFreqFromMem(var freq : Double; var mode : String; var bandwidth : Integer; var info : String);
  public
    MainCon      : TSQLConnection;
    BandMapCon   : TSQLConnection;
    RbnMonCon    : TSQLConnection;
    //what the log says about spotted calls and entities, shared by the RBN
    //monitor and the band maps. Fetches go through qRbnMon
    RbnLogCache  : TRbnLogCache;
    LogUploadCon : TSQLConnection;
    dbDXC        : TSQLConnection;

    CallArray : TLotwCalls;  //under csLotwUsers
    IsFilter  : Boolean;
    IsSFilter : Boolean; //Search filter
    //search function uses filter function but user doesn't need to know about it
    //if he wants to use export, program use the same functions for filter enabled

    Ascening  : Boolean;

    Zip1  : TZipCode;
    Zip2  : TZipCode;
    Zip3  : TZipCode;

    UseQSOColor  : Boolean;
    QSOColor     : TColor;
    QSOColorDate : TDateTime;
    function  GetLogList : TDataSet;
    procedure UseSqliteFile(const FileName : String);
    function  FullBackupSettings : TFullBackupSettings;
    function  OpenLogNr : Integer;
    function  LogBackupName(nr : Integer) : String;
    function  FreeLogName(const Wanted : String) : String;
    function  RestoreLog(const WorkFile, NewName : String; Triggers : Boolean;
                         OnProgress : TCopyProgressEvent) : Integer;
    function  OpenLogIsEmpty : Boolean;
    procedure RestoreIntoOpenLog(nr : Integer; const WorkFile : String; Triggers : Boolean);
    function  BackupLog(nr : Integer; const DestFile : String; Compress : Boolean;
                        OnProgress : TCopyProgressEvent) : String;

    property DBName  : String read fDbName;
    //the open SQLite log file; '' on MySQL
    property SqliteFile : String read fSqliteFile;
    //--sqlite=<file>: that file is opened, cqrlog_login.cfg is left alone
    property SqliteFileFromCmdLine : Boolean read fSqliteFileFromCmdLine;
    //the log list the log grid shows: log_nr, log_name (qLogList on MySQL;
    //on SQLite the log files, numbered in the order they are listed)
    property LogList : TDataSet read GetLogList;
    property HomeDir : String read fHomeDir write fHomeDir; //~/.config/cqrlog
    property OrderBy : String read fOrderBy write fOrderBy;  //default value is qsodate,time_on
    property DataDir : String read fDataDir write fDataDir;
    property ShareDir   : String read fShareDir write fShareDir;
    property MembersDir : String read fMembersDir;
    property GlobalMembersDir : string read fGlobalMembersDir;
    property ZipCodeDir : String read fZipCodeDir;
    property UsrHomeDir : String read fUsrHomeDir;
    property DebugLevel : Integer read fDebugLevel write fDebugLevel;
    //^ 0 - nothing, 1 - SQL queries 2 - Transactions, etc.
    property VersionString : String read fVersionString write fVersionString;
    property HelpDir : String read fHelpDir write fHelpDir;

    property CWStopped   : Boolean read fCWStopped write fCWStopped;
    property SortType    : TSortType read fSortType write fSortType;

    property cDLLSSLName  : String read fDLLSSLName;
    property cDLLUtilName : String read fDLLUtilName;

    property LogName : String read fLogName write fLogName;

    property MySQLVersion : Currency read fMySQLVersion write fMySQLVersion;

    function  GetProfileText(nr : Integer) : String;
    function  GetNRFromProfile(text : String) : Integer;
    function  GetDefaultProfileText : String;
    function  QSLMgrFound(call,date : String; var qsl_via : String) : Boolean;
    function  GetWAZInfoIndex(waz,freq : String) : Integer;
    function  GetWAZInfoString(Index : Integer) : String;
    function  GetITUInfoIndex(itu,freq : String) : Integer;
    function  GetITUInfoString(Index : Integer) : String;
    function  GetIOTAInfoIndex(iota : String) : Integer;
    function  GetIOTAInfoString(Index : Integer) : String;
    function  GetIOTAName(iota : String) : String;
    function  GetIOTAForDXCC(call,pref : String;cmbIOTA : TComboBox; date : TDateTime) : Boolean;
    //OwnQ, when given, is a query on the caller's own connection: the
    //callbook update thread must not run the lookup on a main-thread cursor
    function  FindCounty1(qth,pfx : String; var StoreTo : String; OwnQ : TSQLQuery = nil) : String;
    function  FindCounty2(qth,pfx : String; var StoreTo : String; OwnQ : TSQLQuery = nil) : String;
    function  FindCounty3(qth,pfx : String; var StoreTo : String; OwnQ : TSQLQuery = nil) : String;
    function  GetMyLocFromProfile(profile : String) : String;
    function  SendQSL(call,mode,freq : String; adif : Word) : String;
    function  GetSCPCalls(call : String) : String;
    function  UsesLotw(call : String) : Boolean;
    function  OpenConnections(host,port,user,pass : String) : Boolean;
    function  OpenSqliteConnections(const FileName : String) : Boolean;
    function  SqliteLogDir : String;
    function  SqliteLogFileOf(nr : Integer) : String;
    procedure RefreshSqliteLogList(const Select : String);
    function  CreateSqliteLog(const NewName : String; CopyConfigFrom : Integer) : String;
    function  LogUploadSeedSql : TStringArray;
    procedure RenameSqliteLog(nr : Integer; const NewName : String);
    procedure DeleteSqliteLog(nr : Integer);
    function  LogExists(nr : Word) : Boolean;
    function  GetProperDBName(nr : Word) : String;
    function  GetQSOCount : Integer;
    procedure GetQSODistanceSum(var SumDist:int64;var LongestDist:integer;var MainLocCount:Integer);
    function  UseseQSL(call : String) : Boolean;
    function  QueryLocate(qry : TSQLQuery; Column : String; Value : Variant; DisableGrid : Boolean; exatly : Boolean = True) : Boolean;
    function  BandModFromFreq(freq : String;var mode,band : String) : Boolean;
    function  TriggersExistsOnCqrlog_main : Boolean;
    function  CallExistsInLog(callsign,band,mode,LastDate,LastTime : String) : Boolean;
    function  RbnMonDXCCInfo(adif : Word; band, mode : String; var index : integer) : String;
    function  RbnLastQso(const callsign,band,mode : String) : String;
    function  RbnMembership(const callsign, date : String) : String;
    function  ReopenConnection(con : TSQLConnection; const What : String) : Boolean;
    function  PingConnection(con : TSQLConnection; const What : String; out Reopened : Boolean) : Boolean;
    function  PingConnection(con : TSQLConnection; const What : String) : Boolean;
    function  ReconnectRbnMon : Boolean;
    function  ReconnectBandMap : Boolean;
    function  PingRbnMon : Boolean;
    function  GetNewLogNumber : Integer;
    function  NewDbConnection : TSQLConnection;
    procedure LoadDbBackend;
    procedure AskForBackend(ini : TIniFile);
    procedure FillFirstSqliteLog;
    procedure CreateOnlineLogTriggers(Con : TSQLConnection);

    procedure SaveQSO(date : TDateTime; time_on,time_off,call : String; freq : Currency;mode,rst_s,
                      rst_r, stn_name,qth,qsl_s,qsl_r,qsl_via,iota,pwr : String; itu,waz : Integer;
                      loc, my_loc,county,award,remarks : String; adif : Integer;
                      idcall,state,dok,cont : String; qso_dxcc : Boolean; profile : Integer;
                      nclub1,nclub2,nclub3,nclub4,nclub5, PropMode, Satellite : String;
                      RxFreq : Currency;srx : String;stx : String;srx_string : String;stx_string : String;
                      contestname : String; Op : String);

    procedure EditQSO(date : TDateTime; time_on,time_off,call : String; freq : Currency;mode,rst_s,
                      rst_r, stn_name,qth,qsl_s,qsl_r,qsl_via,iota,pwr : String; itu,waz : Integer;
                      loc, my_loc,county,award,remarks : String; adif : Word; idcall,state,dok,cont : String;
                      qso_dxcc : Boolean; profile : Integer; PropMode, Satellite : String;
                      RxFreq : Currency; idx : LongInt;srx : String;stx : String;srx_string : String;stx_string : String;
                      contestname : String; Op : String);
    procedure PrepareImport;
    procedure DoAfterImport;
    procedure InsertProfiles(cmbProfile : TComboBox; ShowAll : Boolean);
    procedure InsertProfiles(cmbProfile : TComboBox; ShowAll,loc,qth,rig : Boolean); overload;
    procedure RefreshMainDatabase(id : Integer = 0);
    procedure LoadClubsSettings;
    procedure SeedRbnSources;
    function  CachedDxccStatus(Adif : Word; const Band, Mode : String) : Integer;
    procedure LoadZipSettings;
    procedure CheckForDatabases;
    procedure CreateDatabase(nr : Word; log_name : String);
    procedure EditDatabaseName(nr : Word; log_name : String);
    procedure RefreshLogList(nr : Word = 0);
    procedure DeleteLogDatabase(nr : Word);
    procedure OpenDatabase(nr : Word);
    procedure OpenDatabaseUse;
    procedure LockThreadConnections;
    procedure UnlockThreadConnections;
    procedure EnsureSqliteIndexes;
    procedure EnsureSqliteViews;
    procedure SetUpgradeSqlMode(const Sql : String);
    procedure UseOpenLogAgain;
    procedure CheckSqliteLogVersion;
    procedure SaveConfigFile;
    procedure CloseDatabases;
    procedure TruncateTables(nr : Word);
    //writes Text as the config of log database Db, inserting the row when
    //the log has none (a log cleared before 3.3.1)
    procedure StoreConfigFile(const Db, Text : String);
    procedure LoadLoTWCalls;
    procedure LoadeQSLCalls;
    procedure LoadMasterSCP;
    procedure RepairTables(nr : Word);
    procedure CreateQSLTmpTable;
    procedure StartMysqldProcess;
    procedure RemoveeQSLUploadedFlag(id : Integer);
    procedure RemoveLoTWUploadedFlag(id : Integer);
    procedure StoreFreqMemories(grid : TStringGrid);
    procedure LoadFreqMemories(grid : TStringGrid);
    procedure GetPreviousFreqFromMem(var freq : Double; var mode : String; var bandwidth : Integer; var info : String);
    procedure GetNextFreqFromMem(var freq : Double; var mode : String; var bandwidth : Integer; var info : String);
    procedure OpenFreqMemories(mode : String);
    procedure SaveBandChanges(band : String; BandBegin, BandEnd, BandCW, BandRTTY, BandSSB, RXOffset, TXOffset : Currency);
    procedure GetRXTXOffset(Freq : Currency; var RXOffset,TXOffset : Currency);
    procedure LoadQSODateColorSettings;
    procedure PrepareEmptyLogUploadStatusTables(lQ : TSQLQuery;lTr : TSQLTransaction);
  end;

var
  dmData : TdmData;
  handle : THandle;
  reg    : TRegExpr;
  MemNR  : array of integer;

implementation

  {$R *.lfm}

uses dUtils, dDXCC, fMain, fImportProgress, fNewQSO, dDXCluster, uMyIni,
     fTRXControl, fRotControl, uVersion, dLogUpload, fDbError, fLogUploadStatus, dMembership, dSqlUserData, dSqlUpload, dSqlQsl, dSqlRef, dSqlStat, dSqlImpExp, dSqlQso, dSqlSchema, uDebugLog,
     uDbUtils, uInternalConnection, fDbSqlSel, uMySqlClient, uCtyVersion, uZipCode, uAdifTag, LazUTF8{$IFDEF UNIX}, BaseUnix{$ENDIF};

//for SQLite's upper(), see uSqliteConnection.SqliteUpperText
function Utf8Upper(const S : String) : String;
begin
  Result := UTF8UpperCase(S)
end;

procedure TdmData.CheckForDatabases;
var
  Exists : Boolean = False;
begin
  if trmQ.Active then
    trmQ.Rollback;
  //SQLite: every log file carries its own shared tables, the log list is
  //the log directory
  if DbBackend = dbSQLite then
  begin
    RefreshSqliteLogList(fSqliteFile);
    //a new installation: the first log, as CreateDatabase(1,'Log 001') below
    //the caller is an event: an exception left here was only the generic
    //"risk data corruption" dialog, without a word of where it came from
    if Length(fSqliteLogs) = 0 then
    try
      CreateSqliteLog('Log 001', 0)
    except
      on E : Exception do
      begin
        DbgLogException('DB', 'creating the first SQLite log', E);
        Application.MessageBox(PChar('The log could not be created: '+E.Message),'Error',mb_ok + mb_IconError)
      end
    end;
    exit
  end;
  mQ.SQL.Clear;
  mQ.SQL.Text := dmSqlSchema.SqlCommonDbExists;
  trmQ.StartTransaction;
  mQ.Open;
  if mQ.RecordCount > 0 then
    Exists := True;
  mQ.Close;
  trmQ.Rollback;
  if not Exists then
  begin
    trmQ.StartTransaction;
    if fDebugLevel>=1 then Writeln(scCommon.Script.Text);
    scCommon.ExecuteScript;
    trmQ.Commit;


    trmQ.StartTransaction;
    mQ.Close;
    mQ.SQL.Text := dmSqlSchema.SqlInsertVersion(cDB_COMN_VER);
    mQ.ExecSQL;
    trmQ.Commit;

    PrepareBandDatabase;
    PrepareDXClusterDatabase;

    CreateDatabase(1,'Log 001');

    //we must incialize dxcc tables, first
    with TfrmImportProgress.Create(self) do
    try
      lblComment.Caption := 'Importing DXCC data ...';
      Directory  := dmData.fHomeDir + 'ctyfiles' + PathDelim;
      ImportType := imptImportDXCCTables;
      ShowModal
    finally
      Free
    end;

    with TfrmImportProgress.Create(self) do
    try
      lblComment.Caption := 'Importing QSL data ...';
      Directory     := dmData.fHomeDir + 'ctyfiles' + PathDelim;
      FileName      := Directory+'qslmgr.csv';
      ImportType    := imptImportQSLMgrs;
      CloseAfImport := True;
      ShowModal
    finally
      Free
    end
  end;
  mQ.SQL.Clear;
  qLogList.Close;
  if trLogList.Active then
    trLogList.Rollback;
  qLogList.SQL.Text := dmSqlSchema.SqlLogList;
  trLogList.StartTransaction;
  qLogList.Open;
end;

procedure TdmData.CreateViews;
var
  i : Integer;
begin
  if trmQ.Active then trmQ.Rollback;
  trmQ.StartTransaction;
  mQ.SQL.Text := '';
  for i:=0 to scViews.Script.Count-1 do
  begin
    if Pos(';',scViews.Script.Strings[i]) = 0 then
      mQ.SQL.Add(scViews.Script.Strings[i])
    else begin
      mQ.SQL.Add(scViews.Script.Strings[i]);
      if fDebugLevel>=1 then Writeln(mQ.SQL.Text);
      mQ.ExecSQL;
      mQ.SQL.Text := ''
    end
  end;
  trmQ.Commit
end;

//MySQL: drops the views of the open log and creates them again from scViews
procedure TdmData.RebuildViews;
begin
  if TableExists('view_cqrlog_main_by_callsign') then
  begin
    trQ1.StartTransaction;
    Q1.SQL.Text := dmSqlSchema.SqlDropViewByCallsign;
    if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
    Q1.ExecSQL;
    trQ1.Commit
  end;

  if TableExists('view_cqrlog_main_by_qsodate') then
  begin
    trQ1.StartTransaction;
    Q1.SQL.Text := dmSqlSchema.SqlDropViewByQsodate;
    if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
    Q1.ExecSQL;
    trQ1.Commit
  end;

  if TableExists('view_cqrlog_main_by_qsodate_asc') then
  begin
    trQ1.StartTransaction;
    Q1.SQL.Text := dmSqlSchema.SqlDropViewByQsodateAsc;
    if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
    Q1.ExecSQL;
    trQ1.Commit
  end;

  CreateViews
end;

procedure TdmData.CreateDatabase(nr : Word; log_name : String);
var
  db : String;
  i  : Integer;
begin
  db := GetProperDBName(nr);

  mQ.Close;
  if trmQ.Active then
    trmQ.Rollback;

  mQ.SQL.Clear;
  mQ.SQL.Text := dmSqlSchema.SqlCreateLogDatabase(db);
//"if not exists is" because bug in TSQLScript caused that database was created but without
//any table, so if user try to create new database which already exists but it is not in the
//log list, database will be created and added to the log list

  trmQ.StartTransaction;
  if fDebugLevel>=1 then Writeln(mQ.SQL.Text);
  mQ.ExecSQL;
  trmQ.Commit;

  //a step can fail, e.g. on tables left there by an earlier failed creation;
  //MainCon must go back to the open log in any case
  try
    mQ.SQL.Text := dmSqlSchema.SqlUseDb(db);
    if fDebugLevel>=1 then Writeln(mQ.SQL.Text);
    trmQ.StartTransaction;
    mQ.ExecSQL;
    trmQ.Commit;

    trmQ.StartTransaction;
    mQ.SQL.Text := '';
    for i:=0 to scLog.Script.Count-1 do
    begin
      if Pos(';',scLog.Script.Strings[i]) = 0 then
        mQ.SQL.Add(scLog.Script.Strings[i])
      else begin
        mQ.SQL.Add(scLog.Script.Strings[i]);
        if fDebugLevel>=1 then Writeln(mQ.SQL.Text);
        mQ.ExecSQL;
        mQ.SQL.Text := ''
      end
    end;
    trmQ.Commit;

//^^ because of bug in  TSQLSript. For the firt time cretreates the database,
//second database - no effect. My workaround works. Semicolon is a delimitter.

    CreateViews;

    trmQ.StartTransaction;
    mQ.SQL.Text := dmSqlSchema.SqlInsertVersion(cDB_MAIN_VER);
    if fDebugLevel>=1 then Writeln(mQ.SQL.Text);
    mQ.ExecSQL;
    trmQ.Commit;

    mQ.SQL.Text := dmSqlSchema.SqlInsertLog(nr, log_name);
    trmQ.StartTransaction;
    if fDebugLevel>=1 then Writeln(mQ.SQL.Text);
    mQ.ExecSQL;
    trmQ.Commit;

    PrepareEmptyLogUploadStatusTables(mQ,trmQ);
  finally
    mQ.Close;
    if trmQ.Active then
      trmQ.Rollback;
    UseOpenLogAgain
  end;
  RefreshLogList(nr)
end;

function TdmData.OpenConnections(host,port,user,pass : String) : Boolean;
var
  sql : String;

  procedure CloseAll;
  begin
    if MainCon.Connected      then MainCon.Connected      := False;
    if dbDXC.Connected        then dbDXC.Connected        := False;
    if LogUploadCon.Connected then LogUploadCon.Connected := False;
    if RbnMonCon.Connected    then RbnMonCon.Connected    := False;
    if BandMapCon.Connected   then BandMapCon.Connected   := False;
  end;

  //sslParam holds one or more FPC mysql_option Params (newline-separated)
  procedure ApplyParams(const sslParam : String);

    procedure Setup(con : TSQLConnection);
    begin
      con.CharSet      := 'utf8mb4'; //utf8 is utf8mb3, emoji from callbooks need 4 bytes
      con.HostName     := host;
      con.Params.Text  := 'Port='+port+LineEnding+sslParam+MySqlPluginDirParam;
      con.UserName     := user;
      con.Password     := pass;
      con.DatabaseName := 'information_schema';
    end;

  begin
    Setup(MainCon);
    Setup(BandMapCon);
    Setup(RbnMonCon);
    Setup(dbDXC);
    Setup(LogUploadCon);
  end;

  procedure OpenAll;
  begin
    MainCon.Connected      := True;
    dbDXC.Connected        := True;
    LogUploadCon.Connected := True;
    BandMapCon.Connected   := True;
    RbnMonCon.Connected    := True;
  end;

begin
  Result := True;
  CloseAll;

  //TLS optional + no cert verify (connects to no-TLS servers, which is the
  //common case). If the server still mandates TLS it rejects with "secure
  //transport required" -> retry with TLS additionally enforced.
  ApplyParams(cDBSSLNoVerify);
  try
    OpenAll;
  except
    //Only an ESQLDatabaseError carries the server errno; anything else is fatal.
    on E : ESQLDatabaseError do
    begin
      if E.ErrorCode <> cErrSecureTransportRequired then
      begin
        Application.MessageBox(PChar('Error during connection to database: '+E.Message),
                               'Error',mb_ok + mb_IconError);
        Exit(False)
      end;
      if fDebugLevel >= 1 then
        Writeln('Server requires secure transport, retrying connection with TLS enabled');
      CloseAll;
      ApplyParams(cDBSSLNoVerify + LineEnding + cDBSSLForceTLS);
      try
        OpenAll
      except
        on E2 : Exception do
        begin
          Application.MessageBox(PChar('Error during connection to database: '+E2.Message),
                                 'Error',mb_ok + mb_IconError);
          Exit(False)
        end
      end
    end;
    on E : Exception do
    begin
      Application.MessageBox(PChar('Error during connection to database: '+E.Message),
                             'Error',mb_ok + mb_IconError);
      Exit(False)
    end
  end;

  //connections are open now (plaintext or TLS) - apply the session sql_mode
  try
    UseStandardEscaping;
    sql := cDBSessionSetupSql;
    MainCon.ExecuteDirect(sql);
    dbDXC.ExecuteDirect(sql);
    LogUploadCon.ExecuteDirect(sql);
    BandMapCon.ExecuteDirect(sql);
    RbnMonCon.ExecuteDirect(sql)
  except
    on E : Exception do
    begin
      Application.MessageBox(PChar('Error during connection to database: '+E.Message),
                             'Error',mb_ok + mb_IconError);
      Result := False
    end
  end
end;

//SQLite: all five connections open the same file; WAL lets the threads read
//while the main thread writes (measured in tools/sqlite-probe)
function TdmData.OpenSqliteConnections(const FileName : String) : Boolean;

  procedure OpenOne(con : TSQLConnection);
  begin
    if con.Connected then con.Connected := False;
    con.DatabaseName := FileName;
    con.Connected    := True
  end;

begin
  Result := True;
  Writeln('Opening SQLite log file ', FileName);
  if not FileExists(FileName) then
  begin
    Writeln('SQLite log file does not exist');
    Application.MessageBox(PChar('The log file does not exist:'+LineEnding+FileName),
                           'Error',mb_ok + mb_IconError);
    Exit(False)
  end;
  try
    OpenOne(MainCon);
    OpenOne(dbDXC);
    OpenOne(LogUploadCon);
    OpenOne(BandMapCon);
    OpenOne(RbnMonCon)
  except
    on E : Exception do
    begin
      Writeln('Error during opening the log file: ', E.ClassName, ': ', E.Message);
      Application.MessageBox(PChar('Error during opening the log file: '+E.Message),
                             'Error',mb_ok + mb_IconError);
      Result := False
    end
  end
end;

function TdmData.SqliteLogDir : String;
begin
  Result := fHomeDir + 'logs' + PathDelim
end;

function TdmData.SqliteLogFileOf(nr : Integer) : String;
var
  l : TSqliteLog;
begin
  Result := '';
  for l in fSqliteLogs do
    if l.Nr = nr then
      Exit(l.FileName)
end;

function TdmData.GetLogList : TDataSet;
begin
  if DbBackend = dbSQLite then
  begin
    if fSqliteLogList = nil then
      RefreshSqliteLogList(fSqliteFile);
    Result := fSqliteLogList
  end
  else
    Result := qLogList
end;

//The log files in the log directory, and the open file when it lives
//elsewhere (--sqlite). The row of Select is the current one.
procedure TdmData.RefreshSqliteLogList(const Select : String);
var
  i : Integer;
begin
  if fSqliteLogList = nil then
  begin
    fSqliteLogList := TBufDataset.Create(self);
    fSqliteLogList.FieldDefs.Add('log_nr', ftInteger);
    fSqliteLogList.FieldDefs.Add('log_name', ftString, 100);
    fSqliteLogList.FieldDefs.Add('log_file', ftString, 1024);
    fSqliteLogList.CreateDataset;
    fSqliteLogList.FieldByName('log_file').Visible := False;
    dsrLogList.DataSet := fSqliteLogList
  end;

  //a file without its own number gets one now and keeps it
  fSqliteLogs := ListSqliteLogs(SqliteLogDir, fSqliteFile, True);
  fSqliteLogList.DisableControls;
  try
    fSqliteLogList.First;
    while not fSqliteLogList.IsEmpty do
      fSqliteLogList.Delete;
    for i := 0 to High(fSqliteLogs) do
    begin
      fSqliteLogList.Append;
      fSqliteLogList.FieldByName('log_nr').AsInteger  := fSqliteLogs[i].Nr;
      fSqliteLogList.FieldByName('log_name').AsString := SqliteLogNameOf(fSqliteLogs[i].FileName);
      fSqliteLogList.FieldByName('log_file').AsString := fSqliteLogs[i].FileName;
      fSqliteLogList.Post
    end;
    fSqliteLogList.First;
    if Select <> '' then
      fSqliteLogList.Locate('log_file', ExpandFileName(Select), [])
  finally
    fSqliteLogList.EnableControls
  end;
  if fDebugLevel>=1 then
    Writeln('SQLite logs in ', SqliteLogDir, ': ', Length(fSqliteLogs))
end;

//SQLite counterpart of USE <log>: every connection moves to the log file.
//The threads that query on their own connections hold their locks meanwhile.
//The complete backup on exit (Preferences -> Exit & Auto backup). Until these
//keys were added an SQLite log file was saved with every ADIF backup, so they
//start from the ADIF ones; only on MySQL the backup has to be switched on.
function TdmData.FullBackupSettings : TFullBackupSettings;
begin
  Result.Enabled  := cqrini.ReadBool('Backup', 'FullEnable',
                       (DbBackend = dbSQLite) and cqrini.ReadBool('Backup', 'Enable', False));
  Result.Path     := dmUtils.NativePath(cqrini.ReadString('Backup', dmUtils.PlatformKey('FullPath'),
                       cqrini.ReadString('Backup', dmUtils.PlatformKey('Path'), fDataDir)));
  Result.Path1    := dmUtils.NativePath(cqrini.ReadString('Backup', dmUtils.PlatformKey('FullPath1'),
                       cqrini.ReadString('Backup', dmUtils.PlatformKey('Path1'), '')));
  Result.LastOnly := cqrini.ReadBool('Backup', 'FullLast', cqrini.ReadInteger('Backup', 'BackupType', 0) > 0);
  Result.Compress := cqrini.ReadBool('Backup', 'FullCompress', cqrini.ReadBool('Backup', 'Compress', True))
end;

function TdmData.OpenLogNr : Integer;
var
  l : TSqliteLog;
begin
  Result := 0;
  if DbBackend <> dbSQLite then
    Exit(StrToIntDef(Copy(fDBName, Length('cqrlog') + 1, 3), 0));
  for l in fSqliteLogs do
    if SameFileName(l.FileName, fSqliteFile) then
      Exit(l.Nr)
end;

//What a backup of log nr is called. MySQL logs may share a name, so the
//number goes first; an SQLite log's name is its file name
function TdmData.LogBackupName(nr : Integer) : String;
var
  Con : TInternalConnection;
begin
  if DbBackend = dbSQLite then
    Exit(SqliteLogNameOf(SqliteLogFileOf(nr)));
  Con := GetNewInternalConnection();
  try
    Con.T.StartTransaction;
    Con.Q.SQL.Text := 'SELECT log_name FROM cqrlog_common.log_list WHERE log_nr = ' + IntToStr(nr);
    Con.Q.Open;
    Result := Format('%.3d %s', [nr, Con.Q.Fields[0].AsString]);
    Con.Q.Close;
    Con.T.Rollback
  finally
    Con.Free
  end;
  Result := SqliteLogNameFrom(Result)
end;

//Wanted, or Wanted (2), Wanted (3) ... when there is a log called so
function TdmData.FreeLogName(const Wanted : String) : String;
var
  Con : TInternalConnection;
  i : Integer = 1;
  Taken : Boolean;
begin
  if DbBackend = dbSQLite then
    Exit(SqliteLogNameOf(FreeSqliteLogFile(SqliteLogDir, SqliteLogNameFrom(Wanted))));
  Con := GetNewInternalConnection();
  try
    repeat
      Result := Wanted;
      if i > 1 then
        Result := Result + ' (' + IntToStr(i) + ')';
      Con.T.StartTransaction;
      Con.Q.SQL.Text := 'SELECT count(*) FROM cqrlog_common.log_list WHERE log_name = ' + QuotedStr(Result);
      Con.Q.Open;
      Taken := Con.Q.Fields[0].AsInteger > 0;
      Con.Q.Close;
      Con.T.Rollback;
      Inc(i)
    until not Taken
  finally
    Con.Free
  end
end;

//in the database Con uses now
procedure TdmData.CreateOnlineLogTriggers(Con : TSQLConnection);
var
  Line, Sql : String;
begin
  Sql := '';
  for Line in scOnlineLogTriggers.Script do
  begin
    Sql := Sql + Line + LineEnding;
    if Pos(';', Line) > 0 then
    begin
      Con.ExecuteDirect(Sql);
      Sql := ''
    end
  end
end;

//Nothing the user made is in the open log, a backup may replace it
function TdmData.OpenLogIsEmpty : Boolean;
const
  cTables : array[0..3] of String = ('cqrlog_main', 'notes', 'long_note', 'profiles');
var
  Table : String;
begin
  Result := True;
  Q.Close;
  if trQ.Active then trQ.Rollback;
  trQ.StartTransaction;
  try
    for Table in cTables do
    begin
      Q.SQL.Text := 'SELECT count(*) FROM ' + Table;
      Q.Open;
      Result := Result and (Q.Fields[0].AsInteger = 0);
      Q.Close
    end
  finally
    Q.Close;
    trQ.Rollback
  end
end;

//Replaces the content of the open log nr with WorkFile (as for RestoreLog).
//Between CloseDatabases and OpenDatabase only: no query is open, and the
//settings of the old log are not saved over the restored ones. After an error
//the log is as it was.
procedure TdmData.RestoreIntoOpenLog(nr : Integer; const WorkFile : String; Triggers : Boolean);
var
  Con : TInternalConnection;
  HadTriggers : Boolean;

  procedure CloseOne(c : TSQLConnection);
  begin
    if c.Connected then c.Connected := False
  end;

begin
  if Assigned(frmLogUploadStatus) then
    frmLogUploadStatus.StopUploadAndWait;

  if DbBackend = dbSQLite then
  begin
    LockThreadConnections;
    try
      CloseOne(MainCon);
      CloseOne(dbDXC);
      CloseOne(LogUploadCon);
      CloseOne(BandMapCon);
      CloseOne(RbnMonCon);
      try
        ReplaceSqliteLogFile(WorkFile, fSqliteFile, SqliteLogNameOf(fSqliteFile), nr)
      finally
        OpenSqliteConnections(fSqliteFile);
        dmDXCluster.InvalidateBands
      end
    finally
      UnlockThreadConnections
    end;
    exit
  end;

  HadTriggers := TriggersExistsOnCqrlog_main;
  Con := GetNewInternalConnection();
  try
    //a value that does not fit is an error, not cut silently
    Con.SqlConnection.ExecuteDirect('SET SESSION sql_mode=CONCAT(@@sql_mode,' + QuotedStr(',STRICT_TRANS_TABLES') + ')');
    //DROP TRIGGER would wait for a year for somebody's open transaction
    Con.SqlConnection.ExecuteDirect('SET SESSION lock_wait_timeout=30');
    Con.SqlConnection.ExecuteDirect(dmSqlSchema.SqlUseDb(GetProperDBName(nr)));
    //they would write every restored QSO to the upload queue
    if HadTriggers then
    begin
      Con.SqlConnection.ExecuteDirect(dmSqlUpload.SqlDropTrigger('cqrlog_main_bd'));
      Con.SqlConnection.ExecuteDirect(dmSqlUpload.SqlDropTrigger('cqrlog_main_ai'));
      Con.SqlConnection.ExecuteDirect(dmSqlUpload.SqlDropTrigger('cqrlog_main_bu'))
    end;
    try
      RestoreLogTables(WorkFile, Con.SqlConnection, GetProperDBName(nr))
    except
      if HadTriggers then
        CreateOnlineLogTriggers(Con.SqlConnection);
      raise
    end;
    if Triggers then
      CreateOnlineLogTriggers(Con.SqlConnection)
  finally
    Con.Free
  end
end;

//Makes a new log from WorkFile (uLogRestore: unpacked, checked, of today's
//version) and returns its number. No existing log is touched; on MySQL the
//shared tables stay as they are, the other logs use them too
function TdmData.RestoreLog(const WorkFile, NewName : String; Triggers : Boolean;
                            OnProgress : TCopyProgressEvent) : Integer;
var
  Con : TInternalConnection;

  //a database not in the log list may be somebody's data
  function DatabaseExists(nr : Integer) : Boolean;
  begin
    Con.T.StartTransaction;
    Con.Q.SQL.Text := 'SELECT count(*) FROM information_schema.schemata WHERE schema_name = ' +
                      QuotedStr(GetProperDBName(nr));
    Con.Q.Open;
    Result := Con.Q.Fields[0].AsInteger > 0;
    Con.Q.Close;
    Con.T.Rollback
  end;

begin
  Result := GetNewLogNumber;
  if DbBackend = dbSQLite then
  begin
    ForceDirectories(SqliteLogDir);
    RestoreToSqliteFile(WorkFile, SqliteLogFileFor(SqliteLogDir, NewName), NewName, Result);
    RefreshLogList();
    exit
  end;

  Con := GetNewInternalConnection();
  try
    while LogExists(Result) or DatabaseExists(Result) do
      Inc(Result);
    if Result > 999 then
      raise Exception.Create('There is no free log number');
    try
      //a value that does not fit is an error, not cut silently
      Con.SqlConnection.ExecuteDirect('SET SESSION sql_mode=CONCAT(@@sql_mode,' + QuotedStr(',STRICT_TRANS_TABLES') + ')');
      CreateDatabase(Result, cUnfinishedLogName);
      Con.SqlConnection.ExecuteDirect(dmSqlSchema.SqlUseDb(GetProperDBName(Result)));
      RestoreLogTables(WorkFile, Con.SqlConnection, GetProperDBName(Result), OnProgress);
      if Triggers then
        CreateOnlineLogTriggers(Con.SqlConnection);
      EditDatabaseName(Result, NewName)
    except
      on E : Exception do
      begin
        //its locks would stop the DROP
        FreeAndNil(Con);
        try
          //made here, DatabaseExists said there was none
          DeleteLogDatabase(Result)
        except
          //no connection: the log stays in the list under cUnfinishedLogName
          on E2 : Exception do
            Writeln('[RestoreLog] ', E2.Message)
        end;
        raise Exception.Create(E.Message)
      end
    end
  finally
    Con.Free
  end
end;

//Writes the complete log nr to DestFile on a connection of its own. Returns
//what an SQLite log has no column for, '' when nothing is missing
function TdmData.BackupLog(nr : Integer; const DestFile : String; Compress : Boolean;
                           OnProgress : TCopyProgressEvent) : String;
var
  Con : TInternalConnection;
  Db : String;

  function IntOf(const Sql : String) : Integer;
  begin
    Con.T.StartTransaction;
    Con.Q.SQL.Text := Sql;
    Con.Q.Open;
    Result := Con.Q.Fields[0].AsInteger;
    Con.Q.Close;
    Con.T.Rollback
  end;

var
  MainVer, CommonVer : Integer;
  Triggers : Boolean;
begin
  Result := '';
  if DbBackend = dbSQLite then
  begin
    BackupSqliteLogFile(SqliteLogFileOf(nr), DestFile, Compress);
    exit
  end;

  Db := GetProperDBName(nr);
  Con := GetNewInternalConnection();
  try
    //the file has today's tables, so the data must have them too
    MainVer := IntOf('SELECT nr FROM ' + Db + '.db_version');
    CommonVer := IntOf('SELECT nr FROM cqrlog_common.db_version');
    if (MainVer <> cDB_MAIN_VER) or (CommonVer <> cDB_COMN_VER) then
      raise Exception.CreateFmt('The log has database version %d/%d, this CQRLOG needs %d/%d. ' +
                                'Open the log once to upgrade it, then back it up.',
                                [MainVer, CommonVer, cDB_MAIN_VER, cDB_COMN_VER]);
    Triggers := IntOf('SELECT count(*) FROM information_schema.triggers WHERE trigger_schema = ' +
                      QuotedStr(Db)) > 0;
    Result := BackupLogToFile(Con.SqlConnection, 'cqrlog_common', Db, nr, DestFile,
                              Triggers, Compress, OnProgress)
  finally
    Con.Free
  end
end;

//connections the cluster, RBN and band map threads query; every query holds
//its lock for the whole round trip. Always taken in this order
procedure TdmData.LockThreadConnections;
begin
  dmDXCluster.LockDatabase;
  EnterCriticalsection(csRbnMon);
  EnterCriticalsection(csPreviousQSO)
end;

procedure TdmData.UnlockThreadConnections;
begin
  LeaveCriticalsection(csPreviousQSO);
  LeaveCriticalsection(csRbnMon);
  dmDXCluster.UnlockDatabase
end;

procedure TdmData.UseSqliteFile(const FileName : String);
var
  ini : TIniFile;
begin
  if FileName = '' then
    raise Exception.Create('No SQLite log file to open');
  if SameFileName(FileName, fSqliteFile) and MainCon.Connected then
    exit;
  LockThreadConnections;
  try
    if not OpenSqliteConnections(FileName) then
      raise Exception.Create('Can not open the log file ' + FileName);
    dmDXCluster.InvalidateBands
  finally
    UnlockThreadConnections
  end;
  fSqliteFile := FileName;
  //TInternalConnection opens the same file
  UpdateConnectionInfoRecord('', '', '', '', FileName);
  if not fSqliteFileFromCmdLine then
  begin
    ini := TIniFile.Create(GetAppConfigDir(False)+'cqrlog_login.cfg');
    try
      ini.WriteString('Login','SqliteFile',FileName)
    finally
      ini.Free
    end
  end
end;

//the rows a new or cleared log starts its upload queue with: nothing to
//upload for any online log (PrepareEmptyLogUploadStatusTables on MySQL)
function TdmData.LogUploadSeedSql : TStringArray;
const
  C_LOGS : array[0..3] of String = (C_HAMQTH, C_CLUBLOG, C_HRDLOG, C_UDPLOG);
var
  i : Integer;
begin
  Result := nil;
  SetLength(Result, Length(C_LOGS) + 1);
  Result[0] := dmSqlUpload.SqlSeedLogChangesDone;
  for i := 0 to High(C_LOGS) do
    Result[i+1] := dmSqlUpload.SqlSeedUploadStatus(C_LOGS[i])
end;

//A new log file next to the others. The shared tables (bands, DX clusters,
//DXCC, ...) come from the open log, so the new log starts with what this one
//has, as a new MySQL log does with cqrlog_common. Returns the file.
function TdmData.CreateSqliteLog(const NewName : String; CopyConfigFrom : Integer) : String;
var
  Seed : TStringArray;
  ConfigFrom : String = '';
  SharedFrom : String;
begin
  Result := SqliteLogFileFor(SqliteLogDir, NewName);
  ForceDirectories(SqliteLogDir);

  //the config is read from the file, so the open log's has to be there first
  if CopyConfigFrom > 0 then
  begin
    ConfigFrom := SqliteLogFileOf(CopyConfigFrom);
    if SameFileName(ConfigFrom, fSqliteFile) and Assigned(cqrini) then
      SaveConfigFile
  end;

  Seed := LogUploadSeedSql;

  //no log open (a new installation): nothing to take the shared tables from
  if (fSqliteFile <> '') and FileExists(fSqliteFile) then
    SharedFrom := fSqliteFile
  else
    SharedFrom := '';
  if fDebugLevel>=1 then
    Writeln('Creating SQLite log ', Result, ' from ', SharedFrom, ', config from ', ConfigFrom);
  CreateSqliteLogFromFile(Result, NewName, GetNewLogNumber, SharedFrom, ConfigFrom,
                          cDB_MAIN_VER, cDB_COMN_VER, Seed);
  if SharedFrom = '' then
  begin
    UseSqliteFile(Result);
    FillFirstSqliteLog
  end;
  RefreshSqliteLogList(Result)
end;

//the shared tables of a log that had no other log to copy them from: what
//CheckForDatabases puts into a new cqrlog_common on MySQL
procedure TdmData.FillFirstSqliteLog;
begin
  PrepareBandDatabase;
  PrepareDXClusterDatabase;

  with TfrmImportProgress.Create(self) do
  try
    lblComment.Caption := 'Importing DXCC data ...';
    Directory  := dmData.fHomeDir + 'ctyfiles' + PathDelim;
    ImportType := imptImportDXCCTables;
    ShowModal
  finally
    Free
  end;

  with TfrmImportProgress.Create(self) do
  try
    lblComment.Caption := 'Importing QSL data ...';
    Directory     := dmData.fHomeDir + 'ctyfiles' + PathDelim;
    FileName      := Directory+'qslmgr.csv';
    ImportType    := imptImportQSLMgrs;
    CloseAfImport := True;
    ShowModal
  finally
    Free
  end
end;

procedure TdmData.RenameSqliteLog(nr : Integer; const NewName : String);
var
  OldFile, NewFile, OldPrefix, NewPrefix : String;
begin
  OldFile := SqliteLogFileOf(nr);
  NewFile := ExtractFilePath(OldFile) + NewName + cSqliteLogExt;
  if SameFileName(OldFile, NewFile) then
    exit;
  RenameSqliteLogFile(OldFile, NewFile, NewName);
  //the local settings follow the log
  OldPrefix := fHomeDir + 'sqlite-' + SqliteLogNameOf(OldFile) + '-';
  NewPrefix := fHomeDir + 'sqlite-' + NewName + '-';
  if FileExists(OldPrefix + 'local.cfg') then
    RenameFile(OldPrefix + 'local.cfg', NewPrefix + 'local.cfg');
  RefreshSqliteLogList(NewFile)
end;

procedure TdmData.DeleteSqliteLog(nr : Integer);
var
  f : String;
begin
  f := SqliteLogFileOf(nr);
  if fDebugLevel>=1 then
    Writeln('Deleting SQLite log ', f);
  DeleteSqliteLogFile(f);
  DeleteFile(fHomeDir + 'sqlite-' + SqliteLogNameOf(f) + '-local.cfg');
  RefreshSqliteLogList(fSqliteFile)
end;

function TdmData.LogExists(nr : Word) : Boolean;
begin
  if DbBackend = dbSQLite then
    Exit(SqliteLogFileOf(nr) <> '');
  if trmQ.Active then
    trmQ.Rollback;
  mQ.SQL.Text := dmSqlSchema.SqlLogExists(nr);
  trmQ.StartTransaction;
  mQ.Open;
  Result := mQ.RecordCount > 0;
  mQ.Close;
  trmQ.Rollback
end;

procedure TdmData.EditDatabaseName(nr : Word; log_name : String);
begin
  mQ.Close;
  if trmQ.Active then
    trmQ.Rollback;
  mQ.SQL.Text := dmSqlSchema.SqlRenameLog(log_name, nr);
  trmQ.StartTransaction;
  mQ.ExecSQL;
  trmQ.Commit;
  RefreshLogList(nr)
end;

procedure TdmData.RefreshLogList(nr : Word = 0);
begin
  if DbBackend = dbSQLite then
  begin
    if nr > 0 then
      RefreshSqliteLogList(SqliteLogFileOf(nr))
    else
      RefreshSqliteLogList(fSqliteFile);
    exit
  end;
  qLogList.Close;
  if trLogList.Active then
    trLogList.Rollback;
  qLogList.SQL.Text := dmSqlSchema.SqlLogList;
  trLogList.StartTransaction;
  qLogList.Open;
  if nr > 0 then
    qLogList.Locate('log_nr',nr,[])
end;

procedure TdmData.DeleteLogDatabase(nr : Word);
var
  db : String;
begin
  db := GetProperDBName(nr);

  mQ.Close;
  if trmQ.Active then
    trmQ.Rollback;
  mQ.SQL.Text := dmSqlSchema.SqlDropLogDatabase(db);
  trmQ.StartTransaction;
  mQ.ExecSQL;
  mQ.SQL.Text := dmSqlSchema.SqlDeleteLog(nr);
  mQ.ExecSQL;
  trmQ.Commit;
  RefreshLogList()
end;

function TdmData.GetProperDBName(nr : Word) : String;
begin
  if (nr < 10) then
    Result := '00'+IntToStr(nr)
  else if (nr < 100) then
    Result := '0'+IntToStr(nr)
  else
    Result := IntToStr(nr);
  Result := 'cqrlog'+Result
end;

//MySQL: every connection with a session of its own switches to the log
//CreateDatabase and TruncateTables switch MainCon to another log with USE;
//everything unqualified on MainCon (SaveQSO, the grid) would go there
procedure TdmData.UseOpenLogAgain;
begin
  if (DbBackend <> dbMySQL) or (fDBName = '') then
    exit;
  MainCon.ExecuteDirect(dmSqlSchema.SqlUseDb(fDBName));
  //ExecuteDirect leaves its transaction active
  if Assigned(MainCon.Transaction) and MainCon.Transaction.Active then
    MainCon.Transaction.Rollback
end;

procedure TdmData.OpenDatabaseUse;
begin
  if trQ.Active then
    trQ.Rollback;
  Q.SQL.Text := dmSqlSchema.SqlUseDb(fDBName);
  if fDebugLevel>=1 then Writeln(Q.SQL.Text);
  trQ.StartTransaction;
  Q.ExecSQL;
  trQ.Commit;

  //cluster threads may be inside a fetch on this connection right now
  dmDXCluster.LockDatabase;
  try
    if dmDXCluster.trQ.Active then
      dmDXCluster.trQ.Rollback;
    dmDXCluster.Q.Close;
    dmDXCluster.Q.SQL.Text := dmSqlSchema.SqlUseDb(fDBName);
    if fDebugLevel>=1 then Writeln(dmDXCluster.Q.SQL.Text);
    dmDXCluster.trQ.StartTransaction;
    dmDXCluster.Q.ExecSQL;
    dmDXCluster.trQ.Commit
  finally
    dmDXCluster.UnlockDatabase
  end;

  if dmLogUpload.trQ.Active then dmLogUpload.trQ.Rollback;
  dmLogUpload.Q.Close;
  dmLogUpload.Q.SQL.Text := dmSqlSchema.SqlUseDb(fDBName);
  if fDebugLevel>=1 then Writeln(dmLogUpload.Q.SQL.Text);
  dmLogUpload.Q.ExecSQL;
  dmLogUpload.trQ.Commit;

  dmDXCluster.InvalidateBands;

  //the band map thread may be inside a fetch on this query right now
  EnterCriticalsection(csPreviousQSO);
  try
    if trBandMapFil.Active then trBandMapFil.Rollback;
    qBandMapFil.Close;
    qBandMapFil.SQL.Text := dmSqlSchema.SqlUseDb(fDBName);
    if fDebugLevel>=1 then Writeln(qBandMapFil.SQL.Text);
    qBandMapFil.ExecSQL;
    trBandMapFil.Commit
  finally
    LeaveCriticalsection(csPreviousQSO)
  end;

  //the RBN worker may be inside a fetch on this query right now
  EnterCriticalsection(csRbnMon);
  try
    if trRbnMon.Active then trRbnMon.Rollback;
    qRbnMon.Close;
    qRbnMon.SQL.Text := dmSqlSchema.SqlUseDb(fDBName);
    if (fDebugLevel>=1) then Writeln(qRbnMon.SQL.Text);
    trRbnMon.StartTransaction;
    qRbnMon.ExecSQL;
    trRbnMon.Commit
  finally
    LeaveCriticalsection(csRbnMon)
  end;
end;

//An SQLite log file is created with the current schema. The upgrade steps
//are MySQL DDL; until SQLite has steps of its own, an older file is reported
//instead of being run through them.
procedure TdmData.CheckSqliteLogVersion;
var
  MainVer, CommonVer : Integer;
begin
  trQ.StartTransaction;
  try
    Q.SQL.Text := dmSqlSchema.SqlLogVersion;
    Q.Open;
    MainVer := Q.Fields[0].AsInteger;
    Q.Close;
    Q.SQL.Text := dmSqlSchema.SqlCommonVersion;
    Q.Open;
    CommonVer := Q.Fields[0].AsInteger;
    Q.Close
  finally
    Q.Close;
    trQ.Rollback
  end;
  if fDebugLevel>=1 then
    Writeln('SQLite log version ', MainVer, '/', CommonVer, ', program ', cDB_MAIN_VER, '/', cDB_COMN_VER);
  if (MainVer <> cDB_MAIN_VER) or (CommonVer <> cDB_COMN_VER) then
    Application.MessageBox(PChar(Format('The log file has database version %d/%d, this '+
      'CQRLOG expects %d/%d. Upgrading SQLite log files is not supported yet.',
      [MainVer, CommonVer, cDB_MAIN_VER, cDB_COMN_VER])),'Warning',mb_ok+mb_IconWarning)
end;

procedure TdmData.OpenDatabase(nr : Word);
var
  l : TStringList;
  IniPrefix : String;
begin
  //a running upload would send the rest of it to the new log (MySQL: USE on
  //its session; SQLite: its connection moves to another file)
  if Assigned(frmLogUploadStatus) then
    frmLogUploadStatus.StopUploadAndWait;

  //SQLite: the connections already sit on the log file, and `main` is how
  //SQLite qualifies its tables, so <log>.cqrlog_config works unchanged
  if DbBackend = dbSQLite then
  begin
    UseSqliteFile(SqliteLogFileOf(nr));
    fDBName := 'main';
    IniPrefix := 'sqlite-' + SqliteLogNameOf(fSqliteFile) + '-'
  end
  else begin
    fDBName := GetProperDBName(nr);
    IniPrefix := IntToStr(nr);
    OpenDatabaseUse
  end;

  //the old ini is dropped only once the new log answered; a log that fails
  //above (missing database, ...) used to leave cqrini nil and every later
  //open, even of a healthy log, ended in an access violation
  Q.SQL.Text := dmSqlSchema.SqlConfig;
  trQ.StartTransaction;
  l := TStringList.Create;
  try
    Q.Open;
    l.Text := Q.Fields[1].AsString;
    Q.Close;
    trQ.Rollback;

    //SQLite logs have no lasting number; the log name keeps their local
    //settings apart from each other and from MySQL log 1's
    if Assigned(cqrini) then
      cqrini.SwitchTo(fHomeDir+IniPrefix+'cqrlog.cfg',fHomeDir+IniPrefix+'local.cfg',l)
    else begin
      l.SaveToFile(fHomeDir+IniPrefix+'cqrlog.cfg');
      cqrini := TMyIni.Create(fHomeDir+IniPrefix+'cqrlog.cfg',fHomeDir+IniPrefix+'local.cfg');
      cqrini.LoadLocalSectionsList
    end
  finally
    Q.Close;
    if trQ.Active then trQ.Rollback;
    l.Free
  end;

  dmSqlRef.RebuildDxccId(fDBName);

  fUtf8mb4Announced := False;
  if DbBackend = dbSQLite then
    begin
    CheckSqliteLogVersion;
    EnsureSqliteIndexes;
    EnsureSqliteViews
    end
  else begin
    //old logs have zero dates; MySQL 5.7 and newer refused to rebuild their
    //tables because of them (MariaDB does not)
    SetUpgradeSqlMode(cAllowZeroDatesSql);
    try
    trQ.StartTransaction;
    try
      Q.SQL.Text := dmSqlSchema.SqlLogVersion;
      Q.Open;
      UpgradeMainDatabase(Q.Fields[0].AsInteger)
    finally
      Q.Close();
      trQ.Rollback
    end;

    trQ.StartTransaction;
    try
      Q.SQL.Text := dmSqlSchema.SqlCommonVersion;
      Q.Open;
      UpgradeCommonDatabase(Q.Fields[0].AsInteger)
    finally
      Q.Close();
      trQ.Rollback
    end;
    EnsureForkSafeSchema
    finally
      SetUpgradeSqlMode(cRestoreSqlModeSql)
    end
  end;
  dmUtils.TimeOffset     := cqrini.ReadFloat('Program','offset',0);
  //the offset compensated a wrong shadow (about -1.25 h); with the shadow
  //computed right an old value would move it off, so it is cleared once
  if not cqrini.ReadBool('Program','GraylineOffsetCleared',False) then
  begin
    cqrini.WriteFloat('Program','GraylineOffset',0);
    cqrini.WriteBool('Program','GraylineOffsetCleared',True)
  end;
  dmUtils.GrayLineOffset := cqrini.ReadFloat('Program','GraylineOffset',0);
  dmUtils.SysUTC         := cqrini.ReadBool('Program','SysUTC',True);

  //qCQRLOG.SQL.Text := GetMainSQL;
  //qCQRLOG.Open;
  fSortType := stDate;

  //dxcc_ref is the one part of the DXCC engine that comes from the database.
  //dmDXCC reads it on MainCon and hands it to the shared DxccService; the
  //file-backed tables are already loaded by then (dmDXCC.DataModuleCreate).
  //dmDXCluster used to repeat both of these on dbDXC.
  dmDXCC.LoadDXCCRefArray;

  dmUtils.LoadBandsSettings;

  frmTRXControl.cmbRig.ItemIndex:=cqrini.ReadInteger('TRX', dmUtils.PlatformKey('RigInUse'), 1);
  frmTRXControl.cmbRigCloseUp(nil);
  frmTRXControl.InitializeRigAtStart;
  frmRotControl.rbRotor1.Checked:= cqrini.ReadBool('ROT',dmUtils.PlatformKey('Use1'),True);
  frmRotControl.rbRotor2.Checked:= not(cqrini.ReadBool('ROT',dmUtils.PlatformKey('Use1'),True));
  frmRotControl.InicializeRot;

  OpenFreqMemories('');

  LoadClubsSettings;
  SeedRbnSources;
  RbnLogCache.InvalidateAll;
  LoadZipSettings;

  dmLogUpload.RestoreOnlineLogTriggers;

  LoadQSODateColorSettings
end;

procedure TdmData.SaveConfigFile;
var
  l   : TStringList;
begin
  if trQ.Active then
    trQ.Rollback;
  Q.Close;
  cqrini.SaveToDisk;
  l := TStringList.Create;
  try
    l.LoadFromFile(cqrini.IniFileName);
    StoreConfigFile(fDBName, l.Text)
  finally
    l.Free
  end;
  if fDebugLevel>=1 then Writeln('Saving ini file to database')
end;

procedure TdmData.StoreConfigFile(const Db, Text : String);
var
  ins : Boolean;
begin
  Q.Close;
  if trQ.Active then
    trQ.Rollback;
  trQ.StartTransaction;
  try
    Q.SQL.Text := dmSqlSchema.SqlConfigCount(Db);
    Q.Open;
    ins := Q.Fields[0].AsInteger = 0;
    Q.Close;
    if ins then
      Q.SQL.Text := dmSqlSchema.SqlInsertConfig(Db)
    else
      Q.SQL.Text := dmSqlSchema.SqlUpdateConfig(Db);
    Q.Prepare;
    Q.Params[0].AsString := Text;
    Q.ExecSQL;
    trQ.Commit
  except
    Q.Close;
    if trQ.Active then
      trQ.Rollback;
    raise
  end;
  Q.Close
end;

procedure TdmData.CloseDatabases;
var
  i : Integer;
begin
  SaveConfigFile;
  LockThreadConnections;
  try
  for i := 0 to ComponentCount-1 do
  begin
    if (Components[i] is TSQLQuery) then
    begin
      if (Components[i] as TSQLQuery).Name <> 'qLogList' then
        (Components[i] as TSQLQuery).Close
    end;
    if (Components[i] is TSQLTransaction) then
    begin
      if (Components[i] as TSQLTransaction).Name <> 'trLogList' then
        (Components[i] as TSQLTransaction).Rollback
    end
  end;
  for i := 0 to dmDXCluster.ComponentCount-1 do
  begin
    if (dmDXCluster.Components[i] is TSQLQuery) then
    begin
      (dmDXCluster.Components[i] as TSQLQuery).Close
    end;
    if (dmDXCluster.Components[i] is TSQLTransaction) then
    begin
      (dmDXCluster.Components[i] as TSQLTransaction).Rollback
    end
  end
  finally
    UnlockThreadConnections
  end
end;

procedure TdmData.DeleteMySQLPidFile;
var
  res       : Byte;
  SearchRec : TSearchRec;
begin
  res := FindFirst(fHomeDir+'database/' + '*.pid', faAnyFile, SearchRec);
  while Res = 0 do
  begin
    if FileExists(fHomeDir+'database/' + SearchRec.Name) then
      DeleteFileUTF8(fHomeDir+'database/' + SearchRec.Name);
    Res := FindNext(SearchRec)
  end;
  FindClose(SearchRec)
end;

//True while Pid is a running mysqld/mariadbd
function IsMySqlServerPid(const Pid : String) : Boolean;
var
  Output : String = '';
begin
  Result := False;
  if StrToIntDef(Pid, 0) <= 0 then
    exit;
  {$IFDEF UNIX}
  if RunCommand('ps', ['-p', Pid, '-o', 'comm='], Output, [poNoConsole]) then
  begin
    Output := LowerCase(Output);
    Result := (Pos('mysqld', Output) > 0) or (Pos('mariadbd', Output) > 0)
  end
  {$ENDIF}
end;

procedure TdmData.KillMySQL(const OnStart : Boolean = True);
var
  i         : Integer;
  res       : Byte;
  SearchRec : TSearchRec;
  f         : TextFile;
  pid       : String = '';
  pidfile   : String = '';
  p         : TProcess;
begin
  res := FindFirst(fDataDir + '*.pid', faAnyFile, SearchRec);
  while Res = 0 do
  begin
    if fDebugLevel>=1 then Writeln(fDataDir + SearchRec.Name);
    if FileExists(fDataDir + SearchRec.Name) then
    begin
      pidfile := fDataDir + SearchRec.Name;
      AssignFile(f,pidfile);
      Reset(f);
      ReadLn(f,pid); //get process id from <computer-name.pid>
      pid := Trim(pid);
      CloseFile(f);
      break
    end;
    Res := FindNext(SearchRec)
  end;
  FindClose(SearchRec);

  if pid = '' then
    exit;

  //a pid file left by a crash can name a process that reused the number:
  //kill only a MySQL/MariaDB server, otherwise just forget the stale file
  if IsMySqlServerPid(pid) then
  begin
    p := TProcess.Create(nil);
    try
      p.Executable := 'kill';
      p.Parameters.Add(pid);
      if (dmData.DebugLevel>=1) or (fDebugLevel>=1) then Writeln('p.Executable: ',p.Executable,' Parameters: ',p.Parameters.Text);
      p.Execute;
      if OnStart then
      begin
        //up to the 3 s it always waited, but no longer than the server needs
        for i := 1 to 30 do
        begin
          if not IsMySqlServerPid(pid) then
            break;
          Sleep(100)
        end
      end
    finally
      p.Free
    end
  end
  else if fDebugLevel>=1 then
    Writeln('Stale pid file, process ', pid, ' is not a MySQL server');
  DeleteFileUTF8(pidfile);
  DeleteFileUTF8(fDataDir+'sock')
end;

procedure TdmData.PrepareDirectories;
begin
  //creting directory in $HOME/.config
  chdir(ExtractFilePath(ParamStr(0)));

  fShareDir := ExpandFileNameUTF8('..'+PathDelim+'share'+PathDelim+'cqrlog'+
               PathDelim);
  //a build started from the source tree (src/cqrlog, or the app bundle in src
  //whose executable resolves to it) has the data in the repository root
  if (not DirectoryExistsUTF8(fShareDir)) and
     DirectoryExistsUTF8(ExpandFileNameUTF8('..'+PathDelim+'images')) then
    fShareDir := IncludeTrailingPathDelimiter(ExpandFileNameUTF8('..'));

  if not DirectoryExistsUTF8(fHomeDir) then
    CreateDirUTF8(fHomeDir);

  if not DirectoryExistsUTF8(fHomeDir+'database') then
    CreateDir(fHomeDir+'database');

  if not DirectoryExistsUTF8(fHomeDir+'members') then
    CreateDirUTF8(fHomeDir+'members');
  fMembersDir := fHomeDir+'members'+PathDelim;
  fGlobalMembersDir := fShareDir+'members'+PathDelim;

  if DirectoryExistsUTF8(fHomeDir+'zipcodes') then
    fZipCodeDir := fHomeDir+'zipcodes'+PathDelim
  else
    fZipCodeDir := fShareDir+'zipcodes'+PathDelim;

  if not DirectoryExistsUTF8(fHomeDir+'images') then
    CreateDirUTF8(fHomeDir+'images');

  fHelpDir := fShareDir+'help'+PathDelim;

  if not DirectoryExistsUTF8(fHomeDir + 'lotw') then
    CreateDirUTF8(fHomeDir + 'lotw');
  if not DirectoryExistsUTF8(fHomeDir + 'eQSL') then
    CreateDirUTF8(fHomeDir + 'eQSL');
  if not DirectoryExistsUTF8(fHomeDir + 'call_data') then
    CreateDirUTF8(fHomeDir + 'call_data');
  if not DirectoryExistsUTF8(fHomeDir+'dxcc_data') then
    CreateDirUTF8(fHomeDir+'dxcc_data');
  if not DirectoryExistsUTF8(fHomeDir+'ctyfiles') then
    CreateDirUTF8(fHomeDir+'ctyfiles');
  if not DirectoryExistsUTF8(fHomeDir+'xplanet') then
    CreateDirUTF8(fHomeDir+'xplanet');
  if not DirectoryExistsUTF8(fHomeDir+'voice_keyer') then
    CreateDirUTF8(fHomeDir+'voice_keyer');
  if not DirectoryExistsUTF8(fHomeDir+'dok_data') then
    CreateDirUTF8(fHomeDir+'dok_data')
end;

procedure TdmData.PrepareCtyData;
var
  s,d : String;
begin
  s := fShareDir+'ctyfiles'+PathDelim;
  d := fHomeDir+'ctyfiles'+PathDelim;

  if not FileExistsUTF8(fHomeDir+'ctyfiles'+PathDelim+'AreaOK1RR.tbl') then
  begin
    if fDebugLevel>=1 then
    begin
      Writeln('');
      Writeln('Ctyfiles dir: ',ExpandFileNameUTF8(s));
      Writeln('Local ctyfiles dir: ',d)
    end;

    CopyFile(s+'AreaOK1RR.tbl',d+'AreaOK1RR.tbl',True);
    CopyFile(s+'CallResolution.tbl',d+'CallResolution.tbl',True);
    CopyFile(s+'Country.tab',d+'Country.tab',True);
    CopyFile(s+'CountryDel.tab',d+'CountryDel.tab',True);
    CopyFile(s+'Ambiguous.tbl',d+'Ambiguous.tbl',True);
    CopyFile(s+'Exceptions.tab',d+'Exceptions.tab',True);
    CopyFile(s+'iota.tbl',d+'iota.tbl',True);
    CopyFile(s+'qslmgr.csv',d+'qslmgr.csv',True);
    CopyFile(s+CTY_VERSION_FILE,d+CTY_VERSION_FILE,True)
  end;

  //us states
  if not FileExistsUTF8(d+'us_states.tab') then
    CopyFile(s+'us_states.tab',d+'us_states.tab');

  if not FileExistsUTF8(fHomeDir+'lotw1.txt') then
    CopyFile(s+'lotw1.txt',fHomeDir+'lotw1.txt',True);
  if not FileExistsUTF8(fHomeDir+'eqsl.txt') then
    CopyFile(s+'eqsl.txt',fHomeDir+'eqsl.txt',True);
  if not FileExistsUTF8(fHomeDir+'MASTER.SCP') then
    CopyFile(s+'MASTER.SCP',fHomeDir+'MASTER.SCP',True);

  if not FileExistsUTF8(fHomeDir+'sat_name.tab') then
    CopyFile(s+'sat_name.tab', fHomeDir+'sat_name.tab');
  if not FileExistsUTF8(fHomeDir+'prop_mode.tab') then
    CopyFile(s+'prop_mode.tab', fHomeDir+'prop_mode.tab')
end;

procedure TdmData.PrepareDXCCData;
var
  l,ll : TStringList;
begin
  if FileExistsUTF8(fHomeDir+'dxcc_data'+PathDelim+'country.tab') then
    exit;
  l  := TStringList.Create;
  ll := TStringList.Create;
  try
    l.Clear;
    ll.Clear;
    ll.LoadFromFile(fHomeDir+'ctyfiles'+PathDelim+'Country.tab');
    l.AddStrings(ll);
    ll.LoadFromFile(fHomeDir+'ctyfiles'+PathDelim+'CallResolution.tbl');
    l.AddStrings(ll);
    ll.LoadFromFile(fHomeDir+'ctyfiles'+PathDelim+'AreaOK1RR.tbl');
    l.AddStrings(ll);
    l.SaveToFile(fHomeDir+'dxcc_data'+PathDelim+'country.tab');
    CopyFile(fHomeDir+'ctyfiles'+PathDelim+'CountryDel.tab',
             fHomeDir+'dxcc_data'+PathDelim+'country_del.tab');
    CopyFile(fHomeDir+'ctyfiles'+PathDelim+'Exceptions.tab',
             fHomeDir+'dxcc_data'+PathDelim+'exceptions.tab');
    CopyFile(fHomeDir+'ctyfiles'+PathDelim+'Ambiguous.tbl',
             fHomeDir+'dxcc_data'+PathDelim+'ambiguous.tab')
  finally
    l.Free;
    ll.Free
  end
end;

procedure TdmData.PrepareXplanetDir;
var
  s,d : String;
begin
  s := fShareDir+'xplanet'+PathDelim;
  d := fHomeDir+'xplanet'+PathDelim;
  if not FileExistsUTF8(d+'geoconfig') then
    CopyFile(s+'geoconfig',d+'geoconfig')
end;

procedure TdmData.PrepareVoice_keyerDir;
var
  s,d : String;
begin
  s := fShareDir+'voice_keyer'+PathDelim;
  d := fHomeDir+'voice_keyer'+PathDelim;
  if not FileExistsUTF8(d+'voice_keyer.sh') then
    CopyFile(s+'voice_keyer.sh',d+'voice_keyer.sh')
end;

function TdmData.FindLib(const Path,LibName : String) : String;
var
  l : TStringList;
begin
  l:= FindAllFiles(Path, LibName, False);
  if (l.Count=0) then
  begin
    Result := ''
  end
  else begin
    Result := l.Strings[0]
  end;
  {
  res := FindFirst(Path + LibName, faAnyFile, SearchRec);
  try
    while Res = 0 do
    begin
      Writeln(Path + SearchRec.Name);
      if FileExistsUTF8(Path + SearchRec.Name) then
      begin
        Result := (Path + SearchRec.Name);
        Break
      end;
      Res := FindNext(SearchRec)
    end
  finally
    FindClose(SearchRec)
  end
 end; }
end;

//one line about the system for the debug output
function OperatingSystemInfo : String;
{$IFDEF UNIX}
var
  f : TextFile;
  u : UtsName;
{$ENDIF}
begin
  {$IFDEF WINDOWS}
  Result := Trim(Format('Windows %d.%d build %d %s',
                        [Win32MajorVersion, Win32MinorVersion, Win32BuildNumber, Win32CSDVersion]))
  {$ELSE}
  Result := '';
  if FileExists('/proc/version') then
  try
    AssignFile(f, '/proc/version');
    Reset(f);
    try
      ReadLn(f, Result)
    finally
      CloseFile(f)
    end
  except
    Result := ''
  end;
  if (Result = '') and (fpUname(u) = 0) then
    Result := u.Sysname + ' ' + u.Release + ' ' + u.Version + ' ' + u.Machine
  {$ENDIF}
end;

procedure TdmData.DataModuleCreate(Sender: TObject);
var
  lib    : String;
  i      : Integer;
  c      : TConnectionName;
  MySQLVer : String;
  param    : String;

begin
  InitCriticalSection(csPreviousQSO);
  InitCriticalSection(csRbnMon);
  SqliteUpperText := @Utf8Upper;
  InitCriticalSection(csEQSLUsers);
  InitCriticalSection(csLotwUsers);
  cqrini       := nil;
  IsSFilter    := False;
  fDLLSSLName  := '';
  fDLLUtilName := '';

  fDebugLevel := GetDebugLevel;

  Writeln('');
  Writeln('Cqrlog Ver:',cVERSION,' Date:',cBUILD_DATE);
  Writeln('**** DEBUG LEVEL ',fDebugLevel,' ****');
  if fDebugLevel=0 then
   Begin
    Writeln('**** CHANGE WITH --debug=NR PARAMETER ****');
    Writeln('*** Parameter -h or --help for details ***');
   end;
  Writeln('');

  Writeln('OS: ', OperatingSystemInfo);

  if fDebugLevel>0 then
  begin
    //the files actually loaded (ssl_openssl loads them at start), not the
    //first names tried: Windows and Linux try several versions
    Writeln('SSL libraries:');
    if InitSSLInterface then
    begin
      Writeln('   ',SSLLibFile);
      Writeln('   ',SSLUtilFile)
    end
    else
      Writeln('   none loaded, HTTPS will not work')
  end;

  {$IFDEF DARWIN}
  begin
    lib := '';
    if FileExists(ExtractFilePath(ParamStr(0)) + '../Frameworks/libmariadb.3.dylib') then
      lib := ExtractFilePath(ParamStr(0)) + '../Frameworks/libmariadb.3.dylib'
    else if FileExists('/opt/homebrew/lib/libmysqlclient.dylib') then
      lib := '/opt/homebrew/lib/libmysqlclient.dylib'
    else if FileExists('/usr/local/lib/libmysqlclient.dylib') then
      lib := '/usr/local/lib/libmysqlclient.dylib';
    if lib <> '' then
    begin
      try
        InitialiseMysql(lib);
        Writeln('MySQL library loaded from: ', lib);
      except
        on E: Exception do
          Writeln('Note: Could not preload MySQL library from ', lib, ': ', E.Message);
      end;
    end;
  end;
  {$ENDIF}
  {$IFDEF WINDOWS}
  //the MariaDB client from the installer; only an external server is asked
  //for, the program never starts one on Windows
  try
    lib := LoadBundledMySqlClient;
    if lib <> '' then
      Writeln('MySQL library loaded from: ', lib)
  except
    on E: Exception do
      Writeln('Note: could not load the bundled MySQL library: ', E.Message)
  end;
  {$ENDIF}

  CreateDBConnections;

  MainCon.KeepConnection := True;
  MainCon.Transaction := trmQ;
  //transactions first: SetDatabase of a query whose transaction is not on
  //MainCon yet replaces it by MainCon.Transaction, so a query declared in
  //dData.lfm before its transaction (qLogList, Q2, CQ, ...) ran on trmQ and
  //every trmQ commit or rollback (CreateViews on each upgrade) closed it
  for i:=0 to ComponentCount-1 do
    if Components[i] is TSQLTransaction then
      (Components[i] as TSQLTransaction).DataBase := MainCon;
  for i:=0 to ComponentCount-1 do
    if Components[i] is TSQLQuery then
      (Components[i] as TSQLQuery).DataBase := MainCon;

  //the dSql* modules run on their own cursors and are not our components,
  //so the loop above does not reach them
  dmSqlUserData.AttachTo(MainCon);
  dmSqlStat.AttachTo(MainCon);
  dmSqlImpExp.AttachTo(MainCon);
  dmSqlQsl.AttachTo(MainCon);
  dmSqlRef.AttachTo(MainCon);
  dmSqlQso.AttachTo(MainCon);

  //special connection for band map thread
  BandMapCon.Transaction    := trBandMapFil;
  qBandMapFil.Transaction   := trBandMapFil;
  qBandMapFil.DataBase      := BandMapCon;
  trBandMapFil.DataBase     := BandMapCon;

  RbnMonCon.Transaction    := trRbnMon;
  qRbnMon.Transaction      := trRbnMon;
  qRbnMon.DataBase         := RbnMonCon;
  trRbnMon.DataBase        := RbnMonCon;

  FormatSettings.ShortDateFormat := 'yyyy-mm-dd';

  reg := TRegExpr.Create;
  fVersionString := cVERSION;
  fOrderBy := 'qsodate,time_on';

  fHomeDir    := GetAppConfigDir(False);
  fDataDir    := fHomeDir + 'database' + PathDelim;
  fUsrHomeDir := GetUserDir;

  PrepareDirectories;
  PrepareCtyData;
  PrepareDXCCData;
  PrepareXplanetDir;
  PrepareVoice_keyerDir;
  LoadLoTWCalls;
  LoadeQSLCalls;
  fScpIndex := TScpIndex.Create;
  LoadMasterSCP;

  cqrini := TMyIni.Create(fHomeDir+'cqrlog.cfg',fHomeDir+'local.cfg');

  //Mysql still may be running, so we must close it first
  KillMySQL;

  if fDebugLevel>=1 then
  begin
    Writeln('*');
    Writeln('User home directory:    ',fUsrHomeDir);
    Writeln('Program home directory: ',fHomeDir);
    Writeln('Data directory:         ',fDataDir);
    Writeln('Memebers directory:     ',fMembersDir);
    Writeln('ZIP code directory:     ',fZipCodeDir);
    Writeln('Binary dir:             ',ExtractFilePath(Paramstr(0)));
    Writeln('Share dir:              ',fShareDir);
    Writeln('*')
  end;

  tmrDBPing.Interval := CDB_PING_INT*1000;
  tmrDBPing.Enabled  := True;
end;

procedure TdmData.DataModuleDestroy(Sender: TObject);
begin
  DeleteOldConfigFiles;
  if dmData.DebugLevel>=1 then Writeln('Closing dData');
  qCQRLOG.Close;
  reg.Free;
  DeleteFile(dmData.HomeDir + 'xplanet'+PathDelim+'marker');
  BandMapCon.Connected := False;
  MainCon.Connected := False;
  DoneCriticalsection(csPreviousQSO);
  DoneCriticalsection(csRbnMon);
  FreeAndNil(fEQSLUsers);
  DoneCriticalsection(csEQSLUsers);
  DoneCriticalsection(csLotwUsers);
  FreeAndNil(RbnLogCache);
  FreeAndNil(fScpIndex);
  KillMySQL(False)
end;

procedure TdmData.Q1BeforeOpen(DataSet: TDataSet);
begin
  if fDebugLevel >=1 then Writeln(Q1.SQL.Text)
end;

procedure TdmData.Q2BeforeOpen(DataSet: TDataSet);
begin
   if fDebugLevel >=1 then Writeln(Q2.SQL.Text)
end;


procedure TdmData.QBeforeOpen(DataSet: TDataSet);
begin
  if fDebugLevel >=1 then Writeln(Q.SQL.Text)
end;

procedure TdmData.mQBeforeOpen(DataSet: TDataSet);
begin
  if fDebugLevel>=1 then Writeln(mQ.SQL.Text)
end;

procedure TdmData.qCQRLOGBeforeOpen(DataSet: TDataSet);
begin
  if fDebugLevel>=1 then Writeln(qCQRLOG.SQL.Text)
end;

procedure TdmData.qLogListBeforeOpen(DataSet: TDataSet);
begin
  if fDebugLevel>=1 then Writeln(qLogList.SQL.Text)
end;

procedure TdmData.W1BeforeOpen(DataSet: TDataSet);
begin
   if fDebugLevel >=1 then Writeln(W1.SQL.Text)
end;
procedure TdmData.WBeforeOpen(DataSet: TDataSet);
begin
   if fDebugLevel >=1 then Writeln(W.SQL.Text)
end;

procedure TdmData.scLogException(Sender: TObject; Statement: TStrings;
  TheException: Exception; var Continue: boolean);
begin
  {
  Writeln('Statement:',Statement.Text);
  Writeln('Exception:',TheException.Message);
  Continue := False
  }
end;

procedure TdmData.scViewsException(Sender: TObject; Statement: TStrings;
  TheException: Exception; var Continue: boolean);
begin
  {
  Writeln('Statement:',Statement.Text);
  Writeln('Exception:',TheException.Message);
  Continue := False
  }
end;

//Every cDB_PING_INT s. After a network drop to the server every connection is
//dead and the user learns it from the next Save QSO. The ping finds them and
//reopens them first. Connections shared with a worker thread are pinged under
//that thread's lock, by the module owning it
procedure TdmData.tmrDBPingTimer(Sender: TObject);
var
  reopened : Boolean;
begin
  if fDBName = '' then    //no log open yet
    exit;
  try
    if not PingConnection(MainCon,'MainCon',reopened) then
      exit;
    if reopened then
    begin
      //ReopenConnection closed every dataset on MainCon, the log grid included;
      //show the first page again, as Cancel filter does
      if Assigned(frmMain) and frmMain.Visible then
        frmMain.acCancelFilter.Execute
    end;
    //the band map thread runs CallExistsInLog on it under csPreviousQSO
    EnterCriticalsection(csPreviousQSO);
    try
      PingConnection(BandMapCon,'BandMapCon')
    finally
      LeaveCriticalsection(csPreviousQSO)
    end;
    PingRbnMon;
    dmDXCluster.PingDatabase;
    dmLogUpload.RetryOnlineLogTriggers
    //LogUploadCon on purpose not: TUploadThread uses dmLogUpload.Q without a
    //lock. It is pinged before every upload (UploadDataToOnlineLogs)
  except
    on E : Exception do
      DbgLog('DB','ping timer: ' + E.Message)
  end
end;


//MaxLength in the window limits only typing. A longer text from the callbook,
//WSJT-X or another remote program made a strict MySQL refuse the whole QSO.
//The lengths are those of cqrlog_main, in characters
procedure LimitQsoTexts(var rst_s,rst_r,stn_name,qth,qsl_via,iota,pwr,county,award,remarks,state,dok,cont,
                        srx,stx,srx_string,stx_string,contestname,Op : String);

  procedure Limit(var Text : String; MaxChars : Integer);
  begin
    Text := Utf8Truncate(Trim(Text), MaxChars)
  end;

begin
  Limit(rst_s, 20);
  Limit(rst_r, 20);
  Limit(stn_name, 40);
  Limit(qth, 60);
  Limit(qsl_via, 30);
  Limit(iota, 6);
  Limit(pwr, 10);
  Limit(county, 30);
  Limit(award, 50);
  Limit(remarks, 200);
  Limit(state, 4);
  Limit(dok, 12);
  Limit(cont, 2);
  Limit(srx, 6);
  Limit(stx, 6);
  Limit(srx_string, 50);
  Limit(stx_string, 50);
  Limit(contestname, 40);
  Limit(Op, 20);
  dok  := UpperCase(dok);
  cont := UpperCase(cont)
end;

procedure TdmData.SaveQSO(date : TDateTime; time_on,time_off,call : String; freq : Currency;mode,rst_s,
                 rst_r, stn_name,qth,qsl_s,qsl_r,qsl_via,iota,pwr : String; itu,waz : Integer;
                 loc, my_loc,county,award,remarks : String; adif : Integer;
                 idcall,state,dok,cont : String; qso_dxcc : Boolean; profile : Integer;
                 nclub1,nclub2,nclub3,nclub4,nclub5, PropMode, Satellite : String;
                 RxFreq : Currency;srx : String;stx : String;srx_string : String;stx_string : String;
                 contestname : String; Op : String);
var
  qsodate : String;
  band    : String;
  changed : Integer;
  sWAZ, sITU : String;
  rx_freq : String;
begin
  //a QSO with this call changes what the log says about it and its entity
  RbnLogCache.InvalidateCall(call);
  band := dmUtils.GetBandFromFreq(CurrToStr(freq));
  if qso_dxcc then
    changed := 1
  else
    changed := 0;
  sWAZ := IntToStr(waz);
  sITU := IntToStr(itu);
  if waz = 0 then
    sWAZ := 'null';
  if itu = 0 then
    sITU := 'null';
  rx_freq := FloatToStr(RxFreq);
  if (rx_freq = '0') then
    rx_freq := 'null';
  LimitQsoTexts(rst_s, rst_r, stn_name, qth, qsl_via, iota, pwr, county, award, remarks, state, dok, cont,
                srx, stx, srx_string, stx_string, contestname, Op);
  qsodate := (FormatDateTime('YYYY-MM-DD',date));
  //locators go in normalised, the free-text fields trimmed
  dmSqlQso.InsertQso(qsodate, time_on, time_off, call, freq, mode, rst_s, rst_r,
                  trim(stn_name), trim(qth), qsl_s, qsl_r, qsl_via, iota, pwr, sITU, sWAZ,
                  dmUtils.StdFormatLocator(loc), dmUtils.StdFormatLocator(my_loc),
                  trim(county), trim(award), trim(remarks), adif, idcall, state, changed, band,
                  profile, cont, nclub1, nclub2, nclub3, nclub4, nclub5, PropMode, Satellite, rx_freq,
                  srx, stx, srx_string, stx_string, contestname, dok, Op)
end;

procedure TdmData.EditQSO(date : TDateTime; time_on,time_off,call : String; freq : Currency;mode,rst_s,
                 rst_r, stn_name,qth,qsl_s,qsl_r,qsl_via,iota,pwr : String; itu,waz : Integer;
                 loc, my_loc,county,award,remarks : String; adif : Word; idcall,state,dok,cont : String;
                 qso_dxcc : Boolean; profile : Integer; PropMode, Satellite : String;
                 RxFreq : Currency; idx : LongInt;srx : String;stx : String;srx_string : String;stx_string : String;
                 contestname : String; Op : String);
var
  qsodate : String;
  band    : String;
  changed : Integer;
  sWAZ, sITU : String;
  rx_freq : String;
begin
  band  := dmUtils.GetBandFromFreq(CurrToStr(freq));
  if qso_dxcc then
    changed := 1
  else
    changed := 0;
  sWAZ := IntToStr(waz);
  sITU := IntToStr(itu);
  if waz = 0 then
    sWAZ := 'null';
  if itu = 0 then
    sITU := 'null';
  rx_freq := FloatToStr(RxFreq);
  if (rx_freq = '0') then
    rx_freq := 'null';

  LimitQsoTexts(rst_s, rst_r, stn_name, qth, qsl_via, iota, pwr, county, award, remarks, state, dok, cont,
                srx, stx, srx_string, stx_string, contestname, Op);
  qsodate := (FormatDateTime('YYYY-MM-DD',date));
  dmSqlQso.UpdateQso(qsodate, time_on, time_off, call, freq, mode, rst_s, rst_r,
                  qsl_s, qsl_r, qsl_via, iota, pwr, sWAZ, sITU, loc, my_loc, county, Trim(remarks),
                  adif, changed, Trim(stn_name), Trim(qth), award, band, profile, idcall, state, cont,
                  PropMode, Satellite, rx_freq, stx, stx_string, srx, srx_string, contestname, dok, Op, idx)
end;

const
  //the indexes of cqrlog_main that PrepareImport drops for speed and
  //DoAfterImport rebuilds: name, columns. EnsureForkSafeSchema creates the
  //missing ones of a MySQL log on every open.
  //adif_band_mode: "worked on this band/mode" of every DX cluster/RBN spot,
  //  without it a not yet worked slot of a frequent country reads all of
  //  its QSOs (~20 ms per spot on a 500k QSO log)
  //contestname: the statistics of the contest window after every QSO
  //main_index: ascending, the id the database adds to every index is ascending
  //  too, so read backwards it gives cOrderNewestFirst without sorting
  C_MAIN_INDEXES : array[0..9] of array[0..1] of String = (
    ('main_index', 'qsodate,time_on'),
    ('callsign', 'callsign'),
    ('name', 'name'),
    ('qth', 'QTH'),
    ('adif', 'adif'),
    ('idcall', 'idcall'),
    ('band', 'band'),
    ('callsign_qsodate_band', 'callsign,qsodate,band'),
    ('adif_band_mode', 'adif,band,mode'),
    ('contestname', 'contestname'));

procedure TdmData.PrepareImport;
var
  i : Integer;
begin
  if dmData.trQ.Active then
    dmData.trQ.Rollback;
  dmData.trQ.StartTransaction;
  for i := Low(C_MAIN_INDEXES) to High(C_MAIN_INDEXES) do
  begin
    dmData.Q.SQL.Text := dmSqlSchema.SqlDropIndex(C_MAIN_INDEXES[i][0]);
    dmData.Q.ExecSQL
  end;
  dmData.trQ.Commit
end;

procedure TdmData.DoAfterImport;
var
  i : Integer;
begin
  if dmData.trQ.Active then
    dmData.trQ.Rollback;
  dmData.trQ.StartTransaction;
  for i := Low(C_MAIN_INDEXES) to High(C_MAIN_INDEXES) do
  begin
    dmData.Q.SQL.Text := dmSqlSchema.SqlCreateIndex(C_MAIN_INDEXES[i][0], C_MAIN_INDEXES[i][1]);
    dmData.Q.ExecSQL
  end;
  dmData.trQ.Commit
end;

procedure TdmData.PrepareBandDatabase;
const
  //band, b_begin, b_end, cw, rtty, ssb -- the edges as SQL number literals;
  //cw is where CW ends, rtty and ssb where they begin
  C_BANDS : array[0..30] of array[0..5] of String = (
    ('2190M', '0.135', '0.139', '0.135', '0.139', '0.139'),
    ('630M', '0.472', '0.480', '0.472', '0.472', '0.480'),
    ('160M', '1.80', '2.0', '1.838', '1.839', '1.843'),
    ('80M', '3.5', '3.8', '3.580', '3.580', '3.620'),
    ('60M', '5.0', '5.9', '5.2', '5.2', '5.3'),
    ('40M', '7.0', '7.200', '7.035', '7.035', '7.043'),
    ('30M', '10.100', '10.150', '10.140', '10.142', '10.150'),
    ('20M', '14.000', '14.350', '14.070', '14.070', '14.112'),
    ('17M', '18.068', '18.168', '18.095', '18.095', '18.111'),
    ('15M', '21.000', '21.450', '21.070', '21.070', '21.120'),
    ('12M', '24.890', '24.990', '24.915', '24.915', '24.931'),
    ('10M', '28.000', '30.000', '28.070', '28.070', '28.300'),
    ('8M', '40.0000', '45.0000', '40.3000', '40.3000', '40.6800'),
    ('6M', '50.000', '52.000', '50.110', '50.110', '50.120'),
    ('5M', '54.0000', '69.9000', '59.5000', '59.6000', '59.6000'),
    ('4M', '70.000', '71.000', '70.150', '70.150', '70.150'),
    ('2M', '144.00', '146.00', '144.110', '144.110', '144.150'),
    ('1.25M', '219.00', '225.00', '221.0', '221.0', '222.0'),
    ('70CM', '430.000', '440.000', '432.100', '432.100', '433.600'),
    ('33CM', '902.000', '928.000', '903.000', '903.000', '910.000'),
    ('23CM', '1240.000', '1300.000', '1245.000', '1250.000', '1260.000'),
    ('13CM', '2300', '2450', '2310', '2310', '2320'),
    ('9CM', '3400', '3475', '3400', '3400', '3420'),
    ('6CM', '5650', '5850', '5670', '5670', '5675'),
    ('3CM', '10000', '10500', '10500', '10500', '10500'),
    ('1.25CM', '24000', '24250', '24240', '24250', '24250'),
    ('6MM', '47000', '47200', '47100', '47100', '47200'),
    ('4MM', '75500', '81500', '75500', '81500', '81500'),
    ('2.5MM', '122250', '123000', '122250', '123000', '123000'),
    ('2MM', '134000', '141000', '141000', '141000', '141000'),
    ('1MM', '241000', '248000', '241000', '248000', '248000'));
var
  i : Integer;
begin
  trQ.StartTransaction;
  for i := Low(C_BANDS) to High(C_BANDS) do
  begin
    Q.SQL.Text := dmSqlRef.SqlInsertBand(C_BANDS[i][0], C_BANDS[i][1], C_BANDS[i][2],
                                         C_BANDS[i][3], C_BANDS[i][4], C_BANDS[i][5]);
    Q.ExecSQL
  end;
  trQ.Commit;
  Q.Close
end;

function TdmData.QueryLocate(qry : TSQLQuery; Column : String; Value : Variant; DisableGrid : Boolean; exatly : Boolean = True) : Boolean;
//
// Workaround for bug http://mantis.freepascal.org/bug_view_page.php?bug_id=17624
//
begin
  Result := False;
  if DisableGrid then
    qry.DisableControls;
  qry.First;
  try
    while not qry.EOF do
    begin
      if exatly then
      begin
        if UpperCase(qry.FieldByName(Column).AsVariant) = UpperCase(Value) then
        begin
          Result := True;
          break
        end
        else
          qry.Next
      end
      else begin
        if Pos(UpperCase(Value),UpperCase(qry.FieldByName(Column).AsVariant))=1 then
        begin
          Result := True;
          break
        end
        else
          qry.Next
      end
    end
  finally
    if DisableGrid then
      qry.EnableControls
  end
end;


procedure TdmData.InsertProfiles(cmbProfile : TComboBox; ShowAll : Boolean);
var
  loc, qth, rig : Boolean;
begin
  loc := cqrini.ReadBool('Profiles','Locator',True);
  qth := cqrini.ReadBool('Profiles','QTH',True);
  rig := cqrini.ReadBool('Profiles','RIG',False);
  InsertProfiles(cmbProfile,ShowAll,loc,qth,rig)
end;

procedure TdmData.InsertProfiles(cmbProfile : TComboBox; ShowAll,loc,qth,rig : Boolean);
begin
  cmbProfile.Clear;
  cmbProfile.Items.Add('');
  dmSqlUserData.ListProfiles(cmbProfile.Items, ShowAll, loc, qth, rig)
end;

function TdmData.GetProfileText(nr : Integer) : String;
var
  loc, qth, rig : Boolean;
begin
  Result := '';
  if nr = 0 then
    exit;

  loc := cqrini.ReadBool('Profiles','Locator',True);
  qth := cqrini.ReadBool('Profiles','QTH',True);
  rig := cqrini.ReadBool('Profiles','RIG',False);
  Result := dmSqlUserData.GetProfileText(nr, loc, qth, rig)
end;

function TdmData.GetNRFromProfile(text : String) : Integer;
var
  tmp : String;
begin
  if text = '' then
    Result := -1
  else
    tmp := copy(text,1,Pos('-',text)-1);
  if NOT TryStrToInt(tmp, Result) then
    Result := -1
end;

function TdmData.GetDefaultProfileText : String;
var
  p : Integer;
begin
  p := cqrini.ReadInteger('Profiles','Selected',0);
  Result := GetProfileText(p)
end;

//RBN server presets: fills cqrlog_common.rbn_sources when it is empty, from the
//keys the RBN monitor and the Grayline used before there were presets (they
//could differ, so both are kept), or with the public RBN telnet server on a
//fresh install. Runs once per log opening, after cqrini exists
procedure TdmData.SeedRbnSources;

  function Preset(const Description, ServerPort, DefaultUser : String) : TRbnSource;
  var
    p : Integer;
  begin
    Result := Default(TRbnSource);
    Result.Description := Description;
    p := Pos(':', ServerPort);
    if p > 0 then
    begin
      Result.Address := Trim(Copy(ServerPort, 1, p-1));
      if not TryStrToInt(Trim(Copy(ServerPort, p+1, 6)), Result.Port) then
        Result.Port := 7000
    end
    else begin
      Result.Address := Trim(ServerPort);
      Result.Port    := 7000
    end;
    Result.UserName := Trim(UpperCase(DefaultUser))
  end;

var
  Monitor, Grayline : TRbnSource;
  Id : Integer;
begin
  //once: "connect the monitor when its window opens" used to be the only way to
  //have RBN up after start, so it becomes "connect after program starts" too
  if not cqrini.ReadBool('RBN', 'ConnectOnStartMigrated', False) then
  begin
    if cqrini.ReadBool('RBN', 'AutoConnectM', False) then
      cqrini.WriteBool('RBN', 'ConnectOnStart', True);
    cqrini.WriteBool('RBN', 'ConnectOnStartMigrated', True)
  end;
  if Length(dmSqlRef.LoadRbnSources) > 0 then
    exit;
  Monitor  := Preset('RBN', cqrini.ReadString('RBNMonitor', 'ServerName', 'telnet.reversebeacon.net:7000'),
                     cqrini.ReadString('RBNMonitor', 'UserName', cqrini.ReadString('Station', 'Call', '')));
  Grayline := Preset('RBN (Grayline)', cqrini.ReadString('RBN', 'Server', ''),
                     cqrini.ReadString('RBN', 'login', ''));
  if Monitor.Address = '' then
    Monitor := Preset('RBN', 'telnet.reversebeacon.net:7000', cqrini.ReadString('Station', 'Call', ''));
  Id := dmSqlRef.InsertRbnSource(Monitor);
  if cqrini.ReadInteger('RBN', 'MainSourceId', 0) = 0 then
    cqrini.WriteInteger('RBN', 'MainSourceId', Id);
  if (Grayline.Address <> '') and
     ((Grayline.Address <> Monitor.Address) or (Grayline.Port <> Monitor.Port)) then
    dmSqlRef.InsertRbnSource(Grayline)
end;

procedure TdmData.PrepareDXClusterDatabase;
const
  //description, address, port
  C_CLUSTERS : array[0..2] of array[0..2] of String = (
    ('OK0DXH', '194.213.40.187', '41112'),
    ('OZ2DXC', '80.198.77.12', '8000'),
    ('HamQTH', 'hamqth.com', '7300'));
var
  i : Integer;
begin
  Q.Close;
  trQ.StartTransaction;
  for i := Low(C_CLUSTERS) to High(C_CLUSTERS) do
  begin
    Q.SQL.Text := dmSqlRef.SqlInsertDefaultDxCluster(C_CLUSTERS[i][0], C_CLUSTERS[i][1], C_CLUSTERS[i][2]);
    if fDebugLevel >=1 then
      Writeln(Q.SQL.Text);
    Q.ExecSQL
  end;
  trQ.Commit
end;

//Reads the list of QSOs again and goes to the QSO id. It used to run from a
//timer of a modal window, which blocked the program for 500 ms after every
//saved QSO
procedure TdmData.RefreshMainDatabase(id : Integer = 0);
var
  OldCursor : TCursor;
begin
  OldCursor := Screen.Cursor;
  Screen.Cursor := crHourGlass;
  try try
    qCQRLOG.Close;
    if fDebugLevel >= 1 then
      Writeln(qCQRLOG.SQL.Text);
    qCQRLOG.Open;
    if id > 0 then
      QueryLocate(qCQRLOG,'id_cqrlog_main',id, True)
    else begin
      if Ascening then
        qCQRLOG.Last
    end;
    frmMain.ReloadGrid
  except
    //shown here: the QSO is saved already and the caller has to finish its work
    on E : Exception do
      Application.HandleException(Self)
  end
  finally
    Screen.Cursor := OldCursor
  end
end;

function TdmData.QSLMgrFound(call,date : String; var qsl_via : String) : Boolean;
begin
   // dmData.QSLMgrFound() needs date. if not set causes mysterious
   // "'' is not valid date error" sometimes. (usually at first logged qso)
   // So cheking both exist is needed.
  if (call = '') or (date = '') then
   Begin
     Result := False;
     Exit;
   end;

  qsl_via := '';
  if trQSLMgr.Active then //left active when a previous call raised
    trQSLMgr.Rollback;
  trQSLMgr.StartTransaction;
  qQSLMgr.SQL.Text := dmSqlQsl.SqlQslManager(call, date);
  if fDebugLevel >=1 then Writeln(qQSLMgr.SQL.Text);
  qQSLMgr.Open();
  qQSLMgr.Last;
  if trim(qQSLMgr.Fields[1].AsString) <> '' then
  begin
    Result  := True;
    qsl_via := Trim(qQSLMgr.Fields[2].AsString)
  end
  else
    Result := False;
  qQSLMgr.Close();
  if trQSLMgr.Active then
    trQSLMgr.RollBack
end;

function TdmData.GetWAZInfoIndex(waz,freq : String) : Integer;
var
  iwaz : Integer=0;
  band : String='';
begin
  Result := 0;
  if (waz = '') then
    exit;
  if not TryStrToInt(waz,iwaz) then
    exit;
  if not ((iwaz > 0) and (iwaz < 41)) then
    exit;
  band := dmUtils.GetBandFromFreq(freq);
  if dmSqlQso.WazConfirmedOnBand(waz, band) then
    Result := 4 //waz already confirmed
  else if dmSqlQso.WazWorkedOnBand(waz, band) then
    Result := 3 //qsl needed
  else if dmSqlQso.WazWorked(waz) then
    Result := 2 //new band waz zone
  else
    Result := 1 //new zone
end;

function TdmData.GetWAZInfoString(Index : Integer) : String;
begin
  Result := '';
  case Index of
    1 : Result := 'New WAZ zone!';
    2 : Result := 'New band WAZ zone!';
    3 : Result := 'QSL needed for WAZ!';
    4 : Result := 'WAZ zone already confirmed'
  end
end;

function TdmData.GetITUInfoIndex(itu,freq : String) : Integer;
var
  iitu : Integer=0;
  band : String='';
begin
  Result := 0;
  if (itu = '') then
    exit;
  if not TryStrToInt(itu,iitu) then
    exit;
  if not ((iitu > 0) and (iitu < 76)) then
    exit;
  band := dmUtils.GetBandFromFreq(freq);
  if dmSqlQso.ItuConfirmedOnBand(itu, band) then
    Result := 4 //itu already confirmed
  else if dmSqlQso.ItuWorkedOnBand(itu, band) then
    Result := 3 //qsl needed
  else if dmSqlQso.ItuWorked(itu) then
    Result := 2 //new band itu zone
  else
    Result := 1 //new zone
end;

function TdmData.GetITUInfoString(Index : Integer) : String;
begin
  Result := '';
  case Index of
    1 : Result := 'New ITU zone!';
    2 : Result := 'New band ITU zone!';
    3 : Result := 'QSL needed for ITU!';
    4 : Result := 'ITU zone already confirmed';
  end
end;

function TdmData.GetIOTAInfoIndex(iota : String) : Integer;
begin
  Result := 0;
  if not dmUtils.IsIOTAOK(iota) then
    exit;
  if dmSqlQso.IotaConfirmed(iota) then
    Result := 3 //iota already confirmed
  else if dmSqlQso.IotaWorked(iota) then
    Result := 2 //qsl needed
  else
    Result := 1 //new iota
end;

function TdmData.GetIOTAInfoString(Index : Integer) : String;
begin
  Result := '';
  case Index of
    1 : Result := 'New IOTA!';
    2 : Result := 'QSL needed for IOTA!';
    3 : Result := 'IOTA already confirmed';
  end
end;

function TdmData.GetIOTAName(iota : String) : String;
begin
  Result := '';
  if not dmUtils.IsIOTAOK(iota) then
    exit;
  Result := dmSqlRef.GetIotaName(iota)
end;

function TdmData.GetIOTAForDXCC(call,pref : String;cmbIOTA : TComboBox; date : TDateTime) : Boolean;
var
  tmp  : String = '';
  rows : TDataSet;
begin
  if fDebugLevel>=1 then Writeln('GetIOTAForDXCC');
  Result := False;
  tmp := cmbIOTA.Text;
  cmbIOTA.Items.Clear;
  if (pref = '') or (pref='!') or (pref='#') or (pref = '?') then
   exit;
  rows := dmSqlRef.OpenIotaForDxccRows(pref);
  try
    rows.First;
    while not rows.Eof do
    begin
      cmbIOTA.Items.Add(rows.Fields[0].AsString);
      if rows.Fields[1].AsString <> '' then
      begin
        reg.Expression  := rows.Fields[1].AsString;
        reg.InputString := call;
        if reg.ExecPos(1) then
        begin
          tmp := rows.Fields[0].AsString;
        end;
      end;
      rows.Next;
    end
  finally
    dmSqlRef.CloseRows
  end;
  Result := cmbIOTA.Items.Count > 0;
  cmbIOTA.Text := tmp
end;

//The band map log check thread reads Club1..5 (RbnMembership) under
//csRbnMon, so they are replaced under the same lock
procedure TdmData.LoadClubsSettings;
begin
  EnterCriticalsection(csRbnMon);
  try
    dmMembership.LoadClubSettings(1, dmMembership.Club1);
    dmMembership.LoadClubSettings(2, dmMembership.Club2);
    dmMembership.LoadClubSettings(3, dmMembership.Club3);
    dmMembership.LoadClubSettings(4, dmMembership.Club4);
    dmMembership.LoadClubSettings(5, dmMembership.Club5);

    if dmMembership.Club1.MainFieled = 'call' then
      dmMembership.Club1.MainFieled := 'idcall';
    if dmMembership.Club2.MainFieled = 'call' then
      dmMembership.Club2.MainFieled := 'idcall';
    if dmMembership.Club3.MainFieled = 'call' then
      dmMembership.Club3.MainFieled := 'idcall';
    if dmMembership.Club4.MainFieled = 'call' then
      dmMembership.Club4.MainFieled := 'idcall';
    if dmMembership.Club5.MainFieled = 'call' then
      dmMembership.Club5.MainFieled := 'idcall'
  finally
    LeaveCriticalsection(csRbnMon)
  end;
  //the selected clubs may differ now; the band maps ask again
  if Assigned(RbnLogCache) then
    RbnLogCache.InvalidateMembership
end;

procedure TdmData.LoadZipSettings;
var
  tmp    : String;
begin
  tmp := cqrini.ReadString('ZipCode','First','');
  Zip1.Name       := copy(tmp,1,Pos(';',tmp)-1);
  Zip1.LongName   := copy(tmp,Pos(';',tmp)+1,Length(tmp)-Pos(';',tmp)+1);
  Zip1.StoreField := cqrini.ReadString('ZipCode','FirstSaveTo','');
  Zip1.ZipPos     := cqrini.ReadInteger('ZipCode','FirstPos',0);
  Zip1.DXCC       := cqrini.ReadString('ZipCode','FirstDXCC','')+';';

  tmp := cqrini.ReadString('ZipCode','Second','');
  Zip2.Name       := copy(tmp,1,Pos(';',tmp)-1);
  Zip2.LongName   := copy(tmp,Pos(';',tmp)+1,Length(tmp)-Pos(';',tmp)+1);
  Zip2.StoreField := cqrini.ReadString('ZipCode','SecondSaveTo','');
  Zip2.ZipPos     := cqrini.ReadInteger('ZipCode','SecondPos',0);
  Zip2.DXCC       := cqrini.ReadString('ZipCode','SecondDXCC','')+';';

  tmp := cqrini.ReadString('ZipCode','Third','');
  Zip3.Name       := copy(tmp,1,Pos(';',tmp)-1);
  Zip3.LongName   := copy(tmp,Pos(';',tmp)+1,Length(tmp)-Pos(';',tmp)+1);
  Zip3.StoreField := cqrini.ReadString('ZipCode','ThirdSaveTo','');
  Zip3.ZipPos     := cqrini.ReadInteger('ZipCode','ThirdPos',0);
  Zip3.DXCC       := cqrini.ReadString('ZipCode','ThirdDXCC','')+';';
end;

function TdmData.FindCounty1(qth,pfx : String; var StoreTo : String; OwnQ : TSQLQuery = nil) : String;
var
  ZipCode : String;
begin
  Result := '';
  if (Zip1.StoreField <> '') and (Zip1.Name<>'') and ZipIsForCountry(pfx,Zip1.DXCC) then
  begin
    ZipCode  := dmUtils.ExtractZipCode(qth,Zip1.ZipPos);
    if fDebugLevel>=1 then Writeln('ZipCode: ',ZipCode);
    if OwnQ = nil then
      Result := dmSqlRef.GetCountyByZip(1, ZipCode)
    else
      Result := dmSqlRef.GetCountyByZipOn(OwnQ, 1, ZipCode);
    StoreTo := Zip1.StoreField
  end
end;

function TdmData.FindCounty2(qth,pfx : String; var StoreTo : String; OwnQ : TSQLQuery = nil) : String;
var
  ZipCode : String;
begin
  Result := '';
  if (Zip2.StoreField <> '') and (Zip2.Name<>'') and ZipIsForCountry(pfx,Zip2.DXCC) then
  begin
    ZipCode    := dmUtils.ExtractZipCode(qth,Zip2.ZipPos);
    if OwnQ = nil then
      Result := dmSqlRef.GetCountyByZip(2, ZipCode)
    else
      Result := dmSqlRef.GetCountyByZipOn(OwnQ, 2, ZipCode);
    StoreTo := Zip2.StoreField
  end
end;

function TdmData.FindCounty3(qth,pfx : String; var StoreTo : String; OwnQ : TSQLQuery = nil) : String;
var
  ZipCode : String;
begin
  Result := '';
  if (Zip3.StoreField <> '') and (Zip3.Name<>'') and ZipIsForCountry(pfx,Zip3.DXCC) then
  begin
    ZipCode    := dmUtils.ExtractZipCode(qth,Zip3.ZipPos);
    if OwnQ = nil then
      Result := dmSqlRef.GetCountyByZip(3, ZipCode)
    else
      Result := dmSqlRef.GetCountyByZipOn(OwnQ, 3, ZipCode);
    StoreTo := Zip3.StoreField
  end
end;

function TdmData.GetMyLocFromProfile(profile : String) : String;
var
  nr : Integer;
begin
  nr := GetNRFromProfile(Profile);
  Result := dmSqlUserData.GetProfileLocator(nr)
end;

function TdmData.SendQSL(call,mode,freq : String; adif : Word) : String;
begin
  Result := '';
  if cqrini.ReadBool('NewQSO','AutoQSLS',True) and (cqrini.ReadString('NewQSO','QSL_S','') <> '') then
  begin
    Result := cqrini.ReadString('NewQSO','QSL_S','');

    if cqrini.ReadBool('NewQSO','AutoDQSLS',False) or cqrini.ReadBool('NewQSO','AutoQQSLS',False) then
    begin
      if not dmSqlQso.QslAlreadySent(adif, mode, not cqrini.ReadBool('NewQSO','AutoDQSLS',False), call) then
        Result := cqrini.ReadString('NewQSO','QSL_S','')
      else
        Result := ''
    end
  end
end;

procedure TdmData.LoadLoTWCalls;
var
  Calls : TLotwCalls = nil;

  procedure GrowArray(NextIndex: integer);
  begin
    if NextIndex >= Length(Calls) then
      SetLength(Calls, Length(Calls) * 2);
  end;

var
  i : Integer;
  f : TextFile;
  a : String;
begin
  SetLength(Calls, 1);
  i := 0;
  if FileExists(fHomeDir+'lotw1.txt') then
  begin
    AssignFile(f,fHomeDir+'lotw1.txt');
    Reset(f);
    while not Eof(f) do
    begin
      GrowArray(i);
      Readln(f,a);
      Calls[i] := a;
      inc(i)
    end;
    if fDebugLevel>=1 then Writeln('Loaded ',i,' LoTW users');
    CloseFile(f)
  end;
  SetLength(Calls, i); //Shrink the array
  //threads look calls up while the list is reloaded
  EnterCriticalsection(csLotwUsers);
  try
    CallArray := Calls
  finally
    LeaveCriticalsection(csLotwUsers)
  end
end;

procedure TdmData.LoadMasterSCP;
//Search lives in TScpIndex (core/uScpIndex.pas, LCL-free with tests). Loading
//there assigns a new buffer, so the reload after a country files update is a
//safe swap.
begin
  if not FileExists(fHomeDir+'MASTER.SCP') then
    exit;
  fScpIndex.LoadFromFile(fHomeDir+'MASTER.SCP');
  if fDebugLevel>=1 then Writeln('Loaded ',fScpIndex.Count,' SCP calls')
end;

function TdmData.GetSCPCalls(call : String) : String;
var
  Hits : TStringList;
begin
  Result := '';
  Hits := TStringList.Create;
  try
    fScpIndex.Find(call,Hits);
    Hits.Delimiter := ' ';
    Hits.StrictDelimiter := True;
    if Hits.Count > 0 then
      Result := ' ' + Hits.DelimitedText //same format as before: space separated with a leading space
  finally
    Hits.Free
  end
end;


function TdmData.UsesLotw(call : String) : Boolean;
var
  Calls : TLotwCalls;
  i : Integer;
  h : Integer;
begin
  Result := False;
  if call = '' then
    exit;
  call := dmUtils.GetIDCall(UpperCase(call));
  if call = '' then
    exit;
  EnterCriticalsection(csLotwUsers);
  try
    Calls := CallArray //a reload makes a new array, this one stays
  finally
    LeaveCriticalsection(csLotwUsers)
  end;
  for i:=0 to High(Calls) do
  begin
    if Calls[i] = '' then
      Break;
    h := Ord(Calls[i][1]);
    if h = Ord(Call[1]) then
    begin
      if Calls[i] = call then
      begin
        if fDebugLevel>=1 then Writeln('Found - ' + Calls[i]);
        Result := True;
        Break
      end
    end
    else begin
      if h > Ord(Call[1]) then
      begin
        if fDebugLevel>=1 then Writeln('NOT found - ' + Calls[i]);
        Break
      end
    end
  end
end;

procedure TdmData.LoadeQSLCalls;
var
  NewList : TStringList;
  Old     : TStringList;
  i       : Integer;
begin
  NewList := TStringList.Create;
  try
    if FileExists(fHomeDir+'eqsl.txt') then
    begin
      NewList.LoadFromFile(fHomeDir+'eqsl.txt');
      for i := 0 to NewList.Count-1 do
        NewList[i] := UpperCase(Trim(NewList[i]))
    end;
    NewList.CaseSensitive := True;
    NewList.Duplicates := dupIgnore;
    NewList.Sorted := True;
    if fDebugLevel>=1 then Writeln('Loaded ',NewList.Count,' eQSL users');
    //cluster threads look calls up while the list is reloaded
    EnterCriticalsection(csEQSLUsers);
    try
      Old := fEQSLUsers;
      fEQSLUsers := NewList
    finally
      LeaveCriticalsection(csEQSLUsers)
    end;
    NewList := Old
  finally
    NewList.Free
  end
end;

function TdmData.UseseQSL(call : String) : Boolean;
var
  i : Integer;
begin
  EnterCriticalsection(csEQSLUsers);
  try
    Result := Assigned(fEQSLUsers) and (call <> '') and fEQSLUsers.Find(call, i)
  finally
    LeaveCriticalsection(csEQSLUsers)
  end
end;
procedure TdmData.GetQSODistanceSum(var SumDist:int64; var LongestDist:integer;var MainLocCount:Integer);

var
   qrb,
   qrc,
   Myloc,
   loc :String;
   FilterSql : String;
   rows : TDataSet;

  //one row per my_loc/loc pair, the third field is its QSO count
  procedure HandleRecord;
   Begin
        Myloc := rows.Fields[0].AsString;
        if length(Myloc) = 4 then Myloc := Myloc +'LL';
        loc := rows.Fields[1].AsString;
        if length(loc) = 4 then loc := loc +'LL';
        dmUtils.DistanceFromLocator(dmUtils.CompleteLoc(Myloc),loc,qrb,qrc);
        if StrToIntDef(qrb,0) > LongestDist then  LongestDist := StrToIntDef(qrb,0);
        SumDist:= SumDist + int64(StrToIntDef(qrb,0)) * rows.Fields[2].AsInteger;
  end;

begin
  SumDist :=0;
  LongestDist :=0;
  MainLocCount := 0;

  if IsFilter then
    FilterSql := dmData.qCQRLOG.SQL.Text
  else
    FilterSql := '';

  rows := dmSqlQso.OpenQsoLocatorsRows(FilterSql);
  try
    while not rows.Eof do
     begin
      HandleRecord;
      rows.Next;
     end
  finally
    dmSqlQso.CloseRows
  end;
  MainLocCount := dmSqlQso.GetSquareCountFor(FilterSql)
end;
function TdmData.GetQSOCount : Integer;
begin
  if IsFilter then
    Result := dmSqlQso.GetQsoCount(dmData.qCQRLOG.SQL.Text)
  else
    Result := dmSqlQso.GetQsoCount('')
end;

procedure TdmData.TruncateTables(nr : Word);
var
  lQ  : TSQLQuery;
  lTr : TSQLTransaction;
begin
  Q.Close;
  //an SQLite log is its own file: no USE, the file is cleared directly
  if DbBackend = dbSQLite then
  begin
    ClearSqliteLogFile(SqliteLogFileOf(nr), LogUploadSeedSql);
    exit
  end;
  lQ  := TSQLQuery.Create(nil);
  lTr := TSQLTransaction.Create(nil);
  try
    lQ.DataBase  := MainCon;
    lTr.DataBase := MainCon;
    lQ.Transaction := lTr;

    lQ.SQL.Text := dmSqlSchema.SqlUseDb(GetProperDBName(nr));
    lQ.ExecSQL;
    lTr.Commit;

    lTr.StartTransaction;
    lQ.SQL.Text := dmSqlSchema.SqlTruncateClub1;
    lQ.ExecSQL;
    lQ.SQL.Text := dmSqlSchema.SqlTruncateClub2;
    lQ.ExecSQL;
    lQ.SQL.Text := dmSqlSchema.SqlTruncateClub3;
    lQ.ExecSQL;
    lQ.SQL.Text := dmSqlSchema.SqlTruncateClub4;
    lQ.ExecSQL;
    lQ.SQL.Text := dmSqlSchema.SqlTruncateClub5;
    lQ.ExecSQL;
    lQ.SQL.Text := dmSqlSchema.SqlTruncateConfig;
    lQ.ExecSQL;
    //#527: without the row, importing a config right after clearing did
    //nothing and still said it was imported
    lQ.SQL.Text := dmSqlSchema.SqlInsertEmptyConfig;
    lQ.ExecSQL;
    lQ.SQL.Text := dmSqlSchema.SqlDeleteAllQsosForTruncate;
    lQ.ExecSQL;
    lQ.SQL.Text := dmSqlSchema.SqlDeleteUploadStatus;
    lQ.ExecSQL;
    lQ.SQL.Text := dmSqlSchema.SqlDeleteLogChanges;
    lQ.ExecSQL;
    //as a fresh log: without upload_status rows nothing marks a change as
    //uploaded and every upload sends all changes since the clearing again
    PrepareEmptyLogUploadStatusTables(lQ, lTr);
    lQ.SQL.Text := dmSqlSchema.SqlTruncateDxccId;
    lQ.ExecSQL;
    lQ.SQL.Text := dmSqlSchema.SqlTruncateLongNote;
    lQ.ExecSQL;
    lQ.SQL.Text := dmSqlSchema.SqlTruncateNotes;
    lQ.ExecSQL;
    lQ.SQL.Text := dmSqlSchema.SqlTruncateProfiles;
    lQ.ExecSQL;
    lQ.SQL.Text := dmSqlSchema.SqlTruncateVersion;
    lQ.ExecSQL;
    lQ.SQL.Text := dmSqlSchema.SqlTruncateZipcode1;
    lQ.ExecSQL;
    lQ.SQL.Text := dmSqlSchema.SqlTruncateZipcode2;
    lQ.ExecSQL;
    lQ.SQL.Text := dmSqlSchema.SqlTruncateZipcode3;
    lQ.ExecSQL;
    lTr.Commit
  finally
    lQ.Close;
    FreeAndNil(lQ);
    FreeAndNil(lTr);
    UseOpenLogAgain
  end
end;


procedure TdmData.UpgradeCommonDatabase(old_version : Integer);
var
  err : Boolean = False;
begin
  if old_version < cDB_COMN_VER then
  begin
    if trQ1.Active then trQ1.Rollback;
    trQ1.StartTransaction;
    try try
      if old_version < 3 then
      begin
        Q1.SQL.Text := dmSqlRef.SqlInsertBand('2190M', '0.472', '0.480', '0.472', '0.472', '0.480');
        if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
        Q1.ExecSQL
      end;

      if (old_version < 4) then
      begin
        Q1.SQL.Text := dmSqlSchema.SqlAddBandRxOffset;
        if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
        Q1.ExecSQL;

        Q1.SQL.Text := dmSqlSchema.SqlAddBandTxOffset;
        if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
        Q1.ExecSQL
      end;

      if old_version < 5 then
      begin
        Q1.SQL.Text := dmSqlRef.SqlInsertBand('2.5MM', '122250.0', '123000.0', '122251.0', '122251.0', '122251.0');
        if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
        Q1.ExecSQL;
        Q1.SQL.Text := dmSqlRef.SqlInsertBand('2MM', '134000.0', '141000.0', '134930.0', '134930.0', '134930.0');
        if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
        Q1.ExecSQL;
        Q1.SQL.Text := dmSqlRef.SqlInsertBand('1MM', '241000.0', '250000.0', '248000.0', '248000.0', '248000.0');
        if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
        Q1.ExecSQL;
      end;

      if old_version < 6 then
      begin
        Q1.SQL.Text := dmSqlRef.SqlInsertBand('8M', '40.0000', '45.0000', '40.3000', '40.3000', '40.6800');
        if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
        Q1.ExecSQL;
        Q1.SQL.Text := dmSqlRef.SqlInsertBand('5M', '54.0000', '69.9000', '59.5000', '59.6000', '59.6000');
        if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
        Q1.ExecSQL;
      end;

      //version 7 (rbn_sources) and 8 (utf8mb4) run in EnsureForkSafeSchema

      Q1.SQL.Text := dmSqlSchema.SqlSetCommonVersion(cDB_COMN_VER);
      if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
      Q1.ExecSQL
    except
      on E : Exception do
      begin
        err := True;
        Application.MessageBox(PChar('Database upgrade crashed with this error:'+LineEnding+E.Message),'Error',mb_ok+mb_IconError);
      end
    end
    finally
      if err then
        trQ1.Rollback
      else
        trQ1.Commit
    end
  end
end;

procedure TdmData.UpgradeMainDatabase(old_version : Integer);
var
  max : Integer;
begin
  if fDebugLevel>=1 then Writeln('[UpgradeMainDatabase] Old version: ', old_version,  '  cDB_MAIN_VER: ', cDB_MAIN_VER);

  if old_version < cDB_MAIN_VER then
  begin
    if trQ1.Active then trQ1.Rollback;
    try try
      if old_version < 2 then
      begin
        trQ1.StartTransaction;
        Q1.SQL.Text := dmSqlSchema.SqlAddEqslQslSent;
        if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
        Q1.ExecSQL;
        Q1.SQL.Text := dmSqlSchema.SqlAddEqslQslsDate;
        if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
        Q1.ExecSQL;
        Q1.SQL.Text := dmSqlSchema.SqlAddEqslQslRcvd;
        if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
        Q1.ExecSQL;
        Q1.SQL.Text := dmSqlSchema.SqlAddEqslQslrDate;
        if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
        Q1.ExecSQL;
        trQ1.Commit
      end;

      if old_version < 4 then
      begin
        trQ1.StartTransaction;
        Q1.SQL.Text := dmSqlSchema.SqlFixNullEqslQslSent;
        if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
        Q1.ExecSQL;
        Q1.SQL.Text := dmSqlSchema.SqlFixNullEqslQslRcvd;
        if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
        Q1.ExecSQL;

        Q1.SQL.Text := dmSqlSchema.SqlFixNullQslS;
        if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
        Q1.ExecSQL;
        Q1.SQL.Text := dmSqlSchema.SqlFixNullQslR;
        if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
        Q1.ExecSQL;

        Q1.SQL.Text := dmSqlSchema.SqlFixNullLotwQsls;
        if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
        Q1.ExecSQL;
        Q1.SQL.Text := dmSqlSchema.SqlFixNullLotwQslr;
        if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
        Q1.ExecSQL;

        Q1.SQL.Text := dmSqlSchema.SqlQslSNotNull;
        if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
        Q1.ExecSQL;
        Q1.SQL.Text := dmSqlSchema.SqlQslRNotNull;
        if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
        Q1.ExecSQL;

        Q1.SQL.Text := dmSqlSchema.SqlLotwQslsNotNull;
        if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
        Q1.ExecSQL;
        Q1.SQL.Text := dmSqlSchema.SqlLotwQslrNotNull;
        if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
        Q1.ExecSQL;

        Q1.SQL.Text := dmSqlSchema.SqlEqslQslSentNotNull;
        if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
        Q1.ExecSQL;
        Q1.SQL.Text := dmSqlSchema.SqlEqslQslRcvdNotNull;
        if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
        Q1.ExecSQL ;
        trQ1.Commit
      end;

      if old_version < 5 then
      begin
        trQ1.StartTransaction;
        Q1.SQL.Text := dmSqlSchema.SqlQslSWiden;
        if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
        Q1.ExecSQL;
        trQ1.Commit
      end;

      if old_version < 6 then
      begin
        trQ1.StartTransaction;
        Q1.SQL.Text := dmSqlSchema.SqlModeNotNull;
        if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
        Q1.ExecSQL;
        trQ1.Commit
      end;

      if old_version < 7 then
      begin
        if not TableExists('log_changes') then
        begin
          trQ1.StartTransaction;
          Q1.SQL.Clear;
          Q1.SQL.Add('CREATE TABLE log_changes (');
          Q1.SQL.Add('  id int NOT NULL AUTO_INCREMENT PRIMARY KEY,');
          Q1.SQL.Add('  id_cqrlog_main int NULL,');
          Q1.SQL.Add('  cmd varchar(10) NOT NULL,');
          Q1.SQL.Add('  qsodate date NULL,');
          Q1.SQL.Add('  time_on varchar(5) NULL,');
          Q1.SQL.Add('  callsign varchar(20) NULL,');
          Q1.SQL.Add('  mode varchar(10) NULL,');
          Q1.SQL.Add('  freq numeric(10,4) NULL,');
          Q1.SQL.Add('  band varchar(6) NULL,');
          Q1.SQL.Add('  old_qsodate date NULL,');
          Q1.SQL.Add('  old_time_on varchar(5) NULL,');
          Q1.SQL.Add('  old_callsign varchar(20) NULL,');
          Q1.SQL.Add('  old_mode varchar(10) NULL,');
          Q1.SQL.Add('  old_freq numeric(10,4) NULL,');
          Q1.SQL.Add('  old_band varchar(6) NULL');
          Q1.SQL.Add(') COLLATE '+QuotedStr('utf8_bin')+';');
          if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
          Q1.ExecSQL;
          trQ1.Commit;

          trQ1.StartTransaction;
          Q1.SQL.Clear;
          Q1.SQL.Add('ALTER TABLE log_changes');
          Q1.SQL.Add('ADD INDEX id_cqrlog_main (id_cqrlog_main);');
          if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
          Q1.ExecSQL;
          trQ1.Commit;

          { version older than 1.8.0 may have all tables in MyISAM engine
            new version has as default InnoDB. Creating Foreign key between
            tables in two different engines fail with error no 150.

            This happen only when user updates from old version where cqrlog_main was created in
            MyISAM engine. I hope this won't happen so often, cqrlog can live without
            this foreign key

          trQ1.StartTransaction;
          Q1.SQL.Clear;
          Q1.SQL.Add('ALTER TABLE log_changes');
          Q1.SQL.Add('ADD FOREIGN KEY (id_cqrlog_main) REFERENCES cqrlog_main (id_cqrlog_main) ON DELETE SET NULL ON UPDATE CASCADE;');
          if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
          Q1.ExecSQL;
          trQ1.Commit
          }
        end;

        if not TableExists('upload_status') then
        begin
          trQ1.StartTransaction;
          Q1.SQL.Clear;
          Q1.SQL.Add('CREATE TABLE upload_status (');
          Q1.SQL.Add('  id int NOT NULL AUTO_INCREMENT PRIMARY KEY,');
          Q1.SQL.Add('  logname varchar(30) NOT NULL,');
          Q1.SQL.Add('  id_log_changes int(11) NULL,');
          Q1.SQL.Add('  FOREIGN KEY (id_log_changes) REFERENCES log_changes (id) ON DELETE SET NULL');
          Q1.SQL.Add(') COLLATE '+QuotedStr('utf8_bin')+';');
          if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
          Q1.ExecSQL;
          trQ1.Commit
        end
      end;

      if old_version < 8 then
      begin
        PrepareEmptyLogUploadStatusTables(Q1,trQ1);
      end;

      if old_version < 9 then
      begin
        trQ1.StartTransaction;
        Q1.SQL.Text := dmSqlSchema.SqlAddUpdDeleted;
        if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
        Q1.ExecSQL;
        trQ1.Commit
      end;

      if old_version < 10 then
      begin
        trQ1.StartTransaction;
        Q1.SQL.Clear;
        Q1.SQL.Add('CREATE TABLE call_alert (');
        Q1.SQL.Add('  id int NOT NULL AUTO_INCREMENT PRIMARY KEY,');
        Q1.SQL.Add('  callsign varchar(20) NOT NULL,');
        Q1.SQL.Add('  band varchar(6) NULL,');
        Q1.SQL.Add('  mode varchar(10) NULL');
        Q1.SQL.Add(') COLLATE '+QuotedStr('utf8_bin')+';');
        if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
        Q1.ExecSQL;
        trQ1.Commit;

        trQ1.StartTransaction;
        Q1.SQL.Text := dmSqlSchema.SqlIndexCallAlertId;
        if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
        Q1.ExecSQL;

        Q1.SQL.Text := dmSqlSchema.SqlIndexCallAlertCallsign;
        if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
        Q1.ExecSQL;
        trQ1.Commit
      end;

      if old_version < 11 then
      begin
        trQ1.StartTransaction;
        Q1.SQL.Clear;
        Q1.SQL.Add('CREATE TABLE freqmem (');
        Q1.SQL.Add('  id int NOT NULL AUTO_INCREMENT PRIMARY KEY,');
        Q1.SQL.Add('  freq numeric(10,4) NOT NULL,');
        Q1.SQL.Add('  mode varchar(10) NOT NULL,');
        Q1.SQL.Add('  bandwidth int NOT NULL,');
        Q1.SQL.Add('  info varchar(25) NULL');      //null makes log backward compatible with old cqrlogs
        Q1.SQL.Add(') COLLATE '+QuotedStr('utf8_bin')+';');
        if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
        Q1.ExecSQL;
        trQ1.Commit
      end;

      if old_version < 12 then
      begin
        trQ1.StartTransaction;
        Q1.SQL.Text := dmSqlSchema.SqlLocDefault;
        if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
        Q1.ExecSQL;
        Q1.SQL.Text := dmSqlSchema.SqlMyLocDefault;
        if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
        Q1.ExecSQL;
        trQ1.Commit
      end;

      if old_version < 14 then
      begin
        trQ1.StartTransaction;
        Q1.SQL.Text := dmSqlSchema.SqlModeWiden;
        if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
        Q1.ExecSQL;
        trQ1.Commit;

        trQ1.StartTransaction;
        Q1.SQL.Text := dmSqlSchema.SqlLogChangesModeWiden;
        if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
        Q1.ExecSQL;
        trQ1.Commit;

        trQ1.StartTransaction;
        Q1.SQL.Text := dmSqlSchema.SqlLogChangesOldModeWiden;
        if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
        Q1.ExecSQL;
        trQ1.Commit;

        trQ1.StartTransaction;
        Q1.SQL.Text := dmSqlSchema.SqlCallAlertModeWiden;
        if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
        Q1.ExecSQL;
        trQ1.Commit;

        trQ1.StartTransaction;
        Q1.SQL.Text := dmSqlSchema.SqlFreqMemModeWiden;
        if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
        Q1.ExecSQL;

        trQ1.Commit
      end;

      if (old_version < 15) then
      begin
        trQ1.StartTransaction;
        Q1.SQL.Text := dmSqlSchema.SqlAddRxFreq;
        if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
        Q1.ExecSQL;
        trQ1.Commit;

        trQ1.StartTransaction;
        Q1.SQL.Text := dmSqlSchema.SqlAddSatellite;
        if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
        Q1.ExecSQL;
        trQ1.Commit;

        trQ1.StartTransaction;
        Q1.SQL.Text := dmSqlSchema.SqlAddPropMode;
        if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
        Q1.ExecSQL;
        trQ1.Commit
      end;

      if (old_version < 16) then
      begin
        if (not FieldExists('cqrlog_main', 'stx')) then
        begin
          trQ1.StartTransaction;
          Q1.SQL.Text := dmSqlSchema.SqlAddStx;
          if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
          Q1.ExecSQL;
          trQ1.Commit;
        end;

        if (not FieldExists('cqrlog_main', 'srx')) then
        begin
          trQ1.StartTransaction;
          Q1.SQL.Text := dmSqlSchema.SqlAddSrx;
          if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
          Q1.ExecSQL;
          trQ1.Commit;
        end;


        if (not FieldExists('cqrlog_main', 'stx_string')) then
        begin
          trQ1.StartTransaction;
          Q1.SQL.Text := dmSqlSchema.SqlAddStxString;
          if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
          Q1.ExecSQL;
          trQ1.Commit;
        end;

        if (not FieldExists('cqrlog_main', 'srx_string')) then
        begin
          trQ1.StartTransaction;
          Q1.SQL.Text := dmSqlSchema.SqlAddSrxString;
          if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
          Q1.ExecSQL;
          trQ1.Commit;
        end;

        if (not FieldExists('cqrlog_main', 'contestname')) then
        begin
          trQ1.StartTransaction;
          Q1.SQL.Text := dmSqlSchema.SqlAddContestName;
          if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
          Q1.ExecSQL;
          trQ1.Commit;
        end;

        trQ1.StartTransaction;
        Q1.SQL.Text := dmSqlSchema.SqlLogChangesCmdWiden;
        if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
        Q1.ExecSQL;
        trQ1.Commit;

        if (not FieldExists('freqmem', 'info')) then
        begin
          trQ1.StartTransaction;
          Q1.SQL.Text := dmSqlSchema.SqlAddFreqMemInfo;
          Q1.ExecSQL;
          trQ1.Commit
        end;
      end;

      if (old_version < 17) then
            begin
              if (not FieldExists('cqrlog_main', 'dok')) then
              begin
                trQ1.StartTransaction;
                Q1.SQL.Text := dmSqlSchema.SqlAddDok;
                if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
                Q1.ExecSQL;
                trQ1.Commit;
              end;
      end;

      if (old_version < 18) then
            begin
              if (not FieldExists('cqrlog_main', 'operator')) then
              begin
                trQ1.StartTransaction;
                Q1.SQL.Text := dmSqlSchema.SqlAddOperator;
                if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
                Q1.ExecSQL;
                trQ1.Commit;
              end;
      end;

      if (old_version < 19) then
            begin
              if (ConstraintExists('log_changes', 'log_changes_ibfk_1')) then
              begin
                trQ1.StartTransaction;
                Q1.SQL.Text := dmSqlSchema.SqlDropLogChangesFk;
                if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
                Q1.ExecSQL;
                trQ1.Commit;
              end;

              // PrepareEmptyLogUploadStatusTables() would have been called
              // for older versions
              if (old_version >= 8) then
              begin
                trQ1.StartTransaction;
                Q1.SQL.Text := dmSqlUpload.SqlLastLogChangeId;
                Q1.Open;
                max := Q1.Fields[0].AsInteger;
                Q1.Close;
                Q1.SQL.Text := dmSqlSchema.SqlSeedUdpLogStatus(max);
                if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
                Q1.ExecSQL;
                trQ1.Commit;
              end;
      end;

      //version 20 (callsign_qsodate_band index) and 21 (utf8mb4) run in
      //EnsureForkSafeSchema

      RebuildViews;

      trQ1.StartTransaction;
      Q1.SQL.Text := dmSqlSchema.SqlSetLogVersion(cDB_MAIN_VER);
      if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
      Q1.ExecSQL;
      trQ1.Commit
    except
      on E : Exception do
      begin
        Application.MessageBox(PChar('Database upgrade crashed with this error:'+LineEnding+E.Message),'Error',mb_ok+mb_IconError);
      end
    end
    finally
      if trQ1.Active then
        trQ1.Rollback
    end
  end
end;

//Schema steps that a version number cannot be trusted for, run on every log open.
//OH1KH's forks (CqrlogImproved, CqrlogAlpha) number their own migrations with the
//same db_version values: their common 7/8 and log 20/21 are different changes than
//ours. A data directory used by them already has the version we would upgrade to,
//so our steps never ran (issue #600: cqrlog_common.rbn_sources doesn't exist).
//Every step checks the real state of the schema, so it costs one query when done.
//An exception leaves the rest for the next start.
procedure TdmData.EnsureForkSafeSchema;
var
  cnt      : Integer;
  i        : Integer;
  Existing : TStringList;
begin
  if trQ1.Active then trQ1.Rollback;
  try try
    //log version 20: composite index used to match downloaded LoTW/eQSL QSOs
    //against the log by (callsign, qsodate, band). On a large log creating it
    //can take a while; it runs once.
    trQ1.StartTransaction;
    Q1.SQL.Text := dmSqlSchema.SqlCallDateBandIndexExists;
    Q1.Open;
    cnt := Q1.Fields[0].AsInteger;
    Q1.Close;
    if cnt = 0 then
    begin
      Q1.SQL.Text := dmSqlSchema.SqlCreateCallDateBandIndex;
      if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
      Q1.ExecSQL
    end;
    trQ1.Commit;

    //indexes of cqrlog_main (C_MAIN_INDEXES) added after log version 21 have
    //no version number, the forks would skip a numbered step. Every missing
    //one is created, which also repairs a log whose import was killed between
    //PrepareImport and DoAfterImport. On a large log it can take a while, once.
    trQ1.StartTransaction;
    Existing := TStringList.Create;
    try
      Existing.CaseSensitive := False;
      Q1.SQL.Text := dmSqlSchema.SqlMainIndexNames;
      Q1.Open;
      while not Q1.EOF do
      begin
        Existing.Add(Q1.Fields[0].AsString);
        Q1.Next
      end;
      Q1.Close;
      for i := Low(C_MAIN_INDEXES) to High(C_MAIN_INDEXES) do
        if Existing.IndexOf(C_MAIN_INDEXES[i][0]) < 0 then
        begin
          Q1.SQL.Text := dmSqlSchema.SqlCreateIndex(C_MAIN_INDEXES[i][0], C_MAIN_INDEXES[i][1]);
          if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
          Q1.ExecSQL
        end
    finally
      Existing.Free
    end;
    trQ1.Commit;

    //main_index used to be descending. MariaDB 10.8+ and MySQL 8 really store it
    //that way and then sort the whole log for every page of the QSO list
    trQ1.StartTransaction;
    Q1.SQL.Text := dmSqlSchema.SqlDescendingMainIndex;
    Q1.Open;
    cnt := Q1.Fields[0].AsInteger;
    Q1.Close;
    if cnt > 0 then
    begin
      Q1.SQL.Text := dmSqlSchema.SqlRebuildIndex(C_MAIN_INDEXES[0][0], C_MAIN_INDEXES[0][1]);
      if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
      Q1.ExecSQL
    end;
    trQ1.Commit;

    //the views by date did not order the QSOs of the same minute
    trQ1.StartTransaction;
    Q1.SQL.Text := dmSqlSchema.SqlOldQsoViews;
    Q1.Open;
    cnt := Q1.Fields[0].AsInteger;
    Q1.Close;
    trQ1.Commit;
    if cnt > 0 then
      RebuildViews;

    //common version 7: RBN server presets. The old [RBN] Server and
    //[RBNMonitor] ServerName keys become presets when the log is opened, see
    //SeedRbnSources. CREATE TABLE IF NOT EXISTS
    trQ1.StartTransaction;
    Q1.SQL.Text := dmSqlSchema.SqlCreateRbnSources;
    if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
    Q1.ExecSQL;
    trQ1.Commit;

    //log version 21 and common version 8: utf8mb3 -> utf8mb4. Rebuilds every
    //utf8mb3 table, on a large log it can take a while. The log goes first,
    //one dialog tells about both databases.
    trQ1.StartTransaction;
    ConvertDatabaseToUtf8mb4(fDBName);
    ConvertDatabaseToUtf8mb4('cqrlog_common');
    trQ1.Commit
  except
    on E : Exception do
      Application.MessageBox(PChar('Database upgrade crashed with this error:'+LineEnding+E.Message),'Error',mb_ok+mb_IconError)
  end
  finally
    if trQ1.Active then
      trQ1.Rollback
  end
end;

procedure TdmData.SetUpgradeSqlMode(const Sql : String);
begin
  if trQ1.Active then trQ1.Rollback;
  trQ1.StartTransaction;
  try
    Q1.SQL.Text := Sql;
    if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
    Q1.ExecSQL;
    trQ1.Commit
  except
    //the upgrade itself tells when something is wrong with the connection
    on E : Exception do
    begin
      if trQ1.Active then trQ1.Rollback;
      DbgLogException('DB', 'sql_mode of the upgrade', E)
    end
  end
end;

//PrepareImport drops the indexes of cqrlog_main; a program that ended before
//DoAfterImport left the log without them for good. Writes only when one is
//missing. EnsureForkSafeSchema does the same for MySQL
procedure TdmData.EnsureSqliteIndexes;
var
  Existing : TStringList;
  i        : Integer;
begin
  if trQ1.Active then trQ1.Rollback;
  Existing := TStringList.Create;
  try try
    Existing.CaseSensitive := False;
    trQ1.StartTransaction;
    Q1.SQL.Text := dmSqlSchema.SqlMainIndexNames;
    Q1.Open;
    while not Q1.EOF do
    begin
      Existing.Add(Q1.Fields[0].AsString);
      Q1.Next
    end;
    Q1.Close;
    for i := Low(C_MAIN_INDEXES) to High(C_MAIN_INDEXES) do
      if Existing.IndexOf(IndexName('cqrlog_main', C_MAIN_INDEXES[i][0])) < 0 then
      begin
        Q1.SQL.Text := dmSqlSchema.SqlCreateIndex(C_MAIN_INDEXES[i][0], C_MAIN_INDEXES[i][1]);
        if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
        Q1.ExecSQL
      end;
    trQ1.Commit
  except
    //the log works without them, only slower; the next start tries again
    on E : Exception do
      DbgLogException('DB', 'indexes of the SQLite log', E)
  end
  finally
    Q1.Close;
    if trQ1.Active then
      trQ1.Rollback;
    Existing.Free
  end
end;

//The views by date did not order the QSOs of the same minute.
//EnsureForkSafeSchema does the same for MySQL
procedure TdmData.EnsureSqliteViews;
var
  Sql : String;
  cnt : Integer;
begin
  if trQ1.Active then trQ1.Rollback;
  try try
    trQ1.StartTransaction;
    Q1.SQL.Text := SqliteOldViewsSql;
    Q1.Open;
    cnt := Q1.Fields[0].AsInteger;
    Q1.Close;
    if cnt > 0 then
      for Sql in SqliteRebuildViewsSql do
      begin
        Q1.SQL.Text := Sql;
        if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
        Q1.ExecSQL
      end;
    trQ1.Commit
  except
    //one transaction: the old views stay, the next start tries again
    on E : Exception do
      DbgLogException('DB', 'views of the SQLite log', E)
  end
  finally
    Q1.Close;
    if trQ1.Active then
      trQ1.Rollback
  end
end;

//utf8mb3 tables of Db, see TdmSqlSchema.SqlUtf8mb3Tables; the caller frees the list
function TdmData.Utf8mb3Tables(const Db : String) : TStringList;
begin
  Result := TStringList.Create;
  Q1.SQL.Text := dmSqlSchema.SqlUtf8mb3Tables(Db);
  if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
  Q1.Open;
  try
    while not Q1.EOF do
    begin
      Result.Add(Q1.Fields[0].AsString);
      Q1.Next
    end
  finally
    Q1.Close
  end
end;

//utf8mb3 tables of Db to utf8mb4.
//The log is converted first and cqrlog_common right after it, one dialog
//tells about both.
//Exception when a table stays locked by another connection, the next start
//tries again (EnsureForkSafeSchema runs on every log open)
procedure TdmData.ConvertDatabaseToUtf8mb4(const Db : String);
var
  Tables : TStringList;
  Common : TStringList;
  Dbs    : String;
  i      : Integer;
begin
  Tables := Utf8mb3Tables(Db);
  try
    if (Tables.Count > 0) and (not fUtf8mb4Announced) then
    begin
      Dbs := 'database ' + Db;
      if Db <> 'cqrlog_common' then
      begin
        Common := Utf8mb3Tables('cqrlog_common');
        try
          if Common.Count > 0 then
            Dbs := 'databases ' + Db + ' and cqrlog_common'
        finally
          Common.Free
        end
      end;
      //the ALTERs block the main thread, so tell before they start
      Application.MessageBox(PChar('CQRLOG will now convert the ' + Dbs +
        ' to the utf8mb4 character set, so names and QTHs can keep emoji.' + LineEnding +
        LineEnding + 'On a large log it may take a while. Please do not close the program.'),
        'Database upgrade', mb_ok + mb_IconInformation);
      fUtf8mb4Announced := True
    end;
    if Tables.Count > 0 then
    begin
      Screen.Cursor := crHourGlass;
      Application.ProcessMessages //Cocoa: let the window repaint after the dialog
    end;

    //lock_wait_timeout=30 from cDBSessionSetupSql: a table locked by another
    //connection fails the ALTER instead of waiting for a year (the default)
    try
      for i := 0 to Tables.Count-1 do
      begin
        Q1.SQL.Text := dmSqlSchema.SqlConvertTableToUtf8mb4(Db, Tables[i]);
        if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
        Q1.ExecSQL
      end;
      Q1.SQL.Text := dmSqlSchema.SqlAlterDatabaseUtf8mb4(Db);
      if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
      Q1.ExecSQL
    finally
      Screen.Cursor := crDefault
    end
  finally
    Tables.Free
  end
end;

procedure TdmData.RepairTables(nr : Word);
var
  db : String;
begin
  db := GetProperDBName(nr);
  Q.Close;
  try
    if trQ.Active then trQ.RollBack;
    trQ.StartTransaction;
    Q.SQL.Text := dmSqlSchema.SqlBaseTables(db);
    Q.Open;
    while not Q.Eof do
    begin
      Q1.Close;
      if trQ1.Active then trQ1.Rollback;

      trQ1.StartTransaction;
      Q1.SQL.Text := dmSqlSchema.SqlRepairTable(db, Q.Fields[0].AsString);
      if fDebugLevel>=1 then Writeln(Q1.SQL.Text);
      Q1.ExecSQL;
      trQ1.Commit;

      Q.Next
    end
  finally
    dmData.Q1.Close;
    if trQ1.Active then trQ1.Rollback;
    dmData.Q.Close;
    if trQ.Active then trQ.RollBack
  end
end;

procedure TdmData.CreateQSLTmpTable;
var
  i : Integer;
  s : String;
begin
  Q.Close;
  if trQ.Active then
    trQ.Rollback;
  trQ.StartTransaction;
  //scQSLExport is MySQL (AUTO_INCREMENT); SQLite has its own spelling
  if DbBackend = dbSQLite then
  begin
    try
      for s in SqliteQslExportSql do
      begin
        Q.SQL.Text := s;
        if fDebugLevel>=1 then Writeln(Q.SQL.Text);
        Q.ExecSQL
      end;
      trQ.Commit
    finally
      if trQ.Active then trQ.Rollback
    end;
    exit
  end;
  try try
     Q.SQL.Text := '';
    for i:=0 to scQSLExport.Script.Count-1 do
    begin
      if Pos(';',scQSLExport.Script.Strings[i]) = 0 then
        Q.SQL.Add(scQSLExport.Script.Strings[i])
      else begin
        Q.SQL.Add(scQSLExport.Script.Strings[i]);
        if fDebugLevel>=1 then Writeln(Q.SQL.Text);
        Q.ExecSQL;
        Q.SQL.Text := ''
      end
    end
  except
    trQ.Rollback
  end
  finally
    if trQ.Active then trQ.Commit
  end
//^^ because of bug in  TSQLSript. For the firt time cretreates the database,
//second database - no effect. My workaround works. Semicolon is a delimitter.
end;

function TdmData.GetMysqldPath : String;
//Path of the database server binary. mariadbd is its current name, mysqld
//the old one that most distributions still provide as a symlink; mariadb
//(without the d) is the client and cannot start the database. The first
//path found wins, a copy bundled with the program is the fallback.
const
  {$IFDEF DARWIN}
  cServerPathsDarwin : array[0..7] of String = (
    '/opt/homebrew/opt/mariadb/bin/mariadbd',
    '/opt/homebrew/opt/mariadb/bin/mysqld',
    '/usr/local/opt/mariadb/bin/mariadbd',
    '/usr/local/opt/mariadb/bin/mysqld',
    '/opt/homebrew/bin/mariadbd',
    '/opt/homebrew/bin/mysqld',
    '/usr/local/bin/mariadbd',
    '/usr/local/bin/mysqld');
  {$ENDIF}
  cServerPaths : array[0..6] of String = (
    '/usr/sbin/mariadbd',      //Debian, Ubuntu
    '/usr/sbin/mysqld',        //openSUSE, Debian symlink
    '/usr/bin/mysqld_safe',    //Fedora
    '/usr/bin/mariadbd-safe',  //Fedora without the mysql symlinks
    '/usr/libexec/mariadbd',   //Fedora, RHEL
    '/usr/bin/mariadbd',       //Arch
    '/usr/bin/mysqld');
var
  i : Integer;
begin
  {$IFDEF DARWIN}
  for i := Low(cServerPathsDarwin) to High(cServerPathsDarwin) do
    if FileExistsUTF8(cServerPathsDarwin[i]) then
      Exit(cServerPathsDarwin[i]);
  {$ENDIF}
  for i := Low(cServerPaths) to High(cServerPaths) do
    if FileExistsUTF8(cServerPaths[i]) then
      Exit(cServerPaths[i]);
  if FileExistsUTF8(ExtractFilePath(Paramstr(0)) + 'mysqld') then //bundled (AppImage)
    Exit(ExtractFilePath(Paramstr(0)) + 'mysqld');
    
  Result := 'mysqld' //don't know where the server is, so hopefully it is in $PATH
end;

procedure TdmData.PrepareMysqlConfigFile;
var
  f : TextFile;
  l : TStringList;
  i : Integer;
begin
  if not FileExistsUTF8(fHomeDir+'database'+DirectorySeparator+'mysql.cnf') then
  begin
    AssignFile(f,fHomeDir+'database'+DirectorySeparator+'mysql.cnf');
    Rewrite(f);
    Writeln(f,scMySQLConfig.Script.Text);
    CloseFile(f)
  end
  else begin
    //innodb_additional_mem_pool_size is deprecated in MySQL >= 5.6.3
    //and MySQL in Ubuntu 16.04 doesn't start with this parameter
    //in mysql.cnf
    //it seems I can remove it in all versions of MySQL used by CQRLOG

    l := TStringList.Create;
    try try
      l.LoadFromFile(fHomeDir+'database'+DirectorySeparator+'mysql.cnf');
      i := l.IndexOf('innodb_additional_mem_pool_size=1M');
      if i > -1 then
      begin
        l.Strings[i] := '#innodb_additional_mem_pool_size=1M';
        l.SaveToFile(fHomeDir+'database'+DirectorySeparator+'mysql.cnf')
      end
    except
      on E : Exception do
        Writeln(E.Message)
    end
    finally
      FreeAndNil(l);
    end
  end
end;

procedure TdmData.StartMysqldProcess;
var
  mysqld    : String;
  Connected : Boolean = False;
  Tryies    : Word = 0;
  index     :integer;
  paramList :TStringList;
  StartedAt : TDateTime;
  ExecError : String = '';
  ErrFile   : String;
  ErrAge    : LongInt;
begin
  mysqld := GetMysqldPath;
  PrepareMysqlConfigFile;
  MySQLProcess := TProcess.Create(nil);
  MySQLProcess.Executable := mysqld;
  index:=0;
  paramList := TStringList.Create;
  paramList.Delimiter := ' ';
  paramList.DelimitedText := (' --defaults-file='+fHomeDir+'database/'+'mysql.cnf'+
                              ' --datadir='+fHomeDir+'database/'+
                              ' --socket='+fHomeDir+'database/sock'+
                              ' --port=64000');
  MySQLProcess.Parameters.Clear;
  while index < paramList.Count do
  begin
    MySQLProcess.Parameters.Add(paramList[index]);
    inc(index);
  end;
  paramList.Free;

  if dmData.DebugLevel>=1 then Writeln('MySQLProcess.Executable: ',MySQLProcess.Executable,' Parameters: ',MySQLProcess.Parameters.Text);
  StartedAt := Now;
  //a binary that does not exist (the bare name from $PATH) raises here
  try
    MySQLProcess.Execute
  except
    on E : Exception do
    begin
      ExecError := E.Message;
      if fDebugLevel>=1 then Writeln('Could not run ', mysqld, ': ', ExecError)
    end
  end;

  if MainCon.Connected then
    MainCon.Connected := False;

  MainCon.HostName     := '127.0.0.1';
  MainCon.Params.Text  := 'Port=64000'+LineEnding+cDBSSLNoVerify;
  MainCon.DatabaseName := 'information_schema';
  MainCon.UserName     := 'cqrlog';
  MainCon.Password     := 'cqrlog';

  //nothing to wait for when the server did not run
  while ExecError = '' do
  begin
    try try
      Connected := True;
      inc(Tryies);
      MainCon.Connected := True
    except
      on E : Exception do
      begin
        if fDebugLevel>=1 then Writeln('Trying to connect to database');
        Sleep(1000);
        Connected := False;
        if fDebugLevel>=1 then Writeln(E.Message);
        if fDebugLevel>=1 then Writeln('Trying:',Tryies);
	if (Tryies > 7) then
	  Break
	else
          Continue
      end
    end
    finally
      MainCon.Connected := False
    end;
    if Connected or (Tryies>5) then break
  end;
  MainCon.DatabaseName := '';
  if not Connected then
  begin
    ErrFile := fDataDir + 'mysql.err';
    ErrAge  := FileAgeUTF8(ErrFile);
    with TfrmDbError.Create(nil) do
    try
      ServerPath := mysqld;
      StartError := ExecError;
      //mysql.err is appended to, an old one says nothing about this start;
      //file times have a 2 s resolution on some file systems
      ErrLogWritten := (ErrAge <> -1) and
                       (FileDateToDateTime(ErrAge) >= StartedAt - 2/SecsPerDay);
      ShowModal
    finally
      Free
    end
  end
end;

function TdmData.BandModFromFreq(freq : String;var mode,band : String) : Boolean;
var
  tmp : Extended;
  cw, ssb : Extended;
  rows : TDataSet;
begin
  Result := False;
  if (freq = '') then
    exit;
  if not TryStrToFloat(freq,tmp) then
    exit;
  tmp := tmp/1000;
  freq := FloatToStr(tmp);

  rows := dmSqlRef.OpenBandByFreqRows(freq);
  try
    rows.Last;   //to get proper record count
    if dmData.DebugLevel>=1 then Writeln('qBands.RecorfdCount: ',rows.RecordCount);
    if rows.RecordCount = 0 then
      exit;
    rows.First;
    band := rows.Fields[1].AsString;
    cw   := rows.Fields[4].AsFloat;
    ssb  := rows.Fields[6].AsFloat
  finally
    dmSqlRef.CloseRows
  end;

  Result := True;
  if (tmp <= cw) then
    mode := 'CW'
  else begin
    if (tmp >= ssb) then
      mode := 'SSB'
    else
      mode := 'RTTY';
  end;
  if dmData.DebugLevel>=1 then Writeln('TdmData.BandModFromFreq:',Result,' cw ',FloatToStr(cw),' ssb ',FloatToStr(ssb))
end;

function TdmData.TriggersExistsOnCqrlog_main : Boolean;
begin
  Q.Close;
  if trQ.Active then trQ.Rollback;
  try
    Q.SQL.Text := dmSqlSchema.SqlShowTriggers(fDBName);
    Q.Open;
    Result := Q.RecordCount > 0
  finally
    Q.Close;
    trQ.RollBack
  end
end;

procedure TdmData.DeleteOldConfigFiles;
var
  res: byte;
  SearchRec: TSearchRec;
begin
  res := FindFirst(fHomeDir + '*cqrlog.cfg', faAnyFile, SearchRec);
  while Res = 0 do
  begin
    if FileExists(fHomeDir + SearchRec.Name) then
      DeleteFile(fHomeDir + SearchRec.Name);
    if fDebugLevel>=1 then
      Writeln('Deleting config file: ',SearchRec.Name);
    Res := FindNext(SearchRec)
  end;
  FindClose(SearchRec)
end;

function TdmData.TableExists(TableName : String) : Boolean;
var
  t  : TSQLQuery;
  tr : TSQLTransaction;
begin
  Result := True;
  t := TSQLQuery.Create(nil);
  tr := TSQLTransaction.Create(nil);
  try
    t.Transaction := tr;
    tr.DataBase   := MainCon;
    t.DataBase    := MainCon;

    t.SQL.Text := dmSqlSchema.SqlTableExists(fDBName, TableName);
    if fDebugLevel>=1 then Writeln(t.SQL.Text);
    t.Open;
    Result := t.RecordCount>0
  finally
    t.Close;
    tr.Rollback;
    FreeAndNil(t);
    FreeAndNil(tr)
  end
end;

function TdmData.FieldExists(TableName, FieldName : String) : Boolean;
var
  t  : TSQLQuery;
  tr : TSQLTransaction;
begin
  Result := True;
  t := TSQLQuery.Create(nil);
  tr := TSQLTransaction.Create(nil);
  try
    t.Transaction := tr;
    tr.DataBase   := MainCon;
    t.DataBase    := MainCon;

    t.SQL.Text := dmSqlSchema.SqlFieldExists(fDBName, TableName, FieldName);
    if fDebugLevel>=1 then Writeln(t.SQL.Text);
    t.Open;
    Result := t.RecordCount>0
  finally
    t.Close;
    tr.Rollback;
    FreeAndNil(t);
    FreeAndNil(tr)
  end
end;

function TdmData.ConstraintExists(TableName, ConstraintName : String) : Boolean;
var
  t  : TSQLQuery;
  tr : TSQLTransaction;
begin
  Result := True;
  t := TSQLQuery.Create(nil);
  tr := TSQLTransaction.Create(nil);
  try
    t.Transaction := tr;
    tr.DataBase   := MainCon;
    t.DataBase    := MainCon;

    t.SQL.Text := dmSqlSchema.SqlConstraintExists(fDBName, TableName, ConstraintName);
    if fDebugLevel>=1 then Writeln(t.SQL.Text);
    t.Open;
    Result := t.RecordCount>0
  finally
    t.Close;
    tr.Rollback;
    FreeAndNil(t);
    FreeAndNil(tr)
  end
end;


procedure TdmData.PrepareEmptyLogUploadStatusTables(lQ : TSQLQuery;lTr : TSQLTransaction);
const
  C_LOGS : array[0..3] of String = (C_HAMQTH, C_CLUBLOG, C_HRDLOG, C_UDPLOG);
var
  Commit : Boolean = False;
  i : Integer;
begin
  Commit := not lTr.Active;

  if Commit then
    lTr.StartTransaction;

  lQ.SQL.Text := dmSqlUpload.SqlSeedLogChangesDone;
  if fDebugLevel>=1 then Writeln(lQ.SQL.Text);
  lQ.ExecSQL;

  for i := Low(C_LOGS) to High(C_LOGS) do
  begin
    lQ.SQL.Text := dmSqlUpload.SqlSeedUploadStatus(C_LOGS[i]);
    if fDebugLevel>=1 then Writeln(lQ.SQL.Text);
    lQ.ExecSQL
  end;

  if Commit then
    lTr.Commit
end;


{
eqsl_qsl_sent varchar(1) default '' not null,
eqsl_qslsdate date default null,
}
procedure TdmData.RemoveeQSLUploadedFlag(id : Integer);
var
  t  : TSQLQuery;
  tr : TSQLTransaction;
begin
  t := TSQLQuery.Create(nil);
  tr := TSQLTransaction.Create(nil);
  try try
    dmLogUpload.DisableOnlineLogSupport;

    t.Transaction := tr;
    tr.DataBase   := MainCon;
    t.DataBase    := MainCon;

    tr.StartTransaction;
    t.SQL.Text := dmSqlQsl.SqlClearEqslSent(id);
    if fDebugLevel>=1 then Writeln(t.SQL.Text);
    t.ExecSQL
  except
    on E : Exception do
    begin
      Writeln(E.Message);
      tr.Rollback
    end
  end;
  finally
    t.Close;
    if tr.Active then
      tr.Commit;

    if dmLogUpload.LogUploadEnabled then
      dmLogUpload.EnableOnlineLogSupport(False);

    FreeAndNil(t);
    FreeAndNil(tr)
  end
end;

{
lotw_qslsdate DATE default null,
lotw_qsls VARCHAR(3) DEFAULT '' not null,
}
procedure TdmData.RemoveLoTWUploadedFlag(id : Integer);
var
  t  : TSQLQuery;
  tr : TSQLTransaction;
begin
  t := TSQLQuery.Create(nil);
  tr := TSQLTransaction.Create(nil);
  try try
    dmLogUpload.DisableOnlineLogSupport;

    t.Transaction := tr;
    tr.DataBase   := MainCon;
    t.DataBase    := MainCon;

    tr.StartTransaction;
    t.SQL.Text := dmSqlQsl.SqlClearLotwSent(id);
    if fDebugLevel>=1 then Writeln(t.SQL.Text);
    t.ExecSQL
  except
    on E : Exception do
    begin
      Writeln(E.Message);
      tr.Rollback
    end
  end;
  finally
    t.Close;
    if tr.Active then
      tr.Commit;

    if dmLogUpload.LogUploadEnabled then
      dmLogUpload.EnableOnlineLogSupport(False);

    FreeAndNil(t);
    FreeAndNil(tr)
  end
end;

//Closes a query of a worker thread. ROLLBACK raises when the server is gone;
//in a finally block that skipped the LeaveCriticalsection after it and the
//main thread hung on the lock. The next query reports the dead connection
procedure TdmData.EndThreadQuery(Query : TSQLQuery; Transaction : TSQLTransaction);
begin
  try
    Query.Close;
    if Transaction.Active then
      Transaction.Rollback
  except
    on E : Exception do
      DbgLogException('DB', 'end of ' + Query.Name, E)
  end
end;

function TdmData.CallExistsInLog(callsign,band,mode,LastDate,LastTime : String) : Boolean;
begin
  Result := False;
  EnterCriticalsection(csPreviousQSO);
  try try
    qBandMapFil.Close;

    //this ugly query is because I made a stupid mistake when stored qsodate and time_on as Varchar(), now it's probably
    //too late to rewrite it (Petr, OK2CQR)
    qBandMapFil.SQL.Text := dmSqlQso.SqlQsoAfter(callsign, band, mode, LastDate, LastTime);
    if fDebugLevel>=1 then Writeln(qBandMapFil.SQL.Text);
    qBandMapFil.Open;
    Result := qBandMapFil.RecordCount > 0
  finally
    EndThreadQuery(qBandMapFil, trBandMapFil)
  end
  finally
    LeaveCriticalsection(csPreviousQSO)
  end
end;

function TdmData.CachedDxccStatus(Adif : Word; const Band, Mode : String) : Integer;
begin
  EnterCriticalsection(csRbnMon);
  try
    RbnMonDXCCInfo(Adif, Band, Mode, Result)
  finally
    LeaveCriticalsection(csRbnMon)
  end
end;

function TdmData.RbnMonDXCCInfo(adif : Word; band, mode : String; var index : integer) : String;
var
  sAdif : String = '';
begin
  // index : 0 - unknown country, no qsl needed
  // index : 1 - New country
  // index : 2 - New band country
  // index : 3 - New mode country
  // index : 4 - QSL needed
  if (adif = 0) then
  begin
    Result := 'Unknown country';
    index  := 0;
    exit
  end;
  index := 1;
  sAdif := IntToStr(adif);

  if trRbnMon.Active then
    trRbnMon.Rollback;

  try try
    qRbnMon.SQL.Text := dmSqlStat.SqlSpotQsoCfmOnBandMode(dmData.DBName, sAdif, band, mode);
    trRbnMon.StartTransaction;
    qRbnMon.Open;
    if qRbnMon.Fields[0].AsInteger > 0 then
    begin
      Result := 'Confirmed country!!';
      index  := 0
    end
    else begin
      qRbnMon.Close;
      qRbnMon.SQL.Text := dmSqlStat.SqlSpotQsoOnBandMode(dmData.DBName, sAdif, band, mode);
      qRbnMon.Open;
      if qRbnMon.Fields[0].AsInteger > 0 then
      begin
        Result := 'QSL needed !!';
        index := 4
      end
      else begin
        qRbnMon.Close;
        qRbnMon.SQL.Text := dmSqlStat.SqlSpotQsoOnBand(dmData.DBName, sAdif, band);
        qRbnMon.Open;
        if qRbnMon.Fields[0].AsInteger > 0 then
        begin
          Result := 'New mode country!!';
          index  := 3
        end
        else begin
          qRbnMon.Close;
          qRbnMon.SQL.Text := dmSqlStat.SqlSpotQsoWithDxcc(dmData.DBName, sAdif);
          qRbnMon.Open;
          if qRbnMon.Fields[0].AsInteger>0 then
          begin
            Result := 'New band country!!';
            index  := 2
          end
          else begin
            Result := 'New country!!';
            index  := 1
          end
        end
      end
    end
  except
    //a dead connection answered "New country", and RbnLogCache kept that for
    //10 minutes; the RBN thread (the only caller) reconnects on this one
    on E : ESQLDatabaseError do
      raise;
    on E : Exception do
      Writeln(E.Message)
  end
  finally
    qRbnMon.Close;
    trRbnMon.Rollback
  end
end;

//Called through RbnLogCache from the RBN worker thread AND from the band map
//log check thread. qRbnMon is one query on one
//connection, and two threads inside the MySQL client at once hang it, so the
//two fetches below take csRbnMon for the whole round trip
function TdmData.RbnLastQso(const callsign,band,mode : String) : String;
begin
  Result := '';
  EnterCriticalsection(csRbnMon);
  try try
    qRbnMon.Close;
    qRbnMon.SQL.Text := dmSqlQso.SqlLastQsoParams;
    qRbnMon.Prepare;
    qRbnMon.ParamByName('callsign').AsString := callsign;
    qRbnMon.ParamByName('band').AsString := band;
    qRbnMon.ParamByName('mode').AsString := mode;
    if fDebugLevel>=1 then Writeln(qRbnMon.SQL.Text);
    qRbnMon.Open;
    if not qRbnMon.EOF then
      Result := qRbnMon.Fields[0].AsString + ' ' + qRbnMon.Fields[1].AsString
  finally
    EndThreadQuery(qRbnMon, trRbnMon)
  end
  finally
    LeaveCriticalsection(csRbnMon)
  end
end;

//Called through RbnLogCache from the band map log check thread: the short
//names of the clubs the heard station is a member of on the day, 'EPC, SOTA'.
//Only clubs looked up by callsign (MainFields = call); a club keyed by QTH,
//award, county or state cannot be told from a spot. One query per such club,
//on qRbnMon under csRbnMon like RbnLastQso; the cache keeps the answer per
//call and day, so this runs once per heard station
function TdmData.RbnMembership(const callsign, date : String) : String;
var
  n      : Integer;
  Club   : TClub;
  idcall : String;
begin
  Result := '';
  idcall := dmUtils.GetIDCall(callsign);
  EnterCriticalsection(csRbnMon);
  try
    for n := 1 to 5 do
    begin
      case n of
        1 : Club := dmMembership.Club1;
        2 : Club := dmMembership.Club2;
        3 : Club := dmMembership.Club3;
        4 : Club := dmMembership.Club4;
        else Club := dmMembership.Club5
      end;
      if (Club.Name = '') or (Club.ClubField = '') or (Club.MainFieled <> 'idcall') then
        Continue;
      qRbnMon.Close;
      qRbnMon.SQL.Text := dmSqlRef.SqlClubMember('club'+IntToStr(n), Club.ClubField, idcall, date);
      if fDebugLevel>=1 then Writeln(qRbnMon.SQL.Text);
      try
        qRbnMon.Open;
        if not qRbnMon.EOF then
        begin
          if Result <> '' then
            Result := Result + ', ';
          Result := Result + Club.Name
        end
      finally
        qRbnMon.Close;
        trRbnMon.RollBack
      end
    end
  finally
    LeaveCriticalsection(csRbnMon)
  end
end;

//Reopens a connection whose TCP session died under it, typically "Server has
//gone away" (2006) after a network drop to a server in the LAN. Restores the
//per-session state OpenConnections/OpenDatabase had set on it (sql_mode,
//USE <log>). Closing the connection closes every dataset on it, so the caller
//refreshes what it shows. Returns False when the server is still unreachable.
//Caller holds the lock of connections shared with a worker thread
function TdmData.ReopenConnection(con : TSQLConnection; const What : String) : Boolean;
begin
  Result := False;
  try
    //forced: a transaction left open can not be rolled back on a dead
    //connection, the error kept the connection open for good
    con.Close(True);
    con.Connected := True;
    //SQLite: the connection reopens the file itself, PRAGMAs included
    if DbBackend = dbMySQL then
    begin
      UseStandardEscaping;
      con.ExecuteDirect(cDBSessionSetupSql);
      if fDBName <> '' then
        con.ExecuteDirect(dmSqlSchema.SqlUseDb(fDBName))
    end;
    //ExecuteDirect leaves the transaction it started active; callers use
    //StartTransaction without checking
    if Assigned(con.Transaction) and con.Transaction.Active then
      con.Transaction.Rollback;
    Result := True;
    DbgLog('DB',What + ': reconnected')
  except
    on E : Exception do
    begin
      DbgLog('DB',What + ': reconnect failed: ' + E.Message);
      try
        con.Close(True)
      except
      end
    end
  end
end;

//Cheap round trip to find a dead connection before a user action hits it.
//Returns False when the connection was found dead and could not be reopened;
//Reopened tells the caller its datasets were closed on the way
function TdmData.PingConnection(con : TSQLConnection; const What : String; out Reopened : Boolean) : Boolean;
var
  wasActive : Boolean;
begin
  Result   := True;
  Reopened := False;
  //left closed by a failed reopen. ExecuteDirect would open it by itself, but
  //without the session setup
  if not con.Connected then
  begin
    Result   := ReopenConnection(con, What);
    Reopened := Result;
    exit
  end;
  try
    wasActive := Assigned(con.Transaction) and con.Transaction.Active;
    con.ExecuteDirect('SELECT 1');
    if (not wasActive) and Assigned(con.Transaction) and con.Transaction.Active then
      con.Transaction.Rollback
  except
    on E : ESQLDatabaseError do
    begin
      DbgLog('DB',What + ': ping failed (' + E.Message + ')');
      Result   := ReopenConnection(con, What);
      Reopened := Result
    end
  end
end;

function TdmData.PingConnection(con : TSQLConnection; const What : String) : Boolean;
var
  dummy : Boolean;
begin
  Result := PingConnection(con, What, dummy)
end;

//Called by the RBN worker after a query on RbnMonCon raised ESQLDatabaseError.
//Nothing else reopened this connection, so the worker had no way to recover.
//Returns False when the server is still unreachable; the caller waits and
//retries with the next spot
function TdmData.ReconnectRbnMon : Boolean;
begin
  EnterCriticalsection(csRbnMon);
  try
    Result := ReopenConnection(RbnMonCon,'RbnMonCon')
  finally
    LeaveCriticalsection(csRbnMon)
  end
end;

//the same for the band map thread after CallExistsInLog failed
function TdmData.ReconnectBandMap : Boolean;
begin
  EnterCriticalsection(csPreviousQSO);
  try
    Result := ReopenConnection(BandMapCon,'BandMapCon')
  finally
    LeaveCriticalsection(csPreviousQSO)
  end
end;

//the same under the lock, for the ping timer
function TdmData.PingRbnMon : Boolean;
begin
  EnterCriticalsection(csRbnMon);
  try
    Result := PingConnection(RbnMonCon,'RbnMonCon')
  finally
    LeaveCriticalsection(csRbnMon)
  end
end;

procedure TdmData.StoreFreqMemories(grid : TStringGrid);
var
  i : Integer;
begin
  try try
    dmData.qFreqMemGrid.Close;
    if dmData.trFreqMemGrid.Active then  dmData.trFreqMemGrid.Rollback;
    dmData.trFreqMemGrid.StartTransaction;
    dmData.qFreqMemGrid.SQL.Text := dmSqlUserData.SqlDeleteFreqMemories;
    dmData.qFreqMemGrid.ExecSQL;
    dmData.trFreqMemGrid.Commit;

    dmData.trFreqMemGrid.StartTransaction;
    dmData.qFreqMemGrid.SQL.Text := dmSqlUserData.SqlInsertFreqMemory;
    for i:= 1 to grid.RowCount-1 do
    begin
      qFreqMemGrid.Prepare;
      {$IF DEFINED(DARWIN) OR DEFINED(CPUAARCH64)} //aarch64 Linux too (Raspberry Pi)
      //compiler bug: FPC 3.2.2 for aarch64 with -O2 miscompiles
      //TParam.AsFloat (silently stores 0); the Currency path avoids it
      qFreqMemGrid.Params[0].AsCurrency := StrToCurr(grid.Cells[0,i]);
      {$ELSE}
      qFreqMemGrid.Params[0].AsFloat   := StrToFloat(grid.Cells[0,i]);
      {$ENDIF}
      qFreqMemGrid.Params[1].AsString  := grid.Cells[1,i];
      qFreqMemGrid.Params[2].AsInteger := StrToInt(grid.Cells[2,i]);
      qFreqMemGrid.Params[3].AsUTF8String  := grid.Cells[3,i];
      qFreqMemGrid.ExecSQL;
    end
  except
    dmData.trFreqMemGrid.Rollback
  end
  finally
    dmData.qFreqMemGrid.Close;
    if dmData.trFreqMemGrid.Active then
      dmData.trFreqMemGrid.Commit;
    OpenFreqMemories(frmTRXControl.GetRawMode)
  end
end;

procedure TdmData.LoadFreqMemories(grid : TStringGrid);
begin
  try
    grid.clear;
    grid.RowCount := 1;
    dmData.qFreqMemGrid.Close;
    if  dmData.trFreqMemGrid.Active then dmData.trFreqMemGrid.Rollback;
    dmData.trFreqMemGrid.StartTransaction;
    dmData.qFreqMemGrid.SQL.Text := dmSqlUserData.SqlFreqMemoriesForGrid;
    dmData.qFreqMemGrid.Open;
    while not dmData.qFreqMemGrid.Eof do
    begin
      grid.RowCount := grid.RowCount + 1;
      grid.Cells[0,grid.RowCount-1] := FloatToStrF(qFreqMemGrid.Fields[0].AsFloat,ffFixed,15,3);
      grid.Cells[1,grid.RowCount-1] := qFreqMemGrid.Fields[1].AsString;
      grid.Cells[2,grid.RowCount-1] := IntToStr(qFreqMemGrid.Fields[2].AsInteger);
      grid.Cells[3,grid.RowCount-1] := qFreqMemGrid.Fields[3].AsUTF8String;
      qFreqMemGrid.Next
    end
  finally
    dmData.qFreqMemGrid.Close;
    dmData.trFreqMemGrid.Rollback
  end

end;

procedure TdmData.OpenFreqMemories(mode : String);
var
  c : integer;
begin
  qFreqMem.Close;
  if trFreqMem.Active then trFreqMem.Rollback;

  if not cqrini.ReadBool('TRX',dmUtils.PlatformKey('MemModeRelated'),False) then mode:='';   //use related settings!!

  qFreqMem.SQL.Text := dmSqlUserData.SqlFreqMemoriesForMode(mode);
  if fDebugLevel>=1 then
                    Writeln('FreqmemSql:',qFreqMem.SQL.Text);
  trFreqMem.StartTransaction;
  qFreqMem.Open;
  qFreqMem.Last;  //to get proper record count
  FreqMemCount:=qFreqMem.RecordCount;
  setLength(MemNR,(FreqMemCount)+1);
  qFreqMem.First;
  qFreqMem.prior;
  fFirstMemId := qFreqMem.Fields[0].AsInteger;
  c:=-1;

  repeat
    begin
      inc(c);
       MemNR[c]:= qFreqMem.Fields[0].AsInteger;
       if fDebugLevel>=1 then
          Writeln('FreqmemNR:',c,'=',MemNR[c]);
       qFreqMem.Next;
    end;
   until qFreqMem.Eof;

  qFreqMem.Last;
  fLastMemId := qFreqMem.Fields[0].AsInteger;


  if fDebugLevel>=1 then
     Writeln('FreqmemFirst:',fFirstMemId,'  FreqmemLast:',fLastMemId);
end;

procedure TdmData.GetCurrentFreqFromMem(var freq : Double; var mode : String; var bandwidth : Integer; var info : String);
var
   c: integer;
begin
  if qFreqMem.Active and (FreqMemCount > 0) then
  begin
    freq      := qFreqMem.Fields[1].AsFloat;
    mode      := qFreqMem.Fields[2].AsString;
    bandwidth := qFreqMem.Fields[3].AsInteger;
    info      := qFreqMem.Fields[4].AsString;
    frmTRXControl.edtMemNr.Font.Color:= clDefault; // May be red if previous was "None"
    if info='' then
          begin
            for c:=0 to  FreqMemCount do
                if MemNR[c]= qFreqMem.Fields[0].AsInteger then break;
            frmTRXControl.edtMemNr.Text := IntToStr(c+1)+' of '+ IntToStr(FreqMemCount);
            end
               else frmTRXControl.edtMemNr.Text := info;
    frmTRXControl.infosetstage :=1;
  end
  else begin
     freq      := 0;
     mode      := 'CW';
     bandwidth := 0;
     frmTRXControl.edtMemNr.Font.Color:= clRed;
     frmTRXControl.edtMemNr.Text := 'None';
     frmTRXControl.infosetstage :=1;
  end;
  if fDebugLevel>=1 then Writeln('Freq:',freq,' mode:',mode,' bandwidth:',bandwidth);
end;

procedure TdmData.GetPreviousFreqFromMem(var freq : Double; var mode : String; var bandwidth : Integer; var info : String);
begin
  if not qFreqMem.Active then
  begin
    OpenFreqMemories(frmTRXControl.GetRawMode);
    qFreqMem.Last
  end
  else begin
    //if qFreqMem.Bof then  doesn't work because when it's on the first record, it has to call Prior again to be sure that
    //it's really first - that caused user has to click twice to get on the end of the table
    if fDebugLevel>=1 then writeln('-----------UP---', qFreqMem.Fields[0].AsInteger,' ',   fFirstMemId);
    if (fFirstMemId = qFreqMem.Fields[0].AsInteger) then
      qFreqMem.Last
    else
      qFreqMem.Prior
  end;
  GetCurrentFreqFromMem(freq,mode,bandwidth,info)
end;


procedure TdmData.GetNextFreqFromMem(var freq : Double; var mode : String; var bandwidth : Integer; var info : String);
begin
  if not qFreqMem.Active then
  begin
    OpenFreqMemories(frmTRXControl.GetRawMode);
    qFreqMem.First
  end
  else begin
    //if qFreqMem.Eof then the same problem like with Bof()
    if fDebugLevel>=1 then writeln('-----------DN---', qFreqMem.Fields[0].AsInteger,' ',   fLastMemId);
    if (fLastMemId = qFreqMem.Fields[0].AsInteger) then
      qFreqMem.First
    else
      qFreqMem.Next
  end;
  GetCurrentFreqFromMem(freq,mode,bandwidth,info)
end;


procedure TdmData.SaveBandChanges(band : String; BandBegin, BandEnd, BandCW, BandRTTY, BandSSB, RXOffset, TXOffset : Currency);
begin
  dmSqlRef.SaveBand(band, BandBegin, BandEnd, BandCW, BandRTTY, BandSSB, RXOffset, TXOffset);
  dmDXCluster.InvalidateBands
end;

procedure TdmData.GetRXTXOffset(Freq : Currency; var RXOffset,TXOffset : Currency);
begin
  dmSqlRef.GetBandOffsets(Freq, RXOffset, TXOffset)
end;

procedure TdmData.CreateDBConnections;
begin
  LoadDbBackend;
  MainCon      := NewDbConnection;
  BandMapCon   := NewDbConnection;
  RbnMonCon    := NewDbConnection;
  //20000: a contest evening can bring that many distinct call/band/mode in
  //the ten minutes an entry lives
  RbnLogCache  := TRbnLogCache.Create(20000);
  RbnLogCache.OnLastQso     := @RbnLastQso;
  RbnLogCache.OnDxccStatus  := @CachedDxccStatus;
  RbnLogCache.OnMembership  := @RbnMembership;
  LogUploadCon := NewDbConnection;
  dbDXC        := NewDbConnection;
  if DbBackend = dbSQLite then
  begin
    TraceSqliteWrites := fDebugLevel >= 1;
    TCqrSqliteConnection(MainCon).TraceName      := 'MainCon';
    TCqrSqliteConnection(BandMapCon).TraceName   := 'BandMapCon';
    TCqrSqliteConnection(RbnMonCon).TraceName    := 'RbnMonCon';
    TCqrSqliteConnection(LogUploadCon).TraceName := 'LogUploadCon';
    TCqrSqliteConnection(dbDXC).TraceName        := 'dbDXC'
  end
end;


function TdmData.GetDebugLevel : Integer;
var
  i : Integer;
begin
  Result := 0;
  Application.CaseSensitiveOptions:=False; // this is done at start but to be sure...
  if Application.HasOption('debug') then
     if TryStrToInt(Application.GetOptionValue('debug'),i) then
                                                               Result:=i;
end;

function TdmData.GetNewLogNumber : Integer;
var
  t  : TSQLQuery;
  tr : TSQLTransaction;
  i  : Integer = 1;
begin
  if DbBackend = dbSQLite then
    Exit(NextSqliteLogNr(fSqliteLogs));
  Result := 0;
  t := TSQLQuery.Create(nil);
  tr := TSQLTransaction.Create(nil);
  try
    t.Transaction := tr;
    tr.DataBase   := MainCon;
    t.DataBase    := MainCon;

    t.SQL.Text := dmSqlSchema.SqlLogNumbers;
    if fDebugLevel>=1 then Writeln(t.SQL.Text);
    t.Open;

    t.First;
    while not t.EOF do
    begin
      if (i = t.Fields[0].AsInteger) then
      begin
        inc(i)
      end
      else begin
        break
      end;

      t.Next
    end;

    Result := i
  finally
    t.Close;
    tr.Rollback;
    FreeAndNil(t);
    FreeAndNil(tr)
  end
end;

procedure TdmData.LoadQSODateColorSettings;
begin
  UseQSOColor  := cqrini.ReadBool('Program', 'QSODiffColor', False);
  QSOColor     := cqrini.ReadInteger('Program', 'QSOColor', clBlack);

  if UseQSOColor then
  begin
    if dmUtils.IsDateOK(cqrini.ReadString('Program', 'QSOColorDate', '')) then
      QSOColorDate := dmUtils.StrToDateFormat(cqrini.ReadString('Program', 'QSOColorDate', ''))
    else
      QSOColorDate := dmUtils.StrToDateFormat('2050-12-31')
  end
  else
    QSOColorDate := now
end;

//[Login] Backend in cqrlog_login.cfg; a missing key means MySQL, so every
//existing installation keeps running exactly as before
//--sqlite=<file> opens that SQLite log and leaves cqrlog_login.cfg alone,
//a developer switch; users pick the backend in the first-run dialog
procedure TdmData.LoadDbBackend;
var
  ini : TIniFile;
begin
  if Application.HasOption('sqlite') then
  begin
    DbBackend   := dbSQLite;
    fSqliteFileFromCmdLine := True;
    fSqliteFile := ExpandFileName(Application.GetOptionValue('sqlite'))
  end
  else begin
    ForceDirectories(GetAppConfigDir(False));
    ini := TIniFile.Create(GetAppConfigDir(False)+'cqrlog_login.cfg');
    try
      //neither a backend nor a MySQL login: a new installation
      if not (ini.ValueExists('Login','Backend') or ini.ValueExists('Login','SaveToLocal')) then
        AskForBackend(ini)
      else
        DbBackend := BackendFromConfig(ini.ReadString('Login','Backend',''));
      if DbBackend = dbSQLite then
        fSqliteFile := ini.ReadString('Login','SqliteFile','')
    finally
      ini.Free
    end
  end;
  Writeln('Database backend: ', BackendToConfig(DbBackend), ' ', fSqliteFile)
end;

//The first-run dialog, asked here because the answer decides which class the
//connections are. The answer is remembered in [Login] Backend and not asked
//again. A MySQL answer leaves frmDbSqlSel for fDBConnect, which sets up the
//server as it always did; closing the dialog without OK starts with SQLite
//this time and asks again next time.
procedure TdmData.AskForBackend(ini : TIniFile);
begin
  Application.CreateForm(TfrmDbSqlSel, frmDbSqlSel);
  frmDbSqlSel.Early := True;
  frmDbSqlSel.ShowModal;
  if frmDbSqlSel.sqlite or (not frmDbSqlSel.Answered) then
  begin
    DbBackend := dbSQLite;
    if frmDbSqlSel.Answered then
    begin
      ini.WriteString('Login','Backend',BackendToConfig(dbSQLite));
      //the first log opens by itself, as the dialog promised
      ini.WriteBool('Login','SqliteAutoOpen',True)
    end;
    FreeAndNil(frmDbSqlSel)
  end
  else begin
    DbBackend := dbMySQL;
    ini.WriteString('Login','Backend',BackendToConfig(dbMySQL))
  end
end;

//one place that decides which connection class the backend uses; the SQLite
//one sets its required PRAGMAs on every connect (uSqliteConnection)
function TdmData.NewDbConnection : TSQLConnection;
var
  MySQLCon : TMySQL57Connection;
begin
  if DbBackend = dbSQLite then
  begin
    Result := TCqrSqliteConnection.Create(self);
    Result.KeepConnection := True;
    exit
  end;

  MySQLCon := TMySQL57Connection.Create(self);
  MySQLCon.SkipLibraryVersionCheck := True;
  MySQLCon.KeepConnection := True;

  Result := MySQLCon
end;

end.


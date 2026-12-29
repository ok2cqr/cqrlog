program cqrlog;

{$mode objfpc}{$H+}
{$IFDEF WINDOWS}{$APPTYPE GUI}{$ENDIF}
uses
  uQtWorkaround,
  {$IFDEF UNIX}cmem,cthreads,{$ENDIF}{$IFDEF WINDOWS}uWinStdIO,{$ENDIF}uScrollBars,
  Interfaces, // this includes the LCL widgetset
  Forms, sysutils, Classes, fMain, fPreferences, dUtils, fNewQSO, dialogs,
  fChangeLocator, fChangeOperator, dData, dDXCC, fMarkQSL, fDXCCStat, fSort,
  fFilter, fImportProgress,
  fSelectDXCC, fGrayline, fCallbook, fTRXControl,
  fFreq, fChangeFreq, fAdifImport, fSplash, fSearch, fQTHProfiles,
  fNewQTHProfile, fEnterFreq, fExportProgress, fNewDXCluster, fDXCluster,
  fDXClusterList, dDXCluster, fWorking, fQSLMgr, fSendSpot,
  fQSODetails, fWAZITUStat, fIOTAStat, fClubSettings, fLoadClub,
  fRefCall, fGraphStat, fBandMap, fBandMapWatch, fLongNote, fDatabaseUpdate,
  fExLabelPrint, fImportLoTWWeb, fLoTWExport, fGroupEdit, fDefaultFreq,
  fKeyTexts, fCWType, fSplitSettings, MemDSLaz, SDFLaz,
  turbopoweripro, fShowStations, uMyIni, fPropagation, fSQLConsole,
  fCallAttachment, fEditDetails, fQSLViewer, fCWKeys, fSCP, fDBConnect, fNewLog,
  fRebuildMembStat, uVersion, fAbout, fChangelog, fBigSquareStat, feQSLDownload,
  feQSLUpload, fSOTAExport, fEDIExport, fNewQSODefValues, fQSLExpPref,
  fRotControl, dLogUpload, fLogUploadStatus, frCWKeys, fCallAlert,
  fNewCallAlert, fConfigStorage, fRbnFilter, fRbnMonitor, fRbnSources, fRbnSourceEdit, fRbnControl,
  fRadioMemories, fAddRadioMemory, fException, fCommentToCall,
  fNewCommentToCall, fFindCommentToCall, frExportPref, fExportPref,
  fWorkedGrids, fPropDK0WCY, fRemind, fContest, fMonWsjtx, fXfldigi,
  dMembership, dSatellite, dSqlUserData, dSqlUpload, dSqlQsl, dSqlRef, dSqlImpExp, dSqlStat, dSqlQso, dSqlSchema, uRigControl, uRotControl, azidis3, aziloc, fDOKStat,
  fCabrilloExport, uDbUtils, dQTHProfile, uConnectionInfo, gline2, uDebugLog,
  fDbSqlSel, fProgress, fDbError, fCountyStat, uBandMapStore, uRbnConnection, fBandMapGfx,
  uVersionCheck, fNewVersion, fWelcome;
var
  Splash : TfrmSplash;

{$R *.res}

begin
  //Numbers and dates go into SQL, ADIF and the hamlib protocol as text, so the
  //separators must not follow the user's locale (Windows loads it; on Unix
  //these are the FPC defaults already). ShortDateFormat is set in dData.
  {$IFDEF WINDOWS}
  //LCL loads the locale again on every WM_SETTINGCHANGE, which would overwrite
  //the values below while CQRLOG is running
  Application.UpdateFormatSettings := False;
  {$ENDIF}
  FormatSettings.DecimalSeparator  := '.';
  FormatSettings.ThousandSeparator := ',';
  FormatSettings.DateSeparator     := '-';
  FormatSettings.TimeSeparator     := ':';
  FormatSettings.ShortTimeFormat   := 'hh:nn';
  FormatSettings.LongTimeFormat    := 'hh:nn:ss';

  Application.CaseSensitiveOptions:=False;

  {$IFDEF WINDOWS}
  //a GUI exe has no stdout, in no thread; every Writeln would fail with I/O
  //error 103 (see uWinStdIO). --debug output goes to a file in the config
  //dir, otherwise nowhere
  if not IsConsole then
  begin
    if Application.HasOption('debug') then
    begin
      ForceDirectories(GetAppConfigDir(False));
      RedirectStdIO(GetAppConfigDir(False)+'cqrlog-console.log')
    end
    else
      RedirectStdIO('')
  end;
  {$ENDIF}

  // Fix default BidiMode
  // see http://bugs.freepascal.org/view.php?id=22044
  Application.BidiMode:= bdLeftToRight;

  if ((Application.HasOption('v','version')) or (Application.HasOption('h','help'))) then
     Begin
        Writeln('Cqrlog Ver:',cVERSION,' Date:',cBUILD_DATE);
        if Application.HasOption('v','version') then exit;
        Writeln;
        Writeln('-h     --help           Print this help and exit');
        Writeln('-r KEY --remote=KEY     Start with remote mode KEY= one of J,M,K');
        Writeln('                        (for KEY see: NewQSO shortcut keys)');
        Writeln('-v     --version        Print version and exit');
        Writeln('       --debug=NR       Set debug level to NR');
        Writeln;
        Writeln('Debug level NRs:');
        Writeln('     0  No debug meesages');
        Writeln('     1  All debug messages');
        Writeln('     2  All debug messages + some additional RBNmonitor & DXCluster debugs');
        Writeln('Negative values can be combined (binary bitwise OR)');
        Writeln('    -2  AdifImport & ImportProgress debug messages');
        Writeln('    -4  Wsjtx remote & Worked grids debug messages');
        Writeln('    -8  CW keying & TRXControl debug messages');
        Writeln('   -16  Grayline map RBN debug messages');
        Writeln;
        Exit;
     end;

  Application.Initialize;
  InstallExceptionWindow;
  Splash := TfrmSplash.create(application);
  Splash.show;
  Splash.Update;
  application.ProcessMessages;
  Splash.Update;
  application.ProcessMessages;
  Application.CreateForm(TfrmNewQSO, frmNewQSO);
  Application.CreateForm(TdmSqlUserData, dmSqlUserData);
  Application.CreateForm(TdmSqlUpload, dmSqlUpload);
  Application.CreateForm(TdmSqlQsl, dmSqlQsl);
  Application.CreateForm(TdmSqlRef, dmSqlRef);
  Application.CreateForm(TdmSqlImpExp, dmSqlImpExp);
  Application.CreateForm(TdmSqlStat, dmSqlStat);
  Application.CreateForm(TdmSqlQso, dmSqlQso);
  Application.CreateForm(TdmSqlSchema, dmSqlSchema);
  Application.CreateForm(TdmData, dmData);
  Application.CreateForm(TdmLogUpload, dmLogUpload);
  Application.CreateForm(TfrmMain, frmMain);
  Application.CreateForm(TdmUtils, dmUtils);
  Application.CreateForm(TdmDXCC, dmDXCC);
  Application.CreateForm(TdmDXCluster, dmDXCluster);
  //before the forms that listen to it: Application frees the newest component
  //first, so the connection outlives them and they can unsubscribe
  RbnMainConnection;
  Application.CreateForm(TfrmGrayline, frmGrayline);
  Application.CreateForm(TfrmCallbook, frmCallbook);
  Application.CreateForm(TfrmTRXControl, frmTRXControl);
  Application.CreateForm(TfrmDXCluster, frmDXCluster);
  Application.CreateForm(TfrmQSODetails, frmQSODetails);
  Application.CreateForm(TfrmBandMap, frmBandMap);
  Application.CreateForm(TfrmPropagation, frmPropagation);
  Application.CreateForm(TfrmCWKeys, frmCWKeys);
  Application.CreateForm(TfrmSCP, frmSCP);
  Application.CreateForm(TfrmRotControl, frmRotControl);
  Application.CreateForm(TfrmLogUploadStatus, frmLogUploadStatus);
  Application.CreateForm(TfrmCWType, frmCWType);
  Application.CreateForm(TfrmRbnControl, frmRbnControl);
  Application.CreateForm(TfrmRbnMonitor, frmRbnMonitor);
  Application.CreateForm(TfrmWorkedGrids, frmWorkedGrids);
  Application.CreateForm(TfrmPropDK0WCY, frmPropDK0WCY);
  Application.CreateForm(TfrmReminder, frmReminder);
  Application.CreateForm(TfrmContest, frmContest);
  Application.CreateForm(Tfrmxfldigi, frmxfldigi);
  Application.CreateForm(TdmMembership, dmMembership);
  Application.CreateForm(TdmSatellite, dmSatellite);
  Application.CreateForm(TfrmProgress, frmProgress);

  Splash.Update;
  application.ProcessMessages;
  Splash.close;
  Splash.Release;
  Application.Run;
end.


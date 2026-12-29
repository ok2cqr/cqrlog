(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

{ Console test runner for LCL-free units extracted from forms and data modules.

  Usage:  ./coretests --format=plain --all  }

program coretests;

{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  Classes, SysUtils, consoletestrunner,
  uScpIndex, uWinKeyerProtocol, uCWDevice, uCWWinKeyer, uCWMacros, uBandPlan, uLocator, uHamQTHApi, uQRZApi, uSunPosition, uAdifTag, uAdifProfile, uSqlDialect, uSqliteSchema, uSqliteConnection, uDbCopy, uSqliteLogFile, uLogRestore, uBatchInsert, uCallKeyList, uCommandLine, uTarGz, uUrlEncode, uCtyVersion, uLogDate, uSqlText, uZipCode, uProfileFilter, uErrorReport, uDebugLog,
  tScpLookup, tWinKeyerProtocol, tCWMacroExpansion, tBandLookup, tLocatorMath, tHamQTHApi, tQRZApi, tSunPosition,
  tAdifTag, tAdifProfile, tSqlDialect, tSqliteSchema, tSqliteLogFile, tLogRestore, tBatchRows, tSqliteTransactions, tSqliteDialectSql, tSqliteLogList, tCallKeyList, tCommandLine, tTarGz, tHamlibArgs, tUrlEncode, tCtyVersion, tLogDate, tSqlText, tZipCode, tProfileFilter, tErrorReportText, tDebugLog;

type
  TCoreTestRunner = class(TTestRunner)
  end;

var
  App: TCoreTestRunner;

begin
  //what LazUTF8 does in CQRLOG: strings are UTF-8, fpjson results are not
  //converted to a legacy code page
  SetMultiByteConversionCodePage(CP_UTF8);
  App := TCoreTestRunner.Create(nil);
  try
    App.Initialize;
    App.Title := 'CQRLOG shared core tests';
    App.Run;
  finally
    App.Free;
  end;
end.

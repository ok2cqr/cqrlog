(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

{ Several TSQLTransaction objects on one connection, the way dData uses
  MainCon (trQ, trQ1, trmQ, trLogList, ... -- some left active for as long as
  their dataset is open).

  On MySQL they share one session: START TRANSACTION commits whatever the
  session had pending, and COMMIT/ROLLBACK with nothing pending do nothing.
  Plain SQLite refuses a BEGIN inside a transaction instead ("cannot start a
  transaction within a transaction"); TCqrSqliteConnection behaves like MySQL. }

unit tSqliteTransactions;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, sqldb, uSqliteConnection;

type
  TSqliteTransactionsTest = class(TTestCase)
  private
    FFile : String;
    FCon, FOther : TCqrSqliteConnection;
    FT1, FT2, FOtherTr : TSQLTransaction;
    FQ1, FQ2 : TSQLQuery;
    function Rows : Integer;
    procedure ChangeSchemaOnOther;
    function CountOnCon : Integer;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure SecondStartCommitsTheFirst;
    procedure CommitOfFinishedTransactionIsNoOp;
    procedure RollbackOfFinishedTransactionIsNoOp;
    procedure RollbackStillRollsBack;
    procedure OpenReadSurvivesOtherCommit;
    procedure WriteAfterStaleReadSucceeds;
    procedure ClosedPreparedQueryReleasesSnapshot;
    procedure ClosedQueryWithParamsReleasesSnapshot;
    procedure OpenGridAllowsWriteAfterOtherCommit;
    procedure SecondReconnectWithPreparedQuery;
    procedure SecondReconnectWithOpenQuery;
    procedure QueryAfterOtherChangedSchema;
    procedure PreparedQueryAfterOtherChangedSchema;
    procedure MaxOfNothingIsNotAnInteger;
    procedure CoalescedMaxOfNothingIsZero;
  end;

implementation

procedure TSqliteTransactionsTest.SetUp;
begin
  FFile := GetTempFileName(GetTempDir(False), 'cqrtr') + '.cqrlog';
  FCon := TCqrSqliteConnection.Create(nil);
  FCon.DatabaseName := FFile;
  FCon.AllowCreate := True;
  FT1 := TSQLTransaction.Create(nil);
  FT1.DataBase := FCon;
  FT1.Action := caNone;
  FT2 := TSQLTransaction.Create(nil);
  FT2.DataBase := FCon;
  FT2.Action := caNone;
  FCon.Transaction := FT1;
  FQ1 := TSQLQuery.Create(nil);
  FQ1.DataBase := FCon;
  FQ1.Transaction := FT1;
  FQ2 := TSQLQuery.Create(nil);
  FQ2.DataBase := FCon;
  FQ2.Transaction := FT2;
  FCon.Connected := True;
  FCon.ExecNoTransaction('CREATE TABLE t (n INTEGER)');

  //a second connection sees only what is really committed
  FOther := TCqrSqliteConnection.Create(nil);
  FOther.DatabaseName := FFile;
  FOtherTr := TSQLTransaction.Create(nil);
  FOtherTr.DataBase := FOther;
  FOther.Transaction := FOtherTr;
  FOther.Connected := True
end;

procedure TSqliteTransactionsTest.TearDown;
begin
  FQ1.Free;
  FQ2.Free;
  FOther.Connected := False;
  FCon.Connected := False;
  FT1.Free;
  FT2.Free;
  FOtherTr.Free;
  FOther.Free;
  FCon.Free;
  DeleteFile(FFile);
  DeleteFile(FFile + '-wal');
  DeleteFile(FFile + '-shm')
end;

function TSqliteTransactionsTest.Rows : Integer;
var
  q : TSQLQuery;
begin
  q := TSQLQuery.Create(nil);
  try
    q.DataBase := FOther;
    q.Transaction := FOtherTr;
    q.SQL.Text := 'SELECT count(*) FROM t';
    q.Open;
    Result := q.Fields[0].AsInteger;
    q.Close;
    FOtherTr.Rollback
  finally
    q.Free
  end
end;

procedure TSqliteTransactionsTest.SecondStartCommitsTheFirst;
begin
  FT1.StartTransaction;
  FQ1.SQL.Text := 'INSERT INTO t VALUES (1)';
  FQ1.ExecSQL;
  AssertEquals('not committed yet', 0, Rows);
  FT2.StartTransaction;
  AssertEquals('START on the same session committed it, as on MySQL', 1, Rows);
  FQ2.SQL.Text := 'INSERT INTO t VALUES (2)';
  FQ2.ExecSQL;
  FT2.Commit;
  AssertEquals(2, Rows)
end;

procedure TSqliteTransactionsTest.CommitOfFinishedTransactionIsNoOp;
begin
  FT1.StartTransaction;
  FT2.StartTransaction;
  FT2.Commit;
  FT1.Commit;
  AssertFalse(FT1.Active)
end;

procedure TSqliteTransactionsTest.RollbackOfFinishedTransactionIsNoOp;
begin
  FT1.StartTransaction;
  FT2.StartTransaction;
  FQ2.SQL.Text := 'INSERT INTO t VALUES (2)';
  FQ2.ExecSQL;
  FT2.Commit;
  FT1.Rollback;
  AssertEquals('the rollback had nothing left to undo', 1, Rows)
end;

procedure TSqliteTransactionsTest.RollbackStillRollsBack;
begin
  FT1.StartTransaction;
  FQ1.SQL.Text := 'INSERT INTO t VALUES (1)';
  FQ1.ExecSQL;
  FT1.Rollback;
  AssertEquals(0, Rows)
end;

procedure TSqliteTransactionsTest.OpenReadSurvivesOtherCommit;
var
  i : Integer;
begin
  FCon.ExecNoTransaction('WITH RECURSIVE c(x) AS (SELECT 1 UNION ALL SELECT x+1 FROM c WHERE x < 500) ' +
                         'INSERT INTO t SELECT x FROM c');
  //trLogList style: a dataset stays open on its transaction
  FQ1.PacketRecords := 10;
  FQ1.SQL.Text := 'SELECT n FROM t ORDER BY n';
  FQ1.Open;
  //meanwhile another transaction writes and commits
  FT2.StartTransaction;
  FQ2.SQL.Text := 'INSERT INTO t VALUES (1000)';
  FQ2.ExecSQL;
  FT2.Commit;
  i := 0;
  while not FQ1.EOF do
  begin
    Inc(i);
    FQ1.Next
  end;
  AssertTrue('the open read still delivers its rows', i >= 500);
  FQ1.Close;
  FT1.Commit
end;

procedure TSqliteTransactionsTest.WriteAfterStaleReadSucceeds;
var
  q : TSQLQuery;
begin
  //MainCon reads (a dataset left open, a snapshot taken) ...
  FT1.StartTransaction;
  FQ1.SQL.Text := 'SELECT count(*) FROM t';
  FQ1.Open;
  FQ1.Close;
  //... another connection (dQTHProfile's own) writes and commits ...
  q := TSQLQuery.Create(nil);
  try
    q.DataBase := FOther;
    q.Transaction := FOtherTr;
    q.SQL.Text := 'INSERT INTO t VALUES (7)';
    q.ExecSQL;
    FOtherTr.Commit
  finally
    q.Free
  end;
  //... and MainCon writes in the same transaction: MySQL writes to the
  //current data, plain SQLite says "database is locked" (BUSY_SNAPSHOT)
  FQ1.SQL.Text := 'INSERT INTO t VALUES (8)';
  FQ1.ExecSQL;
  FT1.Commit;
  AssertEquals(2, Rows)
end;

procedure TSqliteTransactionsTest.ClosedPreparedQueryReleasesSnapshot;
var
  q : TSQLQuery;
begin
  FCon.ExecNoTransaction('WITH RECURSIVE c(x) AS (SELECT 1 UNION ALL SELECT x+1 FROM c WHERE x < 500) ' +
                         'INSERT INTO t SELECT x FROM c');
  //a prepared query, read only partly and closed: Close does not finalize
  //it, and sqlite3conn's FreeFldBuffers did not reset it either
  FT1.StartTransaction;
  FQ1.PacketRecords := 10;
  FQ1.SQL.Text := 'SELECT n FROM t ORDER BY n';
  FQ1.Prepare;
  FQ1.Open;
  FQ1.Close;
  q := TSQLQuery.Create(nil);
  try
    q.DataBase := FOther;
    q.Transaction := FOtherTr;
    q.SQL.Text := 'INSERT INTO t VALUES (1000)';
    q.ExecSQL;
    FOtherTr.Commit
  finally
    q.Free
  end;
  FQ2.SQL.Text := 'INSERT INTO t VALUES (1001)';
  FQ2.ExecSQL;
  FT2.Commit;
  AssertEquals(502, Rows);
  FQ1.UnPrepare
end;

//what opening a log does on MainCon (views, upgrades) while dbDXC, RbnMonCon
//and the others already know the old schema
procedure TSqliteTransactionsTest.ChangeSchemaOnOther;
begin
  FOther.ExecuteDirect('DROP VIEW IF EXISTS v');
  FOther.ExecuteDirect('CREATE VIEW v AS SELECT n FROM t');
  FOtherTr.Commit
end;

function TSqliteTransactionsTest.CountOnCon : Integer;
begin
  FQ1.Close;
  FQ1.SQL.Text := 'SELECT count(*) FROM t';
  FQ1.Open;
  Result := FQ1.Fields[0].AsInteger;
  FQ1.Close;
  FT1.Rollback
end;

//the first query of a connection after another one changed the schema
//failed with "database schema has changed" (DX cluster spots)
procedure TSqliteTransactionsTest.QueryAfterOtherChangedSchema;
begin
  FCon.ExecNoTransaction('INSERT INTO t VALUES (1)');
  AssertEquals(1, CountOnCon);
  ChangeSchemaOnOther;
  AssertEquals(1, CountOnCon)
end;

//a query kept prepared failed for good after a schema change: once with
//"database schema has changed", then with "not an error" (RBN spots)
procedure TSqliteTransactionsTest.PreparedQueryAfterOtherChangedSchema;
var
  i : Integer;
begin
  FCon.ExecNoTransaction('INSERT INTO t VALUES (1), (2), (3)');
  FQ1.SQL.Text := 'SELECT count(*) FROM t WHERE n > :n';
  FQ1.Prepare;
  FQ1.Params[0].AsInteger := 1;
  FQ1.Open;
  AssertEquals(2, FQ1.Fields[0].AsInteger);
  FQ1.Close;
  FT1.Rollback;
  ChangeSchemaOnOther;
  for i := 1 to 2 do
  begin
    FQ1.Params[0].AsInteger := 1;
    FQ1.Open;
    AssertEquals('run ' + IntToStr(i), 2, FQ1.Fields[0].AsInteger);
    FQ1.Close;
    FT1.Rollback
  end;
  FQ1.UnPrepare
end;

procedure TSqliteTransactionsTest.ClosedQueryWithParamsReleasesSnapshot;
var
  q : TSQLQuery;
begin
  FCon.ExecNoTransaction('WITH RECURSIVE c(x) AS (SELECT 1 UNION ALL SELECT x+1 FROM c WHERE x < 500) ' +
                         'INSERT INTO t SELECT x FROM c');
  //sqlite3conn prepares ":n" as "?": the statement text is not the query's
  FT1.StartTransaction;
  FQ1.PacketRecords := 10;
  FQ1.SQL.Text := 'SELECT n FROM t WHERE n > :n ORDER BY n';
  FQ1.Prepare;
  FQ1.Params[0].AsInteger := 0;
  FQ1.Open;
  FQ1.Close;
  q := TSQLQuery.Create(nil);
  try
    q.DataBase := FOther;
    q.Transaction := FOtherTr;
    q.SQL.Text := 'INSERT INTO t VALUES (1000)';
    q.ExecSQL;
    FOtherTr.Commit
  finally
    q.Free
  end;
  FQ2.SQL.Text := 'INSERT INTO t VALUES (1001)';
  FQ2.ExecSQL;
  FT2.Commit;
  AssertEquals(502, Rows);
  FQ1.UnPrepare
end;

procedure TSqliteTransactionsTest.OpenGridAllowsWriteAfterOtherCommit;
var
  q : TSQLQuery;
begin
  FCon.ExecNoTransaction('WITH RECURSIVE c(x) AS (SELECT 1 UNION ALL SELECT x+1 FROM c WHERE x < 500) ' +
                         'INSERT INTO t SELECT x FROM c');
  //fMain's QSO list (qCQRLOG, PacketRecords = 100) stays open, read in part
  FQ1.PacketRecords := 100;
  FQ1.SQL.Text := 'SELECT n FROM t ORDER BY n';
  FQ1.Open;
  //dQTHProfile writes through its own connection ...
  q := TSQLQuery.Create(nil);
  try
    q.DataBase := FOther;
    q.Transaction := FOtherTr;
    q.SQL.Text := 'INSERT INTO t VALUES (1000)';
    q.ExecSQL;
    FOtherTr.Commit
  finally
    q.Free
  end;
  //... then SaveConfigFile writes on MainCon: on SQLite an unfinished SELECT
  //keeps the old snapshot and the write fails with BUSY_SNAPSHOT
  FQ2.SQL.Text := 'INSERT INTO t VALUES (1001)';
  FQ2.ExecSQL;
  FT2.Commit;
  AssertEquals(502, Rows);
  AssertEquals('the open dataset still has all its rows', 500, FQ1.RecordCount);
  FQ1.Close
end;

//switching logs reconnects every connection to another file; sqldb forgets
//the datasets' statements at the first disconnect, so the second one found
//them still prepared and sqlite3_close refused ("unfinalized statements")
procedure TSqliteTransactionsTest.SecondReconnectWithPreparedQuery;
var
  i : Integer;
begin
  FQ1.SQL.Text := 'SELECT count(*) FROM t';
  for i := 1 to 3 do
  begin
    FQ1.Prepare;
    FQ1.Open;
    FQ1.Close;
    FCon.Connected := False;
    FCon.Connected := True
  end;
  FQ1.Open;
  AssertEquals(0, FQ1.Fields[0].AsInteger);
  FQ1.Close
end;

procedure TSqliteTransactionsTest.SecondReconnectWithOpenQuery;
var
  i : Integer;
begin
  FQ1.SQL.Text := 'SELECT n FROM t';
  for i := 1 to 3 do
  begin
    FQ1.Open;
    FCon.Connected := False;
    FCon.Connected := True
  end;
  FQ1.Open;
  AssertTrue(FQ1.EOF);
  FQ1.Close
end;

//SQLite gives an expression no type, so FPC makes MAX() a string field and
//its NULL "" fails AsInteger: double click on a spot with an IOTA on Windows
procedure TSqliteTransactionsTest.MaxOfNothingIsNotAnInteger;
var
  Failed : Boolean = False;
  n : Integer;
begin
  FQ1.SQL.Text := 'SELECT MAX(n) FROM t';
  FQ1.Open;
  try
    n := FQ1.Fields[0].AsInteger
  except
    on E : Exception do
      Failed := True
  end;
  FQ1.Close;
  FT1.Rollback;
  AssertTrue('MAX() of no rows read as integer; COALESCE may be dropped', Failed)
end;

procedure TSqliteTransactionsTest.CoalescedMaxOfNothingIsZero;
begin
  FQ1.SQL.Text := 'SELECT COALESCE(MAX(n),0) FROM t';
  FQ1.Open;
  AssertEquals(0, FQ1.Fields[0].AsInteger);
  FQ1.Close;
  FCon.ExecNoTransaction('INSERT INTO t VALUES (7)');
  FQ1.Open;
  AssertEquals(7, FQ1.Fields[0].AsInteger);
  FQ1.Close;
  FT1.Rollback
end;

initialization
  RegisterTest(TSqliteTransactionsTest);
end.

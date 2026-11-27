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
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure SecondStartCommitsTheFirst;
    procedure CommitOfFinishedTransactionIsNoOp;
    procedure RollbackOfFinishedTransactionIsNoOp;
    procedure RollbackStillRollsBack;
    procedure OpenReadSurvivesOtherCommit;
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

initialization
  RegisterTest(TSqliteTransactionsTest);
end.

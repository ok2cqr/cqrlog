(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

unit tBatchRows;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, DB, sqldb, uSqliteConnection,
  uSqliteLogFile, uBatchInsert;

type
  TBatchInsertTest = class(TTestCase)
  private
    FCon : TCqrSqliteConnection;
    FTr : TSQLTransaction;
    FBatch : TBatchInsert;
    function Query(const Sql : String) : String;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure WritesFullBatchesAndTheRest;
    procedure LongRowsSplitTheStatement;
    procedure FlushOfNothing;
    procedure BadRowIsFound;
    procedure TextSurvives;
    procedure ParamsOfEveryKind;
    procedure ZeroByteDropped;
  end;

implementation

procedure TBatchInsertTest.SetUp;
begin
  FCon := TCqrSqliteConnection.Create(nil);
  FCon.DatabaseName := ':memory:';
  FCon.AllowCreate := True;
  FCon.Connected := True;
  ExecList(FCon, ['CREATE TABLE t (a INT NOT NULL, b VARCHAR(20), c NUMERIC(10,4))']);
  FTr := TSQLTransaction.Create(nil);
  FTr.DataBase := FCon;
  FTr.StartTransaction;
  FBatch := TBatchInsert.Create(FCon, FTr, 't', 'a,b,c')
end;

procedure TBatchInsertTest.TearDown;
begin
  FBatch.Free;
  if FTr.Active then
    FTr.Rollback;
  FTr.Free;
  FCon.Free
end;

function TBatchInsertTest.Query(const Sql : String) : String;
var
  Q : TSQLQuery;
begin
  Q := TSQLQuery.Create(nil);
  try
    Q.DataBase := FCon;
    Q.Transaction := FTr;
    Q.SQL.Text := Sql;
    Q.Open;
    Result := Q.Fields[0].AsString
  finally
    Q.Free
  end
end;

procedure TBatchInsertTest.WritesFullBatchesAndTheRest;
var
  i : Integer;
begin
  for i := 1 to 1203 do
    FBatch.Add(IntToStr(i) + ',''x'',NULL');
  AssertEquals('1000', Query('SELECT count(*) FROM t'));
  FBatch.Flush;
  AssertEquals('1203', Query('SELECT count(DISTINCT a) FROM t'));
  AssertEquals(1203, FBatch.Written)
end;

procedure TBatchInsertTest.LongRowsSplitTheStatement;
var
  i : Integer;
begin
  for i := 1 to 5 do
    FBatch.Add(IntToStr(i) + ',''' + StringOfChar('x', 200000) + ''',NULL');
  AssertEquals('4', Query('SELECT count(*) FROM t'));
  FBatch.Flush;
  AssertEquals('5', Query('SELECT count(*) FROM t'))
end;

procedure TBatchInsertTest.FlushOfNothing;
begin
  FBatch.Flush;
  FBatch.Add('1,''x'',NULL');
  FBatch.Flush;
  FBatch.Flush;
  AssertEquals('1', Query('SELECT count(*) FROM t'))
end;

procedure TBatchInsertTest.BadRowIsFound;
var
  i : Integer;
  Failed : Boolean = False;
begin
  for i := 1 to 700 do
    if i = 620 then
      FBatch.Add('NULL,''bad'',NULL')
    else
      FBatch.Add(IntToStr(i) + ',''x'',NULL');
  try
    FBatch.Flush
  except
    Failed := True
  end;
  AssertTrue(Failed);
  AssertEquals(620, FBatch.FailedRow)
end;

procedure TBatchInsertTest.TextSurvives;
begin
  FBatch.Add('1,' + TextLiteral('O''Neil :p ? a\b\ Hložek 😀') + ',NULL');
  FBatch.Flush;
  AssertEquals('O''Neil :p ? a\b\ Hložek 😀', Query('SELECT b FROM t'))
end;

procedure TBatchInsertTest.ParamsOfEveryKind;
var
  P : TParams;
begin
  P := TParams.Create(nil);
  try
    P.ParseSQL('values (:a,:b,:c)', True);
    P[0].AsInteger := 7;
    P[1].AsString := 'text';
    P[2].AsCurrency := 14.0123;
    FBatch.Add(P);
    //the same objects are filled again for the next row
    P[1].Clear;
    P[2].AsCurrency := 0;
    FBatch.Add(P);
    FBatch.Flush
  finally
    P.Free
  end;
  AssertEquals('7|text|14.0123', Query('SELECT a||''|''||b||''|''||c FROM t WHERE b IS NOT NULL'));
  AssertEquals('7|null|0', Query('SELECT a||''|''||typeof(b)||''|''||c FROM t WHERE b IS NULL'))
end;

procedure TBatchInsertTest.ZeroByteDropped;
var
  P : TParams;
begin
  P := TParams.Create(nil);
  try
    P.ParseSQL('values (:a,:b,:c)', True);
    P[0].AsInteger := 1;
    P[1].AsString := 'a'#0'b';
    P[2].Clear;
    FBatch.Add(P);
    FBatch.Flush
  finally
    P.Free
  end;
  AssertEquals('ab', Query('SELECT b FROM t'))
end;

initialization
  RegisterTest(TBatchInsertTest)
end.

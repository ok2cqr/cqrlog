(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

unit tSqlText;

{$mode objfpc}{$H+}

interface

uses
  fpcunit, testregistry, uSqlText;

type
  TSqlTextTest = class(TTestCase)
  published
    procedure KeepsLetterCase;
    procedure EndsAtGroupOrderLimit;
    procedure KeywordsInValues;
    procedure KeywordsInNames;
    procedure SubselectIsPartOfCondition;
    procedure NoCondition;
  end;

implementation

const
  cSel = 'SELECT * FROM view_cqrlog_main_by_qsodate ';

procedure TSqlTextTest.KeepsLetterCase;
begin
  AssertEquals('(qth = ''Praha'')', SqlWhereCondition(cSel + 'WHERE (qth = ''Praha'')  ORDER BY qsodate'));
  AssertEquals('name = ''Petr''', SqlWhereCondition(cSel + 'where name = ''Petr'''))
end;

procedure TSqlTextTest.EndsAtGroupOrderLimit;
begin
  AssertEquals('(a = 1)', SqlWhereCondition(cSel + 'WHERE (a = 1) GROUP BY callsign ORDER BY qsodate'));
  AssertEquals('(a = 1)', SqlWhereCondition(cSel + 'WHERE (a = 1)' + LineEnding + 'order by qsodate'));
  AssertEquals('a = 1', SqlWhereCondition(cSel + 'WHERE a = 1 LIMIT 500'))
end;

procedure TSqlTextTest.KeywordsInValues;
begin
  AssertEquals('(remarks LIKE ''%order by O''''Neil where%'')',
               SqlWhereCondition(cSel + 'WHERE (remarks LIKE ''%order by O''''Neil where%'') ORDER BY qsodate'))
end;

procedure TSqlTextTest.KeywordsInNames;
begin
  AssertEquals('border = 1 AND `order` = 2', SqlWhereCondition(cSel + 'WHERE border = 1 AND `order` = 2 ORDER BY x'))
end;

procedure TSqlTextTest.SubselectIsPartOfCondition;
begin
  AssertEquals('id IN (select id from t where a = 1 order by b) AND c = 2',
               SqlWhereCondition(cSel + 'WHERE id IN (select id from t where a = 1 order by b) AND c = 2 LIMIT 1'))
end;

procedure TSqlTextTest.NoCondition;
begin
  AssertEquals('', SqlWhereCondition(cSel + 'ORDER BY qsodate'));
  AssertEquals('', SqlWhereCondition('select * from (select * from t where a = 1) as foo order by b'));
  AssertEquals('', SqlWhereCondition(''))
end;

initialization
  RegisterTest(TSqlTextTest);
end.

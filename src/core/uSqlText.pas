(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

{ Reads a part of an SQL statement the program built, here the condition of
  the filtered QSO list. }

unit uSqlText;

{$mode objfpc}{$H+}

interface

{ The condition after the outermost WHERE, up to GROUP BY, HAVING, ORDER BY or
  LIMIT, in its original letter case; '' when there is none.  Quoted text and
  parentheses are skipped, so a value like 'order 5' does not end it. }
function SqlWhereCondition(const Sql : String) : String;

implementation

uses
  SysUtils;

function SqlWhereCondition(const Sql : String) : String;
const
  cWord = ['A'..'Z','a'..'z','0'..'9','_',#128..#255];
var
  i, Start, Depth, CondStart : Integer;
  Quote : Char;
  Word : String;
begin
  Result := '';
  CondStart := 0;
  Depth := 0;
  i := 1;
  while i <= Length(Sql) do
  begin
    case Sql[i] of
      '''','"','`' :
        begin
          //a doubled quote ends one text and starts another: the same result
          Quote := Sql[i];
          Inc(i);
          while (i <= Length(Sql)) and (Sql[i] <> Quote) do
            Inc(i)
        end;
      '(' : Inc(Depth);
      ')' : Dec(Depth);
    else
      if Sql[i] in cWord then
      begin
        Start := i;
        while (i < Length(Sql)) and (Sql[i+1] in cWord) do
          Inc(i);
        if Depth = 0 then
        begin
          Word := UpperCase(Copy(Sql, Start, i-Start+1));
          if CondStart = 0 then
          begin
            if Word = 'WHERE' then
              CondStart := i + 1
          end
          else if (Word = 'GROUP') or (Word = 'HAVING') or (Word = 'ORDER') or (Word = 'LIMIT') then
            exit(Trim(Copy(Sql, CondStart, Start-CondStart)))
        end
      end
    end;
    Inc(i)
  end;
  if CondStart > 0 then
    Result := Trim(Copy(Sql, CondStart, Length(Sql)))
end;

end.

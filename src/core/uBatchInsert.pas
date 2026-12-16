(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

{ INSERT of many rows in one statement.

  On a MySQL server in the network every statement costs a round trip, some
  3 ms on a home LAN: 65 000 QSOs one by one wait over three minutes for the
  network alone, 500 in one statement make it 130 statements.

  The values go as literals, so on MySQL the session must have
  NO_BACKSLASH_ESCAPES, as all CQRLOG connections do. }

unit uBatchInsert;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, DB, sqldb;

type
  TBatchInsert = class
  private
    FCon : TSQLConnection;
    FTr : TSQLTransaction;
    FHead : String;
    FRows : array of String;
    FCount : Integer;
    FBytes : Int64;
    FWritten : Int64;
    FFailedRow : Integer;
  public
    { Table as the connection spells it, Columns separated by commas.  Nothing
      starts or ends the transaction Tr here, and it must be active. }
    constructor Create(Con : TSQLConnection; Tr : TSQLTransaction; const Table, Columns : String);
    { Adds a row of literals separated by commas; a full batch is written. }
    procedure Add(const Values : String);
    procedure Add(Values : TParams);
    { Writes the rest; the last rows are lost without it.  When the statement
      fails, the rows are tried one by one to find the bad one: FailedRow is
      its number, from 1, among all rows added, and its error is raised. }
    procedure Flush;
    property Written : Int64 read FWritten;
    property FailedRow : Integer read FFailedRow;
  end;

{ A value as an SQL literal. }
function TextLiteral(const Value : String) : String;
function FieldLiteral(F : TField) : String;
function ParamLiteral(P : TParam) : String;

implementation

uses
  FmtBCD;

const
  cRowsPerInsert = 500;
  cBytesPerInsert = 512 * 1024;   //max_allowed_packet is 1 MB on old servers

var
  SqlFormat : TFormatSettings;

function TextLiteral(const Value : String) : String;
begin
  Result := '''' + StringReplace(Value, '''', '''''', [rfReplaceAll]) + ''''
end;

function FieldLiteral(F : TField) : String;
var
  Raw : RawByteString;
begin
  if F.IsNull then
    Exit('NULL');
  case F.DataType of
    ftSmallint, ftInteger, ftWord, ftLargeint, ftAutoInc, ftBoolean :
      Result := IntToStr(F.AsLargeInt);
    ftDate, ftDateTime, ftTimeStamp :
      if F.AsDateTime = 0 then
        Result := 'NULL'
      else if F.DataType = ftDate then
        Result := TextLiteral(FormatDateTime('yyyy"-"mm"-"dd', F.AsDateTime))
      else
        Result := TextLiteral(FormatDateTime('yyyy"-"mm"-"dd hh":"nn":"ss', F.AsDateTime));
    ftBCD, ftCurrency :
      Result := CurrToStr(F.AsCurrency, SqlFormat);
    ftFMTBcd :
      Result := BCDToStr(F.AsBCD, SqlFormat);
    ftFloat :
      Result := FloatToStr(F.AsFloat, SqlFormat)
  else
    //UTF-8 on both sides; the mark keeps the bytes from being converted
    Raw := F.AsString;
    SetCodePage(Raw, CP_UTF8, False);
    Result := TextLiteral(Raw)
  end
end;

function ParamLiteral(P : TParam) : String;
begin
  if P.IsNull then
    Exit('NULL');
  case P.DataType of
    ftSmallint, ftInteger, ftWord, ftLargeint, ftAutoInc :
      Result := IntToStr(P.AsLargeInt);
    ftBCD, ftCurrency :
      Result := CurrToStr(P.AsCurrency, SqlFormat);
    ftFloat :
      Result := FloatToStr(P.AsFloat, SqlFormat)
  else
    //a zero byte in an imported file would end the statement in SQLite
    Result := TextLiteral(StringReplace(P.AsString, #0, '', [rfReplaceAll]))
  end
end;

constructor TBatchInsert.Create(Con : TSQLConnection; Tr : TSQLTransaction; const Table, Columns : String);
begin
  FCon := Con;
  FTr := Tr;
  FHead := 'INSERT INTO ' + Table + ' (' + Columns + ') VALUES ';
  SetLength(FRows, cRowsPerInsert)
end;

procedure TBatchInsert.Add(const Values : String);
begin
  if (FCount > 0) and (FBytes + Length(Values) > cBytesPerInsert) then
    Flush;
  FRows[FCount] := '(' + Values + ')';
  FBytes := FBytes + Length(FRows[FCount]) + 1;
  Inc(FCount);
  if FCount = cRowsPerInsert then
    Flush
end;

procedure TBatchInsert.Add(Values : TParams);
var
  i : Integer;
  Row : String;
begin
  Row := '';
  for i := 0 to Values.Count-1 do
  begin
    if i > 0 then
      Row := Row + ',';
    Row := Row + ParamLiteral(Values[i])
  end;
  Add(Row)
end;

procedure TBatchInsert.Flush;
var
  Rows, i : Integer;
begin
  if FCount = 0 then
    exit;
  Rows := FCount;
  //whatever happens, these rows are not written again
  FCount := 0;
  FBytes := 0;
  try
    FCon.ExecuteDirect(FHead + String.Join(',', FRows, 0, Rows), FTr)
  except
    for i := 0 to Rows-1 do
    try
      FCon.ExecuteDirect(FHead + FRows[i], FTr)
    except
      FFailedRow := FWritten + i + 1;
      raise
    end
  end;
  FWritten := FWritten + Rows
end;

initialization
  SqlFormat := DefaultFormatSettings;
  SqlFormat.DecimalSeparator := '.';
  SqlFormat.ThousandSeparator := #0;
end.

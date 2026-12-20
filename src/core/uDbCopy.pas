(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

{ Copies tables from any sqldb connection into an SQLite log file.

  The destination decides the columns: every column of the SQLite table is
  read from the source by name.  A source column the destination does not have
  would be lost, so it is reported (forks of CQRLOG add their own columns); a
  destination column the source does not have keeps its default.

  Values are bound the way CQRLOG's own SQL expects them in SQLite, which is
  not always what sqldb would do on its own:

    dates      text 'YYYY-MM-DD'.  sqldb binds an ftDate parameter as a Julian
               day number (REAL), and every date comparison in CQRLOG is a
               string comparison (qsodate > '2026-11-27').
    numbers    text with a dot ('14.025').  The NUMERIC column stores it as a
               number; going through text also stays away from TParam.AsFloat,
               which FPC 3.2.2 miscompiles on aarch64 at -O2.
    integers   as integers
    the rest   text, bound as UTF-16: the source bytes are UTF-8, and
               going through TParam.AsString converts them by the system
               code page -- twice-encoded text where that is not UTF-8

  A zero date (MySQL '0000-00-00', which sqldb reads as 0) has no valid SQLite
  form -- sqldb could not read it back -- so it becomes NULL and is counted.
  Where the column does not allow NULL (the date of a QSO) it becomes
  cReplacedDate: one such QSO must not stop the copy of the whole log. }

unit uDbCopy;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, DB, sqldb, FmtBCD;

const
  //stands for a zero date in a NOT NULL column
  cReplacedDate = '1900-01-01';

type
  TTableCopyResult = record
    Table : String;
    Rows : Int64;
    //zero dates stored as NULL
    ZeroDates : Int64;
    //zero dates stored as cReplacedDate, and whose they are ('OK1RR, OK2CQR')
    ReplacedDates : Int64;
    ReplacedDateCalls : String;
    //source columns the destination has no place for (their data is lost)
    LostColumns : String;
    //destination columns the source does not have (left at their default)
    DefaultedColumns : String;
  end;

  TCopyProgressEvent = procedure(const Table : String; Rows : Int64) of object;

{ Copies every row of SrcTable (as the source spells it, e.g.
  cqrlog_common.bands) into DstTable of the SQLite connection Dst, in one
  transaction.  The destination table is expected to be empty.  With SharedTr
  the source is read in that transaction and it stays active, so several
  tables come from one snapshot. }
function CopyTable(Src : TSQLConnection; const SrcTable : String;
                   Dst : TSQLConnection; const DstTable : String;
                   OnProgress : TCopyProgressEvent = nil;
                   SharedTr : TSQLTransaction = nil) : TTableCopyResult;

{ The columns of an SQLite table in declaration order. }
function SqliteTableColumns(Con : TSQLConnection; const Table : String) : TStringArray;

implementation

const
  cProgressEvery = 1000;
  cMaxReplacedCalls = 10;

var
  SqlFormat : TFormatSettings;

function SqliteTableColumns(Con : TSQLConnection; const Table : String) : TStringArray;
var
  Tr : TSQLTransaction;
  Q : TSQLQuery;
begin
  Result := nil;
  Tr := TSQLTransaction.Create(nil);
  Q := TSQLQuery.Create(nil);
  try
    Tr.DataBase := Con;
    Q.DataBase := Con;
    Q.Transaction := Tr;
    Q.SQL.Text := 'SELECT name FROM pragma_table_info(' + QuotedStr(Table) + ') ORDER BY cid';
    Q.Open;
    while not Q.EOF do
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := Q.Fields[0].AsString;
      Q.Next
    end;
    Q.Close;
    Tr.Rollback
  finally
    Q.Free;
    Tr.Free
  end;
  if Length(Result) = 0 then
    raise EDatabaseError.Create('Table ' + Table + ' does not exist in the SQLite file')
end;

{ The columns that refuse NULL. }
function NotNullColumns(Con : TSQLConnection; const Table : String) : TStringArray;
var
  Tr : TSQLTransaction;
  Q : TSQLQuery;
begin
  Result := nil;
  Tr := TSQLTransaction.Create(nil);
  Q := TSQLQuery.Create(nil);
  try
    Tr.DataBase := Con;
    Q.DataBase := Con;
    Q.Transaction := Tr;
    Q.SQL.Text := 'SELECT name FROM pragma_table_info(' + QuotedStr(Table) + ') WHERE "notnull" <> 0';
    Q.Open;
    while not Q.EOF do
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := Q.Fields[0].AsString;
      Q.Next
    end;
    Q.Close;
    Tr.Rollback
  finally
    Q.Free;
    Tr.Free
  end
end;

function Contains(const List : TStringArray; const Name : String) : Boolean;
var
  s : String;
begin
  for s in List do
    if SameText(s, Name) then
      Exit(True);
  Result := False
end;

function AddTo(const List, Name : String) : String;
begin
  if List = '' then Result := Name else Result := List + ',' + Name
end;

{ Binds one source value; returns False for a zero date stored as NULL. }
function BindValue(P : TParam; F : TField) : Boolean;
var
  Raw : RawByteString;
begin
  Result := True;
  if F.IsNull then
  begin
    P.DataType := ftString;
    P.Clear;
    Exit
  end;
  case F.DataType of
    ftSmallint, ftInteger, ftWord, ftLargeint, ftAutoInc, ftBoolean :
      P.AsLargeInt := F.AsLargeInt;
    ftDate, ftDateTime, ftTimeStamp :
      if F.AsDateTime = 0 then
      begin
        P.DataType := ftString;
        P.Clear;
        Result := False
      end
      else if F.DataType = ftDate then
        P.AsString := FormatDateTime('yyyy"-"mm"-"dd', F.AsDateTime)
      else
        P.AsString := FormatDateTime('yyyy"-"mm"-"dd hh":"nn":"ss', F.AsDateTime);
    ftBCD, ftCurrency :
      P.AsString := CurrToStr(F.AsCurrency, SqlFormat);
    ftFMTBcd :
      P.AsString := BCDToStr(F.AsBCD, SqlFormat);
    ftFloat :
      P.AsString := FloatToStr(F.AsFloat, SqlFormat);
    ftTime :
      P.AsString := FormatDateTime('hh":"nn":"ss', F.AsDateTime);
    ftWideString, ftFixedWideChar, ftWideMemo :
      P.AsWideString := F.AsUnicodeString
  else
    //the bytes are UTF-8 on both sides (MySQL connection utf8mb4, SQLite);
    //bound as UTF-16 so no code page conversion can encode them twice
    Raw := F.AsString;
    SetCodePage(Raw, CP_UTF8, False);
    P.AsWideString := UTF8Decode(Raw)
  end
end;

function CopyTable(Src : TSQLConnection; const SrcTable : String;
                   Dst : TSQLConnection; const DstTable : String;
                   OnProgress : TCopyProgressEvent;
                   SharedTr : TSQLTransaction) : TTableCopyResult;
var
  DstCols, Common, NotNull : TStringArray;
  SrcTr, DstTr : TSQLTransaction;
  SrcQ, DstQ : TSQLQuery;
  i : Integer;
  ColList, ParList : String;
  Fields : array of TField;
  CallField : TField;

  procedure ReplaceDate(P : TParam);
  begin
    P.AsString := cReplacedDate;
    Inc(Result.ReplacedDates);
    if CallField = nil then
      exit;
    if Result.ReplacedDates <= cMaxReplacedCalls then
      Result.ReplacedDateCalls := Result.ReplacedDateCalls +
        BoolToStr(Result.ReplacedDateCalls = '', '', ', ') + CallField.AsString
    else if Result.ReplacedDates = cMaxReplacedCalls + 1 then
      Result.ReplacedDateCalls := Result.ReplacedDateCalls + ', ...'
  end;

begin
  Result := Default(TTableCopyResult);
  Result.Table := DstTable;
  DstCols := SqliteTableColumns(Dst, DstTable);
  NotNull := NotNullColumns(Dst, DstTable);

  SrcTr := TSQLTransaction.Create(nil);
  DstTr := TSQLTransaction.Create(nil);
  SrcQ := TSQLQuery.Create(nil);
  DstQ := TSQLQuery.Create(nil);
  try
    SrcTr.DataBase := Src;
    SrcQ.DataBase := Src;
    if SharedTr <> nil then
      SrcQ.Transaction := SharedTr
    else
      SrcQ.Transaction := SrcTr;
    DstTr.DataBase := Dst;
    DstQ.DataBase := Dst;
    DstQ.Transaction := DstTr;

    SrcQ.UniDirectional := True;
    SrcQ.SQL.Text := 'SELECT * FROM ' + SrcTable;
    SrcQ.Open;

    Common := nil;
    for i := 0 to SrcQ.Fields.Count-1 do
      if Contains(DstCols, SrcQ.Fields[i].FieldName) then
      begin
        SetLength(Common, Length(Common) + 1);
        Common[High(Common)] := SrcQ.Fields[i].FieldName
      end
      else
        Result.LostColumns := AddTo(Result.LostColumns, SrcQ.Fields[i].FieldName);
    for i := 0 to High(DstCols) do
      if not Contains(Common, DstCols[i]) then
        Result.DefaultedColumns := AddTo(Result.DefaultedColumns, DstCols[i]);

    ColList := '';
    ParList := '';
    SetLength(Fields, Length(Common));
    for i := 0 to High(Common) do
    begin
      ColList := AddTo(ColList, Common[i]);
      ParList := AddTo(ParList, ':p' + IntToStr(i));
      Fields[i] := SrcQ.FieldByName(Common[i])
    end;
    CallField := SrcQ.FindField('callsign');
    DstQ.SQL.Text := 'INSERT INTO ' + DstTable + ' (' + ColList + ') VALUES (' + ParList + ')';

    DstTr.StartTransaction;
    DstQ.Prepare;
    while not SrcQ.EOF do
    begin
      for i := 0 to High(Fields) do
        if not BindValue(DstQ.Params[i], Fields[i]) then
        begin
          if Contains(NotNull, Common[i]) then
            ReplaceDate(DstQ.Params[i])
          else
            Inc(Result.ZeroDates)
        end;
      DstQ.ExecSQL;
      Inc(Result.Rows);
      if Assigned(OnProgress) and (Result.Rows mod cProgressEvery = 0) then
        OnProgress(DstTable, Result.Rows);
      SrcQ.Next
    end;
    DstTr.Commit;
    SrcQ.Close;
    if SrcTr.Active then
      SrcTr.Rollback;
    if Assigned(OnProgress) then
      OnProgress(DstTable, Result.Rows)
  finally
    if DstTr.Active then DstTr.Rollback;
    if SrcTr.Active then SrcTr.Rollback;
    DstQ.Free;
    SrcQ.Free;
    DstTr.Free;
    SrcTr.Free
  end
end;

initialization
  SqlFormat := DefaultFormatSettings;
  SqlFormat.DecimalSeparator := '.';
  SqlFormat.ThousandSeparator := #0;
end.

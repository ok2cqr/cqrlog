(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)


unit fAdifImport;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, LResources, Forms, Controls, Graphics, Dialogs, StdCtrls,
  Buttons, lcltype, ComCtrls, ExtCtrls, EditBtn, Menus, iniFiles, sqldb,
  dateutils, strutils, LazUTF8, RegExpr, contnrs, db, uBatchInsert;

{$include uADIFhash.pas}

type
  TDateString = string[10]; //Date in yyyy-mm-dd format

//represents a new qso entry in the log; the l_ lengths of uADIFhash are the
//column sizes in characters, see TrimDataLen
type TnewQSOEntry=record
      st:longint; // number of items added;
      BAND:String;
      CALL:String;
      CNTY:String;
      COMMENT:String;
      CONT:String;
      DXCC:String;
      EQSL_QSLRDATE:String;
      EQSL_QSLSDATE:String;
      EQSL_QSL_RCVD:String;
      EQSL_QSL_SENT:String;
      FREQ:String;
      GRIDSQUARE:String;
      IOTA:String;
      ITUZ:String;
      LOTW_QSLRDATE:String;
      LOTW_QSLSDATE:String;
      LOTW_QSL_RCVD:String;
      LOTW_QSL_SENT:String;
      MODE:String;
      SUBMODE:String; //we need this while processing cqrmode
      MY_GRIDSQUARE:String;
      NAME:String;
      NOTES:String;
      PFX:String;
      QSLMSG:String;
      QSLRDATE:String;
      QSLSDATE:String;
      QSL_RCVD:String;
      QSL_SENT:String;
      QSL_VIA:String;
      QSO_DATE:String;
      QTH:String;
      RST_RCVD:String;
      RST_SENT:String;
      SRX:String;
      SRX_STRING:String;
      STX:String;
      STX_STRING:String;
      CONTEST_ID:String;
      DARC_DOK:String;
      TIME_OFF:String;
      TIME_ON:String;
      TX_PWR:String;
      EOH:String;
      EOR:String;
      APP_CQRLOG_QSLS:String;
      APP_CQRLOG_QSLR:String;
      APP_CQRLOG_PROFILE:String;
      APP_CQRLOG_COUNTY:String;
      APP_CQRLOG_DXCC:String;
      CQZ:String;
      STATE:String;
      AWARD:String;
      POWER:String;
      PROP_MODE : String;
      SAT_NAME : String;
      FREQ_RX  : String;
      OP:String;
     end;
type

  TImportNote = record
    Call    : String;
    Text    : String;
    InLog   : Boolean; //the log has a note of this call
    Changed : Boolean;
  end;

  { TfrmAdifImport }

  TfrmAdifImport = class(TForm)
    btnClose: TButton;
    btnImport: TButton;
    chkOverrideLocator: TCheckBox;
    chkRemember: TCheckBox;
    cmbEncoding: TComboBox;
    chkFilterDateRange: TCheckBox;
    chkLotOfQSO: TCheckBox;
    chkNoCheckOnDuplicates: TCheckBox;
    cmbProfiles: TComboBox;
    edtDateFrom: TDateEdit;
    edtDateTo: TDateEdit;
    edtRemarks: TEdit;
    lbFile: TLabel;
    lblComplete: TLabel;
    lblCount: TLabel;
    lblDateFrom: TLabel;
    lblEncoding: TLabel;
    lblError: TLabel;
    lblErrorLog: TLabel;
    lblErrors: TLabel;
    lblFileName: TLabel;
    lblFilteredOut: TLabel;
    lblFilteredOutCount: TLabel;
    lblImport: TLabel;
    lblDateTo: TLabel;
    lblQthProfile: TLabel;
    lblRemaks: TLabel;
    mnuDelImport: TMenuItem;
    mnuedit: TMenuItem;
    mnuImport: TMenuItem;
    mnuDelete: TMenuItem;
    pnlAll: TPanel;
    pnlFilterDateRange: TPanel;
    popErrFile: TPopupMenu;
    Q2: TSQLQuery;
    Q3: TSQLQuery;
    Q4: TSQLQuery;
    sb: TStatusBar;
    tr: TSQLTransaction;
    procedure btnCloseClick(Sender: TObject);
    procedure chkFilterDateRangeChange(Sender: TObject);
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure btnImportClick(Sender: TObject);
    procedure lblErrorLogClick(Sender: TObject);
    procedure lblErrorLogMouseEnter(Sender: TObject);
    procedure mnuDeleteClick(Sender: TObject);
    procedure mnuDelImportClick(Sender: TObject);
    procedure mnueditClick(Sender: TObject);
    procedure mnuImportClick(Sender: TObject);
  private
    LocalDbg     : Boolean;
    AbortImport : boolean;
    FImporting  : Boolean;
    ERR_FILE : String;
    Do_Err_Import : Boolean;
    CutErrText : String;
    WrongRecNr : Integer;
    RecNR      : Integer;
    GlobalProfile : Integer;
    FMyPower: String;
    FMyLoc: String;
    NowDate : String;
    FFilteredOutRecNr: integer;
    FFilterByDate: boolean;
    FFilterDateRange: array [0..1] of TDateString;
    FFreqCache : TStringList;
    //callsign notes: calls=index to the texts, changed ones are written at the end
    FNoteCalls    : TFPHashList;
    FNotes        : array of TImportNote;
    FNoteCount    : Integer;
    FQsoKeys      : TFPHashList; //qsodate|time_on|callsign|band|mode of the log and the import
    FProfiles     : TStringList; //APP_CQRLOG_PROFILE text=profile nr in this log
    FQso          : TParams;      //values of the QSO, in the order of ImportedQsoColumns
    FQsoBatch     : TBatchInsert;
    procedure RunImport;
    function ValidateFilter: boolean;
    function LoadAdifText(const FileName : String; out Note : String) : String;
    function QsoKey(const QsoDate, TimeOn, Call, Band, Mode : String) : String;
    procedure LoadQsoKeys;
    function ImportProfile(const ProfileText : String) : String;
    function QsoInLog(const QsoDate, TimeOn, Call, Band, Mode : String) : Boolean;
    function ImportFreqFromBand(const Band, Mode : String) : String;
    procedure LoadNotes;
    function AddNote(const Call : String) : Integer;
    procedure ImportComment(const Call, Note : String);
    procedure WriteNotes;
    procedure WriteWrongADIF(lines : Array of String; error : String);
    function generateAdifTagHash(aaa:String):longint;
    function fillTypeVariableWithTagData(h:longint;var data:string;var D:TnewQSOEntry;adifTag:String):boolean;
    procedure initializeTypeVariable(var d:TnewQSOEntry);
    function saveNewEntryFromADIFinDatabase(var d:TnewQSOEntry; var err : String) : Boolean;
    function TrimDataLen(adifTag:String;adifdata:String;maxlen:integer): String;
    { private declarations }
  public
    function getNextAdifTag(var vstup,prik,data:string):boolean;
    procedure OpenInTextEditor(OtF:String);
    { public declarations }
  end; 

var
  frmAdifImport: TfrmAdifImport;
  Qvalue : integer;
  Qasked : boolean;

implementation
{$R *.lfm}

uses dData, dSqlUserData, dSqlImpExp, dSqlRef, dUtils, dDXCC, fMain, uMyIni, uVersion, uAdifTag,
  LConvEncoding;

resourcestring
  INVALID_DATE_RANGE_ENTERED = 'Invalid date range is entered';


// The import runs in the one transaction tr. Lookups through other data
// modules start their own transaction on the same connection: on SQLite
// that fails ("cannot start a transaction within a transaction"), on MySQL
// it silently commits the import. So these three run on tr.

function TfrmAdifImport.QsoKey(const QsoDate, TimeOn, Call, Band, Mode : String) : String;
begin
  //TFPHashList keys are short strings; a longer one is never a real QSO key
  Result := Copy(UpperCase(QsoDate+'|'+TimeOn+'|'+Call+'|'+Band+'|'+Mode), 1, 255)
end;

// The keys of every QSO in the log, loaded once: one query per imported QSO
// was the slowest part of an import, and with the indexes dropped for a big
// file ("more than 10 000 QSO") each of them read the whole log.
procedure TfrmAdifImport.LoadQsoKeys;
var
  QsoDate : String;
begin
  FQsoKeys.Clear;
  Q2.Close;
  Q2.SQL.Text := dmSqlImpExp.SqlQsoKeys;
  Q2.Open;
  while not Q2.EOF do
  begin
    //a MySQL DATE column reads back in the locale's format through AsString
    if Q2.Fields[0].DataType in [ftDate, ftDateTime] then
      QsoDate := FormatDateTime('yyyy"-"mm"-"dd', Q2.Fields[0].AsDateTime)
    else
      QsoDate := Q2.Fields[0].AsString;
    FQsoKeys.Add(QsoKey(QsoDate, Q2.Fields[1].AsString, Q2.Fields[2].AsString,
                        Q2.Fields[3].AsString, Q2.Fields[4].AsString), Pointer(1));
    Q2.Next
  end;
  Q2.Close
end;

function TfrmAdifImport.QsoInLog(const QsoDate, TimeOn, Call, Band, Mode : String) : Boolean;
begin
  Result := FQsoKeys.Find(QsoKey(QsoDate, TimeOn, Call, Band, Mode)) <> nil
end;

// The profile an exported QSO carried ("nr|locator|qth|rig|", see
// dSqlUserData.GetExportProfileText) as a profile number of this log: the one
// with the same fields, else a new one. The QSO used to keep the number from
// the other log, which here can be a different profile or none.
function TfrmAdifImport.ImportProfile(const ProfileText : String) : String;
var
  pAr : TExplodeArray;
  pProf, pLoc, pQTH, pEq, pNote : String;
  i : Integer;
begin
  i := FProfiles.IndexOfName(ProfileText);
  if i >= 0 then
    exit(FProfiles.ValueFromIndex[i]);

  Result := '0';
  pAr := dmUtils.Explode('|', ProfileText);
  if (Length(pAr) = 0) or (StrToIntDef(pAr[0], 0) <= 0) then
  begin
    FProfiles.Add(ProfileText + '=' + Result);
    exit
  end;
  pProf := pAr[0];
  pLoc := ''; pQTH := ''; pEq := ''; pNote := '';
  if Length(pAr) > 1 then pLoc  := pAr[1];
  if Length(pAr) > 2 then pQTH  := pAr[2];
  if Length(pAr) > 3 then pEq   := pAr[3];
  if Length(pAr) > 4 then pNote := pAr[4];

  Q4.Close;
  Q4.SQL.Text := dmSqlUserData.SqlProfileByFields(pLoc, pQTH, pEq, pNote);
  if LocalDbg then Writeln(Q4.SQL.Text);
  Q4.Open;
  if not Q4.EOF and (Q4.Fields[0].AsInteger > 0) then
  begin
    Result := Q4.Fields[0].AsString;
    Q4.Close
  end
  else begin
    Q4.Close;
    //the number is taken here by another profile: the next free one
    Q4.SQL.Text := dmSqlUserData.SqlProfileNumberExists(pProf);
    if LocalDbg then Writeln(Q4.SQL.Text);
    Q4.Open;
    if not Q4.EOF then
    begin
      Q4.Close;
      Q4.SQL.Text := dmSqlUserData.SqlMaxProfileNumber;
      if LocalDbg then Writeln(Q4.SQL.Text);
      Q4.Open;
      pProf := IntToStr(Q4.Fields[0].AsInteger+1)
    end;
    Q4.Close;
    Q4.SQL.Text := dmSqlUserData.SqlInsertImportedProfile;
    Q4.Prepare;
    Q4.Params[0].AsString  := pProf;
    Q4.Params[1].AsString  := pLoc;
    Q4.Params[2].AsString  := pQTH;
    Q4.Params[3].AsString  := pEq;
    Q4.Params[4].AsString  := pNote;
    Q4.Params[5].AsInteger := 1;
    if LocalDbg then Writeln(Q4.SQL.Text);
    Q4.ExecSQL;
    Q4.Close;
    Result := pProf
  end;
  FProfiles.Add(ProfileText + '=' + Result)
end;

function TfrmAdifImport.ImportFreqFromBand(const Band, Mode : String) : String;
var
  Col, Key : String;
  i : Integer;
begin
  Col := dmUtils.BandSegmentColumn(Mode);
  Key := UpperCase(Band)+'|'+Col;
  i := FFreqCache.IndexOfName(Key);
  if i >= 0 then
    exit(FFreqCache.ValueFromIndex[i]);
  Result := '';
  Q3.Close;
  Q3.SQL.Text := dmSqlRef.SqlBandModeSegment(Col, UpperCase(Band));
  Q3.Open;
  if not Q3.EOF then
    Result := Q3.Fields[0].AsString;
  Q3.Close;
  FFreqCache.Values[Key] := Result
end;

// The callsign notes are kept in memory during the import: a SELECT and an
// INSERT or UPDATE for every QSO with NOTES took most of the time on a MySQL
// server in the network.
function TfrmAdifImport.AddNote(const Call : String) : Integer;
begin
  if FNoteCount = Length(FNotes) then
    SetLength(FNotes, 2*FNoteCount + 256);
  Result := FNoteCount;
  Inc(FNoteCount);
  FNotes[Result] := Default(TImportNote);
  FNotes[Result].Call := Call;
  FNoteCalls.Add(Copy(Call, 1, 255), Pointer(PtrInt(Result + 1)))
end;

procedure TfrmAdifImport.LoadNotes;
var
  i : Integer;
begin
  Q3.Close;
  Q3.SQL.Text := dmSqlUserData.SqlAllNotes;
  Q3.Open;
  while not Q3.EOF do
  begin
    i := PtrInt(FNoteCalls.Find(Copy(Q3.Fields[0].AsString, 1, 255))) - 1;
    if i < 0 then
    begin
      i := AddNote(Q3.Fields[0].AsString);
      FNotes[i].Text := Q3.Fields[1].AsString
    end
    else
      FNotes[i].Text := ''; //more notes of one call: the import sets them all
    FNotes[i].InLog := True;
    Q3.Next
  end;
  Q3.Close
end;

procedure TfrmAdifImport.ImportComment(const Call, Note : String);
var
  NoteText : String;
  i : Integer;
begin
  NoteText := Trim(Note);
  if NoteText = '' then
    exit;
  i := PtrInt(FNoteCalls.Find(Copy(Call, 1, 255))) - 1;
  if i < 0 then
    i := AddNote(Call);
  //CQRLOG's own export repeats the callsign note on every QSO of the call
  if FNotes[i].Text = NoteText then
    exit;
  FNotes[i].Text    := NoteText;
  FNotes[i].Changed := True
end;

procedure TfrmAdifImport.WriteNotes;
var
  Batch : TBatchInsert;
  i : Integer;
begin
  Batch := TBatchInsert.Create(dmData.MainCon, tr, 'notes', 'callsign,longremarks');
  try
    for i := 0 to FNoteCount-1 do
      if FNotes[i].Changed then
      begin
        if FNotes[i].InLog then
        begin
          Q3.SQL.Text := dmSqlUserData.SqlUpdateNote(FNotes[i].Call, FNotes[i].Text);
          Q3.ExecSQL
        end
        else
          Batch.Add(TextLiteral(FNotes[i].Call) + ',' + TextLiteral(FNotes[i].Text))
      end;
    Batch.Flush
  finally
    Batch.Free
  end
end;

function IsKnownAdifTag(const Tag : String) : Boolean;
var
  lo, hi, mid, c : Integer;
begin
  lo := Low(cAdifTagNames);
  hi := High(cAdifTagNames);
  while lo <= hi do
  begin
    mid := (lo + hi) div 2;
    c := CompareStr(Tag, cAdifTagNames[mid]);
    if c = 0 then
      exit(True);
    if c < 0 then
      hi := mid - 1
    else
      lo := mid + 1
  end;
  Result := False
end;

function TfrmAdifImport.generateAdifTagHash(aaa:String):longint;
var z,x:longint;
begin
  x:=0;
  for z:=1 to length(aaa) do
  begin
    x:=(x shl 3) + ord(upcase(aaa[z]));
    x:=x xor (x shr 16);
    x:=x and $FFFF;
  end;
  //0 matches no h_ constant, so the tag is skipped like any unknown one
  if not IsKnownAdifTag(UpperCase(aaa)) then
    x := 0;
  generateAdifTagHash:=x;
end;

function TfrmAdifImport.getNextAdifTag(var vstup,prik,data:string):boolean;
// vstup - remaining text have to be searched for next tag
// prik - deliveres back the extracted ADIF tag name
// data - deliveres back the extracted ADIF information of the tag
begin
  Result := NextAdifTag(vstup, prik, data)
end;

function TfrmAdifImport.fillTypeVariableWithTagData(h:longint;var data:string;var D:TnewQSOEntry;adifTag:String):boolean;

  begin
    if (h=h_EOH) or (h=h_EOR) then begin
      fillTypeVariableWithTagData:=false;exit;
    end;

    fillTypeVariableWithTagData:=true;
    data := trim(data);
    //a value may span lines now that the file is read whole; only the
    //callsign note keeps its line breaks
    if h <> h_NOTES then
      data := StringReplace(StringReplace(StringReplace(data, #13#10, ' ', [rfReplaceAll]),
                                          #13, ' ', [rfReplaceAll]), #10, ' ', [rfReplaceAll]);

    case h of
    h_BAND                          :d.BAND:=UpperCase(TrimDataLen(adifTag,data,l_BAND));
    h_CALL                          :d.CALL:=UpperCase(TrimDataLen(adifTag,data,l_CALL));
    h_CNTY                          :d.CNTY:=TrimDataLen(adifTag,data,l_CNTY);
    h_COMMENT                       :d.COMMENT:=TrimDataLen(adifTag,data,l_COMMENT);
    h_CONT                          :d.CONT:=UpperCase(TrimDataLen(adifTag,data,l_CONT));
    h_DXCC                          :d.DXCC:=UpperCase(TrimDataLen(adifTag,data,l_DXCC));
    h_EQSL_QSLRDATE                 :d.EQSL_QSLRDATE:=TrimDataLen(adifTag,data,l_EQSL_QSLRDATE);
    h_EQSL_QSLSDATE                 :d.EQSL_QSLSDATE:=TrimDataLen(adifTag,data,l_EQSL_QSLSDATE);
    h_EQSL_QSL_RCVD                 :d.EQSL_QSL_RCVD:=TrimDataLen(adifTag,data,l_EQSL_QSL_RCVD);
    h_EQSL_QSL_SENT                 :d.EQSL_QSL_SENT:=TrimDataLen(adifTag,data,l_EQSL_QSL_SENT);
    h_FREQ                          :d.FREQ:=TrimDataLen(adifTag,data,l_FREQ);
    //cut to 6 as the short string field did (an 8 character locator is not valid here)
    h_GRIDSQUARE                    :d.GRIDSQUARE:=Copy(dmUtils.StdFormatLocator(data),1,l_GRIDSQUARE);
    h_IOTA                          :d.IOTA:=UpperCase(TrimDataLen(adifTag,data,l_IOTA));
    h_ITUZ                          :d.ITUZ:=TrimDataLen(adifTag,data,l_ITUZ);
    h_LOTW_QSLRDATE                 :d.LOTW_QSLRDATE:=TrimDataLen(adifTag,data,l_LOTW_QSLRDATE);
    h_LOTW_QSLSDATE                 :d.LOTW_QSLSDATE:=TrimDataLen(adifTag,data,l_LOTW_QSLSDATE);
    h_LOTW_QSL_RCVD                 :d.LOTW_QSL_RCVD:=TrimDataLen(adifTag,data,l_LOTW_QSL_RCVD);
    h_LOTW_QSL_SENT                 :d.LOTW_QSL_SENT:=TrimDataLen(adifTag,data,l_LOTW_QSL_SENT);

    h_MODE                          :d.MODE    := UpperCase(TrimDataLen(adifTag,data,l_MODE));
    h_SUBMODE                       :d.SUBMODE := UpperCase(TrimDataLen(adifTag,data,l_SUBMODE));

    h_MY_GRIDSQUARE                 :d.MY_GRIDSQUARE:=Copy(dmUtils.StdFormatLocator(data),1,l_MY_GRIDSQUARE);
    h_NAME                          :d.NAME:=TrimDataLen(adifTag,data,l_NAME);
    h_NOTES                         :d.NOTES:=TrimDataLen(adifTag,data,l_NOTES);
    h_PFX                           :d.PFX:=UpperCase(TrimDataLen(adifTag,data,l_PFX));
    h_QSLMSG                        :d.QSLMSG:=TrimDataLen(adifTag,data,l_QSLMSG);
    h_QSLRDATE                      :d.QSLRDATE:=TrimDataLen(adifTag,data,l_QSLRDATE);
    h_QSLSDATE                      :d.QSLSDATE:=TrimDataLen(adifTag,data,l_QSLSDATE);
    h_QSL_RCVD                      :d.QSL_RCVD:=TrimDataLen(adifTag,data,l_QSL_RCVD);
    h_QSL_SENT                      :d.QSL_SENT:=TrimDataLen(adifTag,data,l_QSL_SENT);
    h_QSL_VIA                       :d.QSL_VIA:=TrimDataLen(adifTag,data,l_QSL_VIA);
    h_QSO_DATE                      :d.QSO_DATE:=TrimDataLen(adifTag,data,l_QSO_DATE);
    h_QTH                           :d.QTH:=TrimDataLen(adifTag,data,l_QTH);
    h_RST_RCVD                      :d.RST_RCVD:=TrimDataLen(adifTag,data,l_RST_RCVD);
    h_RST_SENT                      :d.RST_SENT:=TrimDataLen(adifTag,data,l_RST_SENT);
    h_SRX                           :d.SRX:=TrimDataLen(adifTag,data,l_SRX);
    h_SRX_STRING                    :d.SRX_STRING:=TrimDataLen(adifTag,data,l_SRX_STRING);
    h_STX                           :d.STX:=TrimDataLen(adifTag,data,l_STX);
    h_STX_STRING                    :d.STX_STRING:=TrimDataLen(adifTag,data,l_STX_STRING);
    h_CONTEST_ID                    :d.CONTEST_ID:=TrimDataLen(adifTag,data,l_CONTEST_ID);
    h_DARC_DOK                      :d.DARC_DOK:=TrimDataLen(adifTag,data,l_DARC_DOK);
    //HH:MM written by some loggers became 'HH::M'
    h_TIME_OFF                      :d.TIME_OFF:=copy(StringReplace(Trim(data),':','',[rfReplaceAll]),1,4);//can be HHMMSS but cqrlog uses HHMM both
    h_TIME_ON                       :d.TIME_ON:=copy(StringReplace(Trim(data),':','',[rfReplaceAll]),1,4); //are valid adif forms
    h_TX_PWR                        :d.TX_PWR:=TrimDataLen(adifTag,data,l_TX_PWR);
    h_APP_CQRLOG_DXCC               :d.APP_CQRLOG_DXCC:=TrimDataLen(adifTag,data,l_APP_CQRLOG_DXCC);
    h_APP_CQRLOG_QSLS               :d.APP_CQRLOG_QSLS:=TrimDataLen(adifTag,data,l_APP_CQRLOG_QSLS);
    h_APP_CQRLOG_PROFILE            :d.APP_CQRLOG_PROFILE:=TrimDataLen(adifTag,data,l_APP_CQRLOG_PROFILE);
    h_APP_CQRLOG_QSLR               :d.APP_CQRLOG_QSLR:=TrimDataLen(adifTag,data,l_APP_CQRLOG_QSLR);
    h_APP_CQRLOG_COUNTY             :d.APP_CQRLOG_COUNTY:=TrimDataLen(adifTag,data,l_APP_CQRLOG_COUNTY);
    h_CQZ                           :d.CQZ:=TrimDataLen(adifTag,data,l_CQZ);
    h_STATE                         :d.STATE:=UpperCase(TrimDataLen(adifTag,data,l_STATE));
    h_AWARD                         :d.AWARD:=TrimDataLen(adifTag,data,l_AWARD);
    h_PROP_MODE                     :d.PROP_MODE:=TrimDataLen(adifTag,data,l_PROP_MODE);
    h_SAT_NAME                      :d.SAT_NAME:=TrimDataLen(adifTag,data,l_SAT_NAME);
    h_FREQ_RX                       :d.FREQ_RX:=TrimDataLen(adifTag,data,l_FREQ_RX);
    h_OP                            :d.OP:=TrimDataLen(adifTag,data,l_OP);

    else begin
        { writeln('Unnamed...>',pom,'<');fillTypeVariableWithTagData:=false;exit;}
      end;
    end;//case
    d.st:=d.st+1;
  end;


procedure TfrmAdifImport.initializeTypeVariable(var d:TnewQSOEntry);
// empty fields (the record holds long strings, no FillChar)
begin
  d := Default(TnewQSOEntry);
end;


function TfrmAdifImport.saveNewEntryFromADIFinDatabase(var d:TnewQSOEntry; var err : String) : Boolean;
var
  Lines   : Array of String;
  freq  : String = '';
  Band  : String;
  dxcc,id_waz,id_itu : String;
  tmp,mycont : String;
  profile    : String;
  dxcc_adif  : Integer;
  {$IF DEFINED(DARWIN) OR DEFINED(CPUAARCH64)} //aarch64 Linux too (Raspberry Pi)
  RxFreq : Currency = 0; //compiler bug workaround, see Params[40] below
  {$ELSE}
  RxFreq : Double = 0;
  {$ENDIF}

  function IsQsoDateInRange: boolean;
  begin
    Result := (not FFilterByDate) or
      ((FFilterDateRange[0] <= d.QSO_DATE) and (d.QSO_DATE <= FFilterDateRange[1]));
  end;

begin
  Result := True;
  if (d.st>0) and (d.CALL <> '') and (d.QSO_DATE <> '') then
  begin
    //filling and optimize data in variable d
    if (not dmUtils.IsLocOK(d.MY_GRIDSQUARE)) or chkOverrideLocator.Checked then
      d.MY_GRIDSQUARE := FMyLoc;
    d.CALL := UpperCase(d.CALL);

    //convert mode and submode to cqrmode here
    d.MODE:=dmUtils.ModeToCqr(d.MODE,d.SUBMODE,LocalDbg);

         if (d.FREQ  = '') or (d.FREQ = '0') then
      d.FREQ := ImportFreqFromBand(d.BAND,d.MODE);

    d.QSO_DATE      := dmUtils.ADIFDateToDate(d.QSO_DATE);
    if not IsQsoDateInRange then
    begin
      Inc(FFilteredOutRecNr);
      initializeTypeVariable(d);
      exit;
    end;
    d.LOTW_QSLSDATE := dmUtils.ADIFDateToDate(d.LOTW_QSLSDATE);
    d.LOTW_QSLRDATE := dmUtils.ADIFDateToDate(d.LOTW_QSLRDATE);
    d.QSLSDATE      := dmUtils.ADIFDateToDate(d.QSLSDATE);
    d.QSLRDATE      := dmUtils.ADIFDateToDate(d.QSLRDATE);
    d.EQSL_QSLSDATE := dmUtils.ADIFDateToDate(d.EQSL_QSLSDATE);
    d.EQSL_QSLRDATE := dmUtils.ADIFDateToDate(d.EQSL_QSLRDATE);


    d.TIME_ON := copy(d.TIME_ON,1,2) + ':' + copy(d.TIME_ON,3,2);
    if d.TIME_OFF <> '' then
      d.TIME_OFF := copy(d.TIME_OFF,1,2) + ':' + copy(d.TIME_OFF,3,2);
    //a missing or broken TIME_OFF was stored as it came (':', '1:')
    if not dmUtils.IsTimeOK(d.TIME_OFF) then
      d.TIME_OFF := d.TIME_ON;

    if ((d.MODE='CW') and (d.RST_SENT='')) then
      d.RST_SENT := '599';
    if ((d.MODE='CW') and (d.RST_RCVD='')) then
      d.RST_RCVD := '599';

    if d.APP_CQRLOG_QSLS <> '' then
      d.QSL_SENT := d.APP_CQRLOG_QSLS
    else begin
      if d.QSL_SENT = 'Y' then
        d.QSL_SENT := 'B'
      else
        d.QSL_SENT := ''
    end;
    if d.APP_CQRLOG_QSLR <> '' then
      d.QSL_RCVD := d.APP_CQRLOG_QSLR
    else begin
      if d.QSL_RCVD = 'Y' then
        d.QSL_RCVD := 'Q'
      else
        d.QSL_RCVD := ''
    end;

    // d.IOTA  := Trim(d.IOTA); this has been trimmed at  fillTypeVariableWithTagData
    d.IOTA  := UpperCase(d.IOTA);
    //lengths now fixed in  fillTypeVariableWithTagData
    //d.NAME  := Copy(d.NAME, 1 ,40);
    //d.QTH   := Copy(d.QTH, 1, 60);
    //workaround for 'TRegExpr exec: empty input string' error in fpc compiler
    if (trim(d.DARC_DOK) <> '') then
    begin
      d.DARC_DOK := ReplaceRegExpr('Ø', d.DARC_DOK, '0', True);
      d.DARC_DOK := LeftStr(Uppercase(ReplaceRegExpr('[^a-zA-Z0-9]',d.DARC_DOK, '', True)), 12);
    end;
    d.QSL_VIA := UpperCase(d.QSL_VIA);
    if Pos('QSL VIA',d.QSL_VIA) > 0 then
      d.QSL_VIA := copy(d.QSL_VIA,9,Length(d.QSL_VIA)-1);
    d.QSL_VIA := trim(d.QSL_VIA);
    if edtRemarks.Text <> '' then
      d.COMMENT := edtRemarks.Text + ' ' + d.COMMENT;
    if d.TX_PWR = '' then
      d.TX_PWR := FMyPower;
    d.COMMENT := Utf8Truncate(d.COMMENT, l_COMMENT);

    d.MODE := UpperCase(d.MODE);

    d.OP := UpperCase(d.OP);

    if (not dmUtils.IsAdifOK(d.QSO_DATE,d.TIME_ON,d.TIME_OFF,d.CALL,d.FREQ,d.MODE,d.RST_SENT,
                            d.RST_RCVD,d.IOTA,d.ITUZ,d.CQZ,d.GRIDSQUARE,d.MY_GRIDSQUARE,
                            d.BAND,err)) then
    begin
      inc(WrongRecNr);
      lblErrors.Caption   := IntToStr(WrongRecNr);
      lblErrorLog.Caption := dmData.UsrHomeDir + ERR_FILE;
      lblErrorLog.Visible:=true;
      Repaint;
      Application.ProcessMessages;
      Result := False;
      SetLength(Lines,0);
      initializeTypeVariable(d);
      exit
    end;

    if GlobalProfile > 0 then
      profile := IntToStr(GlobalProfile)
    else if d.APP_CQRLOG_PROFILE <> '' then
      profile := ImportProfile(d.APP_CQRLOG_PROFILE)
    else
      profile := '0';

    if Pos(',',d.FREQ) > 0 then
      d.FREQ[Pos(',',d.FREQ)] := '.';
    freq := FormatFloat('0.0000;;',StrToFloat(d.FREQ));
    band := dmUtils.GetBandFromFreq(d.FREQ);

    // begin proof if qso allready exist in log
    if Not chkNoCheckOnDuplicates.Checked then
    begin
      //the log stores the band from FREQ; a file without BAND never matched
      if band <> '' then
        tmp := band
      else
        tmp := d.BAND;
      if QsoInLog(d.QSO_DATE, d.TIME_ON, d.CALL, tmp, d.MODE) then
      begin
        tmp:= d.QSO_DATE+' '+d.TIME_ON+' '+d.CALL+' '+d.BAND+' '+d.MODE+
              #13'It looks like this QSO is in the log.'#13'Do you really want to import it again?';
        if not chkRemember.Checked then
             Qvalue:= Application.MessageBox(Pchar(tmp),'Question',MB_ICONQUESTION +  MB_YESNOCANCEL)
          else
          if not Qasked then
              begin
                Qvalue:= Application.MessageBox(Pchar(tmp),'Question',MB_ICONQUESTION +  MB_YESNOCANCEL);
                Qasked := true;
              end;

        case Qvalue of
        idNo        :begin
                      //the skipped QSO's fields leaked into the next record
                      initializeTypeVariable(d);
                      exit;
                     end;
        idCancel    :begin
                      AbortImport :=true;
                      initializeTypeVariable(d);
                      exit;
                     end;
        end;
        tmp:='';
      end
    end;

    dxcc_adif := dmDXCC.id_country(d.CALL,d.STATE,dmUtils.StrToDateFormat(d.QSO_DATE),dxcc,mycont,tmp,id_waz,tmp,id_itu,tmp,tmp);
    if d.CQZ = '' then
      d.CQZ := id_waz;
    if d.ITUZ = '' then
      d.ITUZ := id_itu;
    //the old test or-ed "<>" and was always true, so CONT from the file was never kept
    d.CONT := UpperCase(d.CONT);
    if (d.CONT<>'EU') and (d.CONT<>'AS') and (d.CONT<>'AF') and (d.CONT<>'NA') and (d.CONT<>'SA') and
       (d.CONT<>'OC') and (d.CONT<>'AN') then
       d.CONT := mycont;

    if d.NOTES <> '' then
      ImportComment(d.CALL,d.NOTES);

    FQso[0].AsString   := d.QSO_DATE;
    FQso[1].AsString   := d.TIME_ON;
    FQso[2].AsString   := d.TIME_OFF;
    FQso[3].AsString   := d.CALL;
    {$IF DEFINED(DARWIN) OR DEFINED(CPUAARCH64)} //aarch64 Linux too (Raspberry Pi)
    //compiler bug: FPC 3.2.2 for aarch64 with -O2 miscompiles
    //TParam.AsFloat (the Double->Variant conversion silently stores 0),
    //so freq would always be imported as 0; the Currency path avoids it
    FQso[4].AsCurrency := StrToCurr(freq);
    {$ELSE}
    FQso[4].AsFloat    := StrToFloat(freq);
    {$ENDIF}
    FQso[5].AsString   := d.MODE;
    FQso[6].AsString   := d.RST_SENT;
    FQso[7].AsString   := d.RST_RCVD;
    FQso[8].AsString   := d.NAME;
    FQso[9].AsString   := d.QTH;
    FQso[10].AsString  := d.QSL_SENT;
    FQso[11].AsString  := d.QSL_RCVD;
    FQso[12].AsString  := d.QSL_VIA;
    FQso[13].AsString  := d.IOTA;
    FQso[14].AsString  := d.TX_PWR;

    if (d.ITUZ = '') then
      FQso[15].Clear
    else
      FQso[15].AsString  := d.ITUZ;

    if (d.CQZ = '') then
      FQso[16].Clear
    else
      FQso[16].AsString  := d.CQZ;

    FQso[17].AsString  := d.GRIDSQUARE;
    FQso[18].AsString  := d.MY_GRIDSQUARE;
    FQso[19].AsString  := d.COMMENT;
    FQso[20].AsString  := d.CNTY;
    FQso[21].AsInteger := dxcc_adif;
    FQso[22].AsString  := dmUtils.GetIDCall(d.CALL);
    FQso[23].AsString  := d.AWARD;
    FQso[24].AsString  := band;
    FQso[25].AsString  := d.STATE;
    FQso[26].AsString  := UpperCase(d.CONT);
    FQso[27].AsInteger := StrToInt(profile);
    if dmUtils.IsDateOK(d.LOTW_QSLSDATE) then
    begin
      FQso[28].AsString  := d.LOTW_QSLSDATE;
      FQso[29].AsString  := 'Y'
    end
    else begin
      if d.LOTW_QSL_SENT = 'Y' then
      begin
        FQso[28].AsString  := NowDate;
        FQso[29].AsString  := 'Y'
      end
      else begin
        FQso[28].Clear;
        FQso[29].AsString := ''
      end
    end;
    if dmUtils.IsDateOK(d.LOTW_QSLRDATE) then
    begin
      FQso[30].AsString  := d.LOTW_QSLRDATE;
      FQso[31].AsString  := 'L'
    end
    else begin
      if d.LOTW_QSL_RCVD = 'Y' then
      begin
        FQso[30].AsString  := NowDate;
        FQso[31].AsString  := 'L'
      end
      else begin
        FQso[30].Clear;
        FQso[31].AsString  := ''
      end
    end;
    if dmUtils.IsDateOK(d.QSLSDATE) then
      FQso[32].AsString  := d.QSLSDATE
    else
      FQso[32].Clear;
    if dmUtils.IsDateOK(d.QSLRDATE) then
      FQso[33].AsString  := d.QSLRDATE
    else
      FQso[33].Clear;
    if dmUtils.IsDateOK(d.EQSL_QSLSDATE) then
    begin
      FQso[34].AsString  := d.EQSL_QSLSDATE;
      FQso[35].AsString  := 'Y'
    end
    else begin
      if (d.EQSL_QSL_SENT = 'Y') then
      begin
        FQso[34].AsString := NowDate;
        FQso[35].AsString := 'Y';
      end
      else begin
        FQso[34].Clear;
        FQso[35].AsString  := ''
      end
    end;
    if dmUtils.IsDateOK(d.EQSL_QSLRDATE) then
    begin
      FQso[36].AsString  := d.EQSL_QSLRDATE;
      FQso[37].AsString  := 'E'
    end
    else begin
      if (d.EQSL_QSL_RCVD='Y') then
      begin
        FQso[36].AsString := NowDate;
        FQso[37].AsString := 'E';
      end
      else begin
        FQso[36].Clear;
        FQso[37].AsString  := ''
      end
    end;
    FQso[38].AsString := d.PROP_MODE;
    FQso[39].AsString := d.SAT_NAME;
    {$IF DEFINED(DARWIN) OR DEFINED(CPUAARCH64)} //aarch64 Linux too (Raspberry Pi)
    //compiler bug: FPC 3.2.2 for aarch64 with -O2 miscompiles
    //TParam.AsFloat (silently stores 0); the Currency path avoids it
    if TryStrToCurr(d.FREQ_RX, RxFreq) then
      FQso[40].AsCurrency := RxFreq
    else
      FQso[40].AsCurrency := 0;
    {$ELSE}
    if TryStrToFloat(d.FREQ_RX, RxFreq) then
      FQso[40].AsFloat := RxFreq
    else
      FQso[40].AsFloat := 0;
    {$ENDIF}

    FQso[41].AsString := d.STX;
    FQso[42].AsString := d.SRX;
    FQso[43].AsString := d.STX_STRING;
    FQso[44].AsString := d.SRX_STRING;
    FQso[45].AsString := d.CONTEST_ID;
    FQso[46].AsString := d.DARC_DOK;
    if (d.OP <> '') then
      FQso[47].AsString := d.OP
    else
      FQso[47].Clear;

    FQsoBatch.Add(FQso);
    //a second copy in the same file is a duplicate too
    if Not chkNoCheckOnDuplicates.Checked then
      FQsoKeys.Add(QsoKey(d.QSO_DATE, d.TIME_ON, d.CALL, band, d.MODE), Pointer(1));
    inc(RecNR);
    if (RecNR mod 100 = 0) then
    begin
      lblCount.Caption := IntToStr(RecNR);
      Repaint;
      Application.ProcessMessages
    end
  end;
  initializeTypeVariable(d)
end;

// The whole file as UTF-8. A file that is not valid UTF-8 (old Windows
// loggers write their code page) is converted from the encoding chosen in
// the window; MariaDB refused such text and SQLite stored it broken.
function TfrmAdifImport.LoadAdifText(const FileName : String; out Note : String) : String;
const
  Encodings : array[2..5] of String = ('cp1250', 'cp1252', 'iso88592', 'iso88591');
var
  fs  : TFileStream;
  Raw : RawByteString = '';
  Enc : String;
begin
  Note := '';
  fs := TFileStream.Create(FileName, fmOpenRead or fmShareDenyWrite);
  try
    SetLength(Raw, fs.Size);
    if fs.Size > 0 then
      fs.ReadBuffer(Raw[1], fs.Size)
  finally
    fs.Free
  end;
  Raw := StripUtf8Bom(Raw);

  case cmbEncoding.ItemIndex of
    1 : Enc := '';                    //UTF-8, as it is
    2..5 : Enc := Encodings[cmbEncoding.ItemIndex];
    else begin                        //auto
      if IsValidUtf8(Raw) then
        Enc := ''
      else begin
        Enc := 'cp1250';
        Note := 'not UTF-8, read as Windows-1250'
      end
    end
  end;
  if Enc = '' then
    Result := Raw
  else
    Result := ConvertEncoding(Raw, Enc, EncodingUTF8);
  SetCodePage(RawByteString(Result), CP_UTF8, False)
end;

//The import lets the window react (ProcessMessages), so Import could be
//clicked again and start a second one inside the first, in its transaction.
//Close stays: it stops the import. So does the "remember" box, the question
//about duplicates comes during the import.
procedure TfrmAdifImport.btnImportClick(Sender: TObject);
var
  Locked : array of TControl;
  WasEnabled : array of Boolean = nil;
  i : Integer;
begin
  if FImporting then
    exit;
  Locked := [btnImport, cmbProfiles, cmbEncoding, edtRemarks, chkLotOfQSO,
             chkNoCheckOnDuplicates, chkOverrideLocator, chkFilterDateRange,
             pnlFilterDateRange, lblErrorLog];
  SetLength(WasEnabled, Length(Locked));
  FImporting := True;
  try
    for i := 0 to High(Locked) do
    begin
      WasEnabled[i] := Locked[i].Enabled;
      Locked[i].Enabled := False
    end;
    RunImport
  finally
    for i := 0 to High(Locked) do
      Locked[i].Enabled := WasEnabled[i];
    FImporting := False
  end
end;

procedure TfrmAdifImport.RunImport;
var
  Reader : TAdifReader;
  AdifText : String;
  adifTag,data:String;
  h:longint;
  D:TnewQSOEntry;
  err : Boolean = False;
  dt : TDateTime;
  hh,m,s,ms : Word;
  ErrText : String = '';
  RecordText : String;
  RecordStart : Integer = 1;
  ErrMsg : String = '';
  EncodingNote : String = '';
  Column : String;
  FailedNr : Integer = 0;
begin
  if lblFileName.Caption='' then exit;
  CutErrText :='';
  AbortImport := false;
  lblComplete.Visible := False;
  GlobalProfile := dmData.GetNRFromProfile(cmbProfiles.Text);
  FMyPower := cqrini.ReadString('NewQSO', 'PWR', '5 W');
  // Read locator from selected profile
  FMyLoc   := dmData.GetMyLocFromProfile(cmbProfiles.Text);
  // If that failed use default configured locator
  if not dmUtils.IsLocOK(FMyLoc) then
     FMyLoc   := cqrini.ReadString('Station', 'LOC', '');
  if LocalDbg then WriteLn('Using '+FMyLoc+' as locator for imports');
  cqrini.WriteInteger('AdifImport', 'Encoding', cmbEncoding.ItemIndex);
  RecNR := 0;
  WrongRecNr := 0;
  FFilteredOutRecNr := 0;
  if not ValidateFilter then
    exit;
  try
    AdifText := LoadAdifText(lblFileName.Caption, EncodingNote)
  except
    on E : Exception do
    begin
      Application.MessageBox(PChar('Cannot read the file:'+LineEnding+E.Message),'Error',mb_OK+mb_IconError);
      exit
    end
  end;
  FFreqCache := TStringList.Create;
  FQsoKeys := TFPHashList.Create;
  FProfiles := TStringList.Create;
  FNoteCalls := TFPHashList.Create;
  FNoteCount := 0;
  FQso := TParams.Create(nil);
  for Column in dmSqlImpExp.ImportedQsoColumns.Split([',']) do
    FQso.CreateParam(ftUnknown, Column, ptInput);
  FQsoBatch := TBatchInsert.Create(dmData.MainCon, tr, 'cqrlog_main', dmSqlImpExp.ImportedQsoColumns);
  Reader := TAdifReader.Create(AdifText);
  AdifText := ''; //the reader holds the only copy
  try try
    initializeTypeVariable(d);
    if chkLotOfQSO.Checked then
    begin
      sb.Panels[0].Text := 'Deleting indexes ...';
      Application.ProcessMessages;
      Repaint;
      dmData.PrepareImport
    end;
    dt := now;
    tr.StartTransaction;
    if not chkNoCheckOnDuplicates.Checked then
    begin
      sb.Panels[0].Text := 'Reading the log ...';
      Application.ProcessMessages;
      LoadQsoKeys
    end;
    LoadNotes;
    sb.Panels[0].Text := 'Importing data ...';
    if EncodingNote <> '' then
      sb.Panels[0].Text := 'Importing data ('+EncodingNote+') ...';
    Application.ProcessMessages;
    Repaint;
    while (not AbortImport) and Reader.Next(adifTag, data) do
    begin
      h:=generateAdifTagHash(adifTag);
      if ((h=h_EOH) or (h=h_EOR)) then
      begin
        RecordText := Copy(Reader.Text, RecordStart, Reader.Position-RecordStart);
        RecordStart := Reader.Position;
        if h=h_EOR then
        begin
          if not saveNewEntryFromADIFinDatabase(d,ErrText) then
            WriteWrongADIF(Trim(RecordText),ErrText);
          if CutErrText<>'' then
            WriteWrongADIF(Trim(RecordText),'Imported with shrink(s):'+#10+CutErrText)
        end
        else
          initializeTypeVariable(d); //the header tags
        CutErrText:='';
      end
      else
        fillTypeVariableWithTagData(h,data,D,adifTag);
    end;
    //the last record without <EOR> used to be dropped without a word
    if (not AbortImport) and (d.CALL <> '') then
    begin
      RecordText := Copy(Reader.Text, RecordStart, Length(Reader.Text));
      if not saveNewEntryFromADIFinDatabase(d,ErrText) then
        WriteWrongADIF(Trim(RecordText),ErrText);
      if CutErrText<>'' then
        WriteWrongADIF(Trim(RecordText),'Imported with shrink(s):'+#10+CutErrText);
      CutErrText:=''
    end;
    //also after Close: what was read so far stays in the log
    FQsoBatch.Flush;
    WriteNotes
  except
    on E : Exception do
    begin
      err := True;
      ErrMsg := E.Message;
      FailedNr := RecNR+WrongRecNr+1;
      if FQsoBatch.FailedRow > 0 then
        FailedNr := FQsoBatch.FailedRow+WrongRecNr;
      if LocalDbg then Writeln('Import failed! ',E.Message);
      tr.Rollback;
      exit
    end
  end
  finally
    Reader.Free;
    FreeAndNil(FQsoBatch);
    FreeAndNil(FQso);
    FreeAndNil(FNoteCalls);
    FNotes := nil;
    FreeAndNil(FFreqCache);
    FreeAndNil(FQsoKeys);
    FreeAndNil(FProfiles);
    if not err then
      tr.Commit;
    dt := dt - now;
    DecodeTime(dt,hh,m,s,ms);
    if LocalDbg then WriteLn('It takes about ',m,' minutes and ',s,' seconds ',ms,' milliseconds');
    lblCount.Caption := IntToStr(RecNR);
    lblFilteredOut.Visible := FFilterByDate;
    lblFilteredOutCount.Visible := FFilterByDate;
    lblFilteredOutCount.Caption := IntToStr(FFilteredOutRecNr);
    if chkLotOfQSO.Checked then
    begin
      sb.Panels[0].Text := 'Recreating indexes ...';
      Application.ProcessMessages;
      Repaint;
      dmData.DoAfterImport
    end;
    Qasked:=false;
    if err then
    begin
      //the whole import is rolled back; it used to say "Complete!" anyway
      sb.Panels[0].Text := 'Import failed, nothing imported';
      lblCount.Caption := '0';
      Application.MessageBox(PChar('Import failed at QSO nr. '+IntToStr(FailedNr)+
        ', nothing was imported.'+LineEnding+LineEnding+ErrMsg),'Error',mb_OK+mb_IconError)
    end
    else begin
      sb.Panels[0].Text := 'Done ...';
      if EncodingNote <> '' then
        sb.Panels[0].Text := 'Done ('+EncodingNote+')';
      lblComplete.Visible := True
    end
  end;
end;

procedure TfrmAdifImport.lblErrorLogClick(Sender: TObject);
Begin
   popErrFile.Popup;
end;
procedure TfrmAdifImport.OpenInTextEditor(OtF:String);
//open in text editor
var
  prg: string;
begin
  try
    prg := cqrini.ReadString('ExtView', dmUtils.PlatformKey('txt'), '');
    if prg<>'' then
      dmUtils.RunProgram(prg, [OtF])
     else //no viewer set: the application the system opens text files with
       dmUtils.OpenWithDesktop(OtF);
  finally
   //done
  end;
end;

procedure TfrmAdifImport.mnueditClick(Sender: TObject);
begin
  popErrFile.Close;
  OpenInTextEditor(lblErrorLog.Caption);
end;

procedure TfrmAdifImport.mnuImportClick(Sender: TObject);
var
  tmp:Char;
begin
  popErrFile.Close;
  try
    tmp := FormatSettings.TimeSeparator;
    FormatSettings.TimeSeparator := '_';
    ERR_FILE := 'errors_'+TimeToStr(now)+'.adi'
  finally
    FormatSettings.TimeSeparator := tmp
  end;
  lblFileName.Caption:= lblErrorLog.Caption;
  lblErrorLog.Caption:='';
  lblCount.Caption :='';
  lblErrors.Caption := '';
  Do_Err_Import:=true;
  lblComplete.Visible := False;
end;

procedure TfrmAdifImport.mnuDeleteClick(Sender: TObject);
begin
  popErrFile.Close;
  if ( Application.MessageBox(pAnsiChar('Do you want to delete file'+#10+lblErrorLog.Caption) , 'Delete file ?',MB_ICONQUESTION + MB_YESNO) = IDYES) then
    Begin
      DeleteFile( lblErrorLog.Caption );
      lblErrorLog.Caption:=''
    end;
end;

procedure TfrmAdifImport.mnuDelImportClick(Sender: TObject);
begin
    popErrFile.Close;
     if ( Application.MessageBox(pAnsiChar('Do you want to delete file'+#10+lblFileName.Caption) , 'Delete file ?',MB_ICONQUESTION + MB_YESNO) = IDYES) then
    Begin
      DeleteFile(lblFileName.Caption);
      Do_Err_Import:=false;
      lblFileName.Caption:=''
    end;
end;

procedure TfrmAdifImport.lblErrorLogMouseEnter(Sender: TObject);
begin
     mnuDelImport.Visible:=Do_Err_Import;
     popErrFile.Popup;
end;

function TfrmAdifImport.ValidateFilter: boolean;
begin
  Result := true;
  FFilterByDate := chkFilterDateRange.Checked;
  if FFilterByDate then
  begin
    FFilterDateRange[0] := IfThen(edtDateFrom.Date <> NullDate, dmUtils.MyDateToStr(edtDateFrom.Date));
    FFilterDateRange[1] := IfThen(edtDateTo.Date <> NullDate, dmUtils.MyDateToStr(edtDateTo.Date));
    if not ((Length(FFilterDateRange[0]) > 0) and (Length(FFilterDateRange[1]) > 0) and
      (FFilterDateRange[0] <= FFilterDateRange[1])) then
    begin
      MessageDlg(Caption, INVALID_DATE_RANGE_ENTERED, mtError, [mbOK], 0);
      Result := false;
    end;
  end;
end;

procedure TfrmAdifImport.FormCreate(Sender: TObject);
var
  tmp : Char;
begin
  Do_Err_Import:=false;
  NowDate := dmUtils.MyDateToStr(now);

  Q2.DataBase := dmData.MainCon;
  Q3.DataBase := dmData.MainCon;
  Q4.DataBase := dmData.MainCon;
  tr.DataBase := dmData.MainCon;
  Q3.Transaction := tr;

  dmData.InsertProfiles(cmbProfiles,False);
  cmbProfiles.Text := dmData.GetDefaultProfileText;
  cmbEncoding.ItemIndex := cqrini.ReadInteger('AdifImport', 'Encoding', 0);
  if (cmbEncoding.ItemIndex < 0) or (cmbEncoding.ItemIndex >= cmbEncoding.Items.Count) then
    cmbEncoding.ItemIndex := 0;
  try
    tmp := FormatSettings.TimeSeparator;
    FormatSettings.TimeSeparator := '_';
    ERR_FILE := 'errors_'+TimeToStr(now)+'.adi'
  finally
    FormatSettings.TimeSeparator := tmp
  end;
  lblErrorLog.Visible:=false;
  //set debug rules for this form
  // bit 1, %1,  ---> -2 for routines in this form
  LocalDbg := dmData.DebugLevel >= 1 ;
  if dmData.DebugLevel < 0 then
      LocalDbg :=  LocalDbg or ((abs(dmData.DebugLevel) and 2) = 2 );
end;

procedure TfrmAdifImport.chkFilterDateRangeChange(Sender: TObject);
begin
  pnlFilterDateRange.Enabled := chkFilterDateRange.Checked;
  lblFilteredOut.Visible := chkFilterDateRange.Checked;
  lblFilteredOutCount.Visible := chkFilterDateRange.Checked;
end;

procedure TfrmAdifImport.btnCloseClick(Sender: TObject);
begin
  AbortImport:=true;
end;

procedure TfrmAdifImport.FormShow(Sender: TObject);
begin
  lblComplete.Visible := False;
  lblFilteredOut.Visible := chkFilterDateRange.Checked;
  lblFilteredOutCount.Visible := chkFilterDateRange.Checked;
  dmUtils.LoadFontSettings(self);
  Qasked:=false;
end;

//maxlen is the column size in characters; a cut in bytes could split a
//UTF-8 character and the column held more than it seemed
function TfrmAdifImport.TrimDataLen(adiftag:String;adifdata:String;maxlen:integer):String;
Begin
 if Utf8CharCount(adifdata)>maxlen then
     Begin
            Result:= trim(Utf8Truncate(adifdata,maxlen)); //trim after cut
            CutErrText:=CutErrText + adiftag+' shrink to '+IntToStr(maxlen)+' chrs:'+adifdata+' -> '+Result+#10;
     end
   else
            Result:=adifdata; //trimmed before
end;


procedure TfrmAdifImport.WriteWrongADIF(lines : Array of String; error : String);
var
  f : TextFile;
  i : Integer;
begin
    for i:= 0 to Length(lines)-1 do
      if LocalDbg then WriteLn(lines[i]);

  if FileExists(dmData.UsrHomeDir + ERR_FILE) then
  begin
    AssignFile(f,dmData.UsrHomeDir + ERR_FILE);
    Append(f);
    for i:= 0 to Length(lines)-1 do
      WriteLn(f,lines[i]);
    Writeln(f,'ERROR: ',error);
    writeln(f);
    CloseFile(f)
  end
  else begin
    AssignFile(f,dmData.UsrHomeDir + ERR_FILE);
    Rewrite(f);
    Writeln(f);
    Writeln(f,'ADIF export from CQRLOG version ' + dmData.VersionString);
    Writeln(f,'Copyright (C) ',YearOf(now),' by Petr, OK2CQR and Martin, OK1RR');
    Writeln(f,'Internet: https://cqrlog.ok2cqr.com');
    Writeln(f,'');
    Writeln(f,'ERROR QSOs FROM ADIF IMPORT');
    Writeln(f,'<ADIF_VER:5>3.1.0');
    Writeln(f,'<CREATED_TIMESTAMP:15>',FormatDateTime('YYYYMMDD hhmmss',dmUtils.GetDateTime(0)));
    Writeln(f, '<PROGRAMID:6>CQRLOG');
    Writeln(f, '<PROGRAMVERSION:',Length(cVERSION),'>',cVERSION);
    Writeln(f,'');
    Writeln(f,'<EOH>');

    for i:= 0 to Length(lines)-1 do
      WriteLn(f,lines[i]);
    Writeln(f,'ERROR: ',error);
    writeln(f);
    CloseFile(f)
  end
end;

end.



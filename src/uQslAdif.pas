(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

{ The ADIF written for a LoTW or eQSL upload: the header and the QSO fields
  both services match on. Each form adds what only its service reads (eQSL
  login in the header, SAT_MODE, comment, QTH nickname). }

unit uQslAdif;

{$mode objfpc}{$H+}

interface

uses
  DB;

//everything before <EOH>, which the caller writes after its own header fields
procedure WriteQslAdifHeader(var f : TextFile);
//QSO_DATE .. RST_RCVD, PROP_MODE, SAT_NAME, FREQ_RX of the current row
procedure WriteQslQsoFields(var f : TextFile; rows : TDataSet);

implementation

uses
  SysUtils, DateUtils, dData, dUtils, uVersion;

procedure WriteQslAdifHeader(var f : TextFile);
begin
  Writeln(f);
  Writeln(f, 'ADIF export from CQRLOG version '+dmData.VersionString);
  Writeln(f, 'Copyright (C) ',YearOf(now),' by Petr, OK2CQR and Martin, OK1RR');
  Writeln(f);
  Writeln(f, 'Internet: https://cqrlog.ok2cqr.com');
  Writeln(f, '<ADIF_VER:5>3.1.0');
  Writeln(f, '<CREATED_TIMESTAMP:15>',FormatDateTime('YYYYMMDD hhmmss',dmUtils.GetDateTime(0)));
  Writeln(f, '<PROGRAMID:6>CQRLOG');
  Writeln(f, '<PROGRAMVERSION:',Length(cVERSION),'>',cVERSION);
  Writeln(f)
end;

procedure WriteQslQsoFields(var f : TextFile; rows : TDataSet);
var
  tmp, ModeOut, SubmodeOut : String;

  procedure Field(const Tag, Value : String);
  begin
    Writeln(f, dmUtils.StringToADIF('<'+Tag, Value))
  end;

  procedure FieldIfSet(const Tag, Column : String);
  begin
    tmp := rows.FieldByName(Column).AsString;
    if tmp <> '' then
      Field(Tag, tmp)
  end;

begin
  tmp := rows.FieldByName('qsodate').AsString;   //yyyy-mm-dd
  Field('QSO_DATE', copy(tmp,1,4) + copy(tmp,6,2) + copy(tmp,9,2));
  tmp := rows.FieldByName('time_on').AsString;   //hh:mm
  Field('TIME_ON', copy(tmp,1,2) + copy(tmp,4,2));
  Field('CALL', dmUtils.RemoveSpaces(rows.FieldByName('callsign').AsString));

  dmUtils.ModeFromCqr(rows.FieldByName('mode').AsString, ModeOut, SubmodeOut, dmData.DebugLevel >= 1);
  Field('MODE', ModeOut);
  if SubmodeOut <> '' then
    Field('SUBMODE', SubmodeOut);

  Field('BAND', rows.FieldByName('band').AsString);
  Field('FREQ', rows.FieldByName('freq').AsString);
  Field('RST_SENT', rows.FieldByName('rst_s').AsString);
  Field('RST_RCVD', rows.FieldByName('rst_r').AsString);

  FieldIfSet('PROP_MODE', 'prop_mode');
  FieldIfSet('SAT_NAME', 'satellite');
  FieldIfSet('FREQ_RX', 'rxfreq')
end;

end.

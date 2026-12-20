(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

{ ADI tag tokenizer (uAdifTag.NextAdifTag), the part of ADIF import that splits
  a line into tags.  The import calls it in a loop until it returns False and
  saves the record on EOR. }

unit tAdifTag;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, uAdifTag;

type
  TAdifTagTest = class(TTestCase)
  private
    //all tags of S as TAG=data, one per line
    function Tags(const S : String) : String;
    //all tags of S through TAdifReader as TAG=data|
    function ReadAll(const S : String) : String;
  published
    procedure OneTag;
    procedure TagNamesAreTrimmed;
    procedure DataIsTrimmed;
    procedure TypeIndicator;
    procedure EorAtEndOfLine;
    procedure RecordsOnOneLine;
    procedure EohFollowedByRecord;
    procedure TextBetweenTagsIgnored;
    procedure LengthLongerThanData;
    procedure LengthPastTheEndKeepsEor;
    procedure LengthUpToTheEndKeepsEor;
    procedure LengthPastTheEndKeepsNextTags;
    procedure ZeroLength;
    procedure UnterminatedTag;
    procedure NoTag;
    procedure IntlCountsCharacters;
    procedure PlainTagCountsBytes;
    procedure LessThanInValue;
    procedure PlainTagCountingCharacters;
    procedure PlainTagCountingBytes;
    procedure ReaderMultiLineValue;
    procedure ReaderRecordWithoutEor;
    procedure ReaderPositionAfterRecord;
    procedure Utf8Validity;
    procedure TruncateKeepsCharacters;
    procedure StrayLessThanSigns;
    procedure ManyStrayLessThanSignsAreFast;
  end;

implementation

function TAdifTagTest.Tags(const S : String) : String;
var
  Rest, Tag, Data : String;
begin
  Result := '';
  Rest := S;
  while NextAdifTag(Rest, Tag, Data) do
    Result := Result + Tag + '=' + Data + LineEnding
end;

procedure TAdifTagTest.OneTag;
var
  Rest, Tag, Data : String;
begin
  Rest := '<CALL:5>OK2CQR';
  AssertTrue(NextAdifTag(Rest, Tag, Data));
  AssertEquals('CALL', Tag);
  AssertEquals('OK2CQ', Data);
  AssertEquals('', Rest)
end;

procedure TAdifTagTest.TagNamesAreTrimmed;
begin
  AssertEquals('CALL=OK2CQR' + LineEnding, Tags('< CALL :6>OK2CQR'))
end;

procedure TAdifTagTest.DataIsTrimmed;
begin
  AssertEquals('NAME=Petr' + LineEnding, Tags('<NAME:6> Petr '))
end;

procedure TAdifTagTest.TypeIndicator;
begin
  AssertEquals('FREQ=14.025' + LineEnding, Tags('<FREQ:6:N>14.025'))
end;

procedure TAdifTagTest.EorAtEndOfLine;
begin
  AssertEquals('CALL=OK2CQR' + LineEnding + 'EOR=' + LineEnding,
               Tags('<CALL:6>OK2CQR <EOR>'))
end;

//#509: <EOR> followed by the next record on the same line
procedure TAdifTagTest.RecordsOnOneLine;
begin
  AssertEquals('CALL=OK2CQR' + LineEnding + 'MODE=CW' + LineEnding + 'EOR=' + LineEnding +
               'CALL=OH1KH' + LineEnding + 'MODE=SSB' + LineEnding + 'eor=' + LineEnding,
               Tags('<CALL:6>OK2CQR<MODE:2>CW<EOR><CALL:5>OH1KH<MODE:3>SSB<eor>'))
end;

procedure TAdifTagTest.EohFollowedByRecord;
begin
  AssertEquals('ADIF_VER=3.1.4' + LineEnding + 'EOH=' + LineEnding + 'CALL=OK2CQR' + LineEnding,
               Tags('Export<ADIF_VER:5>3.1.4 <EOH> <CALL:6>OK2CQR'))
end;

procedure TAdifTagTest.TextBetweenTagsIgnored;
begin
  AssertEquals('CALL=OK2CQR' + LineEnding + 'BAND=20M' + LineEnding,
               Tags('<CALL:6>OK2CQR comment here <BAND:3>20M'))
end;

//a length too long for the data must not swallow the next tag; the value
//ends where that tag starts (it used to keep the 'OK2CQR <BA' it swallowed)
procedure TAdifTagTest.LengthLongerThanData;
begin
  AssertEquals('CALL=OK2CQR' + LineEnding + 'BAND=20M' + LineEnding,
               Tags('<CALL:10>OK2CQR <BAND:3>20M'))
end;

//a '<' in a value is not the next tag (the CALL after it was lost)
procedure TAdifTagTest.LessThanInValue;
begin
  AssertEquals('COMMENT=5W < 10W' + LineEnding + 'CALL=OK2CQR' + LineEnding,
               Tags('<COMMENT:8>5W < 10W<CALL:6>OK2CQR'))
end;

//a UTF-8 file whose lengths count characters (Němec: 5 characters, 6 bytes)
procedure TAdifTagTest.PlainTagCountingCharacters;
begin
  AssertEquals('NAME=Němec' + LineEnding + 'CALL=OK1RR' + LineEnding,
               Tags('<NAME:5>Němec<CALL:5>OK1RR'))
end;

//the same with the length in bytes, as ADIF says
procedure TAdifTagTest.PlainTagCountingBytes;
begin
  AssertEquals('NAME=Němec' + LineEnding + 'CALL=OK1RR' + LineEnding,
               Tags('<NAME:6>Němec <CALL:5>OK1RR'))
end;

function TAdifTagTest.ReadAll(const S : String) : String;
var
  R : TAdifReader;
  Tag, Data : String;
begin
  Result := '';
  R := TAdifReader.Create(S);
  try
    while R.Next(Tag, Data) do
      Result := Result + Tag + '=' + Data + '|'
  finally
    R.Free
  end
end;

procedure TAdifTagTest.ReaderMultiLineValue;
begin
  AssertEquals('NOTES=line one'#10'line two|CALL=OK2CQR|EOR=|',
               ReadAll('<NOTES:17>line one'#10'line two'#10'<CALL:6>OK2CQR<EOR>'))
end;

procedure TAdifTagTest.ReaderRecordWithoutEor;
begin
  AssertEquals('EOH=|CALL=OK2CQR|EOR=|CALL=OH1KH|',
               ReadAll('header text'#13#10'<EOH>'#13#10'<CALL:6>OK2CQR<EOR>'#13#10'<CALL:5>OH1KH'#13#10))
end;

procedure TAdifTagTest.ReaderPositionAfterRecord;
var
  R : TAdifReader;
  Tag, Data : String;
begin
  R := TAdifReader.Create('<CALL:6>OK2CQR <EOR> <CALL:5>OH1KH');
  try
    R.Next(Tag, Data);
    R.Next(Tag, Data);
    AssertEquals('EOR', Tag);
    AssertEquals('<CALL:6>OK2CQR <EOR>', Copy(R.Text, 1, R.Position-1))
  finally
    R.Free
  end
end;

procedure TAdifTagTest.Utf8Validity;
begin
  AssertTrue(IsValidUtf8('OK2CQR Němec'));
  AssertFalse('CP1250 ě', IsValidUtf8('N'#$EC'mec'));
  AssertFalse('cut sequence', IsValidUtf8('N'#$C4));
  AssertEquals('OK', StripUtf8Bom(#$EF#$BB#$BF'OK'));
  AssertEquals('OK', StripUtf8Bom('OK'))
end;

procedure TAdifTagTest.TruncateKeepsCharacters;
begin
  AssertEquals('Něm', Utf8Truncate('Němec', 3));
  AssertEquals('Němec', Utf8Truncate('Němec', 10));
  AssertEquals('', Utf8Truncate('Němec', 0));
  AssertEquals(5, Utf8CharCount('Němec'))
end;

//LoTW import and remote ADIF read a record until <EOR> comes: a value that
//swallowed it left them in an endless loop
procedure TAdifTagTest.LengthPastTheEndKeepsEor;
begin
  AssertEquals('CALL=OK1RR' + LineEnding + 'QSLMSG=tnx' + LineEnding + 'eor=' + LineEnding,
               Tags('<CALL:5>OK1RR<QSLMSG:12>tnx<eor>'));
  AssertEquals('QSLRDATE=202' + LineEnding + 'EOR=' + LineEnding, Tags('<QSLRDATE:8>202<EOR>'))
end;

procedure TAdifTagTest.LengthUpToTheEndKeepsEor;
begin
  AssertEquals('QSLMSG=tnx' + LineEnding + 'EOR=' + LineEnding, Tags('<QSLMSG:8>tnx<EOR>'));
  AssertEquals('QSLMSG=tnx' + LineEnding + 'EOR=' + LineEnding, Tags('<QSLMSG:9>tnx<EOR>'#10))
end;

procedure TAdifTagTest.LengthPastTheEndKeepsNextTags;
begin
  AssertEquals('COMMENT=hello' + LineEnding + 'CALL=OK1RR' + LineEnding + 'EOR=' + LineEnding,
               Tags('<COMMENT:400>hello<CALL:5>OK1RR<EOR>'))
end;

procedure TAdifTagTest.ZeroLength;
begin
  AssertEquals('COMMENT=' + LineEnding + 'CALL=OK2CQR' + LineEnding,
               Tags('<COMMENT:0><CALL:6>OK2CQR'))
end;

procedure TAdifTagTest.UnterminatedTag;
var
  Rest, Tag, Data : String;
begin
  Rest := '<CALL:6';
  AssertFalse(NextAdifTag(Rest, Tag, Data));
  AssertEquals('<CALL:6', Rest)
end;

procedure TAdifTagTest.NoTag;
var
  Rest, Tag, Data : String;
begin
  Rest := 'just text';
  AssertFalse(NextAdifTag(Rest, Tag, Data))
end;

procedure TAdifTagTest.IntlCountsCharacters;
begin
  //Němec is 5 characters, 6 bytes
  AssertEquals('NAME=Němec' + LineEnding + 'CALL=OK1RR' + LineEnding,
               Tags('<NAME_INTL:5>Němec<CALL:5>OK1RR'))
end;

procedure TAdifTagTest.PlainTagCountsBytes;
begin
  AssertEquals('NAME=Něm' + LineEnding, Tags('<NAME:4>Němec'))
end;

procedure TAdifTagTest.StrayLessThanSigns;
begin
  AssertEquals('CALL=OK2CQR|', ReadAll('A < B < C <CALL:6>OK2CQR'));
  AssertEquals('', ReadAll('header <unfinished'))
end;

//each stray '<' used to copy the rest of the file
procedure TAdifTagTest.ManyStrayLessThanSignsAreFast;
var
  S : String;
  i : Integer;
  Started : QWord;
begin
  S := '';
  for i := 1 to 20000 do
    S := S + 'x < y ';
  S := S + '<CALL:6>OK2CQR';
  Started := GetTickCount64;
  AssertEquals('CALL=OK2CQR|', ReadAll(S));
  AssertTrue('took too long', GetTickCount64 - Started < 2000)
end;

initialization
  RegisterTest(TAdifTagTest);
end.

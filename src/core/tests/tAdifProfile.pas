(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

{ QTH profile in ADIF (uAdifProfile): the old APP_CQRLOG_PROFILE text and the
  search for the imported profile among those of the log. }

unit tAdifProfile;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, uAdifProfile;

type
  TAdifProfileTest = class(TTestCase)
  private
    function Log : TQthProfiles;
  published
    procedure TextHasRemarks;
    procedure TextStaysOneLineWithFiveFields;
    procedure ReadsTextWithoutRemarks;
    procedure ReadsTextWithRemarks;
    procedure RejectsTextWithoutNumber;
    procedure FindsProfileWithRemarks;
    procedure RemarksTellProfilesApart;
    procedure LineBreaksDoNotMatter;
    procedure WithoutRemarksTheSameNumberWins;
    procedure WithoutRemarksAnotherNumberIsFound;
    procedure UnknownProfile;
    procedure NumberForNewProfile;
  end;

implementation

function TAdifProfileTest.Log : TQthProfiles;
begin
  SetLength(Result, 3);
  Result[0] := QthProfile(1, 'JO70FD', 'Praha', 'IC-7300', 'dipole');
  Result[1] := QthProfile(2, 'JO70FD', 'Praha', 'IC-7300', 'vertical'#13#10'20 m');
  Result[2] := QthProfile(7, 'JN99AA', 'Chata', 'KX3', '')
end;

procedure TAdifProfileTest.TextHasRemarks;
begin
  AssertEquals('1|JO70FD|Praha|IC-7300|dipole', ProfileToText(Log[0]));
  AssertEquals('7|JN99AA|Chata|KX3|', ProfileToText(Log[2]))
end;

procedure TAdifProfileTest.TextStaysOneLineWithFiveFields;
begin
  AssertEquals('2|JO70FD|Praha|IC-7300|vertical 20 m', ProfileToText(Log[1]));
  AssertEquals('3|JO70FD|Praha/Brno|A/B|C/D',
               ProfileToText(QthProfile(3, 'JO70FD', 'Praha|Brno', 'A|B', 'C|D')))
end;

procedure TAdifProfileTest.ReadsTextWithoutRemarks;
var
  P : TQthProfile;
begin
  AssertTrue(TextToProfile('1|JO70FD|Praha|IC-7300|', P));
  AssertEquals(1, P.Nr);
  AssertEquals('JO70FD', P.Locator);
  AssertEquals('Praha', P.Qth);
  AssertEquals('IC-7300', P.Rig);
  AssertEquals('', P.Remarks);
  AssertTrue('number only', TextToProfile('4', P));
  AssertEquals(4, P.Nr);
  AssertEquals('', P.Locator)
end;

procedure TAdifProfileTest.ReadsTextWithRemarks;
var
  P : TQthProfile;
begin
  AssertTrue(TextToProfile('1|JO70FD|Praha|IC-7300|dipole', P));
  AssertEquals('dipole', P.Remarks)
end;

procedure TAdifProfileTest.RejectsTextWithoutNumber;
var
  P : TQthProfile;
begin
  AssertFalse(TextToProfile('', P));
  AssertFalse(TextToProfile('0|JO70FD|||', P));
  AssertFalse(TextToProfile('Praha', P))
end;

procedure TAdifProfileTest.FindsProfileWithRemarks;
begin
  AssertEquals(1, FindProfile(Log, QthProfile(1, 'JO70FD', 'Praha', 'IC-7300', 'dipole'), False));
  AssertEquals('other number', 1,
               FindProfile(Log, QthProfile(5, 'JO70FD', 'Praha', 'IC-7300', 'dipole'), False))
end;

procedure TAdifProfileTest.RemarksTellProfilesApart;
begin
  AssertEquals(0, FindProfile(Log, QthProfile(1, 'JO70FD', 'Praha', 'IC-7300', ''), False))
end;

procedure TAdifProfileTest.LineBreaksDoNotMatter;
begin
  AssertEquals(2, FindProfile(Log, QthProfile(9, 'JO70FD', 'Praha', 'IC-7300', 'vertical'#10'20 m'), False));
  AssertEquals(2, FindProfile(Log, QthProfile(9, 'JO70FD', 'Praha', 'IC-7300', 'vertical 20 m'), False))
end;

//files of older versions: the profile used to be added again
procedure TAdifProfileTest.WithoutRemarksTheSameNumberWins;
begin
  AssertEquals(2, FindProfile(Log, QthProfile(2, 'JO70FD', 'Praha', 'IC-7300', ''), True))
end;

procedure TAdifProfileTest.WithoutRemarksAnotherNumberIsFound;
begin
  AssertEquals(1, FindProfile(Log, QthProfile(9, 'JO70FD', 'Praha', 'IC-7300', ''), True))
end;

procedure TAdifProfileTest.UnknownProfile;
begin
  AssertEquals(0, FindProfile(Log, QthProfile(1, 'JO70FD', 'Brno', 'IC-7300', ''), True));
  AssertEquals(0, FindProfile(nil, QthProfile(1, 'JO70FD', 'Brno', 'IC-7300', ''), True))
end;

procedure TAdifProfileTest.NumberForNewProfile;
begin
  AssertEquals('free', 5, NewProfileNumber(Log, 5));
  AssertEquals('taken', 8, NewProfileNumber(Log, 2));
  AssertEquals('not given', 8, NewProfileNumber(Log, 0));
  AssertEquals('empty log', 1, NewProfileNumber(nil, 0))
end;

initialization
  RegisterTest(TAdifProfileTest);
end.

unit fChangelog;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, FileUtil, Forms, Controls, Graphics, Dialogs, ExtCtrls,
  StdCtrls, LazHelpHTML, IpHtml, Ipfilebroker;

type

  { TfrmChangelog }

  TfrmChangelog = class(TForm)
    Button1: TButton;
    IpFileDataProvider1: TIpFileDataProvider;
    IpHtmlPanel1: TIpHtmlPanel;
    Panel1: TPanel;
    procedure FormShow(Sender: TObject);
  private
    { private declarations }
  public
    { public declarations }
  end; 

var
  frmChangelog: TfrmChangelog;

implementation

{$R *.lfm}

{ TfrmChangelog }
uses dData;

//the file comes with the installation (share/cqrlog); a copy started from
//the build directory, or an installation missing it, shows where it was
//looked for instead of failing in FormShow
procedure TfrmChangelog.FormShow(Sender: TObject);
var
  FileName : String;

  function Esc(const Text : String) : String;
  begin
    Result := StringReplace(Text, '&', '&amp;', [rfReplaceAll]);
    Result := StringReplace(Result, '<', '&lt;', [rfReplaceAll]);
    Result := StringReplace(Result, '>', '&gt;', [rfReplaceAll])
  end;

  procedure ShowMissing(const Why : String);
  begin
    IpHtmlPanel1.SetHtmlFromStr('<html><body><p>The changelog could not be shown: ' +
      Esc(Why) + '</p><p>' + Esc(FileName) + '</p><p>The changes of each version are also ' +
      'on https://cqrlog.ok2cqr.com</p></body></html>')
  end;

begin
  FileName := dmData.ShareDir + 'changelog.html';
  if not FileExists(FileName) then
  begin
    ShowMissing('the file is missing.');
    exit
  end;
  try
    IpHtmlPanel1.OpenURL(expandLocalHtmlFileName(FileName))
  except
    on E : Exception do
      ShowMissing(E.Message)
  end
end;

end.


unit uVersion;

{$mode objfpc}
interface

const
  cVersionBase     = '3.4.0_';

  {$IFDEF LCLGtk2}
  cVERSION    = cVersionBase+'Gtk2';
  {$ENDIF}
   {$IFDEF LCLGtk3}
  cVERSION    = cVersionBase+'Gtk3';
  {$ENDIF}
  {$IFDEF LCLQt5}
  cVERSION    = cVersionBase+'QT5';
  {$ENDIF}
  {$IFDEF LCLQt6}
  cVERSION    = cVersionBase+'QT6';
  {$ENDIF}
  {$IFDEF LCLCocoa}
  cVERSION    = cVersionBase+'Cocoa';
  {$ENDIF}
  {$IFDEF LCLWin32}
  cVERSION    = cVersionBase+'Win';
  {$ENDIF}

  cMAJOR      = 3;
  cMINOR      = 4;
  cRELEAS     = 0;
  cBUILD      = 1;

  cBUILD_DATE = '2026-11-21';

implementation

end.


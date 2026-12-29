(*
 ***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License.        *
 *                                                                         *
 ***************************************************************************
*)

{ Makes a window fit a bigger font.

  The windows are designed for a 10 pt font. A font size set in the system
  makes the captions and edits bigger, but the positions, the group boxes and
  the window itself stay as they were designed, so the controls get cut off
  or run into each other. FitFormToFont enlarges all of it in the ratio of
  the fonts; with the default font it does nothing. }

unit uFormFit;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Controls, Forms, Graphics;

//how many times wider the widest of the fonts is than the one the windows are
//designed for; 1 for the default fonts, never less
function FontWidthRatio(ACanvas : TCanvas; const AFonts : array of TFont) : Double;

//to be called when the fonts of the window are set and before its saved size is
//loaded; can be called every time the window is shown
procedure FitFormToFont(AForm : TForm);

//what the window is enlarged by now, 1 = as designed
function FittedRatio(AForm : TForm) : Double;

//for the windows that keep their size on their own: a size saved with a smaller
//font must not make the window smaller than FitFormToFont did
procedure KeepFittedSize(AForm : TForm);

implementation

uses
  Math, StdCtrls, ComCtrls;

type
  //lives as long as the window and knows what has been done to it
  TFormFit = class(TComponent)
  public
    Ratio  : Double;
    Width  : Integer;
    Height : Integer;
  end;

  TControlAccess = class(TControl);

function FontWidthRatio(ACanvas : TCanvas; const AFonts : array of TFont) : Double;
const
  cSample      = 'ABCabc 0123456789';
  cSampleWidth = 124; //its width in Noto Sans 10 pt
var
  i : Integer;
begin
  Result := 1;
  for i := 0 to High(AFonts) do
  begin
    ACanvas.Font.Assign(AFonts[i]);
    Result := Max(Result, ACanvas.TextWidth(cSample) / cSampleWidth)
  end;
  //the default fonts of the platforms differ a bit and need no change
  if Result < 1.07 then
    Result := 1
end;

function FindFit(AForm : TForm) : TFormFit;
var
  i : Integer;
begin
  Result := nil;
  for i := 0 to AForm.ComponentCount - 1 do
    if AForm.Components[i] is TFormFit then
      exit(TFormFit(AForm.Components[i]))
end;

function FittedRatio(AForm : TForm) : Double;
var
  Fit : TFormFit;
begin
  Fit := FindFit(AForm);
  if Assigned(Fit) then
    Result := Fit.Ratio
  else
    Result := 1
end;

//the font of the window, and of an edit and a button, which have their own ones
//in Preferences
function MeasureRatio(AForm : TForm) : Double;
var
  Bitmap     : TBitmap;
  EditFont   : TFont;
  ButtonFont : TFont;
  i          : Integer;
begin
  EditFont   := AForm.Font;
  ButtonFont := AForm.Font;
  for i := 0 to AForm.ComponentCount - 1 do
    if AForm.Components[i] is TEdit then
      EditFont := TEdit(AForm.Components[i]).Font
    else if AForm.Components[i] is TButton then
      ButtonFont := TButton(AForm.Components[i]).Font;
  Bitmap := TBitmap.Create;
  try
    Result := FontWidthRatio(Bitmap.Canvas, [AForm.Font, EditFont, ButtonFont])
  finally
    Bitmap.Free
  end
end;

//what AutoAdjustLayout of the LCL does for a change of DPI, without the fonts,
//which are already bigger
procedure ScaleControl(AControl : TControl; Change : Double);
var
  i : Integer;
begin
  if (AControl is TWinControl) and not (AControl is TToolBar) then
    for i := 0 to TWinControl(AControl).ControlCount - 1 do
      ScaleControl(TWinControl(AControl).Controls[i], Change);
  if not (AControl is TToolBar) then
    TControlAccess(AControl).DoAutoAdjustLayout(lapAutoAdjustForDPI, Change, Change)
end;

procedure FitFormToFont(AForm : TForm);
const
  cTitleHeight    = 40; //the title bar is not a part of the size
  cScrollBarWidth = 25;
var
  Fit    : TFormFit;
  Ratio  : Double;
  Change : Double;
  Area   : TRect;
  Bounds : TRect;
begin
  Ratio := MeasureRatio(AForm);
  Fit   := FindFit(AForm);
  if not Assigned(Fit) then
  begin
    if Ratio = 1 then
      exit;
    Fit := TFormFit.Create(AForm);
    Fit.Ratio := 1
  end;
  if SameValue(Ratio, Fit.Ratio, 0.01) then
    exit;

  Change := Ratio / Fit.Ratio;
  Bounds := AForm.BoundsRect;
  AForm.DisableAutoSizing;
  try
    ScaleControl(AForm, Change)
  finally
    AForm.EnableAutoSizing
  end;
  Fit.Ratio := Ratio;

  //bigger than the screen: the rest of the window can be scrolled to
  Area := AForm.Monitor.WorkareaRect;
  Area.Bottom := Area.Bottom - cTitleHeight;
  if (AForm.Width > Area.Width) or (AForm.Height > Area.Height) then
  begin
    //the LCL gives no scroll bars to a dialog
    if AForm.BorderStyle = bsDialog then
      AForm.BorderStyle := bsSizeable;
    AForm.AutoScroll := True;
    if AForm.Height > Area.Height then //room for the vertical scroll bar
      AForm.Width := AForm.Width + cScrollBarWidth;
    AForm.Width  := Min(AForm.Width, Area.Width);
    AForm.Height := Min(AForm.Height, Area.Height)
  end;
  Fit.Width  := AForm.Width;
  Fit.Height := AForm.Height;

  //the window was already placed, keep its middle where it was
  AForm.Left := Max(Area.Left, Bounds.Left - (AForm.Width - Bounds.Width) div 2);
  AForm.Top  := Max(Area.Top, Bounds.Top - (AForm.Height - Bounds.Height) div 2)
end;

procedure KeepFittedSize(AForm : TForm);
var
  Fit : TFormFit;
begin
  Fit := FindFit(AForm);
  if not Assigned(Fit) or (Fit.Ratio = 1) then
    exit;
  AForm.Width  := Max(AForm.Width, Fit.Width);
  AForm.Height := Max(AForm.Height, Fit.Height)
end;

end.

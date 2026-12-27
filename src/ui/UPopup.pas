// Part of an unofficial fork of UltraStar Deluxe, written in December 2026 by
// Claude (Anthropic's AI) under the direction of the fork's owner, see docs/CHANGES.md.
// GPL-2.0-or-later, WITHOUT ANY WARRANTY, see LICENSE.

unit UPopup;

{* Messages over any screen, also while somebody sings. They look like the
 * questions of TUIScreen, every key and click closes them. *}

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

type
  TPopup = class
    private
      fTitle, fText: UTF8String;
      fVisible: boolean;
      procedure Show(const Title, Text: UTF8String);
    public
      procedure Error(const Text: UTF8String);
      procedure Info(const Text: UTF8String);
      procedure Draw;
      procedure ParseInput(PressedKey: cardinal);
      procedure ParseMouse(BtnDown: boolean);
      property Visible: boolean read fVisible;
      property Title: UTF8String read fTitle;
      property Text: UTF8String read fText;
  end;

var
  Popup: TPopup;

implementation

uses
  Math,
  UCanvas,
  URenderer,
  UUIScreen;

procedure TPopup.Show(const Title, Text: UTF8String);
begin
  fTitle := Title;
  fText := Text;
  fVisible := true;
end;

procedure TPopup.Error(const Text: UTF8String);
begin
  Show(Tr('MSG_ERROR_TITLE'), Text);
end;

procedure TPopup.Info(const Text: UTF8String);
begin
  Show(Tr('MSG_INFO_TITLE'), Text);
end;

procedure TPopup.Draw;
const
  W = 920;
  LINE_H = 46;
  BUTTON_H = 76;
var
  X, Y, H: single;
begin
  BeginUI;
  Renderer.DepthTest := false;
  Box(0, 0, UIW, UIH, 0, Black, 0.6);
  // high enough for all lines
  H := 400 + Max(0, Paragraph(fText, 0, 0, W - 112, 34, LINE_H, wtLabel, White, 0) - 2) * LINE_H;
  X := (UIW - W) / 2;
  Y := (UIH - H) / 2;
  Box(X, Y, W, H, 36, Black);
  X := X + 56;
  TextMid(FitText(fTitle, W - 112, 56, wtBlack), X, Y + 84, 56, wtBlack, White);
  Paragraph(fText, X, Y + 162, W - 112, 34, LINE_H, wtLabel, White, 0.9);
  Y := Y + H - 50 - BUTTON_H;
  Box(X, Y, TextW('OK', 34, wtLabel) + 68, BUTTON_H, 20, White);
  TextMid('OK', X + 34, Y + BUTTON_H / 2, 34, wtLabel, Black);
  EndUI;
  Renderer.DepthTest := true;
end;

procedure TPopup.ParseInput(PressedKey: cardinal);
begin
  if PressedKey <> 0 then
    fVisible := false;
end;

procedure TPopup.ParseMouse(BtnDown: boolean);
begin
  if BtnDown then
    fVisible := false;
end;

end.

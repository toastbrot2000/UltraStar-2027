// Part of an unofficial fork of UltraStar Deluxe, written in December 2026 by
// Claude (Anthropic's AI) under the direction of the fork's owner, see docs/CHANGES.md.
// GPL-2.0-or-later, WITHOUT ANY WARRANTY, see LICENSE.

{* UltraStar Deluxe - Karaoke Game
 *
 * UltraStar Deluxe is the legal property of its developers, whose names
 * are too numerous to list here. Please refer to the COPYRIGHT
 * file distributed with this source distribution.
 *
 * This program is free software; you can redistribute it and/or
 * modify it under the terms of the GNU General Public License
 * as published by the Free Software Foundation; either version 2
 * of the License, or (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *}

unit UScreenKeys;

{*
 * All keys on one page.
 *}

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UMenu,
  USong,
  UUIScreen;

type
  TScreenKeys = class(TUIScreen)
    private
      fFrom: PMenu;
    protected
      procedure Paint; override;
      procedure Key(K: cardinal); override;
      procedure Say(var S: TSpoken); override;
      function BackSong: TSong; override;
      function WantsPreview: boolean; override;
    public
      constructor Create; override;
      procedure Open(From: PMenu); // call before FadeTo
  end;

// the list itself, also shown over a paused song
procedure DrawKeyList;
function KeyListText: UTF8String;

implementation

uses
  UAccessibility,
  sdl2,
  Math,
  UCanvas,
  UGraphic,
  UMusic;

type
  TLine = record
    Caps: string; // separated by blanks, UI_ and HUD_ words are translated
    Text: string;
  end;

const
  Songs_: array[0..11] of TLine = (
    (Caps: 'UI_CAP_ARROWS'; Text: 'UI_KEY_MOVE'),
    (Caps: 'UI_CAP_PAGE'; Text: 'UI_KEY_LETTER'),
    (Caps: 'Tab'; Text: 'UI_KEY_VIEW'),
    (Caps: 'R'; Text: 'UI_KEY_RANDOM'),
    (Caps: 'J'; Text: 'UI_KEY_SEARCH'),
    (Caps: 'P'; Text: 'UI_KEY_LIST'),
    (Caps: 'D'; Text: 'UI_KEY_MEDLEY'),
    (Caps: 'F'; Text: 'UI_KEY_MEDLEY_ADD'),
    (Caps: 'O'; Text: 'UI_KEY_SORT'),
    (Caps: 'H'; Text: 'UI_ALL_SCORES'),
    (Caps: 'F5'; Text: 'UI_RELOAD'),
    (Caps: 'M'; Text: 'UI_MORE'));
  Sing: array[0..5] of TLine = (
    (Caps: 'S'; Text: 'HUD_SKIP'),
    (Caps: 'P UI_CAP_SPACE'; Text: 'UI_KEY_PAUSE'),
    (Caps: 'R'; Text: 'HUD_RESTART'),
    (Caps: 'HUD_CTRL UI_CAP_SIDE'; Text: 'UI_KEY_JUMP'),
    (Caps: 'V'; Text: 'UI_KEY_BACK'),
    (Caps: 'K'; Text: 'HUD_SHOW_VOCALS'));
  Who: array[0..3] of TLine = (
    (Caps: 'C'; Text: 'UI_CHANGE'),
    (Caps: 'S'; Text: 'UI_ALONE'),
    (Caps: 'D'; Text: 'UI_KEY_PARTS'),
    (Caps: 'E'; Text: 'UI_EDIT_PLAYER'));
  After: array[0..2] of TLine = (
    (Caps: 'R'; Text: 'UI_REVIEW'),
    (Caps: 'A'; Text: 'UI_SING_AGAIN'),
    (Caps: 'H'; Text: 'UI_ALL_SCORES'));
  Party_: array[0..3] of TLine = (
    (Caps: 'N'; Text: 'UI_PT_REDRAW'),
    (Caps: 'R'; Text: 'UI_KEY_DICE'),
    (Caps: 'A'; Text: 'UI_PT_AGAIN'),
    (Caps: 'P'; Text: 'UI_PT_PEOPLE'));
  Always: array[0..2] of TLine = (
    (Caps: 'F1'; Text: 'UI_KEY_HELP'),
    (Caps: 'F11'; Text: 'UI_KEY_FULL'),
    (Caps: 'UI_CAP_PRINT'; Text: 'UI_KEY_SHOT'));

constructor TScreenKeys.Create;
begin
  inherited;
  Back := bdRead;
end;

procedure TScreenKeys.Open(From: PMenu);
begin
  fFrom := From;
end;

function TScreenKeys.BackSong: TSong;
begin
  Result := Preview.Song;
end;

function TScreenKeys.WantsPreview: boolean;
begin
  Result := true;
end;

procedure TScreenKeys.Key(K: cardinal);
begin
  case K of
    SDLK_ESCAPE, SDLK_BACKSPACE, SDLK_RETURN, SDLK_F1, SDLK_TAB:
      FadeTo(fFrom, SoundLib.Back);
  end;
end;

procedure DrawKeyList;
var
  X, Y, ColW, Full: single;

  procedure Section(const Title: string; const Lines: array of TLine);
  var
    I, P: integer;
    Cap, Rest: string;
    CX, CapsW: single;
    Pass: integer;
  begin
    TextMid(Tr(Title), X, Y, 34, wtBold, White);
    Y := Y + 52;
    // the words of a section stand below each other
    CapsW := 0;
    for Pass := 0 to 1 do
      for I := 0 to High(Lines) do
      begin
        CX := X;
        Rest := Lines[I].Caps;
        repeat
          P := Pos(' ', Rest + ' ');
          Cap := Copy(Rest, 1, P - 1);
          Rest := Copy(Rest, P + 1, MaxInt);
          if Pos('_', Cap) > 0 then
            Cap := Tr(Cap);
          if Pass = 0 then
            CX := CX + Max(48, TextW(Cap, 24, wtBold) + 26) + 8
          else
            CX := CX + KeyCap(Cap, CX, Y) + 8;
        until Rest = '';
        if Pass = 0 then
          CapsW := Max(CapsW, CX - X)
        else
        begin
          CX := X + Min(CapsW, 300) + 10;
          TextMid(FitText(Tr(Lines[I].Text), X + ColW - CX, 28, wtLabel), CX, Y, 28, wtLabel, White);
          Y := Y + 55;
        end;
      end;
    Y := Y + 24;
  end;

begin
  // the middle one has the widest keys
  Full := UIW - 2 * UIEdge - 100;
  ColW := Full * 0.33;
  X := UIEdge;
  Y := 212;
  Section('UI_KEYS_SONGS', Songs_);
  X := X + ColW + 50;
  Y := 212;
  ColW := Full * 0.37;
  Section('UI_KEYS_SING', Sing);
  Section('UI_PARTY', Party_);
  X := X + ColW + 50;
  Y := 212;
  Section('UI_KEYS_WHO', Who);
  Section('UI_KEYS_AFTER', After);
  Section('UI_KEYS_ALWAYS', Always);
end;

// the same list in words
function KeyListText: UTF8String;

  procedure Section(const Title: string; const Lines: array of TLine);
  var
    I, P: integer;
    Cap, Rest: string;
    Text, Caps: UTF8String;
  begin
    AccAppend(Result, Tr(Title) + ':');
    for I := 0 to High(Lines) do
    begin
      Caps := '';
      Rest := Lines[I].Caps;
      repeat
        P := Pos(' ', Rest + ' ');
        Cap := Copy(Rest, 1, P - 1);
        Rest := Copy(Rest, P + 1, MaxInt);
        if Cap = 'UI_CAP_SIDE' then
          Cap := 'UI_CAP_ARROWS'; // the symbols are not read well
        if Pos('_', Cap) > 0 then
          Cap := Tr(Cap);
        AccAppend(Caps, Cap, ' ');
      until Rest = '';
      Text := Caps + ': ' + Tr(Lines[I].Text);
      AccAppend(Result, Text);
    end;
  end;

begin
  Result := '';
  Section('UI_KEYS_SONGS', Songs_);
  Section('UI_KEYS_WHO', Who);
  Section('UI_KEYS_SING', Sing);
  Section('UI_KEYS_AFTER', After);
  Section('UI_PARTY', Party_);
  Section('UI_KEYS_ALWAYS', Always);
end;

procedure TScreenKeys.Say(var S: TSpoken);
begin
  S.Focus := KeyListText;
end;

procedure TScreenKeys.Paint;
begin
  Headline(Tr('HUD_KEYS'));
  DrawKeyList;
  Hint('Esc', Tr('UI_BACK'), SDLK_ESCAPE);
  DrawHints;
end;

end.

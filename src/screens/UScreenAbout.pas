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

unit UScreenAbout;

{*
 * Who made this, and under which license. Opens from the settings.
 *}

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UMenu,
  UUIScreen;

type
  TScreenAbout = class(TUIScreen)
    protected
      procedure Paint; override;
      procedure Key(K: cardinal); override;
      procedure Say(var S: TSpoken); override;
    public
      constructor Create; override;
  end;

implementation

uses
  UAccessibility,
  sdl2,
  UCanvas,
  UConfig,
  UGraphic,
  UMusic;

const
  TEAM = 'Alexanders, blindy, brunzel, canni, hennymcc, jaybinks, krueger, mezzox, mischi, mog, whiteshark, s09bQ5, basisbit, ' +
    'barbeque-squared, RattleSN4K3, dgruss, DeinAlptraum, daniel-j, complexlogic, bohning, HermannDppes, TheNailDev, ePirat, ' +
    'brianch, memcopy, kamischi, rhaamo, TheNotary, GaryCXJk, shazzzzam, jose1711, mrtnmtth, sleumas2000, tobijdc, pkerling, ' +
    'mkinoo, ricardosdl, jmfergeau, PonPonTheDreambunny, sarrchri, j-lag, hoehermann, finn-wa, Goostav5, letscodehu, raulmt, ' +
    'luto, douardda, marcszy91, seigneurfuo, DoubleDee73, mobacon, Bronkoknorb, Travisrowe, qamil95, taligentx, samcarton';

constructor TScreenAbout.Create;
begin
  inherited;
  Back := bdRead;
end;

procedure TScreenAbout.Key(K: cardinal);
begin
  if (K = SDLK_ESCAPE) or (K = SDLK_BACKSPACE) or (K = SDLK_RETURN) then
    FadeTo(@ScreenSettings, SoundLib.Back);
end;

procedure TScreenAbout.Say(var S: TSpoken);
begin
  S.Focus := Tr('UI_ABOUT_1');
  AccAppend(S.Focus, Tr('UI_ABOUT_2'));
  S.More := Tr('UI_ABOUT_TEAM') + ': ' + TEAM;
end;

procedure TScreenAbout.Paint;
const
  W = 1500;
begin
  Headline('UltraStar 2027');
  Paragraph(Tr('UI_ABOUT_1'), UIEdge, 240, W, 34, 48, wtLabel, White);
  TextMid(Tr('UI_ABOUT_TEAM'), UIEdge, 430, 40, wtBold, White);
  Paragraph(TEAM, UIEdge, 490, W, 28, 40, wtLabel, White, 0.85);
  Paragraph(Tr('UI_ABOUT_2'), UIEdge, 760, W, 28, 40, wtLabel, White, 0.85);
  Hint('Esc', Tr('UI_BACK'), SDLK_ESCAPE);
  DrawHints;
end;

end.

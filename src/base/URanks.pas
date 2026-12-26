// Part of an unofficial fork of UltraStar Deluxe, written in December 2026 by
// Claude (Anthropic's AI) under the direction of the fork's owner, see docs/CHANGES.md.
// GPL-2.0-or-later, WITHOUT ANY WARRANTY, see LICENSE.

unit URanks;

{*
 * The rank after a song: eight steps from "Brave soul" to "Legend", each with
 * a small star of its own size and a short sound that gets brighter.
 *
 * The names are in the language files (SING_SCORE_1 .. SING_SCORE_8), the only
 * place to change them. The limits are those of the original game, so a score
 * means the same rank as before.
 *}

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

const
  RANKS = 8;
  // the points from which a rank begins, rank 1 from 1 point
  RANK_FROM: array[2..RANKS] of integer = (2010, 4010, 5010, 6010, 7510, 8510, 9010);

function RankOf(Points: integer): integer; // 1..RANKS, 0 = no points
function RankName(Rank: integer): UTF8String;
procedure PlayRank(Rank: integer);   // quieter than the other sounds
procedure FreeRankSounds;

implementation

uses
  Math,
  SysUtils,
  UIni,
  ULanguage,
  UMusic,
  UPathUtils;

var
  Sounds: array[1..RANKS] of TSoundEffect;

function RankOf(Points: integer): integer;
var
  I: integer;
begin
  if Points <= 0 then
    Exit(0);
  Result := 1;
  for I := Low(RANK_FROM) to High(RANK_FROM) do
    if Points >= RANK_FROM[I] then
      Result := I;
end;

function RankName(Rank: integer): UTF8String;
begin
  Result := Language.Translate('SING_SCORE_' + IntToStr(EnsureRange(Rank, 1, RANKS)));
end;

procedure PlayRank(Rank: integer);
begin
  if (Rank < 1) or (Rank > RANKS) then
    Exit;
  try
    if Sounds[Rank] = nil then
      Sounds[Rank] := TSoundEffect.Create(SoundPath.Append('rank' + IntToStr(Rank) + '.wav'));
    // the files are already soft; a little below the other sounds on top
    Sounds[Rank].Volume := EnsureRange(Ini.SfxVolume / 100, 0, 1) * 0.8;
    Sounds[Rank].Play;
  except
    // no sound is no reason to stop
  end;
end;

procedure FreeRankSounds;
var
  I: integer;
begin
  for I := 1 to RANKS do
    FreeAndNil(Sounds[I]);
end;

end.

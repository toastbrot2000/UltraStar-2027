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

unit USinging;

{*
 * What the next song is sung as. The song selection, the party and the page
 * for the second screen set it, the singing screen reads it.
 *}

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  USong;

type
  TSinging = record
    Medley: boolean;    // the songs in PlaylistMedley, only a part of each
    SwapParts: boolean; // in a duet the first singer gets the second part
    RapIsFree: boolean; // rap without points, the song does not count
  end;

var
  Singing: TSinging;

// The part for a medley comes from the file, or it is worked out here.
function HasMedleyPart(SongIndex: integer): boolean;

implementation

uses
  UNote,
  USongs;

function HasMedleyPart(SongIndex: integer): boolean;
var
  Song, Before: TSong;
begin
  Result := false;
  if (SongIndex < 0) or (SongIndex > High(CatSongs.Song)) then
    Exit;

  Song := CatSongs.Song[SongIndex];
  if (Song.Medley.Source < msCalculated) and Song.CalcMedley then
  begin
    Before := CurrentSong;
    try
      Song.Analyse(false, false, false, false, 0, true);
    finally
      CurrentSong := Before;
    end;
  end;
  Result := Song.Medley.Source >= msCalculated;
end;

end.

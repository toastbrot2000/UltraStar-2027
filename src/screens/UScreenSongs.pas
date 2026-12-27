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

unit UScreenSongs;

{*
 * Choose a song: a grid of covers in views (all, playlists, genres ...), with
 * search, a menu and playlists that are edited in place.
 *}

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UMenu,
  UPlaylist,
  USong,
  UJoystick,
  UUIScreen,
  UUnicodeUtils;

type
  TView = (vwAll, vwPlaylists, vwGenres, vwDecades, vwLanguages, vwMostSung, vwNeverSung, vwDuets);
  TSortBy = (sbArtist, sbTitle, sbNewest, sbOldest, sbEdition, sbFolder);
  TPanelKind = (pkNone, pkMore, pkLists, pkName);
  TMoreItem = (miSort, miRandomMedley, miAddMedley, miStartMedley, miThisMedley, miRap, miOrder, miRename,
    miDelete, miScores, miReload, miKeys, miMenu);

  TGroup = record
    Name, Key: UTF8String;
    Count: integer;
  end;

  TIntArray = array of integer;

  // for the second screen
  TSongGroup = record
    Name: UTF8String;
    Songs: TIntArray; // places in CatSongs.Song
  end;
  TSongGroups = array of TSongGroup;

  TScreenSongs = class(TUIScreen)
    private
      fView: TView;
      fGroups: array of TGroup;
      fGroup: integer;
      fOnGroups: boolean;       // the keys move through the groups
      fList: TIntArray;         // songs on screen, places in CatSongs.Song
      fPos: integer;
      fSort: TSortBy;
      fScroll, fGroupScroll: single;
      fGrow: single;            // 0..1 while the cover below the focus grows
      fGrowOf: TSong;
      fLetter: UTF8String;
      fLetterSince: cardinal;
      fFinding: boolean;        // search
      fWord: UTF8String;
      fBeforeFind: TSong;
      fPanel: TPanelKind;
      fPanelSel: integer;
      fMore: array of TMoreItem;
      fName: UTF8String;        // name of a playlist
      fRenaming: boolean;
      fMedley: TIntArray;       // own medley
      fNote: UTF8String;        // short message at the bottom
      fNoteSince: cardinal;
      fKept: UTF8String;        // selected song while the songs are read again
      function Cols: integer;
      function CoverSize: single;
      function HasGroups: boolean;
      function Song(I: integer): TSong;
      function Current: TSong;
      function InGroup(S: TSong; Index: integer; const Key: UTF8String): boolean;
      function SortKey(S: TSong): UTF8String;
      function FirstLetter(S: TSong): UTF8String;
      procedure BuildGroups;
      procedure FillList;
      procedure BuildList(Keep: TSong);
      procedure SelectionChanged;
      procedure SetView(View: TView);
      procedure SetGroup(I: integer);
      procedure Locate(S: TSong);
      procedure Note(const S: UTF8String);
      procedure Move(DX, DY: integer);
      procedure JumpLetter(Dir: integer);
      procedure JumpTo(const Letter: UTF8String);
      procedure RandomSong(Everywhere: boolean);
      procedure SingIt;
      procedure StartMedley(Wanted: TIntArray; MaxCount: integer);
      procedure RandomMedley;
      procedure ThisMedley;
      procedure AddMedley;
      procedure OpenScores;
      procedure ChangeSort(Dir: integer);
      procedure ToggleRap;
      procedure OpenFind;
      procedure CloseFind;
      procedure OpenMore;
      procedure RunMore;
      function MoreText(Item: TMoreItem): UTF8String;
      procedure OpenLists;
      procedure RunLists;
      procedure NoteSaved; // says so when a playlist could not be written
      procedure OpenName(const Name: UTF8String; Renaming: boolean);
      procedure RunName;
      procedure KeyPanel(K: cardinal);
      procedure KeyFind(K: cardinal);
      procedure DrawTabs;
      procedure DrawGroups;
      procedure DrawTitle;
      procedure DrawGrid;
      procedure DrawPanel;
      procedure DrawEmpty;
    protected
      procedure Paint; override;
      procedure Key(K: cardinal); override;
      procedure Typed(Ch: UCS4Char); override;
      procedure Clicked(ID: integer); override;
      procedure Hovered(ID: integer); override;
      procedure Wheel(Dir: integer); override;
      procedure Answered(Tag: integer); override;
      procedure Say(var S: TSpoken); override;
      function BackSong: TSong; override;
      function WantsPreview: boolean; override;
    public
      constructor Create; override;
      procedure OnShow; override;
      procedure OnHide; override;
      procedure OnShowFinish; override;
      procedure BeforeReload; // the songs are about to be freed
      procedure AfterReload;
      procedure Show(S: TSong); // selects a song
      function GroupsOf(View: TView): TSongGroups;
  end;

function ViewName(View: TView): UTF8String;

implementation

uses
  UAccessibility,
  USetups,
  sdl2,
  Classes,
  Math,
  StrUtils,
  SysUtils,
  UCanvas,
  UCommon,
  UDisplay,
  UGraphic,
  UIni,
  UMusic,
  UNote,
  UPath,
  UPathUtils,
  UProfiles,
  USongArt,
  USinging,
  USongs;

const
  GRID_TOP = 458;
  GAP = 22;
  ID_TAB = 100;
  ID_GROUP = 300;
  ID_ROW = 600;
  ID_SONG = 1000;
  ASK_DELETE = 1;
  MAX_NAME = 40;
  ViewNames: array[TView] of string = ('UI_VIEW_ALL', 'UI_VIEW_LISTS', 'UI_VIEW_GENRES', 'UI_VIEW_DECADES',
    'UI_VIEW_LANGUAGES', 'UI_VIEW_MOST', 'UI_VIEW_NEVER', 'UI_VIEW_DUETS');
  SortNames: array[TSortBy] of string = ('UI_SORT_ARTIST', 'UI_SORT_TITLE', 'UI_SORT_NEWEST', 'UI_SORT_OLDEST',
    'UI_SORT_EDITION', 'UI_SORT_FOLDER');
  SortIni: array[TSortBy] of TSortingType = (sArtist, sTitle, sYearReversed, sYear, sEdition, sFolder);

  // The files use dozens of spellings, they are put into a few families. The
  // words are separated by |.
  Families: array[0..10] of array[0..1] of string = (
    ('CHRISTMAS', 'christmas|weihnacht|xmas'),
    ('MUSICAL', 'soundtrack|musical|disney|film'),
    ('HIPHOP', 'hip hop|hip-hop|hiphop|rap'),
    ('METAL', 'metal'),
    ('PUNK', 'punk'),
    ('SOUL', 'r&b|soul|funk|motown|blues'),
    ('ELECTRONIC', 'synth|electro|dance|house|disco|techno|edm'),
    ('SCHLAGER', 'schlager|volks|ndw|neue deutsche'),
    ('FOLK', 'folk|country'),
    ('ROCK', 'rock|grunge|alternative|indie'),
    ('POP', 'pop'));
  NO_KEY = #1; // songs without year, language or known genre, always last

function HasWord(const Text, Words: string): boolean;
var
  Rest: string;
  P: integer;
begin
  Rest := Words + '|';
  repeat
    P := Pos('|', Rest);
    if Pos(Copy(Rest, 1, P - 1), Text) > 0 then
      Exit(true);
    Delete(Rest, 1, P);
  until Rest = '';
  Result := false;
end;

// a song can be in two families
function GenresOf(S: TSong): UTF8String;
var
  I, N: integer;
  Text: string;
begin
  Result := '|';
  N := 0;
  Text := LowerCase(S.Genre);
  for I := 0 to High(Families) do
    if (N < 2) and HasWord(Text, Families[I][1]) then
    begin
      Result := Result + Families[I][0] + '|';
      Inc(N);
    end;
  if N = 0 then
    Result := '|' + NO_KEY + '|';
end;

function DecadeOf(S: TSong): UTF8String;
begin
  Result := NO_KEY;
  if S.Year > 0 then
    Result := IntToStr(S.Year div 10 * 10);
end;

function LanguageOf(S: TSong): UTF8String;
var
  P: integer;
begin
  Result := S.Language;
  P := Pos(',', Result);
  if P > 0 then
    Result := Copy(Result, 1, P - 1);
  Result := Trim(Result);
  if (Result = '') or SameText(Result, 'Unknown') then
    Result := NO_KEY;
end;

function ViewName(View: TView): UTF8String;
begin
  Result := Tr(ViewNames[View]);
end;

constructor TScreenSongs.Create;
var
  S: TSortBy;
begin
  inherited;
  Back := bdBrowse;
  fSort := sbArtist;
  for S := Low(TSortBy) to High(TSortBy) do
    if Ord(SortIni[S]) = Ini.Sorting then
      fSort := S;
end;

// ---------------------------------------------------------------- lists

function TScreenSongs.Cols: integer;
begin
  Result := Max(1, Round((UIW - 2 * UIEdge + GAP) / 174));
end;

function TScreenSongs.CoverSize: single;
begin
  Result := (UIW - 2 * UIEdge - (Cols - 1) * GAP) / Cols;
end;

function TScreenSongs.HasGroups: boolean;
begin
  Result := not fFinding and (fView in [vwPlaylists, vwGenres, vwDecades, vwLanguages]) and (Length(fGroups) > 0);
end;

function TScreenSongs.Song(I: integer): TSong;
begin
  Result := nil;
  if (I >= 0) and (I <= High(fList)) and (fList[I] <= High(CatSongs.Song)) then
    Result := CatSongs.Song[fList[I]];
end;

function TScreenSongs.Current: TSong;
begin
  Result := Song(fPos);
end;

function TScreenSongs.SortKey(S: TSong): UTF8String;
begin
  Result := S.ArtistASCII + #1 + S.TitleASCII;
  case fSort of
    sbTitle: Result := S.TitleASCII + #1 + S.ArtistASCII;
    sbNewest: Result := Format('%.5d', [99999 - Max(0, S.Year)]) + Result;
    sbOldest:
      if S.Year <= 0 then
        Result := '99999' + Result
      else
        Result := Format('%.5d', [S.Year]) + Result;
    sbEdition: Result := LowerCase(S.Edition) + #1 + Result;
    sbFolder: Result := LowerCase(S.Folder) + #1 + Result;
  end;
  if fView = vwMostSung then
    if Assigned(Profiles.StatOf(S)) then
      Result := Format('%.7d', [9999999 - Profiles.StatOf(S).Times]) + Result;
end;

// what Page Up and Down jump through
function TScreenSongs.FirstLetter(S: TSong): UTF8String;
var
  Text: UTF8String;
begin
  case fSort of
    sbTitle: Text := S.TitleASCII;
    sbNewest, sbOldest:
      begin
        if S.Year <= 0 then
          Exit('?');
        Exit(IntToStr(S.Year));
      end;
    sbEdition: Text := S.Edition;
    sbFolder: Text := S.Folder;
  else
    Text := S.ArtistASCII;
  end;
  Text := UpperCase(Trim(Text));
  Result := '#';
  if (Text <> '') and (Text[1] in ['A'..'Z']) then
    Result := Text[1];
end;

function TScreenSongs.InGroup(S: TSong; Index: integer; const Key: UTF8String): boolean;
begin
  case fView of
    vwGenres: Result := Pos('|' + Key + '|', GenresOf(S)) > 0;
    vwDecades: Result := DecadeOf(S) = Key;
    vwLanguages: Result := LanguageOf(S) = Key;
    vwMostSung: Result := Profiles.StatOf(S) <> nil;
    vwNeverSung: Result := Profiles.StatOf(S) = nil;
    vwDuets: Result := S.isDuet;
  else
    Result := true;
  end;
end;

procedure TScreenSongs.BuildGroups;
var
  I, K: integer;
  Keys: TStringList;
  Text: UTF8String;
  G: TGroup;

  procedure Count(const Key: UTF8String);
  var
    N: integer;
  begin
    N := Keys.IndexOf(Key);
    if N < 0 then
      N := Keys.Add(Key);
    Keys.Objects[N] := TObject(PtrInt(Keys.Objects[N]) + 1);
  end;

  function Before(const A, B: TGroup): boolean;
  begin
    if (A.Key = NO_KEY) <> (B.Key = NO_KEY) then
      Exit(B.Key = NO_KEY);
    if fView = vwDecades then
      Result := A.Key > B.Key
    else
      Result := A.Count > B.Count;
  end;

begin
  SetLength(fGroups, 0);
  if fView = vwPlaylists then
  begin
    SetLength(fGroups, Length(PlaylistMan.Playlists));
    for I := 0 to High(fGroups) do
    begin
      fGroups[I].Name := PlaylistMan.Playlists[I].Name;
      fGroups[I].Key := '';
      fGroups[I].Count := 0;
      for K := 0 to High(PlaylistMan.Playlists[I].Items) do
        if PlaylistMan.Playlists[I].Items[K].SongID >= 0 then
          Inc(fGroups[I].Count);
    end;
    Exit;
  end;
  if not (fView in [vwGenres, vwDecades, vwLanguages]) then
    Exit;

  Keys := TStringList.Create;
  try
    Keys.CaseSensitive := true;
    for I := 0 to High(CatSongs.Song) do
        case fView of
          vwDecades: Count(DecadeOf(CatSongs.Song[I]));
          vwLanguages: Count(LanguageOf(CatSongs.Song[I]));
          vwGenres:
            begin
              Text := GenresOf(CatSongs.Song[I]);
              Delete(Text, 1, 1);
              while Text <> '' do
              begin
                K := Pos('|', Text);
                Count(Copy(Text, 1, K - 1));
                Delete(Text, 1, K);
              end;
            end;
        end;
    for I := 0 to Keys.Count - 1 do
    begin
      G.Key := Keys[I];
      G.Count := PtrInt(Keys.Objects[I]);
      if G.Key = NO_KEY then
      begin
        case fView of
          vwGenres: G.Name := Tr('UI_OTHER');
          vwDecades: G.Name := Tr('UI_NO_YEAR');
        else
          G.Name := Tr('UI_UNKNOWN');
        end;
      end
      else if fView = vwGenres then
        G.Name := Tr('UI_GENRE_' + G.Key)
      else if fView = vwDecades then
        G.Name := Format(Tr('UI_DECADE'), [G.Key])
      else
        G.Name := G.Key;
      SetLength(fGroups, Length(fGroups) + 1);
      K := High(fGroups);
      while (K > 0) and Before(G, fGroups[K - 1]) do
      begin
        fGroups[K] := fGroups[K - 1];
        Dec(K);
      end;
      fGroups[K] := G;
    end;
  finally
    Keys.Free;
  end;
end;

procedure TScreenSongs.FillList;
var
  I, K: integer;
  Sorted: TStringList;
  Words: TStringList;
  Text: UTF8String;
  Fits, Fixed: boolean;
  Items: APlaylistItem;
begin
  SetLength(fList, 0);
  if fFinding then
  begin
    Words := TStringList.Create;
    Sorted := TStringList.Create;
    try
      Words.StrictDelimiter := true;
      Words.Delimiter := ' ';
      Words.QuoteChar := #0;
      Words.DelimitedText := LowerCase(TransliterateToASCII(Trim(fWord)));
      if Trim(fWord) <> '' then
        for I := 0 to High(CatSongs.Song) do
          begin
            with CatSongs.Song[I] do
              Text := TitleASCII + ' ' + ArtistASCII + ' ' + IntToStr(Year) + ' ' + EditionASCII + ' ' + LanguageASCII + ' ' + GenreASCII;
            Fits := true;
            for K := 0 to Words.Count - 1 do
              Fits := Fits and ((Words[K] = '') or (Pos(Words[K], Text) > 0));
            if Fits then
            begin
              // hits in title and artist come before hits in genre or edition
              Text := CatSongs.Song[I].TitleASCII + ' ' + CatSongs.Song[I].ArtistASCII + ' ' + IntToStr(CatSongs.Song[I].Year);
              for K := 0 to Words.Count - 1 do
                Fits := Fits and ((Words[K] = '') or (Pos(Words[K], Text) > 0));
              Sorted.AddObject(IfThen(Fits, '0', '1') + CatSongs.Song[I].ArtistASCII + #1 + CatSongs.Song[I].TitleASCII, TObject(PtrInt(I)));
            end;
          end;
      Sorted.UseLocale := false;
      Sorted.Sort;
      SetLength(fList, Sorted.Count);
      for I := 0 to Sorted.Count - 1 do
        fList[I] := PtrInt(Sorted.Objects[I]);
    finally
      Words.Free;
      Sorted.Free;
    end;
  end
  else
  begin
    fGroup := EnsureRange(fGroup, 0, Max(0, High(fGroups)));
    Fixed := false;
    Sorted := TStringList.Create;
    try
      Sorted.UseLocale := false;
      if fView = vwPlaylists then
      begin
        if fGroup <= High(fGroups) then
        begin
          Fixed := PlaylistMan.Playlists[fGroup].FixedOrder;
          Items := PlaylistMan.Playlists[fGroup].Items;
          for I := 0 to High(Items) do
            if (Items[I].SongID >= 0) and (Items[I].SongID <= High(CatSongs.Song)) then
              Sorted.AddObject(SortKey(CatSongs.Song[Items[I].SongID]), TObject(PtrInt(Items[I].SongID)));
        end;
      end
      else
      begin
        Text := '';
        if fGroup <= High(fGroups) then
          Text := fGroups[fGroup].Key;
        for I := 0 to High(CatSongs.Song) do
          if InGroup(CatSongs.Song[I], fGroup, Text) then
            Sorted.AddObject(SortKey(CatSongs.Song[I]), TObject(PtrInt(I)));
      end;
      if not Fixed then
        Sorted.Sort;
      SetLength(fList, Sorted.Count);
      for I := 0 to Sorted.Count - 1 do
        fList[I] := PtrInt(Sorted.Objects[I]);
    finally
      Sorted.Free;
    end;
  end;

end;

// fills fList and keeps the given song selected if it is still there
procedure TScreenSongs.BuildList(Keep: TSong);
var
  I: integer;
begin
  FillList;
  fPos := EnsureRange(fPos, 0, Max(0, High(fList)));
  if Assigned(Keep) then
    for I := 0 to High(fList) do
      if CatSongs.Song[fList[I]] = Keep then
      begin
        fPos := I;
        Break;
      end;
  SelectionChanged;
end;

procedure TScreenSongs.SelectionChanged;
begin
  if Current = nil then
  begin
    if fFinding then
      Exit; // the last song plays on while somebody types
    Preview.Stop;
    Exit;
  end;
  if Preview.Song <> Current then
    Singing.RapIsFree := false;
  CatSongs.Selected := fList[fPos];
  Preview.Choose(Current);
end;

procedure TScreenSongs.SetView(View: TView);
begin
  fView := View;
  fGroup := 0;
  fPos := 0;
  fOnGroups := false;
  fGroupScroll := 0;
  fScroll := 0;
  BuildGroups;
  BuildList(nil);
end;

procedure TScreenSongs.SetGroup(I: integer);
begin
  fGroup := I;
  fPos := 0;
  fScroll := 0;
  BuildList(nil);
end;

// what a view would show, the screen itself stays as it is
function TScreenSongs.GroupsOf(View: TView): TSongGroups;
var
  OldView: TView;
  OldGroups: array of TGroup;
  OldGroup, I: integer;
  OldList: TIntArray;
  OldFinding: boolean;
begin
  Result := nil;
  OldView := fView;
  OldGroups := nil;
  SetLength(OldGroups, Length(fGroups));
  for I := 0 to High(fGroups) do
    OldGroups[I] := fGroups[I];
  OldGroup := fGroup;
  OldList := fList;
  OldFinding := fFinding;
  fList := nil;
  fFinding := false;
  fView := View;
  try
    BuildGroups;
    SetLength(Result, Length(fGroups));
    for I := 0 to High(fGroups) do
    begin
      fGroup := I;
      FillList;
      Result[I].Name := fGroups[I].Name;
      Result[I].Songs := fList;
      fList := nil;
    end;
  finally
    fView := OldView;
    SetLength(fGroups, Length(OldGroups));
    for I := 0 to High(OldGroups) do
      fGroups[I] := OldGroups[I];
    fGroup := OldGroup;
    fList := OldList;
    fFinding := OldFinding;
  end;
end;

// selects a song; leaves the view if the song is not in it
procedure TScreenSongs.Locate(S: TSong);
begin
  BuildGroups;
  BuildList(S);
  if Assigned(S) and (Current <> S) then
  begin
    SetView(vwAll);
    BuildList(S);
  end;
  fScroll := Max(0, fPos div Cols - 1);
end;

procedure TScreenSongs.Show(S: TSong);
begin
  fFinding := false;
  Typing := false;
  Back := bdBrowse;
  Locate(S);
end;

procedure TScreenSongs.Note(const S: UTF8String);
begin
  fNote := S;
  fNoteSince := SDL_GetTicks;
end;

// ---------------------------------------------------------------- appearing

function TScreenSongs.BackSong: TSong;
begin
  Result := Current;
  if Result = nil then
    Result := Preview.Song;
end;

function TScreenSongs.WantsPreview: boolean;
begin
  Result := true;
end;

procedure TScreenSongs.OnShow;
var
  FromPlayers: boolean;
  S, FromMenu: TSong;
begin
  // the main menu shows a song, "Sing" leads to it
  FromMenu := nil;
  if Display.CurrentScreen = @ScreenMain then
    FromMenu := Preview.Song;
  inherited;
  FromPlayers := (Display.CurrentScreen = @ScreenPlayers) or (Display.CurrentScreen = @ScreenKeys) or
    (Display.CurrentScreen = @ScreenHighScores);

  if Singing.Medley and not FromPlayers then
    SetLength(fMedley, 0);
  Singing.Medley := false;
  Singing.SwapParts := false;
  fPanel := pkNone;
  fOnGroups := false;

  S := nil;
  if (CatSongs.Selected >= 0) and (CatSongs.Selected <= High(CatSongs.Song)) then
    S := CatSongs.Song[CatSongs.Selected];
  if Assigned(FromMenu) then
  begin
    Show(FromMenu);
    Exit;
  end;
  if fFinding and FromPlayers then
  begin
    BuildList(S);
    Exit;
  end;
  // the first time every evening starts with another song
  if (S = nil) or ((Length(fList) = 0) and (fKept = '')) then
  begin
    SetView(vwAll);
    if Length(fList) > 0 then
      S := Song(Random(Length(fList)));
  end;
  Show(S);
end;

procedure TScreenSongs.OnShowFinish;
begin
  inherited;
  Typing := fFinding;
  if Setups.IsNew and not Asking then
    Ask(Tr('UI_SYNC_NEW'), Format(Tr('UI_SYNC_NEW_INFO'), [Setups.Now.Sound]), Tr('UI_SYNC_GO'), ASK_SYNC);
end;

procedure TScreenSongs.OnHide;
begin
  inherited;
  fPanel := pkNone;
end;

function KeyOf(S: TSong): UTF8String;
begin
  Result := '';
  if Assigned(S) and Assigned(S.Path) and Assigned(S.FileName) then
    Result := S.Path.Append(S.FileName).ToUTF8;
end;

procedure TScreenSongs.BeforeReload;
begin
  fKept := KeyOf(Current);
  Preview.Stop;
  SetLength(fList, 0);
  SetLength(fMedley, 0);
end;

procedure TScreenSongs.AfterReload;
var
  I: integer;
begin
  CatSongs.Selected := -1;
  for I := 0 to High(CatSongs.Song) do
    if (CatSongs.Selected < 0) or (KeyOf(CatSongs.Song[I]) = fKept) then
      CatSongs.Selected := I;
end;

// ---------------------------------------------------------------- moving

procedure TScreenSongs.Move(DX, DY: integer);
var
  N, C: integer;
begin
  if fOnGroups then
  begin
    if DY > 0 then
      fOnGroups := false
    else if DX <> 0 then
      SetGroup((fGroup + DX + Length(fGroups)) mod Length(fGroups));
    Exit;
  end;
  C := Cols;
  if (DY < 0) and (fPos < C) then
  begin
    fOnGroups := HasGroups;
    Exit;
  end;
  if Length(fList) = 0 then
    Exit;
  N := fPos + DX + DY * C;
  if (DY > 0) and (N > High(fList)) then
  begin
    if fPos div C < High(fList) div C then
      N := High(fList)
    else
      Exit;
  end;
  fPos := (N + Length(fList)) mod Length(fList);
  SelectionChanged;
end;

procedure TScreenSongs.JumpLetter(Dir: integer);
var
  K: integer;
  L: UTF8String;
begin
  if Length(fList) = 0 then
    Exit;
  fOnGroups := false;
  // there is no alphabet in these lists
  if (fView = vwMostSung) or fFinding or ((fView = vwPlaylists) and PlaylistMan.Playlists[fGroup].FixedOrder) then
  begin
    fPos := EnsureRange(fPos + Dir * 3 * Cols, 0, High(fList));
    SelectionChanged;
    Exit;
  end;
  K := fPos;
  L := FirstLetter(Song(K));
  while (K >= 0) and (K <= High(fList)) and (FirstLetter(Song(K)) = L) do
    K := K + Dir;
  if K < 0 then
    K := High(fList)
  else if K > High(fList) then
    K := 0;
  L := FirstLetter(Song(K));
  if Dir < 0 then
    while (K > 0) and (FirstLetter(Song(K - 1)) = L) do
      Dec(K);
  fPos := K;
  fLetter := L;
  fLetterSince := SDL_GetTicks;
  SelectionChanged;
end;

procedure TScreenSongs.JumpTo(const Letter: UTF8String);
var
  I: integer;
begin
  for I := 0 to High(fList) do
    if FirstLetter(Song(I)) = Letter then
    begin
      fPos := I;
      fOnGroups := false;
      fLetter := Letter;
      fLetterSince := SDL_GetTicks;
      SelectionChanged;
      Exit;
    end;
end;

procedure TScreenSongs.RandomSong(Everywhere: boolean);
var
  N: integer;
begin
  if Everywhere and (fView <> vwAll) then
    SetView(vwAll);
  if Length(fList) < 2 then
    Exit;
  fOnGroups := false;
  repeat
    N := Random(Length(fList));
  until N <> fPos;
  fPos := N;
  SelectionChanged;
end;

// ---------------------------------------------------------------- actions

procedure TScreenSongs.SingIt;
begin
  if Current = nil then
    Exit;
  Typing := false;
  CatSongs.Selected := fList[fPos];
  ScreenPlayers.From := @ScreenSongs;
  ScreenPlayers.Open(false);
  FadeTo(@ScreenPlayers, SoundLib.Start);
end;

// takes the first songs that have a medley part
procedure TScreenSongs.StartMedley(Wanted: TIntArray; MaxCount: integer);
var
  I, N: integer;
begin
  SetLength(PlaylistMedley.Song, 0);
  N := 0;
  for I := 0 to High(Wanted) do
    if (N < MaxCount) and HasMedleyPart(Wanted[I]) then
    begin
      SetLength(PlaylistMedley.Song, N + 1);
      PlaylistMedley.Song[N] := Wanted[I];
      Inc(N);
    end;
  PlaylistMedley.NumMedleySongs := N;
  if N = 0 then
  begin
    Note(Tr('UI_NO_MEDLEY'));
    Exit;
  end;
  Singing.Medley := true;
  SingIt;
end;

procedure TScreenSongs.RandomMedley;
var
  Rest: TIntArray;
  I, K, T: integer;
begin
  Rest := Copy(fList, 0, Length(fList));
  for I := High(Rest) downto 1 do
  begin
    K := Random(I + 1);
    T := Rest[I];
    Rest[I] := Rest[K];
    Rest[K] := T;
  end;
  StartMedley(Rest, 5);
end;

// one song, only its medley part
procedure TScreenSongs.ThisMedley;
var
  One: TIntArray;
begin
  if Current = nil then
    Exit;
  SetLength(One, 1);
  One[0] := fList[fPos];
  StartMedley(One, 1);
end;

procedure TScreenSongs.AddMedley;
var
  I: integer;
begin
  if Current = nil then
    Exit;
  for I := 0 to High(fMedley) do
    if fMedley[I] = fList[fPos] then
    begin
      Note(Tr('UI_MEDLEY_HAS'));
      Exit;
    end;
  if not HasMedleyPart(fList[fPos]) then
  begin
    Note(Tr('UI_NO_MEDLEY'));
    Exit;
  end;
  SetLength(fMedley, Length(fMedley) + 1);
  fMedley[High(fMedley)] := fList[fPos];
  AudioPlayback.PlaySound(SoundLib.Option);
end;

procedure TScreenSongs.OpenScores;
begin
  if Current = nil then
    Exit;
  ScreenHighScores.Open(Current, @ScreenSongs);
  FadeTo(@ScreenHighScores, SoundLib.Start);
end;

procedure TScreenSongs.ChangeSort(Dir: integer);
var
  N: integer;
begin
  N := Ord(High(TSortBy)) + 1;
  fSort := TSortBy((Ord(fSort) + Dir + N) mod N);
  Ini.Sorting := Ord(SortIni[fSort]);
  Ini.SaveValue('Game', 'Sorting', ISorting[Ini.Sorting]);
  BuildList(Current);
end;

procedure TScreenSongs.ToggleRap;
begin
  if Assigned(Current) and Current.hasRap then
  begin
    Singing.RapIsFree := not Singing.RapIsFree;
    if fPanel = pkNone then
      Note(MoreText(miRap));
  end;
end;

procedure TScreenSongs.OpenFind;
begin
  fBeforeFind := Current;
  fFinding := true;
  fOnGroups := false;
  fWord := '';
  fPos := 0;
  fScroll := 0;
  Back := bdRead;
  Typing := true;
  BuildList(nil);
end;

procedure TScreenSongs.CloseFind;
begin
  Show(fBeforeFind);
end;

// ---------------------------------------------------------------- menu

procedure TScreenSongs.OpenMore;

  procedure Add(Item: TMoreItem);
  begin
    SetLength(fMore, Length(fMore) + 1);
    fMore[High(fMore)] := Item;
  end;

begin
  SetLength(fMore, 0);
  Add(miSort);
  if (fView = vwPlaylists) and (Length(fGroups) > 0) then
  begin
    Add(miOrder);
    Add(miRename);
    Add(miDelete);
  end;
  if Assigned(Current) then
  begin
    Add(miScores);
    if Length(fMedley) > 0 then
      Add(miStartMedley);
    Add(miRandomMedley);
    Add(miAddMedley);
    if Length(fMedley) = 0 then
      Add(miThisMedley);
    if Current.hasRap then
      Add(miRap);
  end;
  Add(miReload);
  Add(miKeys);
  Add(miMenu);
  fPanel := pkMore;
  fPanelSel := 0;
end;

function TScreenSongs.MoreText(Item: TMoreItem): UTF8String;
const
  Texts: array[TMoreItem] of string = ('UI_SORT', 'UI_KEY_MEDLEY', 'UI_KEY_MEDLEY_ADD', 'UI_MEDLEY_START', 'UI_MEDLEY_THIS', '',
    '', 'UI_LIST_RENAME', 'UI_LIST_DELETE', 'UI_HIGH_SCORES', 'UI_RELOAD', 'HUD_KEYS', 'UI_MAIN_MENU');
begin
  case Item of
    miRap:
      if Singing.RapIsFree then
        Result := Tr('UI_RAP_NO')
      else
        Result := Tr('UI_RAP_YES');
    miOrder:
      if PlaylistMan.Playlists[fGroup].FixedOrder then
        Result := Tr('UI_ORDER_OWN')
      else
        Result := Tr('UI_ORDER_SORTED');
    miStartMedley: Result := Format(Tr(Texts[Item]), [Length(fMedley)]);
  else
    Result := Tr(Texts[Item]);
  end;
end;

procedure TScreenSongs.RunMore;
var
  Item: TMoreItem;
begin
  Item := fMore[fPanelSel];
  // these stay open
  case Item of
    miSort:
      begin
        ChangeSort(1);
        Exit;
      end;
    miRap:
      begin
        ToggleRap;
        Exit;
      end;
    miOrder:
      begin
        with PlaylistMan.Playlists[fGroup] do
          FixedOrder := not FixedOrder;
        PlaylistMan.SavePlayList(fGroup);
        BuildList(Current);
        Exit;
      end;
  end;
  fPanel := pkNone;
  case Item of
    miRandomMedley: RandomMedley;
    miAddMedley: AddMedley;
    miStartMedley: StartMedley(fMedley, MaxInt);
    miThisMedley: ThisMedley;
    miRename: OpenName(fGroups[fGroup].Name, true);
    miDelete: Ask(Format(Tr('UI_LIST_DELETE_ASK'), [fGroups[fGroup].Name]), Tr('UI_LIST_DELETE_INFO'), Tr('UI_LIST_DELETE_YES'), ASK_DELETE);
    miScores: OpenScores;
    miReload: RequestSongReload;
    miKeys:
      begin
        ScreenKeys.Open(@ScreenSongs);
        FadeTo(@ScreenKeys, SoundLib.Start);
      end;
    miMenu: FadeTo(@ScreenMain, SoundLib.Back);
  end;
end;

procedure TScreenSongs.Answered(Tag: integer);
begin
  if Tag = ASK_SYNC then
  begin
    ScreenSync.Open(@ScreenSongs, true);
    FadeTo(@ScreenSync, SoundLib.Start);
    Exit;
  end;
  if fGroup > High(PlaylistMan.Playlists) then
    Exit;
  PlaylistMan.DelPlaylist(fGroup);
  fGroup := Max(0, fGroup - 1);
  BuildGroups;
  BuildList(nil);
end;

// ---------------------------------------------------------------- playlists

procedure TScreenSongs.OpenLists;
begin
  if Current = nil then
    Exit;
  fPanel := pkLists;
  fPanelSel := 0;
  if (fView = vwPlaylists) and not fFinding then
    fPanelSel := fGroup;
end;

procedure TScreenSongs.RunLists;
var
  Item: integer;
begin
  if fPanelSel > High(PlaylistMan.Playlists) then
  begin
    OpenName('', false);
    Exit;
  end;
  Item := PlaylistMan.GetIndexbySongID(fList[fPos], fPanelSel);
  if Item < 0 then
    PlaylistMan.AddItem(fList[fPos], fPanelSel)
  else
    PlaylistMan.RemoveItem(Item, fPanelSel);
  NoteSaved;
  AudioPlayback.PlaySound(SoundLib.Option);
  if fView = vwPlaylists then
    BuildGroups;
end;

procedure TScreenSongs.NoteSaved;
begin
  if PlaylistMan.SaveFailed then
    Note(Tr('ERROR_SAVE_FILE_FAILED'));
end;

procedure TScreenSongs.OpenName(const Name: UTF8String; Renaming: boolean);
begin
  fPanel := pkName;
  fName := Name;
  fRenaming := Renaming;
  Typing := true;
end;

procedure TScreenSongs.RunName;
var
  I: integer;
begin
  fName := Trim(fName);
  if fName = '' then
    Exit;
  for I := 0 to High(PlaylistMan.Playlists) do
    if SameText(PlaylistMan.Playlists[I].Name, fName) and not (fRenaming and (I = fGroup)) then
    begin
      Note(Tr('UI_LIST_EXISTS'));
      Exit;
    end;
  Typing := fFinding;
  if fRenaming then
  begin
    PlaylistMan.Playlists[fGroup].Name := fName;
    PlaylistMan.SavePlayList(fGroup);
    NoteSaved;
    fPanel := pkNone;
    BuildGroups;
    Exit;
  end;
  I := PlaylistMan.AddPlaylist(fName);
  if Assigned(Current) then
    PlaylistMan.AddItem(fList[fPos], I);
  NoteSaved;
  // the new one moved the others
  if fView = vwPlaylists then
  begin
    if (I <= fGroup) and (Length(fGroups) > 0) then
      Inc(fGroup);
    BuildGroups;
  end;
  fPanel := pkLists;
  fPanelSel := I;
end;

// ---------------------------------------------------------------- input

procedure TScreenSongs.Typed(Ch: UCS4Char);
begin
  if fPanel = pkName then
    AddLetter(fName, Ch, MAX_NAME)
  else if fFinding and (fPanel = pkNone) then
  begin
    AddLetter(fWord, Ch, MAX_NAME);
    fPos := 0;
    fScroll := 0;
    BuildList(nil);
  end;
end;

procedure TScreenSongs.KeyPanel(K: cardinal);
var
  N: integer;
begin
  if fPanel = pkName then
  begin
    case K of
      SDLK_RETURN: RunName;
      SDLK_BACKSPACE: RemoveLetter(fName);
      SDLK_ESCAPE:
        begin
          Typing := fFinding;
          fPanel := pkNone;
        end;
    end;
    Exit;
  end;
  if fPanel = pkMore then
    N := Length(fMore)
  else
    N := Length(PlaylistMan.Playlists) + 1;
  case K of
    SDLK_UP: fPanelSel := (fPanelSel + N - 1) mod N;
    SDLK_DOWN: fPanelSel := (fPanelSel + 1) mod N;
    SDLK_HOME: fPanelSel := 0;
    SDLK_END: fPanelSel := N - 1;
    SDLK_LEFT, SDLK_RIGHT:
      if fPanel = pkMore then
      begin
        if fMore[fPanelSel] = miSort then
          ChangeSort(IfThen(K = SDLK_LEFT, -1, 1))
        else if fMore[fPanelSel] in [miRap, miOrder] then
          RunMore;
      end;
    SDLK_RETURN:
      if fPanel = pkMore then
        RunMore
      else
        RunLists;
    SDLK_ESCAPE, SDLK_BACKSPACE, SDLK_M, SDLK_P:
      begin
        // a song that was taken out disappears only now
        if (fPanel = pkLists) and (fView = vwPlaylists) and not fFinding then
        begin
          BuildGroups;
          BuildList(Current);
        end;
        fPanel := pkNone;
      end;
  end;
end;

procedure TScreenSongs.KeyFind(K: cardinal);
begin
  case K of
    SDLK_LEFT: if fPos > 0 then Move(-1, 0);
    SDLK_RIGHT: if fPos < High(fList) then Move(1, 0);
    SDLK_UP: Move(0, -1);
    SDLK_DOWN: Move(0, 1);
    SDLK_PAGEUP: JumpLetter(-1);
    SDLK_PAGEDOWN: JumpLetter(1);
    SDLK_RETURN:
      if Length(fList) > 0 then
        SingIt;
    SDLK_ESCAPE: CloseFind;
    SDLK_BACKSPACE:
      if fWord = '' then
        CloseFind
      else
      begin
        RemoveLetter(fWord);
        fPos := 0;
        fScroll := 0;
        BuildList(nil);
      end;
  end;
end;

procedure TScreenSongs.Key(K: cardinal);
var
  N: integer;
begin
  if fPanel <> pkNone then
  begin
    KeyPanel(K);
    Exit;
  end;
  if fFinding then
  begin
    KeyFind(K);
    Exit;
  end;

  if ((SDL_GetModState and KMOD_ALT) <> 0) and (K >= SDLK_A) and (K <= SDLK_Z) then
  begin
    JumpTo(Chr(Ord('A') + K - SDLK_A));
    Exit;
  end;

  if Songs.SongList.Count = 0 then
  begin
    case K of
      SDLK_RETURN, SDLK_R, SDLK_F5: RequestSongReload;
      SDLK_ESCAPE, SDLK_BACKSPACE: FadeTo(@ScreenMain, SoundLib.Back);
    end;
    Exit;
  end;

  case K of
    SDLK_LEFT: Move(-1, 0);
    SDLK_RIGHT: Move(1, 0);
    SDLK_UP: Move(0, -1);
    SDLK_DOWN: Move(0, 1);
    SDLK_HOME: if Length(fList) > 0 then begin fPos := 0; SelectionChanged; end;
    SDLK_END: if Length(fList) > 0 then begin fPos := High(fList); SelectionChanged; end;
    SDLK_PAGEUP: JumpLetter(-1);
    SDLK_PAGEDOWN: JumpLetter(1);
    SDLK_TAB:
      begin
        N := Ord(High(TView)) + 1;
        if ShiftHeld then
          SetView(TView((Ord(fView) + N - 1) mod N))
        else
          SetView(TView((Ord(fView) + 1) mod N));
      end;
    SDLK_RETURN:
      if fOnGroups then
        fOnGroups := false
      else
        SingIt;
    SDLK_R: RandomSong(CtrlHeld);
    SDLK_J: OpenFind;
    SDLK_P: OpenLists;
    SDLK_M: OpenMore;
    SDLK_O: ChangeSort(1);
    SDLK_S:
      if Length(fMedley) > 0 then
        StartMedley(fMedley, MaxInt)
      else
        ThisMedley;
    SDLK_D: RandomMedley;
    SDLK_F:
      if not ShiftHeld then
        AddMedley
      else if Length(fMedley) > 0 then
        SetLength(fMedley, Length(fMedley) - 1);
    SDLK_H: OpenScores;
    SDLK_F1:
      begin
        ScreenKeys.Open(@ScreenSongs);
        FadeTo(@ScreenKeys, SoundLib.Start);
      end;
    SDLK_F5: RequestSongReload;
    SDLK_ESCAPE, SDLK_BACKSPACE:
      if fOnGroups then
        fOnGroups := false
      else if fView <> vwAll then
      begin
        // the song stays selected
        fView := vwAll;
        fGroup := 0;
        Locate(Current);
      end
      else
        FadeTo(@ScreenMain, SoundLib.Back);
  end;
end;

procedure TScreenSongs.Clicked(ID: integer);
begin
  if ID >= ID_SONG then
  begin
    ID := ID - ID_SONG;
    if fPanel <> pkNone then
      Key(SDLK_ESCAPE)
    else if ID = fPos then
      SingIt
    else
    begin
      fPos := Min(ID, High(fList));
      fOnGroups := false;
      SelectionChanged;
    end;
  end
  else if ID >= ID_ROW then
  begin
    fPanelSel := ID - ID_ROW;
    Key(SDLK_RETURN);
  end
  else if fPanel <> pkNone then
    Key(SDLK_ESCAPE)
  else if ID >= ID_GROUP then
    SetGroup(ID - ID_GROUP)
  else if ID >= ID_TAB then
    SetView(TView(ID - ID_TAB));
end;

procedure TScreenSongs.Hovered(ID: integer);
begin
  if (ID >= ID_ROW) and (ID < ID_SONG) then
    fPanelSel := ID - ID_ROW;
end;

procedure TScreenSongs.Wheel(Dir: integer);
begin
  if fPanel = pkNone then
  begin
    if (Dir > 0) or (fPos >= Cols) then
      Move(0, Dir);
  end
  else if fPanel <> pkName then
    Key(IfThen(Dir < 0, SDLK_UP, SDLK_DOWN));
end;

// ---------------------------------------------------------------- drawing

procedure TScreenSongs.DrawTabs;
var
  V: TView;
  X, Size, Space, W: single;
begin
  FadeBox(0, 200, 0.55, 0); // bright videos
  Size := 30;
  Space := 40;
  repeat
    W := 70;
    for V := Low(TView) to High(TView) do
      W := W + TextW(Tr(ViewNames[V]), Size, wtLabel) + Space;
    if (W <= UIW - 2 * UIEdge) or (Size <= 24) then
      Break;
    Size := Size - 1;
    Space := Max(22, Space - 4);
  until false;
  X := UIEdge;
  for V := Low(TView) to High(TView) do
  begin
    if V = fView then
    begin
      W := TextW(Tr(ViewNames[V]), Size, wtBold);
      TextMid(Tr(ViewNames[V]), X, 80, Size, wtBold, White, 1, alLeft, 0.8);
      Box(X, 106, W, 8, 4, FocusColor);
    end
    else
    begin
      W := TextW(Tr(ViewNames[V]), Size, wtLabel);
      TextMid(Tr(ViewNames[V]), X, 80, Size, wtLabel, White, 0.9, alLeft, 0.8);
    end;
    Zone(X - 10, 50, W + 20, 66, ID_TAB + Ord(V));
    X := X + W + Space;
  end;
  Cap('Tab', pbR2, X, 80);
end;

procedure TScreenSongs.DrawGroups;
var
  I: integer;
  X, W, Target, Left: single;
  Count: UTF8String;
  Col: TRGB;
begin
  // the selected one stays in the left half
  Target := 0;
  Left := 0;
  for I := 0 to fGroup - 1 do
    Left := Left + 48 + TextW(fGroups[I].Name, 28) + 12 + TextW(IntToStr(fGroups[I].Count), 26) + 14;
  Target := Max(0, Left - UIW * 0.45);
  if SDL_GetTicks - Shown < 50 then
    fGroupScroll := Target;
  fGroupScroll := fGroupScroll + (Target - fGroupScroll) * Limit01(Step * 14);
  X := UIEdge - fGroupScroll;
  for I := 0 to High(fGroups) do
  begin
    Count := IntToStr(fGroups[I].Count);
    W := 48 + TextW(fGroups[I].Name, 28) + 12 + TextW(Count, 26);
    if (X + W > 0) and (X < UIW) then
    begin
      Col := White;
      if I = fGroup then
      begin
        Col := Black;
        if fOnGroups then
          Box(X, 132, W, 60, 30, FocusColor)
        else
          Box(X, 132, W, 60, 30, White);
      end
      else
        Box(X, 132, W, 60, 30, Black, 0.55);
      TextMid(fGroups[I].Name, X + 24, 162, 28, wtLabel, Col);
      TextMid(Count, X + W - 24, 162, 26, wtLabel, Col, 0.75, alRight);
      Zone(X, 132, W, 60, ID_GROUP + I);
    end;
    X := X + W + 14;
  end;
end;

procedure TScreenSongs.DrawTitle;
var
  S: TSong;
  Size, X, MaxW: single;
  Text: UTF8String;
  Stat: TSongStat;
  Artist: UTF8String;
  Rest: array of UTF8String;
  I: integer;
  RestW: single;

  procedure Add(const T: UTF8String);
  begin
    SetLength(Rest, Length(Rest) + 1);
    Rest[High(Rest)] := T;
    RestW := RestW + 40 + TextW(T, 40, wtLabel);
  end;

begin
  S := Current;
  if S = nil then
    Exit;
  Text := TitleOf(S);
  MaxW := UIW - 2 * UIEdge;
  if fPanel <> pkNone then
    MaxW := MaxW - PANEL_W - 40;
  Size := 92;
  while (Size > 56) and (TextW(Text, Size, wtBlack) > MaxW) do
    Size := Size - 4;
  TextMid(FitText(Text, MaxW, Size, wtBlack), UIEdge, 304, Size, wtBlack, White, 1, alLeft, 0.8);

  RestW := 0;
  if S.Year > 0 then
    Add(IntToStr(S.Year));
  if S.isDuet then
    Add(Tr('UI_DUET'));
  Stat := Profiles.StatOf(S);
  if Assigned(Stat) and (Stat.Best > 0) then
    Add(Format(Tr('UI_RECORD'), [Thousands(Stat.Best), Stat.BestBy]));
  // the name of the artist comes first, the rest only where there is room
  while (Length(Rest) > 0) and (TextW(S.Artist, 40, wtLabel) + RestW > MaxW) do
  begin
    RestW := RestW - TextW(Rest[High(Rest)], 40, wtLabel) - 40;
    SetLength(Rest, Length(Rest) - 1);
  end;
  Artist := FitText(S.Artist, MaxW, 40, wtLabel);
  TextMid(Artist, UIEdge, 390, 40, wtLabel, White, 1, alLeft, 0.8);
  X := UIEdge + TextW(Artist, 40, wtLabel) + 40;
  for I := 0 to High(Rest) do
  begin
    if X + TextW(Rest[I], 40, wtLabel) > UIEdge + MaxW + 1 then
      Break;
    TextMid(Rest[I], X, 390, 40, wtLabel, White, 0.85, alLeft, 0.8);
    X := X + TextW(Rest[I], 40, wtLabel) + 40;
  end;
end;

procedure TScreenSongs.DrawGrid;
var
  C, Rows, First, I, K, Pass: integer;
  Size, RowH, Target, X, Y, A, Z: single;

  // the cover of a duet says so
  procedure Flag(X, Y, Size: single);
  var
    W: single;
  begin
    if not Song(I).isDuet then
      Exit;
    W := TextW(Tr('UI_DUET'), 26, wtLabel) + 20;
    Box(X + 8, Y + Size - 44, W, 36, 8, Black, 0.82 * A);
    TextMid(Tr('UI_DUET'), X + 18, Y + Size - 26, 26, wtLabel, White, A);
  end;

begin
  C := Cols;
  Size := CoverSize;
  RowH := Size + GAP;
  Rows := (Length(fList) + C - 1) div C;
  Target := Max(0, Min(fPos div C - 1, Rows - 3));
  // long ways are not scrolled
  if (SDL_GetTicks - Shown < 50) or (Abs(Target - fScroll) > 6) then
    fScroll := Target;
  fScroll := fScroll + (Target - fScroll) * Limit01(Step * 16);
  if Abs(Target - fScroll) < 0.002 then
    fScroll := Target;
  if fGrowOf <> Current then
  begin
    fGrowOf := Current;
    fGrow := 0;
  end;
  fGrow := fGrow + (1 - fGrow) * Limit01(Step * 18);

  First := Max(0, Floor(fScroll) * C);
  // the row above and the one below are loaded early
  for I := Max(0, First - C) to Min(High(fList), First + 5 * C - 1) do
    if (I < First) or (I >= First + 4 * C) then
      ArtOf(Song(I));
  for Pass := 0 to 1 do
    for I := First to Min(High(fList), First + 4 * C - 1) do
      if (I = fPos) = (Pass = 1) then
      begin
        K := I div C;
        X := UIEdge + (I mod C) * RowH;
        Y := GRID_TOP + (K - fScroll) * RowH;
        // rows outside fade before they reach the title or the keys
        A := Limit01(Min(1 + 2.5 * (K - fScroll), 6 - 2.5 * (K - fScroll)));
        if A <= 0.01 then
          Continue;
        if Pass = 1 then
        begin
          Z := 1 + 0.1 * fGrow;
          X := X - Size * (Z - 1) / 2;
          Y := Y - Size * (Z - 1) / 2;
          if not fOnGroups then
            FocusRing(X, Y, Size * Z, Size * Z, 14 * Z);
          Cover(Song(I), X, Y, Size * Z, 14 * Z, A);
          Flag(X, Y, Size * Z);
        end
        else
        begin
          Cover(Song(I), X, Y, Size, 14, A);
          Flag(X, Y, Size);
        end;
        if A > 0.5 then
          Zone(X, Y, Size, Size, ID_SONG + I);
      end;
end;

procedure TScreenSongs.DrawPanel;
var
  I, First, N, Rows: integer;
  Y, RowH: single;
  Text, Value: UTF8String;
begin
  case fPanel of
    pkMore:
      begin
        RowH := Min(70, 780 / Length(fMore));
        Y := Panel(Tr('UI_MORE'), Length(fMore), RowH);
        for I := 0 to High(fMore) do
        begin
          Value := '';
          if fMore[I] = miSort then
            Value := Tr(SortNames[fSort]);
          PanelRow(Y, RowH, I = fPanelSel, MoreText(fMore[I]), Value, ID_ROW + I);
          Y := Y + RowH;
        end;
      end;
    pkLists:
      begin
        N := Length(PlaylistMan.Playlists) + 1;
        Rows := Min(9, N);
        First := Max(0, Min(fPanelSel - Rows div 2, N - Rows));
        Y := Panel(Tr('UI_KEY_LIST'), Rows, 76);
        for I := First to First + Rows - 1 do
        begin
          Value := '';
          if I = N - 1 then
            Text := '+ ' + Tr('UI_LIST_NEW')
          else
          begin
            Text := PlaylistMan.Playlists[I].Name;
            if PlaylistMan.GetIndexbySongID(fList[fPos], I) >= 0 then
              Value := Tr('UI_ADDED');
          end;
          PanelRow(Y, 76, I = fPanelSel, Text, Value, ID_ROW + I);
          Y := Y + 76;
        end;
      end;
    pkName:
      begin
        if fRenaming then
          Y := Panel(Tr('UI_LIST_RENAME'), 1, 88)
        else
          Y := Panel(Tr('UI_LIST_NEW'), 1, 88);
        FocusRing(UIW - UIEdge - PANEL_W + 44, Y + 4, PANEL_W - 88, 76, 18);
        Box(UIW - UIEdge - PANEL_W + 44, Y + 4, PANEL_W - 88, 76, 18, RGB($262626));
        Text := FitEnd(fName, PANEL_W - 140, 38, wtBold);
        TextMid(Text, UIW - UIEdge - PANEL_W + 64, Y + 42, 38, wtBold, White);
        if (SDL_GetTicks div 550) mod 2 = 0 then
          Box(UIW - UIEdge - PANEL_W + 68 + TextW(Text, 38, wtBold), Y + 20, 4, 44, 0, FocusColor);
      end;
  end;
end;

procedure TScreenSongs.DrawEmpty;
begin
  TextMid(Tr('UI_EMPTY'), UIEdge, 560, 76, wtBlack, White);
  if fView = vwPlaylists then
    TextMid(Tr('UI_EMPTY_LIST'), UIEdge, 640, 40, wtLabel, White)
  else
    TextMid(Tr('UI_EMPTY_INFO'), UIEdge, 640, 40, wtLabel, White);
end;

procedure TScreenSongs.Say(var S: TSpoken);
var
  Stat: TSongStat;
  Text: UTF8String;
begin
  if Songs.SongList.Count = 0 then
  begin
    S.Place := Tr('UI_NO_SONGS');
    S.Part := Tr('UI_NO_SONGS_1');
    Exit;
  end;
  S.Place := Tr('UI_KEYS_SONGS');
  if fFinding then
    S.Place := Tr('UI_SEARCH');
  if (fNote <> '') and (SDL_GetTicks - fNoteSince < 2600) then
    S.Note := fNote;

  // a panel says itself what it is
  if fPanel = pkName then
  begin
    S.Focus := fName;
    if fName = '' then
      S.Focus := Tr('UI_TYPE_NAME');
  end;
  if fPanel <> pkNone then
    Exit;

  if fFinding then
  begin
    S.Part := fWord;
    if fWord = '' then
    begin
      S.Part := Tr('UI_FIND_HELP');
      Exit;
    end;
    if Length(fList) = 0 then
      AccAppend(S.Part, Tr('UI_FIND_NOTHING'))
    else
      AccAppend(S.Part, SongsText(Length(fList)), ', ');
  end
  else
  begin
    S.Part := ViewName(fView);
    if HasGroups then
    begin
      Text := fGroups[fGroup].Name;
      AccAppend(Text, SongsText(fGroups[fGroup].Count), ', ');
      if fOnGroups then
      begin
        S.Focus := AccNth(Text, fGroup + 1, Length(fGroups));
        Exit;
      end;
      AccAppend(S.Part, Text, ', ');
    end;
  end;
  if Current = nil then
  begin
    if not fFinding then
    begin
      S.Focus := Tr('UI_EMPTY');
      if fView = vwPlaylists then
        AccAppend(S.Focus, Tr('UI_EMPTY_LIST'));
    end;
    Exit;
  end;
  Text := AccBy(TitleOf(Current), Current.Artist);
  if Current.isDuet then
    AccAppend(Text, Tr('UI_DUET'), ', ');
  S.Focus := AccNth(Text, fPos + 1, Length(fList));
  if Current.Year > 0 then
    S.More := IntToStr(Current.Year);
  Stat := Profiles.StatOf(Current);
  if Assigned(Stat) and (Stat.Best > 0) then
    AccAppend(S.More, Format(Tr('UI_RECORD'), [IntToStr(Stat.Best), Stat.BestBy]));
end;

procedure TScreenSongs.Paint;
var
  X: single;
  A: single;
  Text: UTF8String;
begin
  if Songs.SongList.Count = 0 then
  begin
    TextMid(Tr('UI_NO_SONGS'), UIEdge, 460, 76, wtBlack, White);
    TextMid(Tr('UI_NO_SONGS_1'), UIEdge, 546, 40, wtLabel, White);
    if Assigned(SongPaths) and (SongPaths.Count > 0) then
      TextMid(FitText((SongPaths[0] as IPath).ToUTF8, UIW - 2 * UIEdge, 34, wtLabel), UIEdge, 606, 34, wtLabel, White, 0.85);
    Hint(Tr('HUD_ENTER'), Tr('UI_TRY_AGAIN'), SDLK_RETURN);
    Hint('Esc', Tr('UI_MAIN_MENU'), SDLK_ESCAPE);
    DrawHints;
    Exit;
  end;

  if fFinding then
  begin
    if fWord = '' then
    begin
      TextMid(Tr('UI_FIND_HELP'), UIEdge + 16, 190, 88, wtBlack, White, 0.72);
      X := UIEdge;
    end
    else
    begin
      Text := FitEnd(fWord, UIW - 2 * UIEdge - 420, 88, wtBlack);
      TextMid(Text, UIEdge, 190, 88, wtBlack, White);
      X := UIEdge + TextW(Text, 88, wtBlack) + 8;
      if (Text <> '') and (Text[Length(Text)] = ' ') then
        X := X + 22;
      if Length(fList) = 1 then
        TextMid(Tr('UI_SONGS_1'), X + 46, 198, 36, wtLabel, White)
      else if Length(fList) > 1 then
        TextMid(SongsText(Length(fList)), X + 46, 198, 36, wtLabel, White)
      else
        TextMid(Tr('UI_FIND_NOTHING'), UIEdge, 310, 40, wtLabel, White);
    end;
    if (SDL_GetTicks div 550) mod 2 = 0 then
      Box(X, 144, 6, 92, 0, FocusColor);
  end
  else
  begin
    DrawTabs;
    if HasGroups then
      DrawGroups;
  end;

  if Length(fList) > 0 then
  begin
    DrawTitle;
    DrawGrid;
  end
  else if not fFinding then
    DrawEmpty;

  if (fLetter <> '') and (SDL_GetTicks - fLetterSince < 900) and (fPanel = pkNone) then
  begin
    A := Limit01(4.5 - (SDL_GetTicks - fLetterSince) / 200);
    TextMid(fLetter, UIW - UIEdge, 310, IfThen(Length(fLetter) > 1, 130, 200), wtBlack, White, A, alRight, 0.8);
  end;

  // message, own medley or the place in the list
  if SDL_GetTicks - fNoteSince < 2600 then
    Text := fNote
  else if Length(fMedley) = 1 then
    Text := Tr('UI_MY_MEDLEY_1')
  else if Length(fMedley) > 1 then
    Text := Format(Tr('UI_MY_MEDLEY'), [Length(fMedley)])
  else if (Length(fList) > 0) and not fFinding then
    Text := Format(Tr('UI_N_OF_M'), [fPos + 1, Length(fList)])
  else
    Text := '';
  Text := FitText(Text, 560, 28, wtLabel);
  TextMid(Text, UIEdge, 1030, 28, wtLabel, White);

  if fPanel <> pkNone then
    DrawPanel;

  case fPanel of
    pkMore:
      begin
        Hint(Tr('HUD_ENTER'), Tr('HUD_CHOOSE'), SDLK_RETURN);
        Hint('Esc', Tr('UI_CLOSE'), SDLK_ESCAPE);
      end;
    pkLists:
      begin
        Hint(Tr('HUD_ENTER'), Tr('UI_ADD_REMOVE'), SDLK_RETURN);
        Hint('Esc', Tr('HUD_DONE'), SDLK_ESCAPE);
      end;
    pkName:
      begin
        if Trim(fName) <> '' then
          Hint(Tr('HUD_ENTER'), Tr('UI_SAVE'), SDLK_RETURN);
        Hint('Esc', Tr('UI_CANCEL'), SDLK_ESCAPE);
      end;
  else
    if fFinding then
    begin
      if Length(fList) > 0 then
        Hint(Tr('HUD_ENTER'), Tr('UI_SING'), SDLK_RETURN);
      Hint('Esc', Tr('UI_CANCEL'), SDLK_ESCAPE);
    end
    else if fOnGroups then
      Hint(Tr('HUD_ENTER'), Tr('UI_SHOW_SONGS'), SDLK_RETURN)
    else if Length(fList) = 0 then
    begin
      Hint('J', Tr('UI_SEARCH'), SDLK_J);
      if fView = vwPlaylists then
        Hint('M', Tr('UI_MORE'), SDLK_M);
      Hint('Esc', Tr('UI_VIEW_ALL'), SDLK_ESCAPE);
    end
    else
    begin
      Hint(Tr('HUD_ENTER'), Tr('UI_SING'), SDLK_RETURN);
      Hint('R', Tr('UI_RANDOM'), SDLK_R);
      Hint('J', Tr('UI_SEARCH'), SDLK_J);
      Hint('P', Tr('UI_PLAYLIST'), SDLK_P);
      Hint('M', Tr('UI_MORE'), SDLK_M);
    end;
  end;
  DrawHints;
end;

end.

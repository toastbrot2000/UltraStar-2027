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

unit UScreenParty;

{*
 * The party: who is there, what comes now, three songs, who won, the podium.
 * What happens is decided in UParty and UPartyRules.
 *}

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  Classes,
  UCommon,
  UParty,
  UPartyRules,
  UPartyTitles,
  UProfiles,
  USong,
  UUIScreen;

// the keys of the two sides in guess the song, also for UScreenPartyQuiz
const
  QUIZ_KEYS: array[0..1] of string = ('A', 'L');

// Controllers in guess the song: with two or more the first two connected ones are the
// two sides (any face or shoulder button), with one its two shoulder buttons are.
function QuizPadSide(Pad: integer): integer;   // -1: not one of the two
function QuizKeyLabel(N: integer): UTF8String; // what the side presses, as shown

const
  MAX_FACES = 10;

type
  TTurnSound = (skNone, skForward, skBack, skValue);
  TPlaces = array[0..MAX_FACES-1] of single;

  TScreenParty = class(TUIScreen)
    private
      fRow: integer;         // setup: people, songs, length, start
      fSel: integer;         // person
      fPeople: boolean;      // who is there, in the middle of a party
      fPicked: TList;        // numbers of the profiles, the objects may be new after a while
      fList: integer;        // playlist, -1 = all songs
      fCounts: array of integer; // songs of the playlists, [0] = all
      fSong: integer;        // 0..2
      fSince: cardinal;      // when this picture appeared
      fSeen: boolean;        // this result has counted up already
      fHop: integer;         // of the lot, for the sound
      fTop: integer;         // first row of people that can be seen
      fNextScan: cardinal;   // for microphones
      fScroll: single;
      fGrow: array[0..2] of single;
      fListening: boolean;   // the microphones are open, only while it is shown who gets which one
      fHeard: array[0..1] of cardinal;
      fLevel: array[0..1] of single;
      procedure Listen(On_: boolean);
      function People: integer;
      function Person(I: integer): TProfile;
      function IsHere(P: TProfile): boolean;
      procedure Toggle(I: integer);
      procedure Change(Dir: integer);
      function Trouble: UTF8String; // why it cannot start, '' = it can
      procedure Start;
      procedure Turned(Sound: TTurnSound); // the next picture of this screen
      procedure Sing;
      procedure EndParty;
      procedure NewPerson;
      function Phase(From, Time: integer): single;

      procedure SetupKey(K: cardinal);
      procedure DrawPeople;
      procedure DrawSetup;
      procedure DrawFace(G: TGuest; MidX, Y, Size: single; const Col: TRGB; Mic: integer);
      procedure DrawMic(Mic: integer; MidX, MidY: single);
      procedure DrawCircle(const Who: array of TGuest; MidY: single; const Col: TRGB; out X: TPlaces; out Size: single);
      procedure DrawDemo(MidX, MidY, W: single);
      function EventTime: integer; // ms until everything has happened
      procedure DrawOpening;
      procedure DrawEvent;
      procedure DrawRelay;
      procedure DrawCard;
      procedure DrawSongs;
      procedure DrawOther;
      procedure DrawResult;
      procedure DrawRanking(Y, Alpha: single);
      procedure DrawPodium;
      procedure Footer(Y: single);
    protected
      procedure Paint; override;
      procedure Key(K: cardinal); override;
      procedure Clicked(ID: integer); override;
      procedure Hovered(ID: integer); override;
      procedure Wheel(Dir: integer); override;
      procedure Answered(Tag: integer); override;
      function BackSong: TSong; override;
      function WantsPreview: boolean; override;
    public
      constructor Create; override;
      destructor Destroy; override;
      procedure OnShow; override;
      procedure OnHide; override;
      procedure Edited(P: TProfile); // from the player editor, nil = cancelled
  end;

implementation

uses
  UPopup,
  sdl2,
  Math,
  SysUtils,
  UCanvas,
  UDisplay,
  UGraphic,
  UIni,
  UJoystick,
  UMusic,
  UNote,
  UPlaylist,
  URecord,
  URenderer;

function QuizPadSide(Pad: integer): integer;
var
  I, N: integer;
begin
  Result := -1;
  if not Assigned(Joy) then
    Exit;
  N := 0;
  for I := 0 to cMaxPads - 1 do
    if Joy.IsConnected(I) then
    begin
      if I = Pad then
        Exit(IfThen(N < 2, N, -1));
      Inc(N);
    end;
end;

function QuizKeyLabel(N: integer): UTF8String;
const
  SHOULDER: array[0..1] of UTF8String = ('L1', 'R1');
  BUMPER: array[0..1] of UTF8String = ('LB', 'RB');
begin
  Result := QUIZ_KEYS[N];
  if not Assigned(Joy) or (Joy.Count = 0) then
    Exit;
  if Joy.Count >= 2 then
    Result := IntToStr(N + 1) // the number of the controller
  else if LastInputDevice = idXbox then
    Result := BUMPER[N]
  else
    Result := SHOULDER[N];
end;

const
  ASK_END = 1;

  ROW_PEOPLE = 0;
  ROW_SONGS  = 1;
  ROW_LENGTH = 2;
  ROW_START  = 3;

  // zones, below them the people
  ID_ROW   = 1000;
  ID_LESS  = 1100;
  ID_MORE  = 1200;
  ID_SONG  = 1300;

  FACE = 150;
  COUNT_TIME = 1100; // ms the points count up
  GOLD = $ffd44a;

// faces in a row, fewer on a narrow screen
function Cols: integer;
begin
  Result := EnsureRange(Floor((UIW - 2 * UIEdge - FACE) / 170) + 1, 3, 9);
end;

constructor TScreenParty.Create;
begin
  inherited;
  Back := bdRead;
  fPicked := TList.Create;
  fList := -1;
end;

destructor TScreenParty.Destroy;
begin
  fPicked.Free;
  inherited;
end;

procedure TScreenParty.OnShow;
var
  I: integer;
begin
  inherited;
  Turned(skNone);
  fPeople := fPeople and Party.Running;
  if Party.Running then
    Exit;

  for I := fPicked.Count - 1 downto 0 do
    if Profiles.ByID(PtrInt(fPicked[I])) = nil then
      fPicked.Delete(I);
  // songs and playlists may have changed
  SetLength(fCounts, Length(PlayListMan.Playlists) + 1);
  fCounts[0] := Party.PoolSize('');
  fList := -1;
  for I := 0 to High(PlayListMan.Playlists) do
  begin
    fCounts[I + 1] := Party.PoolSize(PlayListMan.Playlists[I].Name);
    if PlayListMan.Playlists[I].Name = Ini.PartyPlaylist then
      fList := I;
  end;
  fSel := Min(fSel, People - 1);
end;

procedure TScreenParty.OnHide;
begin
  inherited;
  Listen(false);
end;

procedure TScreenParty.Listen(On_: boolean);
var
  I, Old: integer;
begin
  if On_ = fListening then
    Exit;
  fListening := On_;
  if not On_ then
  begin
    AudioInput.CaptureStop;
    Exit;
  end;
  Old := PlayersPlay;
  PlayersPlay := 2;
  AudioInput.CaptureStart;
  PlayersPlay := Old;
  for I := 0 to 1 do
  begin
    fHeard[I] := SDL_GetTicks;
    fLevel[I] := 0;
  end;
end;

function TScreenParty.BackSong: TSong;
begin
  Result := Preview.Song;
  if Party.Running and (Party.Stage = stSongs) then
    Result := Party.SongOf(fSong);
  // the songs are a surprise until they begin
  if Party.Running and (Party.Stage = stSongs) and (Party.Round.Kind = rkMystery) then
    Result := nil;
end;

function TScreenParty.WantsPreview: boolean;
begin
  Result := Party.Running and (Party.Stage = stSongs) and (Party.Round.Kind <> rkMystery);
end;

// 0..1 after From ms, 1 without movement
function TScreenParty.Phase(From, Time: integer): single;
begin
  if Ini.Calm then
    Exit(1);
  Result := Limit01((int64(SDL_GetTicks - fSince) - From) / Time);
end;

procedure TScreenParty.Turned(Sound: TTurnSound);
begin
  fSince := SDL_GetTicks;
  fHop := -1;
  if Party.Stage <> stResult then
    fSeen := false
  else if fSeen then
    fSince := fSince - 10000;
  case Sound of
    skForward: AudioPlayback.PlaySound(SoundLib.Start);
    skBack:    AudioPlayback.PlaySound(SoundLib.Back);
    skValue:   AudioPlayback.PlaySound(SoundLib.Option);
  end;
end;

// ---------------------------------------------------------------- who is there

// and "new" at the end
function TScreenParty.People: integer;
begin
  Result := Profiles.Count + 1;
end;

function TScreenParty.Person(I: integer): TProfile;
begin
  Result := nil;
  if (I >= 0) and (I < Profiles.Count) then
    Result := Profiles[I];
end;

function TScreenParty.IsHere(P: TProfile): boolean;
var
  G: TGuest;
begin
  if not Party.Running then
    Exit(Assigned(P) and (fPicked.IndexOf(pointer(PtrInt(P.ID))) >= 0));
  G := Party.Rules.Find(P);
  Result := Assigned(G) and G.Here;
end;

procedure TScreenParty.Toggle(I: integer);
var
  P: TProfile;
begin
  P := Person(I);
  if P = nil then
  begin
    NewPerson;
    Exit;
  end;
  if not Party.Running then
  begin
    if IsHere(P) then
      fPicked.Remove(pointer(PtrInt(P.ID)))
    else
      fPicked.Add(pointer(PtrInt(P.ID)));
  end
  else if not IsHere(P) then
    Party.Come(P)
  else if Party.Rules.Present > 2 then
    Party.Rules.Leave(Party.Rules.Find(P))
  else
    Exit; // two have to stay
  AudioPlayback.PlaySound(SoundLib.Option);
end;

procedure TScreenParty.NewPerson;
begin
  ScreenProfileEdit.Open(nil, false, true);
  FadeTo(@ScreenProfileEdit, SoundLib.Start);
end;

procedure TScreenParty.Edited(P: TProfile);
begin
  if P = nil then
    Exit;
  if not IsHere(P) then
  begin
    if Party.Running then
      Party.Come(P)
    else
      fPicked.Add(pointer(PtrInt(P.ID)));
  end;
  fSel := Max(0, Profiles.List.IndexOf(P));
end;

// ---------------------------------------------------------------- setup

function TScreenParty.Trouble: UTF8String;
begin
  Result := '';
  if PartyMics = 0 then
    Result := Tr('UI_PT_NO_MIC')
  else if fPicked.Count < 2 then
    Result := Tr('UI_PT_TWO')
  else if fCounts[fList + 1] < MIN_SONGS then
    Result := Format(Tr('UI_PT_FEW_SONGS'), [MIN_SONGS]);
end;

procedure TScreenParty.Change(Dir: integer);
begin
  case fRow of
    ROW_SONGS:
      begin
        if Length(fCounts) < 2 then
          Exit;
        fList := (fList + 1 + Dir + Length(fCounts)) mod Length(fCounts) - 1;
        Ini.PartyPlaylist := '';
        if fList >= 0 then
          Ini.PartyPlaylist := PlayListMan.Playlists[fList].Name;
        Ini.SaveValue('Party', 'Playlist', Ini.PartyPlaylist);
      end;
    ROW_LENGTH:
      begin
        if (Ini.PartyLength + Dir < 0) or (Ini.PartyLength + Dir > 2) then
          Exit;
        Inc(Ini.PartyLength, Dir);
        Ini.SaveValue('Party', 'Length', IntToStr(Ini.PartyLength));
      end;
    else Exit;
  end;
  AudioPlayback.PlaySound(SoundLib.Option);
end;

procedure TScreenParty.Start;
var
  People_: TList;
  List: UTF8String;
  I: integer;
begin
  CheckMics;
  if PartyMics = 0 then
  begin
    FadeTo(@ScreenSettings, SoundLib.Start);
    Exit;
  end;
  if Trouble <> '' then
  begin
    // go where it can be solved
    if fPicked.Count < 2 then
      fRow := ROW_PEOPLE
    else
      fRow := ROW_SONGS;
    Exit;
  end;
  // the playlist in config.ini may be gone, what counts is what the row says
  List := '';
  if fList >= 0 then
    List := PlayListMan.Playlists[fList].Name;
  People_ := TList.Create;
  try
    for I := 0 to fPicked.Count - 1 do
      People_.Add(Profiles.ByID(PtrInt(fPicked[I])));
    Party.Start(People_, List, GoalFor(People_.Count, Ini.PartyLength));
  finally
    People_.Free;
  end;
  fSong := 0;
  Turned(skForward);
end;

procedure TScreenParty.SetupKey(K: cardinal);
begin
  if fRow = ROW_PEOPLE then
    case K of
      SDLK_LEFT: if fSel > 0 then Dec(fSel);
      SDLK_RIGHT: if fSel < People - 1 then Inc(fSel);
      SDLK_HOME: fSel := 0;
      SDLK_END: fSel := People - 1;
      SDLK_UP: if fSel >= Cols then Dec(fSel, Cols);
      SDLK_DOWN:
        if fSel div Cols < (People - 1) div Cols then
          fSel := Min(People - 1, fSel + Cols)
        else if not fPeople then
          fRow := ROW_SONGS;
      SDLK_RETURN, SDLK_SPACE: Toggle(fSel);
    end
  else
    case K of
      SDLK_UP: Dec(fRow);
      SDLK_DOWN: if fRow < ROW_START then Inc(fRow);
      SDLK_LEFT: Change(-1);
      SDLK_RIGHT: Change(1);
      SDLK_RETURN:
        if fRow = ROW_START then
          Start
        else
          Inc(fRow);
    end;

  case K of
    SDLK_S: if not fPeople then Start;
    SDLK_ESCAPE, SDLK_BACKSPACE:
      if fPeople then
      begin
        fPeople := false;
        Party.PeopleChanged;
        Turned(skBack);
      end
      else
        FadeTo(@ScreenMain, SoundLib.Back);
  end;
end;

// ---------------------------------------------------------------- keys

procedure TScreenParty.Sing;
begin
  if not Party.Ready then
  begin
    if PartyMics = 0 then
      Popup.Error(Tr('UI_PT_NO_MIC'))
    else
      Turned(skBack);
    Exit;
  end;
  Party.Sing(fSong);
  FadeTo(@ScreenSing, SoundLib.Start);
end;

procedure TScreenParty.EndParty;
begin
  if Party.Rules.Played > 0 then
    Party.Stage := stPodium
  else
  begin
    Party.Close;
    OnShow;
  end;
  Turned(skBack);
end;

procedure TScreenParty.Answered(Tag: integer);
begin
  if Tag = ASK_END then
    EndParty
  else
    inherited;
end;

procedure TScreenParty.Key(K: cardinal);
var
  Enter, Leave: boolean;

  procedure AskEnd;
  begin
    // nothing to win yet
    if Party.Rules.Played = 0 then
      Ask(Tr('UI_PT_END'), Tr('UI_PT_END_EARLY'), Tr('UI_PT_END_YES'), ASK_END)
    else
      Ask(Tr('UI_PT_END'), Tr('UI_PT_END_INFO'), Tr('UI_PT_END_YES'), ASK_END);
  end;

begin
  if K = SDLK_F1 then
  begin
    ScreenKeys.Open(@ScreenParty);
    FadeTo(@ScreenKeys, SoundLib.Start);
    Exit;
  end;
  if not Party.Running or fPeople then
  begin
    SetupKey(K);
    Exit;
  end;
  if (K = SDLK_P) and (Party.Stage in [stCard, stResult]) then
  begin
    fPeople := true;
    fRow := ROW_PEOPLE;
    Turned(skForward);
    Exit;
  end;

  Enter := (K = SDLK_RETURN) or (K = SDLK_SPACE);
  Leave := (K = SDLK_ESCAPE) or (K = SDLK_BACKSPACE);
  case Party.Stage of
    stEvent:
      if Enter then
      begin
        // the first key only finishes the picture
        if Phase(0, EventTime) < 1 then
          fSince := SDL_GetTicks - cardinal(EventTime)
        else
        begin
          Party.Stage := stCard;
          Turned(skForward);
        end;
      end
      else if Leave then
        AskEnd;

    stCard:
      if Enter and (Party.Round.Kind = rkQuiz) and (Length(Party.Quiz) = 0) then
        Party.Redraw // the songs for it are gone (people changed): another round
      else if Enter and (Party.Round.Kind = rkQuiz) then
      begin
        Listen(false);
        ScreenPartyQuiz.Prepare;
        FadeTo(@ScreenPartyQuiz, SoundLib.Start);
      end
      else if Enter then
      begin
        Party.Stage := stSongs;
        fSong := 0;
        Turned(skForward);
      end
      else if (K = SDLK_N) and (Party.Round.Kind <> rkFinal) then
      begin
        Listen(false); // the list of microphones may be built again
        Party.Redraw;
        Turned(skForward);
      end
      else if Leave then
        AskEnd;

    stSongs:
      if Enter then
        Sing
      else if (K = SDLK_LEFT) and (fSong > 0) then
        Dec(fSong)
      else if (K = SDLK_RIGHT) and (fSong < High(Party.Offer)) then
        Inc(fSong)
      else if (K = SDLK_R) and (Party.Dice > 0) then
      begin
        fSong := 0;
        Party.Throw;
        Turned(skValue);
      end
      else if Leave then
      begin
        Party.Stage := stCard;
        Turned(skBack);
      end;

    stOther:
      if Enter then
        Sing
      else if Leave then
        AskEnd;

    stResult:
      if Enter then
      begin
        // the first key only finishes the counting
        if Phase(0, COUNT_TIME + 600) < 1 then
        begin
          fSince := SDL_GetTicks - COUNT_TIME - 1500;
          Exit;
        end;
        Party.NextRound;
        Turned(skForward);
      end
      else if (K = SDLK_A) and (Party.Round.Kind <> rkQuiz) then
      begin
        Party.Again;
        fSong := Party.Chosen;
        Turned(skForward);
      end
      else if (K = SDLK_R) and Party.CanReview then
        FadeTo(@ScreenReview, SoundLib.Start)
      else if Leave then
        AskEnd;

    stPodium:
      if Enter then
      begin
        Party.Close;
        fRow := ROW_PEOPLE;
        OnShow;
        Turned(skForward);
      end
      else if Leave then
      begin
        Party.Close;
        FadeTo(@ScreenMain, SoundLib.Back);
      end;
  end;
end;

procedure TScreenParty.Hovered(ID: integer);
begin
  if ID >= ID_SONG then
    fSong := ID - ID_SONG
  else if ID >= ID_MORE then
    fRow := ID - ID_MORE
  else if ID >= ID_LESS then
    fRow := ID - ID_LESS
  else if ID >= ID_ROW then
    fRow := ID - ID_ROW
  else
  begin
    fRow := ROW_PEOPLE;
    fSel := ID;
  end;
end;

procedure TScreenParty.Clicked(ID: integer);
begin
  Hovered(ID);
  if ID >= ID_SONG then
    Sing
  else if ID >= ID_MORE then
    Change(1)
  else if ID >= ID_LESS then
    Change(-1)
  else if ID = ID_ROW + ROW_START then
    Start
  else if ID < ID_ROW then
    Toggle(ID);
end;

procedure TScreenParty.Wheel(Dir: integer);
const
  UpDown: array[boolean] of cardinal = (SDLK_DOWN, SDLK_UP);
  Sides: array[boolean] of cardinal = (SDLK_RIGHT, SDLK_LEFT);
begin
  if not Party.Running or fPeople then
    SetupKey(UpDown[Dir < 0])
  else if Party.Stage = stSongs then
    Key(Sides[Dir < 0]);
end;

// ---------------------------------------------------------------- drawing

procedure TScreenParty.Footer(Y: single);
begin
  Box(-2, Y, UIW + 4, UIH - Y + 2, 0, Black);
end;

procedure TScreenParty.DrawPeople;
var
  I, Visible: integer;
  P: TProfile;
  X, Y, W, Target, A, Size: single;
  Here, Focus: boolean;
  Name: UTF8String;
begin
  W := (UIW - 2 * UIEdge - FACE) / (Cols - 1);
  Visible := IfThen(fPeople, 3, 2);
  // only moves when the selected one is outside, the mouse would drag the list along
  fTop := EnsureRange(fTop, fSel div Cols + 1 - Visible, fSel div Cols);
  fTop := Max(0, Min(fTop, (People - 1) div Cols + 1 - Visible));
  Target := fTop;
  if SDL_GetTicks - Shown < 50 then
    fScroll := Target;
  fScroll := fScroll + (Target - fScroll) * Limit01(Step * 14);

  for I := 0 to People - 1 do
  begin
    X := UIEdge + (I mod Cols) * W;
    Y := 196 + (I div Cols - fScroll) * 238;
    // rows that scroll away fade at the edges
    A := Limit01((Y - 120) / 60) * Limit01((196 + Visible * 238 - 100 - Y) / 100);
    if A < 0.02 then
      Continue;
    P := Person(I);
    Here := Assigned(P) and IsHere(P);
    Focus := (fRow = ROW_PEOPLE) and (I = fSel);
    if Focus then
      FocusRing(X, Y, FACE, FACE, FACE * 0.22);
    if P = nil then
    begin
      Name := Tr('UI_PT_NEW_PERSON');
      Portrait(nil, '+', X, Y, FACE, RGB($474747), A);
    end
    else
    begin
      Name := P.Name;
      Portrait(P.Texture, FaceName(Name), X, Y, FACE, P.Col, A * IfThen(Here, 1, IfThen(Focus, 0.65, 0.45)));
    end;
    if Here then
    begin
      Box(X + FACE - 40, Y - 12, 52, 52, 26, White, A);
      Tick(X + FACE - 27, Y + 1, 26, Black, A);
    end;
    Size := 30;
    while (Size > 26) and (TextW(Name, Size, wtBold) > W - 10) do
      Size := Size - 1;
    TextMid(FitText(Name, W - 10, Size, wtBold), X + FACE / 2, Y + FACE + 32, Size, wtBold, White,
      A * IfThen(Here or Focus or (P = nil), 1, 0.75), alCenter, 0.8);
    Zone(X, Y, FACE, FACE + 50, I);
  end;
end;

procedure TScreenParty.DrawSetup;
const
  ROW_H = 88;
  LENGTHS: array[0..2] of string = ('UI_PT_SHORT', 'UI_PT_NORMAL', 'UI_PT_LONG');
var
  Y, W: single;
  Goal, Rounds, Minutes: integer;
  Text: UTF8String;
  Can: boolean;

  procedure Back_(N: integer; Alpha: single; out Ink: TRGB);
  begin
    Ink := White;
    if fRow = N then
    begin
      Box(UIEdge, Y, W, ROW_H - 8, 20, White, Alpha);
      if Alpha > 0.5 then
        Ink := Black;
    end
    else
      Box(UIEdge, Y, W, ROW_H - 8, 20, Black, 0.5);
    Zone(UIEdge, Y, W, ROW_H - 8, ID_ROW + N);
  end;

  procedure Row(N: integer; const Name, Value: UTF8String; Less, More: boolean);
  var
    Ink: TRGB;
    V, MidY: single;
    S: UTF8String;
  begin
    Back_(N, 1, Ink);
    MidY := Y + ROW_H / 2 - 4;
    TextMid(Name, UIEdge + 32, MidY, 32, wtLabel, Ink);
    S := FitText(Value, W - 460, 34, wtBold);
    V := UIEdge + W - 84 - TextW(S, 34, wtBold);
    TextMid(S, V, MidY, 34, wtBold, Ink);
    TextMid(UTF8Encode(WideString(WideChar($2039))), V - 48, MidY, 36, wtBold, Ink, IfThen(Less, 1, 0.25));
    TextMid(UTF8Encode(WideString(WideChar($203A))), UIEdge + W - 56, MidY, 36, wtBold, Ink, IfThen(More, 1, 0.25));
    Zone(V - 70, Y, 62, ROW_H - 8, ID_LESS + N);
    Zone(UIEdge + W - 78, Y, 78, ROW_H - 8, ID_MORE + N);
    Y := Y + ROW_H;
  end;

var
  Ink: TRGB;
begin
  Headline(Tr('UI_PT_WHO'));
  DrawPeople;
  W := UIW - 2 * UIEdge;
  Y := 690;

  Text := Tr('UI_PT_ALL_SONGS');
  if fList >= 0 then
    Text := PlayListMan.Playlists[fList].Name;
  Row(ROW_SONGS, Tr('UI_PT_SONGS'), Format(Tr('UI_PT_SONG_COUNT'), [Text, fCounts[fList + 1]]), High(fCounts) > 0, High(fCounts) > 0);

  Text := Tr(LENGTHS[Ini.PartyLength]);
  if fPicked.Count >= 2 then
  begin
    Goal := GoalFor(fPicked.Count, Ini.PartyLength);
    Rounds := RoundsFor(fPicked.Count, Goal);
    Minutes := Max(1, Round(Rounds * IfThen(PartyMics = 1, 5, 3) / 5)) * 5;
    Text := Format(Tr('UI_PT_LENGTH_INFO'), [Text, Rounds, Minutes]);
  end;
  Row(ROW_LENGTH, Tr('UI_PT_LENGTH'), Text, Ini.PartyLength > 0, Ini.PartyLength < 2);

  Text := Trouble;
  Can := Text = '';
  Back_(ROW_START, IfThen(Can, 1, 0.3), Ink);
  if Can then
    TextMid(Tr('UI_PT_START'), UIW / 2, Y + ROW_H / 2 - 4, 38, wtBlack, Ink, 1, alCenter)
  else
    TextMid(FitText(Text, W - 60, 32, wtLabel), UIW / 2, Y + ROW_H / 2 - 4, 32, wtLabel, Ink, 1, alCenter);

  if fRow = ROW_PEOPLE then
    Hint(Tr('HUD_ENTER'), Tr('HUD_CHOOSE'), SDLK_RETURN);
  if ((fRow = ROW_SONGS) and (High(fCounts) > 0)) or (fRow = ROW_LENGTH) then
    Hint(Arrows, Tr('UI_SET_CHANGE'), SDLK_RIGHT);
  if Can then
  begin
    if fRow = ROW_START then
      Hint(Tr('HUD_ENTER'), Tr('UI_PT_START'), SDLK_RETURN)
    else
      Hint('S', Tr('UI_PT_START'), SDLK_S);
  end;
  if PartyMics = 0 then
    Hint('S', Tr('UI_OPTIONS'), SDLK_S);
  Hint('Esc', Tr('UI_BACK'), SDLK_ESCAPE);
  DrawHints;
end;

// on the color of the singer; Mic -1 = without
procedure TScreenParty.DrawFace(G: TGuest; MidX, Y, Size: single; const Col: TRGB; Mic: integer);
var
  P: TProfile;
  W: single;
  S: UTF8String;
begin
  P := TProfile(G.Tag);
  Box(MidX - Size / 2 - 8, Y - 8, Size + 16, Size + 16, Size * 0.22 + 8, White);
  Portrait(P.Texture, FaceName(G.Name), MidX - Size / 2, Y, Size, P.Col);
  W := Size * 0.24;
  while (W > Size * 0.18) and (TextW(G.Name, W, wtBlack) > Size * 1.35) do
    W := W - 1;
  S := FitText(G.Name, Size * IfThen(Size < 300, 1.5, 1.7), W, wtBlack);
  TextMid(S, MidX, Y + Size + Size * 0.3, W, wtBlack, InkOn(Col), 1, alCenter);
  if Mic >= 0 then
    DrawMic(Mic, MidX, Y - 11);
end;

// number and level of a microphone
procedure TScreenParty.DrawMic(Mic: integer; MidX, MidY: single);
const
  Bars: array[0..4] of single = (0.6, 1, 0.75, 0.95, 0.5);
var
  W, Volume, BarH: single;
  S: UTF8String;
  Silent: boolean;
  I: integer;
begin
  S := Format(Tr('HUD_MIC'), [Mic + 1]);
  // the level shows who has which one
  Volume := 0;
  if Mic <= High(AudioInputProcessor.Sound) then
    Volume := AudioInputProcessor.Sound[Mic].MaxSampleVolume;
  if Volume > 0.002 then
    fHeard[Mic] := SDL_GetTicks;
  Volume := Limit01(Sqrt(Volume) * 1.3);
  if Volume > fLevel[Mic] then
    fLevel[Mic] := Volume
  else
    fLevel[Mic] := fLevel[Mic] + (Volume - fLevel[Mic]) * Limit01(Step * 8);
  Silent := SDL_GetTicks - fHeard[Mic] > 5000;
  if Silent then
    S := Format(Tr('HUD_MIC_SILENT'), [Mic + 1]);
  W := TextW(S, 30, wtBold) + 44;
  if not Silent then
    W := W + 5 * 14 + 8;
  Box(MidX - W / 2 - 4, MidY - 29, W + 8, 58, 20, Black);
  Box(MidX - W / 2, MidY - 25, W, 50, 16, MicColor(Mic));
  TextMid(S, MidX - W / 2 + 22, MidY, 30, wtBold, Black);
  if not Silent then
    for I := 0 to 4 do
    begin
      BarH := Max(8, 34 * Bars[I] * fLevel[Mic]);
      Box(MidX + W / 2 - 22 - (5 - I) * 14 + 6, MidY - BarH / 2, 8, BarH, 4, Black);
    end;
end;

// everybody in a row
procedure TScreenParty.DrawCircle(const Who: array of TGuest; MidY: single; const Col: TRGB; out X: TPlaces; out Size: single);
var
  I, N: integer;
  W: single;
begin
  N := Min(Length(Who), MAX_FACES);
  W := Min(330, (UIW - 2 * UIEdge) / N);
  Size := W * 0.68;
  for I := 0 to N - 1 do
  begin
    X[I] := UIW / 2 + (I - (N - 1) / 2) * W;
    DrawFace(Who[I], X[I], MidY - Size / 2, Size, Col, -1);
  end;
end;

// what is special about the round, as a small moving picture
procedure TScreenParty.DrawDemo(MidX, MidY, W: single);
const
  TONES: array[0..4] of single = (0.62, 0.3, 0.46, 0.14, 0.4);
  WORDS: array[0..3] of single = (0.2, 0.32, 0.14, 0.22);
var
  T, X, Y, H, A, W2: single;
  I, Row: integer;
begin
  H := 250;
  X := MidX - W / 2;
  Y := MidY - H / 2;
  if Party.Round.Kind = rkMystery then
  begin
    // three cards, the middle one turns
    A := EaseOut(Phase(420, 260));
    for I := 0 to 2 do
    begin
      Box(MidX - 165 + I * 115 - 50, MidY - 70, 100, 140, 16, White, IfThen(I = 1, 0.32, 0.14) * A);
      TextMid('?', MidX - 165 + I * 115, MidY, 76, wtBlack, White, A, alCenter);
    end;
    Exit;
  end;
  if not (Party.Round.Kind in [rkBlind, rkGaps, rkRace, rkClosest, rkHold]) then
  begin
    TextMid('VS', MidX, MidY, 150, wtBlack, White, EaseOut(Phase(420, 260)), alCenter, 1);
    Exit;
  end;
  Box(X, Y, W, H, 30, Black);
  T := 0.75;
  if not Ini.Calm then
    T := Frac((SDL_GetTicks - fSince) / 3200);
  case Party.Round.Kind of
    rkBlind:
      begin
        // the bars go away, a line stays where they were
        A := 1 - EaseOut(Limit01((T - 0.3) / 0.15));
        for I := 0 to 4 do
        begin
          Box(X + 30 + I * (W - 60) / 5, Y + 36 + 178 * TONES[I], (W - 60) / 5 - 8, 30, 15, White, 0.3);
          Box(X + 30 + I * (W - 60) / 5, Y + 36 + 178 * TONES[I], (W - 60) / 5 - 8, 30, 15, White, A);
        end;
      end;
    rkGaps:
      for Row := 0 to 2 do
        if Row = 1 then
          TextMid('?  ?  ?', MidX, Y + H / 2, 76, wtBlack, RGB(GOLD), 1, alCenter)
        else
        begin
          A := X + 34;
          for I := 0 to 3 do
          begin
            Box(A, Y + 40 + 72 * Row, (W - 68) * WORDS[(I + Row) mod 4] - 4, 26, 13, White);
            A := A + (W - 68) * WORDS[(I + Row) mod 4] + 10;
          end;
        end;
    rkClosest:
      begin
        // both bars grow; one stops at the line, the other goes past it
        Box(X + 30 + (W - 92) * 0.72 - 4, Y + 34, 8, H - 68, 4, RGB(GOLD));
        for I := 0 to 1 do
        begin
          A := Min(IfThen(I = 0, 0.72, 0.9), T * 1.3) * (W - 92);
          Box(X + 30, Y + 78 + 64 * I, Max(34, A), 34, 17, Party.Colors[I]);
        end;
      end;
    rkHold:
      begin
        // the line moves right; one bar stays ahead of it, the other one falls behind and fades
        A := X + 30 + T * 0.7 * (W - 92);
        for I := 0 to 1 do
        begin
          W2 := IfThen(I = 0, 0.82, 0.62 - 0.25 * T) * (W - 92);
          Box(X + 30, Y + 78 + 64 * I, Max(34, W2), 34, 17, Party.Colors[I], IfThen((I = 1) and (X + 30 + W2 < A), 0.3, 1));
        end;
        Box(A - 4, Y + 34, 8, H - 68, 4, RGB(GOLD));
      end;
    rkRace:
      begin
        Box(X + W - 62, Y + 34, 8, H - 68, 4, RGB(GOLD));
        Star(X + W - 58, Y + 34, 44, RGB(GOLD), 1);
        for I := 0 to 1 do
        begin
          A := Min(1, T * IfThen(I = 0, 1.45, 1.15)) * (W - 92);
          Box(X + 30, Y + 78 + 64 * I, Max(34, A), 34, 17, Party.Colors[I]);
        end;
      end;
  end;
end;

// what kind of round it is, in one sentence, and who sings
procedure TScreenParty.DrawCard;
var
  R: TRound;
  Y, Size, A, T, W: single;
  I, N: integer;
  Mixed: TRGB;
  S: UTF8String;
  X: TPlaces;

  procedure Stars_(G: TGuest; MidX, MidY: single; const Ink: TRGB);
  var
    Half: single;
  begin
    Half := (TextW(IntToStr(G.Stars), 40, wtBlack) + 48) / 2;
    Box(MidX - Half - 18, MidY - 28, 2 * Half + 36, 56, 20, Black);
    Star(MidX - Half + 18, MidY, 38, RGB(GOLD), 1);
    TextMid(IntToStr(G.Stars), MidX - Half + 46, MidY, 40, wtBlack, White);
  end;

  procedure Side(N: integer; MidX: single);
  var
    Ground, Ink: TRGB;
    Mic, K, Cols, Rows: integer;
    Small: single;
  begin
    Ground := Party.Colors[N];
    if R.Kind = rkTogether then
      Ground := Mixed;
    Ink := InkOn(Ground);
    Mic := N;
    if Party.OneMic or (R.Kind = rkQuiz) then
      Mic := -1;
    if R.Kind = rkQuiz then
    begin
      // everybody of this side close together, below it their key
      Cols := 0;
      for K := 0 to R.Size - 1 do
        Inc(Cols, Ord(SideOf(R, K) = N));
      Rows := 1;
      if Cols > 2 then
      begin
        Rows := 2;
        Cols := (Cols + 1) div 2;
      end;
      Small := IfThen(Rows = 2, 150, 220);
      Mic := 0;
      for K := 0 to R.Size - 1 do
        if SideOf(R, K) = N then
        begin
          DrawFace(R.Who[K], MidX + (Mic mod Cols - (Cols - 1) / 2) * Small * 1.5,
            Y - 30 + (Mic div Cols) * Small * 1.5, Small, Ground, -1);
          Inc(Mic);
        end;
      KeyCap(QuizKeyLabel(N), MidX - KeyCapW(QuizKeyLabel(N)) / 2, 928);
    end
    else if R.Kind = rkSwap then
    begin
      // the first one hands over to the second one
      DrawFace(R.Who[N], MidX - 200, Y, 230, Ground, Mic);
      DrawFace(R.Who[N + 2], MidX + 200, Y, 230, Ground, -1);
      TextMid('>', MidX, Y + 115, 90, wtBlack, Ink, 1, alCenter);
    end
    else if (R.Kind = rkBoss) and (N = 1) then
    begin
      // all others, close together
      Cols := R.Size - 1;
      Rows := 1;
      if Cols > 3 then
      begin
        Cols := (R.Size) div 2;
        Rows := 2;
      end;
      Small := Min((UIW / 2 - 200) / Cols / 1.32, IfThen(Rows = 2, 148, 210));
      for K := 1 to R.Size - 1 do
        DrawFace(R.Who[K], MidX + 60 + ((K - 1) mod Cols - (Min(Cols, R.Size - 1 - (K - 1) div Cols * Cols) - 1) / 2) * Small * 1.32,
          Y + IfThen(Rows = 1, 40, 14) + (K - 1) div Cols * Small * 1.52, Small, Ground, -1);
      if Mic >= 0 then
        DrawMic(Mic, MidX + 60, Y - 22);
    end
    else
      DrawFace(R.Who[N], MidX, Y, IfThen(R.Kind = rkFinal, 250, 300), Ground, Mic);
    if R.Kind = rkFinal then
      Stars_(R.Who[N], MidX, 926, Ink);
    if (R.Helper >= 0) and (SideOf(R, R.Helper) = N) then
      TextMid(Format(Tr('UI_PT_HELPS'), [R.Who[R.Helper].Name]), MidX, 928, 28, wtLabel, Ink, 1, alCenter);
  end;

begin
  R := Party.Round;
  Mixed := MixOKLab(Party.Colors);
  if (R.Kind = rkTogether) or IsRelay(R) then
    Box(-2, -2, UIW + 4, UIH + 4, 0, Mixed)
  else
  begin
    Box(-2, -2, UIW + 4, UIH + 4, 0, Party.Colors[1]);
    if MixDistance(Party.Colors[0], Party.Colors[1]) < 0.2 then
      Slant(UIW / 2 + 8, Black, 0.5, 1 - 2.4 * (1 - EaseOut(Phase(0, 620))));
    Slant(UIW / 2, Party.Colors[0], 1, 1 - 2.4 * (1 - EaseOut(Phase(0, 620))));
  end;

  Box(-2, -2, UIW + 4, 382, 0, Black);
  S := Format(Tr('UI_PT_ROUND'), [Party.Rules.Played + 1]);
  if R.Kind = rkFinal then
    S := Tr('UI_PT_LAST')
  else if R.Last then
    S := Tr('UI_PT_LAST_ROUND');
  if R.Twice then
  begin
    S := S + ':  ' + Tr('UI_PT_EV_DOUBLE');
    W := TextW(S, 38, wtBold);
    Star(UIW / 2 - W / 2 - 34, 64, 44, RGB(GOLD), 1);
    Star(UIW / 2 + W / 2 + 34, 64, 44, RGB(GOLD), 1);
    TextMid(S, UIW / 2, 64, 38, wtBold, RGB(GOLD), 1, alCenter);
  end
  else
    TextMid(S, UIW / 2, 64, 38, wtLabel, White, 1, alCenter);
  Size := 150;
  while (Size > 80) and (TextW(KindName(R.Kind), Size, wtBlack) > UIW - 2 * UIEdge) do
    Size := Size - 6;
  A := EaseOut(Phase(120, 300));
  TextMid(FitText(KindName(R.Kind), UIW - 2 * UIEdge, Size, wtBlack), UIW / 2, 182 + 24 * (1 - A), Size, wtBlack, White, A, alCenter);
  TextMid(FitText(KindRule(R, Party.OneMic), UIW - 2 * UIEdge, 42, wtLabel), UIW / 2, 304, 42, wtLabel, White,
    EaseOut(Phase(300, 300)), alCenter);

  Y := 480 + 60 * (1 - EaseOut(Phase(200, 420)));
  if IsRelay(R) then
  begin
    DrawCircle(Slice(R.Who, R.Size), Y + 150, Mixed, X, Size);
    if R.Kind = rkFinal then
      for I := 0 to R.Size - 1 do
        Stars_(R.Who[I], X[I], Y + 150 + Size * 0.95 + 26, InkOn(Mixed))
    else
      TextMid(Format(Tr('UI_PT_STARTS'), [R.Who[0].Name]), UIW / 2, 920, 34, wtBold, InkOn(Mixed), 1, alCenter);
    // the microphone jumps from one to the next
    T := 0;
    if not Ini.Calm then
      T := Max(0, (int64(SDL_GetTicks - fSince) - 1200) / 900);
    N := Trunc(T) mod R.Size;
    A := EaseOut(Limit01((Frac(T) - 0.55) / 0.45));
    W := X[N] + (X[(N + 1) mod R.Size] - X[N]) * A;
    Size := Y + 150 - Size / 2 - 34 - 46 * Sin(Pi * A);
    Box(W - 42, Size - 42, 84, 84, 42, Black);
    MicIcon(W - 29, Size - 29, 58, 0);
  end
  else
    for I := 0 to 1 do
      Side(I, UIW * (0.25 + 0.5 * I));
  if R.Kind = rkTogether then
    TextMid('+', UIW / 2, Y + 150, 170, wtBlack, InkOn(Mixed), 1, alCenter)
  else if not IsRelay(R) and not (R.Kind in [rkSwap, rkQuiz]) then
    DrawDemo(UIW / 2, Y + 150, Min(420, UIW / 2 - 360));

  Footer(968);
  if R.Kind = rkQuiz then
    Hint(Tr('HUD_ENTER'), Tr('UI_QZ_START'), SDLK_RETURN)
  else
    Hint(Tr('HUD_ENTER'), Tr('UI_PT_TO_SONGS'), SDLK_RETURN);
  Hint('P', Tr('UI_PT_PEOPLE'), SDLK_P);
  Hint('Esc', Tr('UI_PT_END_YES'), SDLK_ESCAPE);
  DrawHints;
end;

// ---------------------------------------------------------------- something happens

const
  LOT_TIME = 2800;   // ms until the lot has stopped
  STEAL_TIME = 1900;
  WHEEL_TIME = 2600;

function TScreenParty.EventTime: integer;
begin
  case Party.Event.Kind of
    evGift:  Result := LOT_TIME + 500;
    evSteal: Result := STEAL_TIME + 300;
    evOpening: Result := WHEEL_TIME + 400;
    else     Result := 900;
  end;
end;

// The first picture of a party: the kinds of rounds run through and one of them stays.
procedure TScreenParty.DrawOpening;
const
  ROW_H = 170;
var
  Kinds: array of TRoundKind;
  K: TRoundKind;
  N, Goal, Hops: integer;
  At, Y, Size, A, Stopped: single;
  S: UTF8String;

  procedure Names(const Ink: TRGB; Alpha: single);
  var
    I: integer;
    Size: single;
    S: UTF8String;
  begin
    for I := Max(0, Trunc(At) - 2) to Trunc(At) + 3 do
    begin
      S := KindName(Kinds[I mod N]);
      Size := 130;
      if I = Hops then
        Size := Size + 20 * Stopped;
      while (Size > 70) and (TextW(S, Size, wtBlack) > UIW - 2 * UIEdge) do
        Size := Size - 4;
      TextMid(FitText(S, UIW - 2 * UIEdge, Size, wtBlack), UIW / 2, 560 + (I - At) * ROW_H, Size, wtBlack, Ink, Alpha, alCenter);
    end;
  end;

begin
  Kinds := nil;
  Goal := 0;
  for K := Low(TRoundKind) to High(TRoundKind) do
    if CanOpen(K, Party.Rules.Present, Party.Rules.Mics) or (K = Party.Round.Kind) then
    begin
      if K = Party.Round.Kind then
        Goal := Length(Kinds);
      SetLength(Kinds, Length(Kinds) + 1);
      Kinds[High(Kinds)] := K;
    end;
  N := Length(Kinds);
  Hops := Goal + N * Max(2, 14 div N);
  At := (1 - Power(1 - Phase(300, WHEEL_TIME - 300), 3)) * Hops;
  if Trunc(At + 0.5) <> fHop then
  begin
    if fHop >= 0 then
      if fHop = Hops - 1 then
        AudioPlayback.PlaySound(SoundLib.Start)
      else
        AudioPlayback.PlaySound(SoundLib.Option);
    fHop := Trunc(At + 0.5);
  end;
  Stopped := EaseOut(Phase(WHEEL_TIME, 300));

  Box(-2, -2, UIW + 4, UIH + 4, 0, RGB(GOLD));
  if Stopped < 1 then
    Names(Black, 0.5 * (1 - Stopped));
  // the one that counts is in the black band, the names turn white at its edge
  Y := 560 - ROW_H / 2 - 10 * Stopped;
  Size := ROW_H + 20 * Stopped;
  Box(-2, Y, UIW + 4, Size, 0, Black);
  Renderer.SetScissorRect(0, Round((UIH - Y - Size) / UIPixel), ScreenW, Round(Size / UIPixel));
  Renderer.ScissorTest := true;
  Names(White, 1);
  Renderer.ScissorTest := false;
  // over the names that come and go
  Box(-2, -2, UIW + 4, 302, 0, Black);
  A := EaseOut(Phase(0, 320));
  TextMid(Tr('UI_PT_OPENING'), UIW / 2, 156 + 24 * (1 - A), 150, wtBlack, White, A, alCenter);
  S := KindRule(Party.Round, Party.OneMic);
  Size := 60;
  while (Size > 40) and (TextW(S, Size, wtBlack) > UIW - 2 * UIEdge) do
    Size := Size - 2;
  TextMid(FitText(S, UIW - 2 * UIEdge, Size, wtBlack), UIW / 2, 770, Size, wtBlack, Black, Stopped, alCenter);

  Footer(856);
  Hint(Tr('HUD_ENTER'), Tr('HUD_CONTINUE'), SDLK_RETURN);
  Hint('Esc', Tr('UI_PT_END_YES'), SDLK_ESCAPE);
  DrawHints;
end;

procedure TScreenParty.DrawEvent;
const
  TITLES: array[TEventKind] of string = ('UI_PT_EV_DOUBLE', 'UI_PT_EV_DOUBLE', 'UI_PT_EV_STEAL', 'UI_PT_EV_GIFT', 'UI_PT_OPENING');
var
  E: TPartyEvent;
  Ground, Ink: TRGB;
  S: UTF8String;
  X: TPlaces;
  I, N, Goal, Hop, Hops: integer;
  Size, T, A, MidY, X1, X2: single;
  Who: TGuests;

  procedure Count(Stars, MidX, MidY: single);
  var
    Half: single;
    Text: UTF8String;
  begin
    Text := IntToStr(Round(Stars));
    Half := (TextW(Text, 56, wtBlack) + 66) / 2;
    Box(MidX - Half - 22, MidY - 40, 2 * Half + 44, 80, 28, Black);
    Star(MidX - Half + 24, MidY, 52, RGB(GOLD), 1);
    TextMid(Text, MidX - Half + 64, MidY, 56, wtBlack, White);
  end;

begin
  E := Party.Event;
  if E.Kind = evOpening then
  begin
    DrawOpening;
    Exit;
  end;
  Ground := RGB(GOLD);
  if E.Kind = evSteal then
    Ground := RGB($2b2b2b);
  Ink := InkOn(Ground);
  Box(-2, -2, UIW + 4, UIH + 4, 0, Ground);
  Box(-2, -2, UIW + 4, 300, 0, Black);
  A := EaseOut(Phase(0, 320));
  Size := 150;
  while (Size > 80) and (TextW(Tr(TITLES[E.Kind]), Size, wtBlack) > UIW - 2 * UIEdge) do
    Size := Size - 6;
  TextMid(Tr(TITLES[E.Kind]), UIW / 2, 156 + 24 * (1 - A), Size, wtBlack, White, A, alCenter);
  MidY := 560;
  if E.Kind = evGift then
    MidY := 515;
  S := '';

  case E.Kind of
    evDouble:
      begin
        for I := 0 to 1 do
        begin
          A := EaseOut(Phase(200 + 260 * I, 360));
          Box(UIW / 2 - 270 + 290 * I, MidY - 125, 250, 250, 70, Black, A);
          Star(UIW / 2 - 145 + 290 * I, MidY, 190 * A, RGB(GOLD), A);
        end;
        S := Tr('UI_PT_EV_DOUBLE_INFO');
        A := EaseOut(Phase(700, 200));
      end;

    evGift:
      begin
        Who := nil;
        Goal := 0;
        for I := 0 to High(Party.Rules.Guests) do
          if Party.Rules.Guests[I].Here and (Length(Who) < MAX_FACES) then
          begin
            SetLength(Who, Length(Who) + 1);
            Who[High(Who)] := Party.Rules.Guests[I];
          end;
        for I := 0 to High(Who) do
          if Who[I] = E.Lucky then
            Goal := I;
        N := Length(Who);
        // runs along the faces and slows down
        Hops := Goal + N * Max(2, 12 div N);
        Hop := Min(Hops, Trunc((1 - Sqr(1 - Phase(400, LOT_TIME - 400))) * (Hops + 0.999)));
        if (Hop <> fHop) and (Phase(400, 1) = 1) then
        begin
          if (Hop = Hops) and (fHop >= 0) then
            AudioPlayback.PlaySound(SoundLib.Start)
          else if fHop >= 0 then
            AudioPlayback.PlaySound(SoundLib.Option);
          fHop := Hop;
        end;
        // the frame first, the faces are on top
        Size := Min(330, (UIW - 2 * UIEdge) / N);
        X1 := UIW / 2 + (Hop mod N - (N - 1) / 2) * Size;
        Size := Size * 0.68 + 30;
        Box(X1 - Size / 2, MidY - Size / 2, Size, Size, Size * 0.24, Black);
        DrawCircle(Who, MidY, Ground, X, Size);
        A := EaseOut(Phase(LOT_TIME + 100, 360));
        if A > 0 then
        begin
          Box(X1 + Size / 2 - 60, MidY - Size / 2 - 50, 110, 110, 34, Black, A);
          Star(X1 + Size / 2 - 5, MidY - Size / 2 + 5, 84 * A, RGB(GOLD), A);
        end;
        S := Format(Tr('UI_PT_EV_GIFT_INFO'), [E.Lucky.Name]);
      end;

    evSteal:
      begin
        X1 := UIW * 0.27;
        X2 := UIW * 0.73;
        DrawFace(E.Robbed, X1, MidY - 210, 260, Ground, -1);
        DrawFace(E.Lucky, X2, MidY - 210, 260, Ground, -1);
        T := Phase(700, STEAL_TIME - 700);
        Count(E.Robbed.Stars + Ord(T = 0), X1 - 210, MidY - 80);
        Count(E.Lucky.Stars - Ord(T < 1), X2 + 210, MidY - 80);
        A := EaseOut(T);
        // flies over and goes into the number
        Size := 1 - EaseOut(Phase(STEAL_TIME, 200));
        Box(X1 + (X2 - X1) * A - 75, MidY - 80 - 75 - 130 * Sin(Pi * A), 150, 150, 44, Black, Size);
        Star(X1 + (X2 - X1) * A, MidY - 80 - 130 * Sin(Pi * A), 112, RGB(GOLD), Size);
        S := Format(Tr('UI_PT_EV_STEAL_INFO'), [E.Lucky.Name, E.Robbed.Name]);
        A := EaseOut(Phase(STEAL_TIME, 260));
      end;
  end;
  Size := 60;
  while (Size > 40) and (TextW(S, Size, wtBlack) > UIW - 2 * UIEdge) do
    Size := Size - 2;
  TextMid(FitText(S, UIW - 2 * UIEdge, Size, wtBlack), UIW / 2, 794, Size, wtBlack, Ink, A, alCenter);

  Footer(856);
  if E.Kind <> evDouble then
    DrawRanking(916, EaseOut(Phase(EventTime - 200, 260)));
  Hint(Tr('HUD_ENTER'), Tr('HUD_CONTINUE'), SDLK_RETURN);
  Hint('Esc', Tr('UI_PT_END_YES'), SDLK_ESCAPE);
  DrawHints;
end;

procedure TScreenParty.DrawSongs;
var
  I, N: integer;
  Z, X, MidX, Y, W, A, Size, TextSize: single;
  S: TSong;
begin
  FadeBox(0, 0.3 * UIH, 0.6, 0.25);
  FadeBox(0.3 * UIH, 0.62 * UIH, 0.25, 0.3);
  FadeBox(0.62 * UIH, UIH, 0.3, 0.75);
  Headline(Format(Tr('UI_PT_CHOOSES'), [Party.Rules.Chooser(Party.Round).Name]));
  TextMid(FitText(KindName(Party.Round.Kind) + ': ' + KindRule(Party.Round, Party.OneMic), UIW - 2 * UIEdge, 32, wtLabel),
    UIEdge, 190, 32, wtLabel, White, 1, alLeft, 0.8);

  N := Length(Party.Offer);
  W := (UIW - 2 * UIEdge) / 3;
  Size := Min(440, W - 48);
  for I := 0 to N - 1 do
  begin
    S := Party.SongOf(I);
    fGrow[I] := fGrow[I] + (Ord(I = fSong) - fGrow[I]) * Limit01(Step * 16);
    A := EaseOut(Phase(I * 90, 320));
    Z := Size * (1 + 0.07 * fGrow[I]);
    MidX := UIW / 2 + (I - (N - 1) / 2) * W;
    X := MidX - Z / 2;
    Y := 262 + (440 - Z) / 2 + 40 * (1 - A);
    if I = fSong then
      FocusRing(X, Y, Z, Z, 26);
    if Party.Round.Kind = rkMystery then
    begin
      // face down: only a number
      Box(X, Y, Z, Z, 26, White, 0.14 * A);
      TextMid(IntToStr(I + 1), MidX, Y + Z / 2, Z * 0.5, wtBlack, White, A, alCenter);
      Zone(MidX - Size / 2, 250, Size, 620, ID_SONG + I);
      Continue;
    end;
    Cover(S, X, Y, Z, 26, A);
    TextSize := 42;
    while (TextSize > 34) and (TextW(TitleOf(S), TextSize, wtBold) > W - 40) do
      TextSize := TextSize - 1;
    TextMid(FitText(TitleOf(S), W - 40, TextSize, wtBold), MidX, 786, TextSize, wtBold, White, A, alCenter, 0.8);
    TextMid(FitText(S.Artist, W - 40, 32, wtLabel), MidX, 838, 32, wtLabel, White, A, alCenter, 0.8);
    Zone(MidX - Size / 2, 250, Size, 620, ID_SONG + I);
  end;

  if N > 1 then
    Hint(Arrows, Tr('HUD_CHOOSE'), SDLK_RIGHT);
  Hint(Tr('HUD_ENTER'), Tr('UI_SING'), SDLK_RETURN);
  if Party.Dice > 0 then
    Hint('R', Format(Tr('UI_PT_DICE'), [Party.Dice]), SDLK_R);
  Hint('Esc', Tr('UI_BACK'), SDLK_ESCAPE);
  DrawHints;
end;

// one microphone: the second singer
procedure TScreenParty.DrawOther;
var
  Ink: TRGB;
  R: TRound;
  Name, Info: UTF8String;
  I: integer;
  Size: single;
begin
  R := Party.Round;
  Ink := InkOn(Party.Colors[1]);
  Box(-2, -2, UIW + 4, UIH + 4, 0, Party.Colors[1]);
  Name := R.Who[1].Name;
  if R.Kind = rkBoss then
  begin
    Name := Party.RestName;
    Size := 190;
    if R.Size > 5 then
      Size := 130;
    for I := 1 to R.Size - 1 do
      DrawFace(R.Who[I], UIW * 0.22 + (((I - 1) mod 2) - 0.5) * Size * 1.4, 480 - ((R.Size - 1 + 1) div 2) * Size * 0.75 + (I - 1) div 2 * Size * 1.5, Size, Party.Colors[1], -1);
  end
  else
    DrawFace(R.Who[1], UIW * 0.22, 300, 360, Party.Colors[1], -1);
  Size := 110;
  while (Size > 70) and (TextW(Format(Tr('UI_PT_NOW'), [Name]), Size, wtBlack) > UIW * 0.55 - UIEdge) do
    Size := Size - 4;
  TextMid(FitText(Format(Tr('UI_PT_NOW'), [Name]), UIW * 0.55 - UIEdge, Size, wtBlack), UIW * 0.42, 420, Size, wtBlack, Ink);
  if (R.Kind = rkTogether) and (Party.FirstPoints >= R.Target) then
    Info := Tr('UI_PT_NOW_DONE')
  else if R.Kind = rkTogether then
    Info := Format(Tr('UI_PT_NOW_TEAM'), [Thousands(R.Target - Party.FirstPoints)])
  else
    Info := Format(Tr('UI_PT_NOW_INFO'), [R.Who[0].Name, Thousands(Party.FirstPoints)]);
  Paragraph(Info, UIW * 0.42, 540, UIW * 0.55 - UIEdge, 42, 58, wtLabel, Ink);
  Footer(968);
  Hint(Tr('HUD_ENTER'), Tr('UI_SING'), SDLK_RETURN);
  Hint('Esc', Tr('UI_PT_END_YES'), SDLK_ESCAPE);
  DrawHints;
end;

// one microphone for all: how much everybody has hit
procedure TScreenParty.DrawRelay;
var
  R: TRound;
  J: TRoundResult;
  X: TPlaces;
  Size, A, W, Grown: single;
  I, K: integer;
  Ground, Ink: TRGB;
  Text: UTF8String;
begin
  R := Party.Round;
  J := Party.Outcome;
  Ground := MixOKLab(Party.Colors);
  Ink := InkOn(Ground);
  Grown := EaseOut(Phase(300, COUNT_TIME));
  W := Min(330, (UIW - 2 * UIEdge) / R.Size);
  // whoever won stands on black
  A := EaseOut(Phase(COUNT_TIME + 300, 300));
  if J.Winner >= 0 then
    Box(UIW / 2 + (J.Winner - (R.Size - 1) / 2) * W - W / 2 + 6, 252, W - 12, 570, 34, Black, A);
  DrawCircle(Slice(R.Who, R.Size), 400, Ground, X, Size);
  for I := 0 to R.Size - 1 do
  begin
    if I = J.Winner then
    begin
      Text := FitText(R.Who[I].Name, Size * 1.4, Size * 0.22, wtBlack);
      Ink := MixRGB(InkOn(Ground), White, A);
      // its name is on black now
      Box(X[I] - W / 2 + 8, 400 + Size * 0.5 + 12, W - 16, Size * 0.4, 0, Black, A);
      TextMid(Text, X[I], 400 + Size * 0.8, Size * 0.22, wtBlack, Ink, A, alCenter);
    end
    else
      Ink := InkOn(Ground);
    TextMid(Thousands(Round(J.Points[I] * Grown)), X[I], 660, Min(84, W * 0.27), wtBlack, Ink, 1, alCenter);
    if R.Kind <> rkFinal then
      for K := 0 to J.Stars[I] - 1 do
      begin
        A := EaseOut(Phase(COUNT_TIME + 600 + 180 * K, 300));
        Box(X[I] + (K - (J.Stars[I] - 1) / 2) * 62 - 28, 752 - 28, 56, 56, 18, Black, 0.75 * A);
        Star(X[I] + (K - (J.Stars[I] - 1) / 2) * 62, 752, 38 * A, RGB(GOLD), A);
      end;
    A := EaseOut(Phase(COUNT_TIME + 300, 300));
  end;
end;

// everybody with their stars, the first one at the left
procedure TScreenParty.DrawRanking(Y, Alpha: single);
var
  List: TGuests;
  I, N: integer;
  W, X, Size: single;
  P: TProfile;
begin
  List := Party.Rules.Ranking;
  N := Min(Length(List), 10);
  if N = 0 then
    Exit;
  W := Min(340, (UIW - 2 * UIEdge) / N);
  for I := 0 to N - 1 do
  begin
    X := UIEdge + I * W;
    P := TProfile(List[I].Tag);
    Portrait(P.Texture, FaceName(List[I].Name), X, Y - 34, 68, P.Col, Alpha * IfThen(List[I].Here, 1, 0.4));
    if W < 180 then
    begin
      // no room for names, the letters on the faces have to do
      Star(X + 95, Y, 30, RGB(GOLD), Alpha);
      TextMid(IntToStr(List[I].Stars), X + 114, Y, 34, wtBlack, White, Alpha);
      Continue;
    end;
    Size := 28;
    while (Size > 22) and (TextW(List[I].Name, Size, wtBold) > W - 96) do
      Size := Size - 1;
    TextMid(FitText(List[I].Name, W - 96, Size, wtBold), X + 84, Y - 20, Size, wtBold, White, Alpha);
    Star(X + 101, Y + 20, 34, RGB(GOLD), Alpha);
    TextMid(IntToStr(List[I].Stars), X + 128, Y + 20, 38, wtBlack, White, Alpha);
  end;
end;

procedure TScreenParty.DrawResult;
var
  R: TRound;
  J: TRoundResult;
  Cut, Best, Grown: single;
  Title: UTF8String;

  function Names(N: integer): UTF8String;
  begin
    if (R.Kind = rkBoss) and (N = 1) then
      Exit(Party.RestName);
    if R.Kind = rkQuiz then
      Exit(Party.SideNames(N));
    Result := R.Who[N].Name;
    if R.Kind = rkSwap then
      Result := Format(Tr('UI_PT_AND'), [Result, R.Who[N + 2].Name]);
  end;

  procedure Half(N: integer; X, W: single);
  var
    Ink: TRGB;
    K: integer;
    Size, A, TextX: single;
    S: UTF8String;

    procedure Face(G: TGuest; X: single);
    begin
      Box(X, 290, 136, 136, 34, White);
      Portrait(TProfile(G.Tag).Texture, FaceName(G.Name), X + 5, 295, 126, TProfile(G.Tag).Col);
    end;

  begin
    Ink := InkOn(Party.Colors[N]);
    if R.Kind = rkQuiz then
    begin
      // close together, like the others against the leader
      TextX := Min(150, (W - 136) / Max(1, (R.Size + 1) div 2 - 1));
      Size := 0;
      for K := 0 to R.Size - 1 do
        if SideOf(R, K) = N then
        begin
          Face(R.Who[K], X + Size * TextX);
          Size := Size + 1;
        end;
    end
    else if (R.Kind = rkBoss) and (N = 1) then
    begin
      // close together, the name if there is room
      TextX := Min(150, (W - 136) / Max(1, R.Size - 2));
      for K := 1 to R.Size - 1 do
        Face(R.Who[K], X + (K - 1) * TextX);
    end
    else
      Face(R.Who[N], X);
    if ((R.Kind = rkBoss) and (N = 1)) or (R.Kind = rkQuiz) then
    else if R.Kind = rkSwap then
    begin
      Face(R.Who[N + 2], X + 150);
      TextX := X + 306;
      TextMid(FitText(R.Who[N].Name, X + W - TextX, 40, wtBlack), TextX, 330, 40, wtBlack, Ink);
      TextMid(FitText(R.Who[N + 2].Name, X + W - TextX, 40, wtBlack), TextX, 384, 40, wtBlack, Ink);
    end
    else
      TextMid(FitText(R.Who[N].Name, W - 160, 50, wtBlack), X + 160, 355, 50, wtBlack, Ink);

    Size := 210;
    while (Size > 80) and (TextW(Thousands(J.Points[N]), Size, wtBlack) > W) do
      Size := Size - 6;
    TextMid(Thousands(Round(J.Points[N] * Grown)), X - Size * 0.03, 556, Size, wtBlack, Ink);

    // how far from the number, once the points have counted up
    if R.Kind = rkClosest then
    begin
      if J.Points[N] > R.Target then
        S := Format(Tr('UI_PT_OVER'), [Thousands(J.Points[N] - R.Target), Thousands(R.Target)])
      else if J.Points[N] < R.Target then
        S := Format(Tr('UI_PT_UNDER'), [Thousands(R.Target - J.Points[N]), Thousands(R.Target)])
      else
        S := Format(Tr('UI_PT_EXACTLY'), [Thousands(R.Target)]);
      TextMid(FitText(S, W, 36, wtBold), X, 812, 36, wtBold, Ink, EaseOut(Phase(COUNT_TIME + 300, 300)));
    end;

    // whether the line was held, once the points have counted up
    if R.Kind = rkHold then
    begin
      if R.Held[N] then
        S := Tr('UI_PT_HELD')
      else
        S := Tr('UI_PT_FELL');
      TextMid(FitText(S, W, 36, wtBold), X, 812, 36, wtBold, Ink, EaseOut(Phase(COUNT_TIME + 300, 300)));
    end;

    if R.Kind = rkFinal then
      Exit;
    if (R.Helper = N) and (R.Kind <> rkSwap) then
    begin
      TextMid(FitText(Tr('UI_PT_HELPED'), W, 32, wtLabel), X, 730, 32, wtLabel, Ink);
      Exit;
    end;
    // one after the other, when the points have counted up
    for K := 0 to J.Stars[N] - 1 do
    begin
      A := EaseOut(Phase(COUNT_TIME + 600 + 180 * K, 300));
      Box(X + K * 106, 684, 92, 92, 28, Black, 0.75 * A);
      Star(X + K * 106 + 46, 730, 58 * A, RGB(GOLD), A);
    end;
  end;

  // both together: one number, below it what everybody gave
  procedure Team;
  var
    Ink: TRGB;
    I, K: integer;
    X, A: single;
    S: UTF8String;
  begin
    Ink := InkOn(MixOKLab(Party.Colors));
    S := Thousands(Round(Grown * (J.Points[0] + J.Points[1])));
    TextMid(S, UIEdge - 8, 400, 260, wtBlack, Ink);
    TextMid(Format(Tr('UI_PT_OF'), [Thousands(R.Target)]), UIEdge, 562, 44, wtBold, Ink);
    for I := 0 to 1 do
    begin
      X := UIEdge + I * (UIW / 2 - UIEdge);
      Box(X, 664, 136, 136, 34, White);
      Portrait(TProfile(R.Who[I].Tag).Texture, FaceName(R.Who[I].Name), X + 5, 669, 126, TProfile(R.Who[I].Tag).Col);
      TextMid(FitText(R.Who[I].Name, 560, 44, wtBlack), X + 164, 702, 44, wtBlack, Ink);
      TextMid(Thousands(J.Points[I]), X + 164, 764, 36, wtLabel, Ink);
      if I <> R.Helper then
        for K := 0 to J.Stars[I] - 1 do
        begin
          A := EaseOut(Phase(COUNT_TIME + 600 + 180 * K, 300));
          Box(X + 360 + K * 80, 730, 68, 68, 20, Black, 0.75 * A);
          Star(X + 394 + K * 80, 764, 44 * A, RGB(GOLD), A);
        end;
    end;
  end;

begin
  R := Party.Round;
  J := Party.Outcome;
  Grown := EaseOut(Phase(300, COUNT_TIME));
  Best := Max(1, Max(J.Points[0], J.Points[1]));

  // the line moves away from the one with more points
  Cut := UIW / 2;
  if R.Kind <> rkTogether then
    Cut := Cut + (J.Points[0] - J.Points[1]) / Best * UIW * 0.16 * Grown;
  if (R.Kind = rkTogether) or IsRelay(R) then
    Box(-2, -2, UIW + 4, UIH + 4, 0, MixOKLab(Party.Colors))
  else
  begin
    Box(-2, -2, UIW + 4, UIH + 4, 0, Party.Colors[1]);
    if MixDistance(Party.Colors[0], Party.Colors[1]) < 0.2 then
      Slant(Cut + 8, Black, 0.5);
    Slant(Cut, Party.Colors[0]);
  end;

  if R.Kind = rkTogether then
  begin
    Title := Tr('UI_PT_MISSED');
    if J.Made then
      Title := Tr('UI_PT_MADE');
  end
  else if (J.Winner < 0) and (R.Kind = rkFinal) then
    Title := Tr('UI_PT_DRAW_FINAL')
  else if (R.Kind = rkQuiz) and (Max(J.Points[0], J.Points[1]) <= 0) then
    Title := Tr('UI_PT_QUIZ_NONE')
  else if J.Winner < 0 then
    Title := Tr('UI_PT_DRAW')
  else if (R.Kind = rkSwap) or ((R.Kind = rkBoss) and (J.Winner = 1)) or ((R.Kind = rkQuiz) and (Pos(',', Names(J.Winner)) + Pos(' ', Names(J.Winner)) > 0) and (R.Size > 2)) then
    Title := Format(Tr('UI_PT_THEY_WIN'), [Names(J.Winner)])
  else
    Title := Format(Tr('UI_PT_WINS'), [Names(J.Winner)]);
  Box(-2, -2, UIW + 4, 222, 0, Black);
  TextMid(KindName(R.Kind), UIEdge, 56, 36, wtLabel, White);
  if R.Twice then
    TextMid(Tr('UI_PT_EV_DOUBLE'), UIW - UIEdge, 56, 36, wtBold, RGB(GOLD), EaseOut(Phase(COUNT_TIME + 600, 300)), alRight);
  // the points first, then who won
  TextMid(FitText(Title, UIW - 2 * UIEdge, 84, wtBlack), UIEdge, 138, 84, wtBlack, White,
    EaseOut(Phase(COUNT_TIME + 300, 300)));
  if R.Kind = rkTogether then
    Team
  else if IsRelay(R) then
    DrawRelay
  else
  begin
    Half(0, UIEdge, Cut - UIEdge - 110);
    Half(1, Cut + 110, UIW - UIEdge - Cut - 110);
  end;

  Footer(846);
  fSeen := fSeen or (Phase(COUNT_TIME + 900, 300) = 1);
  DrawRanking(912, EaseOut(Phase(COUNT_TIME + 900, 300)));
  if Party.Rules.RoundsLeft = 0 then
    Hint(Tr('HUD_ENTER'), Tr('UI_PT_PODIUM'), SDLK_RETURN)
  else if Party.Rules.IsReplay then
    Hint(Tr('HUD_ENTER'), Tr('UI_PT_ONCE_MORE'), SDLK_RETURN)
  else
    Hint(Tr('HUD_ENTER'), Tr('UI_PT_NEXT'), SDLK_RETURN);
  if Party.CanReview then
    Hint('R', Tr('UI_REVIEW'), SDLK_R);
  Hint('P', Tr('UI_PT_PEOPLE'), SDLK_P);
  Hint('Esc', Tr('UI_PT_END_YES'), SDLK_ESCAPE);
  DrawHints;
end;

function TitleText(const T: TTitle): UTF8String;
begin
  case T.Kind of
    tkStreak: Result := Format(Tr('UI_PT_TITLE_STREAK'), [T.Value]);
    tkRising: Result := Format(Tr('UI_PT_TITLE_RISING'), [Thousands(T.Value)]);
    else      Result := Format(Tr('UI_PT_TITLE_BEST_SONG'), [Thousands(T.Value)]);
  end;
end;

procedure TScreenParty.DrawPodium;
var
  List: TGuests;
  Titles: TTitles;
  I, K, N: integer;
  X, Y, W, H, A, B, NameW, Won, Size: single;
  P: TProfile;
  Won_: TGuests;
  Text: UTF8String;
begin
  List := Party.Rules.Ranking;
  if Length(List) = 0 then
    Exit;
  Won_ := Party.Rules.Winners;
  Titles := PartyTitles(Party.Rules);
  P := TProfile(List[0].Tag);
  Box(-2, -2, UIW + 4, UIH + 4, 0, P.Col);

  // the same number of stars is the same place
  Text := Format(Tr('UI_PT_CHAMPION'), [List[0].Name]);
  if Length(Won_) = 2 then
    Text := Format(Tr('UI_PT_CHAMPIONS'), [Format(Tr('UI_PT_AND'), [Won_[0].Name, Won_[1].Name])])
  else if Length(Won_) > 2 then
    Text := Format(Tr('UI_PT_CHAMPIONS_MANY'), [Length(Won_)]);
  Size := 110;
  while (Size > 70) and (TextW(Text, Size, wtBlack) > UIW - 2 * UIEdge) do
    Size := Size - 4;
  TextMid(FitText(Text, UIW - 2 * UIEdge, Size, wtBlack), UIEdge, 148, Size, wtBlack, InkOn(P.Col), EaseOut(Phase(0, 500)));
  if Length(Won_) = 1 then
  begin
    Box(UIEdge, 270, 560, 560, 130, White);
    Portrait(P.Texture, FaceName(P.Name), UIEdge + 10, 280, 540, P.Col);
  end
  else
  begin
    N := Ceil(Sqrt(Length(Won_)));
    Size := 560 / N;
    for I := 0 to High(Won_) do
    begin
      P := TProfile(Won_[I].Tag);
      Box(UIEdge + (I mod N) * Size, 270 + (I div N) * Size, Size - 14, Size - 14, Size * 0.22, White);
      Portrait(P.Texture, FaceName(P.Name), UIEdge + (I mod N) * Size + 6, 276 + (I div N) * Size, Size - 26, P.Col);
    end;
  end;
  A := EaseOut(Phase(500, 420));
  Box(UIEdge + 420, 690, 170, 170, 50, Black, A);
  Star(UIEdge + 505, 775, 110 * A, RGB(GOLD), A);

  X := UIEdge + 680;
  W := UIW - UIEdge - X;
  N := Min(Length(List), 10);
  H := Min(100, 640 / N);
  NameW := W - 260 - H;
  for I := 0 to N - 1 do
  begin
    Y := 270 + I * H;
    A := EaseOut(Phase(300 + I * 90, 300));
    P := TProfile(List[I].Tag);
    Box(X, Y, W, H - 10, 20, Black, A);
    TextMid(IntToStr(Party.Rules.PlaceOf(List, I)), X + 44, Y + H / 2 - 5, 36, wtBlack, White, A, alCenter);
    Portrait(P.Texture, FaceName(P.Name), X + 86, Y + 8, H - 26, P.Col, A);
    // won the final, a title of the evening: a line below the name
    Text := '';
    if List[I] = Party.Rules.Champion then
      Text := Tr('UI_PT_WON_FINAL');
    K := UPartyTitles.TitleOf(Titles, List[I]);
    if K >= 0 then
    begin
      if Text <> '' then
        Text := Text + '  ·  ';
      Text := Text + TitleText(Titles[K]);
    end;
    // the titles come a moment after the rows
    if K >= 0 then
      B := A * EaseOut(Phase(1400 + K * 500, 400))
    else
      B := A;
    if (Text <> '') and (H > 90) then
    begin
      TextMid(FitText(List[I].Name, NameW, 36, wtBold), X + 100 + H, Y + 27, 36, wtBold, White, A);
      TextMid(FitText(Text, NameW, 26, wtLabel), X + 100 + H, Y + 64, 26, wtLabel, White, B);
    end
    else if Text <> '' then
    begin
      // low rows: beside the name, if there is room
      TextMid(FitText(List[I].Name, NameW, 36, wtBold), X + 100 + H, Y + H / 2 - 5, 36, wtBold, White, A);
      Won := TextW(List[I].Name, 36, wtBold) + 20;
      if Won + TextW(Text, 26) <= NameW then
        TextMid(Text, X + 100 + H + Won, Y + H / 2 - 4, 26, wtLabel, White, B);
    end
    else
      TextMid(FitText(List[I].Name, NameW, 36, wtBold), X + 100 + H, Y + H / 2 - 5, 36, wtBold, White, A);
    Star(X + W - 110, Y + H / 2 - 5, 36, RGB(GOLD), A);
    TextMid(IntToStr(List[I].Stars), X + W - 78, Y + H / 2 - 5, 36, wtBold, White, A);
  end;

  Footer(968);
  Hint(Tr('HUD_ENTER'), Tr('UI_PT_NEW'), SDLK_RETURN);
  Hint('Esc', Tr('UI_PT_LEAVE'), SDLK_ESCAPE);
  DrawHints;
end;

procedure TScreenParty.Paint;
begin
  // a broken song may have left the offer
  fSong := EnsureRange(fSong, 0, Max(0, High(Party.Offer)));
  if WantsPreview and (Display.NextScreen = nil) then
    Preview.Choose(Party.SongOf(fSong))
  else if not WantsPreview and Assigned(Preview.Song) then
    Preview.Stop;
  if not Party.Running and (SDL_GetTicks >= fNextScan) then
  begin
    fNextScan := SDL_GetTicks + 1500;
    CheckMics;
  end;
  Listen(Party.Running and (Party.Stage = stCard) and not fPeople and not Party.OneMic and (Party.Round.Kind <> rkQuiz));
  if not Party.Running then
    DrawSetup
  else if fPeople then
  begin
    Headline(Tr('UI_PT_WHO_IS_HERE'));
    TextMid(FitText(Tr('UI_PT_PEOPLE_INFO'), UIW - 2 * UIEdge, 32, wtLabel), UIEdge, 940, 32, wtLabel, White, 1, alLeft, 0.8);
    DrawPeople;
    Hint(Tr('HUD_ENTER'), Tr('UI_PT_HERE_OR_GONE'), SDLK_RETURN);
    Hint('Esc', Tr('HUD_DONE'), SDLK_ESCAPE);
    DrawHints;
  end
  else
    case Party.Stage of
      stEvent:  DrawEvent;
      stCard:   DrawCard;
      stSongs:  DrawSongs;
      stOther:  DrawOther;
      stResult: DrawResult;
      stPodium: DrawPodium;
    end;
end;

end.

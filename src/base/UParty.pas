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

unit UParty;

{*
 * A party: connects the rules in UPartyRules with profiles, songs and the
 * singing screen. UScreenParty shows it.
 *}

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UIni,
  Classes,
  sdl2,
  UCommon,
  UPartyHold,
  UPartyRules,
  UPartyQuiz,
  UProfiles,
  USong,
  UPartyScores;

type
  TPartyStage = (
    stSetup,
    stEvent,  // something happens before the round
    stCard,   // what comes now and who sings
    stSongs,  // three songs to choose from
    stOther,  // one microphone: the other one sings the same
    stResult,
    stPodium
  );

  TParty = class
    private
      fPool: UTF8String;      // the playlist, '' = all songs
      fCut: TSong;            // has the part of this round instead of its medley
      fMedley: TMedley;
      fSwaps: TTimes;
      fSwapped: integer;
      fPoints: array[0..1] of integer;
      fTwice: boolean;         // the stars of this round, also if it is drawn again
      fTurboAt: real;          // where the double points begin, part of the part
      fTurboFrom, fTurboTo: real; // seconds, 0 = none
      fBase, fBonus: array[0..1] of integer; // points when they began, points on top
      fWon: cardinal;          // a race: when it was won, 0 = not yet
      fTwistFrom, fTwistTo: real; // seconds: where the voice of the record goes, and comes back in a blackout
      fBlackFirst, fBlackLast: integer; // lines of the song without words in a blackout
      fFirstStart: real;       // seconds, the first line of the part
      fPartEnd: real;          // seconds, the end of the last line of the part
      fParty: int64;           // when the party began, for the saved points
      fLines: array[0..1] of UTF8String; // ratings of the lines of this turn, for the saved points
      fKept: array[0..MAX_CREW-1] of TPartyScore; // what each microphone sang, until the round is judged
      fShare: single;          // the voice of the record now, 0..1
      fLevel: single;          // earn your backup: how loud it should be, 0..1
      fHold: THoldLine;        // hold the line: form and who is out
      fTicked: cardinal;
      fColors: array[0..1] of integer;
      fSingers: array[0..IMaxPlayerCount-1] of TProfile; // before the party
      fSingerCount: integer;
      fKeys: array of UTF8String; // QuizKey of every song in Rules.Songs
      procedure Keep(Side, P: integer; Vocals: real);
      procedure Save(Sides: integer);
      procedure SetShare(Value: single);
      procedure Deal;
      procedure Crew;
      procedure Restore;
      function Lines(Song: TSong; out Index: TIntegerDynArray): TLineTimes;
      function Part(Song: TSong; out First, Last: integer; out Long: real): boolean;
      function IsUsable(Index: integer; out Long: real): boolean;
      procedure OfferSongs(Before: TOffer); // not const: Offer itself is handed in
      procedure OutOfSongs;
      procedure FillPool;
      procedure CheckQuiz;
    public
      Running: boolean;       // from the first round to the podium
      Stage: TPartyStage;
      Rules: TPartyRules;
      Round: TRound;
      Event: TPartyEvent;
      Offer: TOffer;          // places in Rules.Songs
      Long: array[0..2] of real; // seconds of the offered parts
      Chosen: integer;        // place in Offer
      Dice: integer;          // throws that are left
      Outcome: TRoundResult;
      Turn: integer;          // one microphone: 0 or 1
      Colors: array[0..1] of TRGB;
      FirstLine: integer;     // of the part
      Quiz: TQuizItems;       // guess the song: the songs of the round
      constructor Create;
      destructor Destroy; override;

      function PoolSize(const Playlist: UTF8String): integer;
      procedure Start(People: TList; const Playlist: UTF8String; Goal: integer);
      procedure NextRound;
      procedure Redraw;        // another round, what happened before it stays
      procedure PeopleChanged; // somebody came or left
      function Come(P: TProfile): TGuest;
      procedure Throw;         // the dice
      function Ready: boolean;  // false: a microphone is gone, the card says what happens now
      procedure Sing(N: integer);
      procedure Again;         // the last round does not count
      procedure Close;

      function OneMic: boolean;
      function FirstPoints: integer; // one microphone: what the first one got
      function SongOf(N: integer): TSong;
      function Song: TSong;
      function CanReview: boolean;
      function PlaceSong(Place: integer): TSong; // a place in Rules.Songs
      procedure QuizOver(Left, Right: integer);   // guess the song was played: the points of both sides

      // called while singing
      procedure BeforeSinging;
      function CutSong(Song: TSong): boolean;
      procedure SongDropped;
      procedure SongFailed;
      procedure SongSung;
      function NextSwap: real; // seconds, 0 = none
      procedure Tick(Now: real);
      function HidesLine(Index: integer): boolean;
      function SinceSwap(Now: real): real;
      function NowName(N: integer): UTF8String; // who has microphone N
      function NextName(N: integer): UTF8String; // who gets microphone N at the next swap
      function NextFace: TProfile;      // in a relay
      function RestName: UTF8String;  // all who sing against the leader
      function SideNames(N: integer): UTF8String; // everybody on side N: "A, B and C"
      function FaceOf(P: integer): TProfile; // at microphone P
      function Bonus(P: integer): integer;
      function OwnsVocals: boolean; // the round turns the voice of the record up and down
      procedure SongOpened; // the song was opened again: our voice share, before it fades in
      function TurboLeft(Now: real): real; // seconds, 0 = no double points now
      function SinceTurbo(Now: real): real;
      procedure LineRated(P, Rating: integer); // 0..8, see TSingHud.LineDone
      function SinceTwist(Now: real): real;    // seconds since the voice went, 999 = not yet
      function SinceLight(Now: real): real;    // seconds since a blackout ended, 999 = not yet
      function InBlackout(Now: real): boolean;
      function BackupLevel: single;             // earn your backup: the voice of the record, 0..1
      function HoldLine(Now: real): single;     // hold the line: its height now, 0..1
      function HoldForm(P: integer): single;    // the form of microphone P, 0..1
      function HoldOut(P: integer): boolean;
      procedure Hold(Points1, Points2: integer); // what is on the screen; ends the song when somebody is out
      procedure Race(Points1, Points2: integer); // what is on the screen
      function RaceWinner: integer; // -1 = nobody yet
  end;

// the first two microphones that can be used
function PartyMics: integer;
procedure CheckMics; // looks whether one was plugged in or out

function KindName(Kind: TRoundKind): UTF8String;
function KindRule(const R: TRound; OneMic: boolean): UTF8String;

var
  Party: TParty;

implementation

uses
  DateUtils,
  Math,
  SysUtils,
  UDisplay,
  UGraphic,
  ULanguage,
  UMusic,
  UPath,
  UPlatform,
  UNote,
  UPlaylist,
  URecord,
  UReview,
  USinging,
  USongs,
  UPopup,
  UUIScreen;

const
  DICE_THROWS = 2;
  FADE_IN = 5;
  FADE_OUT = 2;
  KIND_KEYS: array[TRoundKind] of string = ('DUEL', 'BLIND', 'GAPS', 'TEAM', 'SWAP', 'RACE', 'BOSS', 'POTATO', 'MYSTERY', 'BARE', 'CLOSEST', 'HOLD', 'FINAL', 'QUIZ');
  BLACKOUT_LINES = 3;
  SHARE_FADE = 1.2;  // seconds from full voice to none
  BACKUP_EARN = 0.12; // a good line: about eight of them and the record is silent
  BACKUP_HELP = 0.25; // a bad line: help comes back quicker than it goes
  TURBO = 20;     // seconds of double points
  RACE_END = 2600; // ms to enjoy it

procedure CheckMics;
begin
  if NewInputDevices then
    RefreshAudioInputDevices(aimFast);
end;

function PartyMics: integer;
var
  State: TBooleanDynArray;
begin
  State := nil;
  AudioInputProcessor.CheckPlayersConfig(2, State);
  if TestSinging and not AudioInputProcessor.Fake then
    Result := 2
  else
    Result := Ord(State[0]) + Ord(State[0] and State[1]);
end;

function KindName(Kind: TRoundKind): UTF8String;
begin
  Result := Language.Translate('UI_PT_' + KIND_KEYS[Kind]);
  if Kind = rkBoss then
    Result := Format(Result, [Party.Round.Who[0].Name]);
end;

// one short sentence
function KindRule(const R: TRound; OneMic: boolean): UTF8String;
begin
  Result := Language.Translate('UI_PT_RULE_' + KIND_KEYS[R.Kind]);
  if R.Kind in [rkTogether, rkRace, rkClosest] then
    Result := Format(Result, [Thousands(R.Target)])
  else if R.Kind = rkBoss then
    Result := Format(Result, [R.Who[0].Name])
  else if OneMic and (R.Kind = rkDuel) then
    Result := Language.Translate('UI_PT_RULE_ONE_MIC')
  else if (R.Kind = rkFinal) and Party.Rules.IsReplay then
    Result := Language.Translate('UI_PT_REPLAY');
end;

constructor TParty.Create;
begin
  inherited;
  Rules := TPartyRules.Create;
  fShare := -1;
end;

destructor TParty.Destroy;
begin
  Rules.Free;
  inherited;
end;

// ---------------------------------------------------------------- songs

// a song for two people at any time
function Fits(Song: TSong): boolean;
begin
  Result := Assigned(Song) and not Song.Main and not Song.isDuet and not Song.Relative;
end;

function FindPlaylist(const Name: UTF8String): integer;
begin
  for Result := 0 to High(PlayListMan.Playlists) do
    if PlayListMan.Playlists[Result].Name = Name then
      Exit;
  Result := -1;
end;

function PoolSongs(const Playlist: UTF8String): TIntegerDynArray;
var
  I, N, L: integer;

  procedure Add(Index: integer);
  var
    K: integer;
  begin
    if (Index < 0) or (Index > High(CatSongs.Song)) or not Fits(CatSongs.Song[Index]) then
      Exit;
    if Playlist <> '' then
      for K := 0 to N - 1 do
        if Result[K] = Index then
          Exit;
    Result[N] := Index;
    Inc(N);
  end;

begin
  Result := nil;
  N := 0;
  if Playlist = '' then
  begin
    SetLength(Result, Length(CatSongs.Song));
    for I := 0 to High(CatSongs.Song) do
      Add(I);
  end
  else
  begin
    L := FindPlaylist(Playlist);
    if L < 0 then
      Exit;
    SetLength(Result, Length(PlayListMan.Playlists[L].Items));
    for I := 0 to High(PlayListMan.Playlists[L].Items) do
      Add(PlayListMan.Playlists[L].Items[I].SongID);
  end;
  SetLength(Result, N);
end;

function TParty.PoolSize(const Playlist: UTF8String): integer;
begin
  Result := Length(PoolSongs(Playlist));
end;

procedure TParty.FillPool;
var
  I: integer;
  List: TIntegerDynArray;
  Stat: TSongStat;
begin
  List := PoolSongs(fPool);
  SetLength(Rules.Songs, Length(List));
  SetLength(fKeys, Length(List));
  for I := 0 to High(List) do
    with Rules.Songs[I] do
    begin
      Index := List[I];
      Artist := CatSongs.Song[Index].Artist;
      Year := CatSongs.Song[Index].Year;
      Times := 0;
      Used := false;
      Bare := Assigned(CatSongs.Song[Index].Karaoke) and CatSongs.Song[Index].Karaoke.IsSet;
      Stat := Profiles.StatOf(CatSongs.Song[Index]);
      if Assigned(Stat) then
        Times := Stat.Times;
      fKeys[I] := QuizKey(CatSongs.Song[Index].Title);
    end;
end;

// are there songs for guess the song, with what was sung up to now
procedure TParty.CheckQuiz;
var
  Seed: cardinal;
begin
  // the rounds are not drawn differently because of this question
  Seed := RandSeed;
  Rules.QuizReady := Length(PickQuiz(Rules.Songs, fKeys)) = QUIZ_SONGS;
  RandSeed := Seed;
end;

function TParty.PlaceSong(Place: integer): TSong;
begin
  Result := nil;
  if (Place >= 0) and (Place <= High(Rules.Songs)) then
    Result := CatSongs.Song[Rules.Songs[Place].Index];
end;

procedure TParty.QuizOver(Left, Right: integer);
var
  I: integer;
begin
  for I := 0 to High(Quiz) do
    Rules.Sung(Quiz[I].Song);
  Outcome := Rules.Judge(Round, Left, Right);
  Rules.Book(Round, Outcome);
  fKept[0] := Default(TPartyScore);
  fKept[0].Points := Left;
  fKept[1] := Default(TPartyScore);
  fKept[1].Points := Right;
  Save(2);
  Stage := stResult;
end;

// the lines that give points, Index: which lines of the song these are
function TParty.Lines(Song: TSong; out Index: TIntegerDynArray): TLineTimes;
var
  I, K, N: integer;
  Counts: boolean;
begin
  Result := nil;
  Index := nil;
  if Length(Song.Tracks) = 0 then
    Exit;
  N := 0;
  SetLength(Result, Length(Song.Tracks[0].Lines));
  SetLength(Index, Length(Result));
  for I := 0 to High(Song.Tracks[0].Lines) do
    with Song.Tracks[0].Lines[I] do
    begin
      Counts := false;
      for K := 0 to High(Notes) do
        Counts := Counts or (Notes[K].NoteType <> ntFreestyle);
      if not Counts then
        Continue;
      Result[N].Start := GetTimeFromBeat(Notes[0].StartBeat, Song);
      Result[N].Stop := GetTimeFromBeat(Notes[High(Notes)].StartBeat + Notes[High(Notes)].Duration, Song);
      Index[N] := I;
      Inc(N);
    end;
  SetLength(Result, N);
  SetLength(Index, N);
end;

function TParty.Part(Song: TSong; out First, Last: integer; out Long: real): boolean;
var
  L: TLineTimes;
  Index: TIntegerDynArray;
  I, K: integer;
begin
  Long := 0;
  L := Lines(Song, Index);
  Result := ChoosePart(L, Song.PreviewStart, First, Last);
  if not Result then
    Exit;
  Long := L[Last].Stop - L[First].Start;
  fPartEnd := L[Last].Stop;
  if Round.Kind = rkSwap then
    fSwaps := SwapTimes(L, First, Last)
  else if IsRelay(Round) then
    fSwaps := RelayTimes(L, First, Last, Round.Size);
  // a twist starts where double points would start, a blackout lasts three lines
  fFirstStart := L[First].Start;
  fTwistFrom := 0;
  fTwistTo := 0;
  fBlackFirst := -1;
  fBlackLast := -1;
  for I := First + 1 to Last - 1 do
    if L[I].Start - L[First].Start >= Long * fTurboAt then
    begin
      fTwistFrom := L[I].Start - 0.4;
      K := Min(Last - 1, I + BLACKOUT_LINES - 1);
      fTwistTo := L[K].Stop + 0.2;
      fBlackFirst := Index[I];
      fBlackLast := Index[K];
      Break;
    end;
  fTurboFrom := 0;
  if Round.Turbo then
    for I := First + 1 to Last do
      if L[I].Start - L[First].Start >= Long * fTurboAt then
      begin
        fTurboFrom := L[I].Start - 0.1;
        fTurboTo := fTurboFrom;
        // to the end of a line, with the points for this line
        for K := I to Last do
          if (K = I) or (L[K].Stop - fTurboFrom <= TURBO) then
            fTurboTo := L[K].Stop + 0.4;
        Break;
      end;
  First := Index[First];
  Last := Index[Last];
end;

// reads the notes, broken songs are not offered
function TParty.IsUsable(Index: integer; out Long: real): boolean;
var
  Before: TSong;
  First, Last: integer;
begin
  Before := CurrentSong;
  try
    Result := CatSongs.Song[Index].Analyse(false, false, Singing.RapIsFree, false, 0, true) and
      Part(CatSongs.Song[Index], First, Last, Long) and (not (IsRelay(Round) or (Round.Kind = rkSwap)) or (Length(fSwaps) > 0));
  finally
    CurrentSong := Before;
  end;
end;

procedure TParty.OfferSongs(Before: TOffer);
var
  I, K, Bad: integer;
begin
  Chosen := 0;
  repeat
    Offer := Rules.Offer(Before, Round.Kind = rkGaps, (Round.Kind = rkBare) or (Rules.ForcedTwist > 0));
    Bad := -1;
    for I := 0 to High(Offer) do
      if not IsUsable(Rules.Songs[Offer[I]].Index, Long[I]) then
        Bad := Offer[I];
    if Bad >= 0 then
    begin
      for K := Bad to High(Rules.Songs) - 1 do
      begin
        Rules.Songs[K] := Rules.Songs[K + 1];
        fKeys[K] := fKeys[K + 1];
      end;
      SetLength(Rules.Songs, High(Rules.Songs));
      SetLength(fKeys, Length(Rules.Songs));
    end;
  until Bad < 0;
  if Length(Offer) = 0 then
    OutOfSongs;
end;

// every song was broken, or the drive is gone
procedure TParty.OutOfSongs;
begin
  if Rules.Played > 0 then
    Stage := stPodium
  else
    Close;
  Popup.Error(Language.Translate('UI_PT_NO_SONGS'));
end;

procedure TParty.Throw;
begin
  if Dice = 0 then
    Exit;
  Dec(Dice);
  OfferSongs(Offer);
end;

function TParty.SongOf(N: integer): TSong;
begin
  Result := nil;
  if (N >= 0) and (N <= High(Offer)) and (Offer[N] <= High(Rules.Songs)) then
    Result := CatSongs.Song[Rules.Songs[Offer[N]].Index];
end;

function TParty.Song: TSong;
begin
  Result := SongOf(Chosen);
end;

// ---------------------------------------------------------------- rounds

function TParty.OneMic: boolean;
begin
  Result := Rules.Mics < 2;
end;

function TParty.FirstPoints: integer;
begin
  Result := fPoints[0];
end;

procedure TParty.Start(People: TList; const Playlist: UTF8String; Goal: integer);
var
  I: integer;
begin
  Rules.Clear;
  for I := 0 to People.Count - 1 do
    Rules.Add(TProfile(People[I]).Name, People[I]).Usual := Profiles.UsualScore(TProfile(People[I]));
  Rules.Goal := Goal;
  fPool := Playlist;
  Move(Singers, fSingers, SizeOf(fSingers));
  fSingerCount := SingerCount;
  Running := true;
  fParty := DateTimeToUnix(Now);
  Singing := Default(TSinging);
  FillPool;
  NextRound;
end;

procedure TParty.NextRound;
begin
  CheckMics;
  Rules.Mics := Max(1, PartyMics);
  fTwice := false;
  Event := Default(TPartyEvent);
  if Rules.RoundsLeft = 0 then
  begin
    Stage := stPodium;
    Exit;
  end;
  CheckQuiz;
  Round := Rules.Draw;
  Event := Rules.DrawEvent(Round);
  fTwice := Round.Twice;
  Stage := stCard;
  if Event.Kind <> evNone then
    Stage := stEvent;
  Deal;
end;

procedure TParty.Redraw;
begin
  CheckMics;
  Rules.Mics := Max(1, PartyMics);
  if Rules.RoundsLeft = 0 then
  begin
    Stage := stPodium;
    Exit;
  end;
  if Round.Kind = rkQuiz then
    Rules.SkipQuiz;
  CheckQuiz;
  Round := Rules.Draw;
  Round.Twice := (fTwice or Round.Last) and (Round.Kind <> rkFinal);
  Stage := stCard;
  Deal;
end;

// songs and colors for the round
procedure TParty.Deal;
var
  I: integer;
begin
  Turn := 0;
  Dice := DICE_THROWS;
  fTurboAt := 0.4 + Random * 0.25;
  Quiz := nil;
  Offer := nil;
  if Round.Kind = rkQuiz then
  begin
    Dice := 0;
    Quiz := PickQuiz(Rules.Songs, fKeys);
  end
  else
    OfferSongs(nil);
  if (Length(Rules.Songs) <= Length(Offer)) or (Round.Kind = rkMystery) then
    Dice := 0; // there are no others, or nobody knows what they are
  if (Length(Offer) = 0) and (Length(Quiz) = 0) then
    Exit;
  // both at once, so that they get different colors
  Singers[0] := Round.Who[0].Tag;
  Singers[1] := Round.Who[1].Tag;
  SingerCount := 2;
  ApplySingers;
  for I := 0 to 1 do
  begin
    fColors[I] := Ini.SingColor[I];
    Colors[I] := GetPlayerColor(fColors[I]);
  end;
end;

procedure TParty.PeopleChanged;
var
  I: integer;
  Gone: boolean;
begin
  if Stage = stResult then
    Exit;
  Gone := Rules.Present < 2;
  for I := 0 to Round.Size - 1 do
    Gone := Gone or not Round.Who[I].Here;
  // somebody who came sings along if it is a round for everybody
  if Gone or ((Round.Kind in [rkBoss, rkPotato, rkQuiz]) and (Rules.Present <> Round.Size)) then
    Redraw;
end;

function TParty.Come(P: TProfile): TGuest;
begin
  Result := Rules.Find(P);
  if Result = nil then
  begin
    Result := Rules.Add(P.Name, P);
    Result.Usual := Profiles.UsualScore(P);
  end;
  Rules.Come(Result);
end;

// who stands at the microphones
procedure TParty.Crew;
var
  I: integer;
begin
  for I := 0 to High(Singers) do
    Singers[I] := nil;
  if OneMic or IsRelay(Round) then
  begin
    Singers[0] := Round.Who[Turn].Tag;
    SingerCount := 1;
  end
  else
  begin
    Singers[0] := Round.Who[0].Tag;
    Singers[1] := Round.Who[1].Tag;
    SingerCount := 2;
  end;
  ApplySingers;
  for I := 0 to PlayersPlay - 1 do
  begin
    Ini.SingColor[I] := fColors[I + Turn];
    Ini.PlayerColor[I] := fColors[I + Turn];
    if (Round.Kind = rkBoss) and (I + Turn = 1) then
      Player[I].Name := RestName;
  end;
end;

function TParty.Ready: boolean;
begin
  CheckMics;
  Result := PartyMics >= Rules.Mics;
  if Result or (PartyMics = 0) then
    Exit;
  Rules.Mics := 1;
  if Round.Kind in [rkRace, rkSwap, rkClosest, rkHold] then
    Redraw
  else
    Stage := stCard;
end;

procedure TParty.Sing(N: integer);
begin
  N := EnsureRange(N, 0, Max(0, High(Offer)));
  if Turn = 0 then
    Chosen := N;
  fSwapped := 0;
  fWon := 0;
  FillChar(fBase, SizeOf(fBase), 0);
  FillChar(fBonus, SizeOf(fBonus), 0);
  SetLength(PlaylistMedley.Song, 1);
  PlaylistMedley.Song[0] := Rules.Songs[Offer[Chosen]].Index;
  PlaylistMedley.NumMedleySongs := 1;
  Singing.Medley := true;
end;

procedure TParty.BeforeSinging;
begin
  Crew;
  ScreenSing.NotesVisible := Round.Kind <> rkBlind;
end;

// called after the song was read: it gets our part
function TParty.CutSong(Song: TSong): boolean;
var
  First, Last: integer;
  Seconds: real;
begin
  Result := Part(Song, First, Last, Seconds);
  if not Result then
    Exit;
  // its track without the voice did not open: not for this round, and not again this evening
  if (Round.Kind = rkBare) and not AudioPlayback.HasInstrumentalTrack then
  begin
    Rules.Songs[Offer[Chosen]].Bare := false;
    Exit(false);
  end;
  fLines[0] := '';
  fLines[1] := '';
  fHold.Start;
  if Turn = 0 then
    // only where the track without the voice really plays, and the voice is loud enough to miss it
    Round.Twist := Rules.TwistFor(Round, AudioPlayback.HasInstrumentalTrack and (Ini.VocalsVolume > 30));
  if (Round.Twist in [twDropOut, twBlackout]) and (fTwistFrom <= 0) then
    Round.Twist := twNone;
  fLevel := 1;
  fShare := -1;
  fTicked := 0;
  FirstLine := First;
  fCut := Song;
  fMedley := Song.Medley;
  Song.Medley.Source := msTag;
  Song.Medley.StartBeat := Song.Tracks[0].Lines[First].Notes[0].StartBeat;
  with Song.Tracks[0].Lines[Last] do
    Song.Medley.EndBeat := Notes[High(Notes)].StartBeat + Notes[High(Notes)].Duration;
  Song.Medley.FadeIn_time := FADE_IN;
  Song.Medley.FadeOut_time := FADE_OUT;
end;

// the song goes back to the medley part it had
procedure TParty.Restore;
begin
  if fShare >= 0 then
    AudioPlayback.SetVocalsBalance(Ini.VocalsVolume / 100);
  fShare := -1;
  if Assigned(fCut) then
    fCut.Medley := fMedley;
  fCut := nil;
  Singing.Medley := false;
end;

procedure TParty.SongDropped;
begin
  Restore;
  Stage := stSongs;
  Turn := 0;
  Display.FadeTo(@ScreenParty);
end;

// The song could not be opened. The message is shown already, the other songs stay.
procedure TParty.SongFailed;
begin
  Restore;
  Stage := stSongs;
  Turn := 0;
  Rules.Songs[Offer[Chosen]].Used := true;
  OfferSongs(Offer);
end;

procedure TParty.SongSung;
var
  I, K, Side: integer;
  Points: array[0..MAX_CREW-1] of integer;
  Hit, Long: array[0..MAX_CREW-1] of real;
  Vocals: real;
begin
  Vocals := fShare;
  if Vocals < 0 then
    Vocals := Ini.VocalsVolume / 100;
  Restore;
  if IsRelay(Round) then
  begin
    // everybody has other lines: what counts is how much of them was hit
    FillChar(Hit, SizeOf(Hit), 0);
    FillChar(Long, SizeOf(Long), 0);
    for I := 0 to High(Review.Lines[0]) do
      with Review.Lines[0][I] do
      begin
        Side := 0;
        for K := 0 to High(fSwaps) do
          Side := Side + Ord(Start >= fSwaps[K] - 0.05);
        Side := Side mod Round.Size;
        Hit[Side] := Hit[Side] + Share * (Stop - Start);
        Long[Side] := Long[Side] + Stop - Start;
      end;
    for I := 0 to High(Points) do
      Points[I] := System.Round(Hit[I] / Max(0.01, Long[I]) * 100) * 100;
    Rules.Sung(Offer[Chosen]);
    Outcome := Rules.Judge(Round, Points);
    Rules.Book(Round, Outcome);
    for I := 0 to Min(SidesOf(Round), Length(fKept)) - 1 do
    begin
      fKept[I] := Default(TPartyScore);
      fKept[I].Points := Points[I];
      fKept[I].Vocals := Vocals;
    end;
    Save(Min(SidesOf(Round), Length(fKept)));
    Stage := stResult;
    Display.FadeTo(@ScreenParty);
    Exit;
  end;

  // a race ends with the points that everybody has seen
  if fWon = 0 then
  begin
    fPoints[Turn] := Player[0].ScoreTotalInt + fBonus[0];
    if not OneMic then
      fPoints[1] := Player[1].ScoreTotalInt + fBonus[1];
  end;
  if OneMic then
    Keep(Turn, 0, Vocals)
  else
  begin
    Keep(0, 0, Vocals);
    Keep(1, 1, Vocals);
  end;
  if OneMic and (Turn = 0) then
  begin
    Turn := 1;
    Stage := stOther;
  end
  else
  begin
    Rules.Sung(Offer[Chosen]);
    Round.Held[0] := not fHold.Out[0];
    Round.Held[1] := not fHold.Out[1];
    Outcome := Rules.Judge(Round, fPoints[0], fPoints[1]);
    Rules.Book(Round, Outcome);
    Save(2);
    Stage := stResult;
  end;
  Display.FadeTo(@ScreenParty);
end;

// what microphone P sang on this side, before the round is judged
procedure TParty.Keep(Side, P: integer; Vocals: real);
begin
  fKept[Side] := Default(TPartyScore);
  fKept[Side].Turn := IfThen(OneMic, Side + 1, 1);
  fKept[Side].Mic := P + 1;
  fKept[Side].Points := fPoints[Side];
  fKept[Side].Bonus := fBonus[P];
  fKept[Side].Notes := Player[P].ScoreInt;
  fKept[Side].LineBonus := Player[P].ScoreLineInt;
  fKept[Side].Golden := Player[P].ScoreGoldenInt;
  fKept[Side].Lines := fLines[P];
  fKept[Side].Vocals := Vocals;
end;

// one row for each side of the round, apart from the high scores; never shown
procedure TParty.Save(Sides: integer);
const
  TWISTS: array[TTwist] of string = ('', 'turbo', 'dropout', 'backup', 'blackout');
  EVENTS: array[TEventKind] of string = ('', 'double', 'steal', 'gift', 'opening');
var
  I, K: integer;
  S: TPartyScore;
begin
  for I := 0 to Sides - 1 do
  begin
    S := fKept[I];
    S.Party := fParty;
    S.Round := Rules.Played;
    S.Kind := LowerCase(KIND_KEYS[Round.Kind]);
    S.Twist := TWISTS[Round.Twist];
    S.Event := EVENTS[Event.Kind];
    if Assigned(Song) then
    begin
      S.Artist := Song.Artist;
      S.Title := Song.Title;
    end;
    S.PartStart := fFirstStart;
    S.PartEnd := fPartEnd;
    S.ProfileID := -1;
    S.Name := '';
    for K := 0 to Round.Size - 1 do
      if SideOf(Round, K) = I then
      begin
        if S.Name <> '' then
          S.Name := S.Name + '+'
        else if Assigned(Round.Who[K].Tag) then
          S.ProfileID := TProfile(Round.Who[K].Tag).ID;
        S.Name := S.Name + Round.Who[K].Name;
      end;
    if Pos('+', S.Name) > 0 then
      S.ProfileID := -1;
    S.Turbo := Round.Turbo;
    S.Target := Round.Target;
    S.Made := -1;
    if Round.Kind = rkTogether then
      S.Made := Ord(Outcome.Made);
    S.Won := Outcome.Winner = I;
    S.Stars := Outcome.Stars[I];
    AddPartyScore(S);
  end;
end;

procedure TParty.Again;
begin
  Rules.Undo;
  Turn := 0;
  Stage := stSongs;
end;

procedure TParty.Close;
begin
  Restore;
  Running := false;
  Stage := stSetup;
  Review.Drop;
  Move(fSingers, Singers, SizeOf(fSingers));
  SingerCount := fSingerCount;
  ApplySingers;
end;

// with two microphones everybody is in the review, with handed over ones nobody knows who sang a line
function TParty.CanReview: boolean;
begin
  Result := not OneMic and not (Round.Kind in [rkSwap, rkQuiz]) and not IsRelay(Round) and Review.Has(Song);
end;

// ---------------------------------------------------------------- while singing

function TParty.NextSwap: real;
begin
  Result := 0;
  if Running and (IsRelay(Round) or (Round.Kind = rkSwap)) and (fSwapped <= High(fSwaps)) then
    Result := fSwaps[fSwapped];
end;

function TParty.SinceSwap(Now: real): real;
begin
  Result := 999;
  if Running and (IsRelay(Round) or (Round.Kind = rkSwap)) and (fSwapped > 0) then
    Result := Now - fSwaps[fSwapped - 1];
end;

// place in Round.Who
function WhoAt(const R: TRound; N, Swapped: integer): integer;
begin
  Result := N;
  if IsRelay(R) then
    Result := Swapped mod R.Size
  else if R.Kind = rkSwap then
    Result := N + 2 * (Swapped mod 2);
end;

function TParty.NowName(N: integer): UTF8String;
begin
  Result := Round.Who[WhoAt(Round, N, fSwapped)].Name;
end;

function TParty.NextName(N: integer): UTF8String;
begin
  Result := Round.Who[WhoAt(Round, N, fSwapped + 1)].Name;
end;

function TParty.NextFace: TProfile;
begin
  Result := Round.Who[WhoAt(Round, 0, fSwapped + 1)].Tag;
end;

function TParty.RestName: UTF8String;
begin
  if Round.Size = 3 then
    Result := Format(Language.Translate('UI_PT_AND'), [Round.Who[1].Name, Round.Who[2].Name])
  else
    Result := Language.Translate('UI_PT_REST');
end;

function TParty.SideNames(N: integer): UTF8String;
var
  I: integer;
  List: array of UTF8String;
begin
  List := nil;
  for I := 0 to Round.Size - 1 do
    if SideOf(Round, I) = N then
    begin
      SetLength(List, Length(List) + 1);
      List[High(List)] := Round.Who[I].Name;
    end;
  Result := '';
  for I := 0 to High(List) do
    if I = 0 then
      Result := List[I]
    else if I = High(List) then
      Result := Format(Language.Translate('UI_PT_AND'), [Result, List[I]])
    else
      Result := Result + ', ' + List[I];
end;

// those who share a microphone take turns on the picture
function TParty.FaceOf(P: integer): TProfile;
begin
  Result := Singers[P];
  if (Round.Kind = rkBoss) and (P + Turn = 1) then
    Result := Round.Who[1 + (SDL_GetTicks div 2500) mod cardinal(Round.Size - 1)].Tag;
end;

// hands the microphones over, counts double points
procedure TParty.SetShare(Value: single);
begin
  fShare := EnsureRange(Value, 0, 1);
  AudioPlayback.SetVocalsBalance(fShare);
end;

procedure TParty.Tick(Now: real);
var
  I, Who: integer;
  Target, Step, Next: single;
begin
  if fWon <> 0 then
  begin
    if SDL_GetTicks - fWon > RACE_END then
      ScreenSing.Finish;
    Exit;
  end;
  // the voice of the record, faded
  if OwnsVocals then
  begin
    Target := Ini.VocalsVolume / 100;
    case Round.Twist of
      twDropOut:  if Now >= fTwistFrom then Target := 0;
      twBlackout: if InBlackout(Now) then Target := 0;
      twBackup:   Target := Target * fLevel;
    end;
    if Round.Kind = rkBare then
      Target := 0;
    Step := 0;
    if fTicked <> 0 then
      Step := (SDL_GetTicks - fTicked) / 1000 / SHARE_FADE;
    fTicked := SDL_GetTicks;
    // the sing screen opens the song a second time before it starts, which sets the voice back
    // to the setting: compare with what is really heard, not only with what we set
    Next := NextShare(fShare, Target, IfThen(Round.Kind = rkBare, 0, Ini.VocalsVolume / 100), Step);
    if (fShare < 0) or ShareLost(Next, AudioPlayback.GetVocalsBalance) then
      SetShare(Next)
    else
      fShare := Next;
  end;

  if Round.Turbo and (fTurboFrom > 0) then
    for I := 0 to Min(1, High(Player)) do
      if Now < fTurboFrom then
        fBase[I] := Player[I].ScoreTotalInt
      else if Now <= fTurboTo then
        fBonus[I] := Max(0, Player[I].ScoreTotalInt - fBase[I]);

  if (NextSwap = 0) or (Now < NextSwap) then
    Exit;
  Inc(fSwapped);
  for I := 0 to High(Player) do
  begin
    Who := WhoAt(Round, I, fSwapped);
    Singers[I] := Round.Who[Who].Tag;
    Player[I].Name := Round.Who[Who].Name;
    Player[I].Level := Singers[I].Level;
    ScreenSing.PlayerNames[I + 1] := Round.Who[Who].Name;
  end;
end;

procedure TParty.SongOpened;
begin
  if not OwnsVocals then
    Exit;
  if fShare < 0 then
    fShare := IfThen(Round.Kind = rkBare, 0, Ini.VocalsVolume / 100);
  AudioPlayback.SetVocalsBalance(fShare);
end;

function TParty.OwnsVocals: boolean;
begin
  Result := Running and ((Round.Kind = rkBare) or (Round.Twist in [twDropOut, twBackup, twBlackout]));
end;

function TParty.Bonus(P: integer): integer;
begin
  Result := 0;
  if Running and (P <= High(fBonus)) then
    Result := fBonus[P];
end;

function TParty.TurboLeft(Now: real): real;
begin
  Result := 0;
  if Running and Round.Turbo and (fTurboFrom > 0) and (Now >= fTurboFrom) and (Now < fTurboTo) then
    Result := fTurboTo - Now;
end;

function TParty.SinceTurbo(Now: real): real;
begin
  Result := 999;
  if TurboLeft(Now) > 0 then
    Result := Now - fTurboFrom;
end;

// a good line takes some of the voice away, a bad one brings it back; both microphones count
procedure TParty.LineRated(P, Rating: integer);
begin
  if Running and (P in [0, 1]) then
  begin
    if fLines[P] <> '' then
      fLines[P] := fLines[P] + ',';
    fLines[P] := fLines[P] + IntToStr(Rating);
  end;
  if Running and (Round.Kind = rkHold) and (fWon = 0) then
    fHold.Rated(P, Rating, LyricsState.GetCurrentTime(), fFirstStart, fPartEnd);
  if not Running or (Round.Twist <> twBackup) then
    Exit;
  if Rating >= 6 then
    fLevel := EnsureRange(fLevel - BACKUP_EARN / Max(1, PlayersPlay), 0, 1)
  else if Rating <= 3 then
    fLevel := EnsureRange(fLevel + BACKUP_HELP / Max(1, PlayersPlay), 0, 1);
end;

function TParty.SinceTwist(Now: real): real;
begin
  Result := 999;
  if Running and (Round.Twist in [twDropOut, twBlackout]) and (Now >= fTwistFrom) then
    Result := Now - fTwistFrom
  else if Running and (Round.Twist = twBackup) and (Now >= fFirstStart - 1) then
    Result := Now - fFirstStart + 1; // told when the singing begins
end;

function TParty.SinceLight(Now: real): real;
begin
  Result := 999;
  if Running and (Round.Twist = twBlackout) and (Now >= fTwistTo) then
    Result := Now - fTwistTo;
end;

function TParty.InBlackout(Now: real): boolean;
begin
  Result := Running and (Round.Twist = twBlackout) and (Now >= fTwistFrom) and (Now < fTwistTo);
end;

function TParty.BackupLevel: single;
begin
  Result := fLevel;
end;

function TParty.HoldLine(Now: real): single;
begin
  Result := fHold.LineAt(Now, fFirstStart, fPartEnd);
end;

function TParty.HoldForm(P: integer): single;
begin
  Result := fHold.Form[EnsureRange(P, 0, 1)];
end;

function TParty.HoldOut(P: integer): boolean;
begin
  Result := fHold.Out[EnsureRange(P, 0, 1)];
end;

procedure TParty.Hold(Points1, Points2: integer);
begin
  if (Round.Kind <> rkHold) or (fWon <> 0) or (fHold.InCount = 2) then
    Exit;
  fPoints[0] := Points1;
  fPoints[1] := Points2;
  fWon := SDL_GetTicks;
  AudioPlayback.Fade(RACE_END / 1000, 0);
  AudioPlayback.PlaySound(SoundLib.Start);
end;

procedure TParty.Race(Points1, Points2: integer);
begin
  if (Round.Kind <> rkRace) or (fWon <> 0) or (Max(Points1, Points2) < Round.Target) then
    Exit;
  fPoints[0] := Points1;
  fPoints[1] := Points2;
  fWon := SDL_GetTicks;
  AudioPlayback.Fade(RACE_END / 1000, 0);
  AudioPlayback.PlaySound(SoundLib.Start);
end;

function TParty.RaceWinner: integer;
begin
  Result := -1;
  if fWon = 0 then
    Exit;
  Result := Ord(fPoints[1] > fPoints[0]);
  // hold the line: whoever is still in; both out at once: the points
  if (Round.Kind = rkHold) and (fHold.InCount = 1) then
    Result := Ord(fHold.Out[0]);
end;

// the second line, the fourth line ...
function TParty.HidesLine(Index: integer): boolean;
begin
  Result := Running and (((Round.Kind = rkGaps) and (Index > FirstLine) and Odd(Index - FirstLine)) or
    ((Round.Twist = twBlackout) and (Index >= fBlackFirst) and (Index <= fBlackLast)));
end;

end.

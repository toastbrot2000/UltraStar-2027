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

unit UScreenReview;

{*
 * A short film of the song that was just sung: whole passages of every singer
 * with sound, video and the notes that were hit. One passage turns into the
 * next without a gap. Two decks take turns: while one plays, the other one
 * is already at the place where the next passage begins.
 *}

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  Classes,
  UCommon,
  UMenu,
  UIni,
  UMusic,
  URenderer,
  UReview,
  USong,
  UUIScreen;

type
  // brings a deck to its place, without holding up the picture
  TCueThread = class(TThread)
    private
      fSound: TAudioPlaybackStream;
      fVideo: IVideo;
      fTime, fVideoTime: real;
    protected
      procedure Execute; override;
  end;

  TDeck = record
    Sound: TAudioPlaybackStream;
    Video: IVideo;
    Cue: TCueThread;
    Clip: TClip;
    Index: integer;   // in the film, -1 = a passage that somebody has chosen
    Loaded: boolean;  // has a clip
    Seen: boolean;    // the video shows a picture of this clip
    Light: single;    // of the video, 0..1
    Now: real;        // position in the song
  end;

  TScreenReview = class(TUIScreen)
    private
      fSong: TSong;
      fDecks: array[0..1] of TDeck;
      fCur: integer;          // the deck that plays
      fAt: integer;           // place in the film
      fRuns, fPaused, fOver: boolean;
      fTurn: cardinal;        // since when the decks change, 0 = they do not
      fTurnTime: single;      // seconds
      fWish: boolean;         // somebody wants the other deck as soon as it is there
      fWishSince: cardinal;
      fNext: TClip;           // wanted, but the decks are changing
      fNextIndex: integer;
      fHasNext: boolean;
      fView: integer;         // whose notes are shown
      fLine: integer;
      fLineSince: cardinal;
      fD: integer;            // the deck that is drawn
      fP, fL: integer;        // the singer and the line that are drawn
      fLight: single;         // of the stage, 0..1
      procedure Load(D: integer; const Clip: TClip; Index: integer);
      function Cued(D: integer): boolean;
      procedure Uncue(D: integer);
      procedure Ahead;
      procedure Turn(Seconds: single);
      procedure Choose(const Clip: TClip; Index: integer);
      procedure Follow;
      procedure Leave;
      procedure Jump(Dir: integer);
      function Volume: single;
      function Intro: single;
      function Cur: TSungLine;
      function Beat: single;
      function ColorOf(P: integer): TRGB;
      procedure DrawVideo(D: integer; Alpha: single);
      procedure DrawDeck(D, P, Line: integer; Alpha: single);
      procedure DrawTitle;
      procedure DrawLights;
      procedure DrawWho;
      procedure DrawNotes;
      procedure DrawWords;
    protected
      procedure Paint; override;
      procedure Key(K: cardinal); override;
      procedure Say(var S: TSpoken); override;
      function BackSong: TSong; override;
    public
      constructor Create; override;
      procedure OnShow; override;
      procedure OnShowFinish; override;
      procedure OnHide; override;
  end;

implementation

uses
  UAccessibility,
  sdl2,
  Math,
  SysUtils,
  UCanvas,
  UGraphic,
  ULog,
  UNote,
  UParty,
  UPath,
  UProfiles;

const
  SKIP_FADE = 0.45;  // s, when somebody does not want to wait
  END_FADE = 1.2;
  PATIENCE = 900;    // ms until a passage begins without its picture
  LANE_Y = 400;
  LANE_H = 300;
  NOTE_H = 44;
  STAR_GOLD: cardinal = $ffd44a;
  NAMES: array[TClipKind] of string = ('UI_RV_BEST', 'UI_RV_PERFECT', 'UI_RV_GOLD', 'UI_RV_GOOD', 'UI_RV_WEAK');

// ---------------------------------------------------------------- the decks

procedure TCueThread.Execute;
begin
  try
    if Assigned(fSound) then
      fSound.Position := fTime;
    if Assigned(fVideo) then
    begin
      fVideo.Position := fVideoTime;
      while not Terminated and not fVideo.Prepare(fVideoTime, 20) do ;
    end;
  except
    on E: Exception do
      Log.LogError('Could not go to ' + FloatToStr(fTime) + ': ' + E.Message, 'TScreenReview');
  end;
end;

procedure TScreenReview.Uncue(D: integer);
begin
  if not Assigned(fDecks[D].Cue) then
    Exit;
  fDecks[D].Cue.Terminate;
  fDecks[D].Cue.WaitFor;
  FreeAndNil(fDecks[D].Cue);
end;

// the deck is at its place
function TScreenReview.Cued(D: integer): boolean;
begin
  with fDecks[D] do
  begin
    if Assigned(Cue) and Cue.Finished then
      Uncue(D);
    Result := Loaded and not Assigned(Cue);
  end;
end;

procedure TScreenReview.Load(D: integer; const Clip: TClip; Index: integer);
begin
  Uncue(D);
  if Assigned(fDecks[D].Sound) then
    fDecks[D].Sound.Stop;
  fDecks[D].Clip := Clip;
  fDecks[D].Index := Index;
  fDecks[D].Loaded := true;
  fDecks[D].Seen := false;
  fDecks[D].Light := 0;
  fDecks[D].Now := Clip.From;
  fDecks[D].Cue := TCueThread.Create(true);
  fDecks[D].Cue.fSound := fDecks[D].Sound;
  fDecks[D].Cue.fVideo := fDecks[D].Video;
  fDecks[D].Cue.fTime := Clip.From;
  fDecks[D].Cue.fVideoTime := Max(0, fSong.VideoGAP + Clip.From);
  fDecks[D].Cue.Start;
end;

// the other deck gets what comes next
procedure TScreenReview.Ahead;
begin
  fDecks[1 - fCur].Loaded := false;
  if fAt < High(Review.Clips) then
    Load(1 - fCur, Review.Clips[fAt + 1], fAt + 1);
end;

function TScreenReview.Volume: single;
begin
  Result := Ini.AudioVolume / 100;
end;

procedure TScreenReview.Turn(Seconds: single);
begin
  if not Cued(1 - fCur) then
    Log.LogInfo('A passage begins before it is ready', 'TScreenReview');
  if Assigned(fDecks[fCur].Sound) then
    fDecks[fCur].Sound.Fade(Seconds, 0);
  fCur := 1 - fCur;
  with fDecks[fCur] do
  begin
    if Index >= 0 then
      fAt := Index;
    if Assigned(Sound) then
    begin
      Sound.Volume := 0;
      Sound.FadeIn(Seconds, Volume);
    end;
    fView := Clip.Player;
    fLine := Review.LineAt(fView, Clip, Now);
  end;
  fLineSince := 0;
  fTurn := SDL_GetTicks;
  fTurnTime := Seconds;
  fWish := false;
end;

// what somebody has chosen, as soon as the other deck is there
procedure TScreenReview.Choose(const Clip: TClip; Index: integer);
begin
  if fOver or not fRuns then
    Exit;
  if fPaused then
    Key(SDLK_RETURN);
  // a change is never cut off
  fHasNext := fTurn <> 0;
  fNext := Clip;
  fNextIndex := Index;
  if fHasNext then
    Exit;
  if not (fDecks[1 - fCur].Loaded and (fDecks[1 - fCur].Index = Index) and (Index >= 0)) then
    Load(1 - fCur, Clip, Index);
  fWish := true;
  fWishSince := SDL_GetTicks;
end;

constructor TScreenReview.Create;
begin
  inherited;
  Back := bdRead;
end;

function TScreenReview.BackSong: TSong;
begin
  Result := fSong;
end;

function TScreenReview.ColorOf(P: integer): TRGB;
begin
  Result := GetPlayerColor(Ini.PlayerColor[P]);
end;

function TScreenReview.Cur: TSungLine;
begin
  Result := Default(TSungLine);
  if (fP <= High(Review.Lines)) and (fL >= 0) and (fL <= High(Review.Lines[fP])) then
    Result := Review.Lines[fP][fL];
end;

procedure TScreenReview.OnShow;
begin
  inherited;
  fSong := CurrentSong;
  fCur := 0;
  fAt := 0;
  fRuns := false;
  fPaused := false;
  fOver := false;
  fWish := false;
  fHasNext := false;
  fTurn := 0;
  fLight := 0;
  fLine := -1;
  fLineSince := 0;
  fView := 0;
  if Review.Clips <> nil then
    fView := Review.Clips[0].Player;
end;

procedure TScreenReview.OnShowFinish;
var
  D: integer;
  Name: IPath;
begin
  inherited;
  AudioPlayback.Close;
  Name := nil;
  if Ini.VideoEnabled and Assigned(fSong.Video) and fSong.Video.IsSet then
    Name := fSong.Path.Append(fSong.Video);
  for D := 0 to 1 do
  begin
    fDecks[D].Sound := AudioPlayback.OpenTrack(fSong.Path.Append(fSong.Audio));
    if Assigned(Name) and Name.IsFile then
      fDecks[D].Video := VideoPlayback.Open(Name);
    if Assigned(fDecks[D].Video) then
      fDecks[D].Video.Play;
    fDecks[D].Loaded := false;
  end;
  if Review.Clips = nil then
    Exit;
  Load(0, Review.Clips[0], 0);
  fWishSince := SDL_GetTicks;
end;

procedure TScreenReview.OnHide;
var
  D: integer;
begin
  inherited;
  fRuns := false;
  for D := 0 to 1 do
  begin
    Uncue(D);
    fDecks[D].Loaded := false;
    FreeAndNil(fDecks[D].Sound);
    if Assigned(fDecks[D].Video) then
      fDecks[D].Video.Stop;
    fDecks[D].Video := nil;
  end;
end;

// called for every picture
procedure TScreenReview.Follow;
var
  D, L: integer;
  T: real;
  Late: boolean;
begin
  Late := SDL_GetTicks - fWishSince > PATIENCE;
  if not fRuns then
  begin
    if not fOver and fDecks[0].Loaded and (Cued(0) or Late) then
    begin
      fRuns := true;
      fCur := 1; // turns to the first one
      Turn(1.0);
      Ahead;
      fTurn := 0;
    end;
    Exit;
  end;
  if fPaused then
    Exit;
  Cued(fCur); // if it has begun without its picture

  for D := 0 to 1 do
    with fDecks[D] do
      if Assigned(Sound) and (Sound.Status = ssPlaying) then
      begin
        T := Sound.Position - Ini.AVDelay / 1000;
        if T >= Clip.From - 0.5 then
          Now := Max(Now, T);
      end;

  if fTurn <> 0 then
  begin
    if SDL_GetTicks - fTurn >= fTurnTime * 1000 then
    begin
      fTurn := 0;
      if fHasNext then
        Choose(fNext, fNextIndex)
      else
        Ahead;
    end;
  end
  else if fWish then
  begin
    if Cued(1 - fCur) or Late then
      Turn(SKIP_FADE);
  end
  else if not fOver then
    with fDecks[fCur] do
      if fDecks[1 - fCur].Loaded then
      begin
        if Now >= Clip.Upto - CLIP_FADE then
          Turn(CLIP_FADE);
      end
      else if (Now >= Clip.Upto - 0.3) or not Assigned(Sound) or (Sound.Status = ssStopped) then
        Leave;

  L := Review.LineAt(fView, fDecks[fCur].Clip, fDecks[fCur].Now);
  if L <> fLine then
  begin
    fLine := L;
    fLineSince := SDL_GetTicks;
  end;
end;

// the film is over, or somebody has seen enough
procedure TScreenReview.Leave;
var
  D: integer;
begin
  if fOver then
    Exit;
  fOver := true;
  for D := 0 to 1 do
    if Assigned(fDecks[D].Sound) then
      fDecks[D].Sound.Fade(END_FADE, 0);
  if Party.Running then
    FadeTo(@ScreenParty, SoundLib.Back)
  else
  begin
    ScreenResults.Again := true;
    FadeTo(@ScreenResults, SoundLib.Back);
  end;
end;

procedure TScreenReview.Jump(Dir: integer);
begin
  if (fWish or fHasNext) and (fNextIndex >= 0) then
    Dir := fNextIndex + Dir
  else
    Dir := fAt + Dir;
  if Dir > High(Review.Clips) then
    Leave
  else if Dir >= 0 then
    Choose(Review.Clips[Dir], Dir);
end;

procedure TScreenReview.Key(K: cardinal);
var
  D: integer;
begin
  case K of
    SDLK_ESCAPE, SDLK_BACKSPACE, SDLK_R: Leave;
    SDLK_LEFT: Jump(-1);
    SDLK_RIGHT: Jump(1);
    SDLK_RETURN, SDLK_SPACE:
      if fRuns and not fOver then
      begin
        fPaused := not fPaused;
        for D := 0 to 1 do
          if Assigned(fDecks[D].Sound) and ((D = fCur) or (fTurn <> 0)) then
            if fPaused then
              fDecks[D].Sound.Pause
            else if fDecks[D].Sound.Status = ssPaused then
              fDecks[D].Sound.Play;
      end;
  end;
end;

// ---------------------------------------------------------------- drawing

function TScreenReview.Beat: single;
begin
  Result := (fDecks[fD].Now - fSong.GAP / 1000) * fSong.BPM / 60;
end;

// comes when it has a picture, the one before stays below it until then
procedure TScreenReview.DrawVideo(D: integer; Alpha: single);
var
  Video: IVideo;
begin
  Video := fDecks[D].Video;
  if not Assigned(Video) or not fDecks[D].Loaded or Assigned(fDecks[D].Cue) then
    Exit;
  try
    Video.GetFrame(Max(0, fSong.VideoGAP + fDecks[D].Now));
  except
    fDecks[D].Video := nil;
    Exit;
  end;
  if not fDecks[D].Seen then
    fDecks[D].Light := 0;
  fDecks[D].Seen := true;
  fDecks[D].Light := Min(1, fDecks[D].Light + Step / Max(0.1, fTurnTime));
  EndUI;
  Renderer.DepthTest := false;
  Video.SetScreenPosition(0, 0, 0);
  Video.Width := RenderW;
  Video.Height := RenderH;
  Video.Reflection := false;
  Video.AspectCorrection := acoCrop;
  Video.Alpha := fDecks[D].Light * Alpha;
  Video.Draw;
  Renderer.DepthTest := false;
  BeginUI;
end;

// the same light as behind the menus, in the color of the singer: warmer while the notes are hit
procedure TScreenReview.DrawLights;
var
  Goal: single;
begin
  if Ini.Calm then
    Exit;
  Goal := 0.3;
  if fRuns and not fPaused and (Review.BeatAt(fP, Floor(Beat)).State = bsHit) then
    Goal := 1;
  fLight := fLight + (Goal - fLight) * Min(1, Step * IfThen(Goal > fLight, 4, 1.5));
  StageLight(ColorOf(fP), 0.26 * fLight);
end;

// who, and what there is to see
procedure TScreenReview.DrawWho;
var
  X, W: single;
  Text: UTF8String;
  Kind: TClipKind;
begin
  if Assigned(Singers[fP]) then
    Portrait(Singers[fP].Texture, FaceName(Player[fP].Name), UIEdge, 72, 116, ColorOf(fP))
  else
    Portrait(nil, FaceName(Player[fP].Name), UIEdge, 72, 116, ColorOf(fP));
  X := UIEdge + 140;
  W := UIW - UIEdge - 96 - 24 - 560 - 40 - X;
  TextMid(FitText(Player[fP].Name, W, 54, wtBlack), X, 104, 54, wtBlack, White, 1, alLeft, 0.6);
  Kind := fDecks[fD].Clip.Kind;
  if Kind = ckBest then
  begin
    Star(X + 17, 160, 44, RGB(STAR_GOLD));
    X := X + 48;
  end;
  Text := Tr(NAMES[Kind]);
  TextMid(Text, X, 160, 36, wtBold, White, 1, alLeft, 0.6);
  X := X + TextW(Text, 36, wtBold) + 28;
  with fDecks[fD].Clip do
    Text := Format(Tr('UI_RV_SHARE'), [Round(Review.ShareOf(fP, Start, Stop) * 100)]);
  TextMid(Text, X, 160, 36, wtLabel, White, 0.9, alLeft, 0.6);
end;

procedure TScreenReview.DrawNotes;
var
  L: PLine;
  N, B, First, Low_, High_, Tone: integer;
  X1, X2, Y, Step_, Offset, Unit_, Left, Miss, Upto: single;
  Col, C: TRGB;
  S: TShape;
  Gold, Rap: boolean;
  Sung: TSungBeat;

  function NoteY(T: single): single;
  begin
    Result := LANE_Y + LANE_H - NOTE_H - Offset - (T - Low_) * Step_;
  end;

  function ColumnOf(Beat: single): single;
  begin
    Result := Left + (Beat - L^.Notes[0].StartBeat) * Unit_;
  end;

begin
  L := @fSong.Tracks[Cur.Track].Lines[Cur.Index];
  if Length(L^.Notes) = 0 then
    Exit;
  Low_ := MaxInt;
  High_ := -MaxInt;
  for N := 0 to High(L^.Notes) do
    if L^.Notes[N].NoteType <> ntFreestyle then
    begin
      Low_ := Min(Low_, L^.Notes[N].Tone);
      High_ := Max(High_, L^.Notes[N].Tone);
    end;
  if Low_ > High_ then
    Exit;
  Step_ := Min(18, (LANE_H - NOTE_H) / Max(1, High_ - Low_));
  Offset := (LANE_H - NOTE_H - (High_ - Low_) * Step_) / 2;
  Left := UIEdge;
  N := High(L^.Notes);
  Unit_ := (UIW - 2 * UIEdge) / Max(1, L^.Notes[N].StartBeat + L^.Notes[N].Duration - L^.Notes[0].StartBeat);
  // a short line does not get huge notes
  if Unit_ > 70 then
  begin
    Unit_ := 70;
    Left := (UIW - Unit_ * (L^.Notes[N].StartBeat + L^.Notes[N].Duration - L^.Notes[0].StartBeat)) / 2;
  end;
  Col := ColorOf(fP);
  Upto := Beat;

  for N := 0 to High(L^.Notes) do
  begin
    if (L^.Notes[N].NoteType = ntFreestyle) or (L^.Notes[N].Duration <= 0) then
      Continue;
    Gold := L^.Notes[N].NoteType in [ntGolden, ntRapGolden];
    Rap := L^.Notes[N].NoteType in [ntRap, ntRapGolden];
    Y := NoteY(L^.Notes[N].Tone);
    X1 := ColumnOf(L^.Notes[N].StartBeat);
    X2 := ColumnOf(L^.Notes[N].StartBeat + L^.Notes[N].Duration);
    S := Shape(X1 + 2, Y, Max(8, X2 - X1 - 4), NOTE_H, IfThen(Rap, 6, NOTE_H / 2), White, 0.4);
    if Gold then
    begin
      C := RGB($ffcd3c);
      S.ColR := C.R;
      S.ColG := C.G;
      S.ColB := C.B;
      S.Alpha := 0.6 * UIAlpha;
    end;
    if Rap then
      S.Stripes := 16;
    BoxShadow(S.X, S.Y + 2, S.W, S.H, S.Radius, 14, 0.35);
    Renderer.DrawShape(S);

    // what was sung
    C := Col;
    if Gold then
      C := RGB(STAR_GOLD);
    S.ColR := C.R;
    S.ColG := C.G;
    S.ColB := C.B;
    S.Alpha := UIAlpha;
    S.Clip := true;
    S.ClipY1 := 0;
    S.ClipY2 := UIH;
    B := L^.Notes[N].StartBeat;
    while B < L^.Notes[N].StartBeat + L^.Notes[N].Duration do
    begin
      Sung := Review.BeatAt(fP, B);
      First := B;
      repeat
        Inc(B);
      until (B >= L^.Notes[N].StartBeat + L^.Notes[N].Duration) or (Review.BeatAt(fP, B).State <> Sung.State) or
        (Review.BeatAt(fP, B).Tone <> Sung.Tone);
      if (Upto <= First) or not (Sung.State in [bsHit, bsMissed]) then
        Continue;
      X1 := ColumnOf(First);
      X2 := ColumnOf(Min(B, Upto));
      if Sung.State = bsHit then
      begin
        S.ClipX1 := X1 - 3 * Ord(First = L^.Notes[N].StartBeat);
        S.ClipX2 := X2 + 3 * Ord((B = L^.Notes[N].StartBeat + L^.Notes[N].Duration) and (Upto >= B));
        Renderer.DrawShape(S);
      end
      else
      begin
        // too high or too low, on its own height
        Tone := Sung.Tone;
        Miss := (L^.Notes[N].Tone - Tone) * Step_;
        if Tone > L^.Notes[N].Tone then
          Miss := Min(Miss, -(NOTE_H / 2 + 16))
        else
          Miss := Max(Miss, NOTE_H / 2 + 16);
        Box(X1 + 1, EnsureRange(Y + NOTE_H / 2 + Miss, LANE_Y - 30, LANE_Y + LANE_H + 30) - 8, Max(16, X2 - X1 - 2), 16, 8, MixRGB(Col, White, 0.25));
      end;
    end;

  end;
end;

// the words, colored as far as they were sung
procedure TScreenReview.DrawWords;
var
  I, N: integer;
  All, Part: UTF8String;
  Parts: array of UTF8String;
  Size, X, Y, Fill, T: single;
begin
  Y := 830;
  with fSong.Tracks[Cur.Track].Lines[Cur.Index] do
  begin
    All := '';
    SetLength(Parts, Length(Notes) + 1);
    for I := 0 to High(Notes) do
    begin
      Parts[I] := All;
      Part := StringReplace(Notes[I].Text, '~', '', [rfReplaceAll]);
      if All = '' then
        Part := TrimLeft(Part);
      All := All + Part;
    end;
    Parts[High(Parts)] := All;
    All := TrimRight(All);
    if All = '' then
      Exit;
    Size := Min(84, 84 * (UIW - 2 * UIEdge) / Max(1, TextW(All, 84, wtBold)));
    X := (UIW - TextW(All, Size, wtBold)) / 2;
    N := -1;
    while (N < High(Notes)) and (Beat >= Notes[N + 1].StartBeat) do
      Inc(N);
    Fill := X;
    if N >= 0 then
    begin
      T := Limit01((Beat - Notes[N].StartBeat) / Max(1, Notes[N].Duration));
      Fill := X + TextW(Parts[N], Size, wtBold) * (1 - T) + TextW(Parts[N + 1], Size, wtBold) * T;
    end;
  end;
  TextAt(All, X, Y, Size, wtBold, White, 1, alLeft, 0.8);
  if Fill <= X + 1 then
    Exit;
  Renderer.ClipText := true;
  Renderer.SetTextClipBoundary(Fill, cdRight);
  TextAt(All, X, Y, Size, wtBold, FocusColor);
  Renderer.ClipText := false;
end;

// 0 = only the title, 1 = the film has begun
function TScreenReview.Intro: single;
begin
  Result := 1;
  if not fRuns then
    Result := 0
  else if (fAt = 0) and (fDecks[fCur].Index = 0) and (fDecks[fCur].Clip.From > 0) then
    Result := Limit01((fDecks[fCur].Now - fDecks[fCur].Clip.Start + 1.2) / 0.4);
end;

procedure TScreenReview.DrawTitle;
var
  A: single;
begin
  A := 1 - Intro;
  if fRuns and (fAt > 0) then
    Exit;
  TextMid(Tr('UI_REVIEW'), UIEdge, 470, 120, wtBlack, White, A, alLeft, 0.6);
  TextMid(FitText(TitleOf(fSong), UIW - 2 * UIEdge, 44, wtBold), UIEdge, 580, 44, wtBold, White, A, alLeft, 0.6);
end;

// all that belongs to one passage comes and goes together
procedure TScreenReview.DrawDeck(D, P, Line: integer; Alpha: single);
var
  Fresh: single;
begin
  if (Alpha <= 0) or not fDecks[D].Loaded then
    Exit;
  fD := D;
  fP := P;
  fL := Line;
  UIAlpha := Alpha;
  DrawWho;
  if fL >= 0 then
  begin
    Fresh := 1;
    if (D = fCur) and (fLineSince <> 0) and not Ini.Calm then
      Fresh := Limit01((SDL_GetTicks - fLineSince) / 160);
    UIAlpha := Alpha * Fresh;
    DrawNotes;
    DrawWords;
  end;
  UIAlpha := 1;
end;

// who, and what there is to hear; not the words, they would talk over the singing
procedure TScreenReview.Say(var S: TSpoken);
var
  Clip: TClip;
  Text: UTF8String;
begin
  S.Place := Tr('UI_REVIEW');
  S.Part := AccBy(TitleOf(fSong), fSong.Artist);
  if fPaused then
    S.Note := Tr('ACC_PAUSED');
  if Review.Clips = nil then
    Exit;
  if fDecks[fCur].Loaded then
    Clip := fDecks[fCur].Clip
  else
    Clip := Review.Clips[fAt];
  Text := Player[Clip.Player].Name;
  AccAppend(Text, Tr(NAMES[Clip.Kind]), ', ');
  AccAppend(Text, Format(Tr('UI_RV_SHARE'), [Round(Review.ShareOf(Clip.Player, Clip.Start, Clip.Stop) * 100)]), ', ');
  S.Focus := AccNth(Text, fAt + 1, Length(Review.Clips));
end;

procedure TScreenReview.Paint;
var
  T, A: single;
  Old: integer;
begin
  UIAlpha := 1;
  Follow;
  T := 1;
  Old := 1 - fCur;
  if fTurn <> 0 then
    T := Limit01((SDL_GetTicks - fTurn) / (fTurnTime * 1000));
  if fTurn <> 0 then
    DrawVideo(Old, 1);
  DrawVideo(fCur, 1);
  Box(0, 0, UIW, UIH, 0, Black, 0.3);
  FadeBox(0, 260, 0.4, 0);
  FadeBox(660, 820, 0, 0.75);
  FadeBox(820, UIH, 0.75, 0.9);
  fD := fCur;
  fP := fView;
  DrawLights;

  // the words of two passages are never on top of each other
  A := Intro;
  if fRuns then
  begin
    if T < 0.5 then
      DrawDeck(Old, fDecks[Old].Clip.Player, Review.LineAt(fDecks[Old].Clip.Player, fDecks[Old].Clip, fDecks[Old].Now), 1 - 2 * T);
    if T > 0.5 then
      DrawDeck(fCur, fView, fLine, A * (2 * T - 1));
  end;
  DrawTitle;
  UIAlpha := A;
  SongAtRight(fSong);
  UIAlpha := 1;

  Hint(Arrows, Tr('UI_RV_JUMP'), SDLK_RIGHT);
  if fPaused then
    Hint(Tr('HUD_ENTER'), Tr('HUD_CONTINUE'), SDLK_RETURN)
  else
    Hint(Tr('HUD_ENTER'), Tr('UI_KEY_PAUSE'), SDLK_RETURN);
  Hint('Esc', Tr('UI_BACK'), SDLK_ESCAPE);
  DrawHints;
end;

end.

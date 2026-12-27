// Part of an unofficial fork of UltraStar Deluxe, written in December 2026 by
// Claude (Anthropic's AI) under the direction of the fork's owner, see docs/CHANGES.md.
// GPL-2.0-or-later, WITHOUT ANY WARRANTY, see LICENSE.

unit UScreenPartyQuiz;

{*
 * "Guess the song" in a party: plays the songs of Party.Quiz as UPartyQuiz
 * says. First the melody as soft tones, then the track without the voice
 * (if the song has one), then the record. The video behind it starts very
 * close and pulls back. A and L are the keys of the two sides.
 *}

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  Classes,
  UJoystick,
  UMusic,
  UPartyQuiz,
  USong,
  UUIScreen;

type
  TScreenPartyQuiz = class(TUIScreen)
    private
      fGame: TQuizGame;
      fSong: TSong;          // the song that is heard
      fStart: real;          // where in the record the quiz begins
      fBacking: boolean;     // the song has a track without the voice
      fMelody: TAudioPlaybackStream;
      fMelodyData: TMemoryStream;
      fNotes: TQuizNotes;    // the melody, also drawn when there is no video
      fVideo: IVideo;
      fPlaying: boolean;     // music and melody run
      fStage: TQuizStage;
      fShare: single;        // of the voice, glides to its target
      fMusic: single;        // volume of the record, glides
      fSince: cardinal;      // when the phase began, for small animations
      fLastPhase: TQuizPhase;
      procedure OpenSong;
      procedure CloseSong;
      procedure MakeMelody;
      procedure Resume;
      procedure Hold;
      procedure Sound;
      procedure Finish;
      procedure DrawVideo;
      procedure DrawNotes;
      procedure DrawSide(N: integer);
      procedure DrawListen;
      procedure DrawChoices;
      procedure DrawReveal;
      function SideTitle(N: integer): UTF8String;
      procedure Buzz(Side: integer);
    protected
      procedure Paint; override;
      procedure Key(K: cardinal); override;
      procedure Clicked(ID: integer); override;
      procedure Hovered(ID: integer); override;
      function ParseController(Pad: integer; Button: TPadButton; Repeated: boolean): boolean; override;
      procedure Answered(Tag: integer); override;
      function BackSong: TSong; override;
    public
      constructor Create; override;
      destructor Destroy; override;
      procedure Prepare; // before it is shown: the songs of Party.Quiz
      procedure OnShow; override;
      procedure OnHide; override;
  end;

implementation

uses
  sdl2,
  Math,
  SysUtils,
  UCanvas,
  UCommon,
  UDisplay,
  UGraphic,
  UIni,
  ULanguage,
  UMenu,
  UNote,
  UParty,
  UPartyRules,
  UPath,
  UProfiles,
  UScreenParty;

const
  ASK_STOP = 1;
  RATE = 44100;
  GLIDE = 1.2;     // seconds from one sound to the next
  TILE = 300;

constructor TScreenPartyQuiz.Create;
begin
  inherited;
  Back := bdRead;
  fGame := TQuizGame.Create;
end;

destructor TScreenPartyQuiz.Destroy;
begin
  // the sound system is already shut down here and took its streams along
  fMelody := nil;
  FreeAndNil(fMelodyData);
  fGame.Free;
  inherited;
end;

function TScreenPartyQuiz.BackSong: TSong;
begin
  Result := nil; // the cover would tell
end;

procedure TScreenPartyQuiz.Prepare;
begin
  fGame.Start(Party.Quiz);
  fLastPhase := fGame.Phase;
end;

procedure TScreenPartyQuiz.OnShow;
begin
  inherited;
  Preview.Stop;
  OpenSong;
end;

procedure TScreenPartyQuiz.OnHide;
begin
  inherited;
  CloseSong;
end;

// ---------------------------------------------------------------- sound

procedure TScreenPartyQuiz.OpenSong;
var
  Stop: real;
  Name: IPath;
begin
  CloseSong;
  if fGame.Phase = qpOver then
    Exit;
  fSong := Party.PlaceSong(fGame.Item.Song);
  fNotes := nil;
  if (fSong = nil) or not Assigned(fSong.Audio) then
  begin
    AudioPlayback.Close; // not the song before
    Exit;
  end;
  if not Assigned(fSong.Karaoke) or (fSong.Karaoke = PATH_NONE) then
    AudioPlayback.Open(fSong.Path.Append(fSong.Audio), nil)
  else
    AudioPlayback.Open(fSong.Path.Append(fSong.Audio), fSong.Path.Append(fSong.Karaoke));
  fBacking := AudioPlayback.HasInstrumentalTrack;
  fSong.GetPreviewRange(AudioPlayback.Length, fStart, Stop);
  MakeMelody;

  fVideo := nil;
  if Ini.VideoEnabled and Assigned(fSong.Video) and not fSong.Video.IsUnset then
  begin
    Name := fSong.Path.Append(fSong.Video);
    if Name.IsFile then
      fVideo := VideoPlayback.Open(Name);
  end;

  fStage := qsMelody;
  fShare := 0;
  fMusic := 0;
  AudioPlayback.SetVolume(0);
  AudioPlayback.SetVocalsBalance(0);
  Resume;
end;

procedure TScreenPartyQuiz.CloseSong;
begin
  if fPlaying then
    AudioPlayback.Fade(0.08, 0);
  fPlaying := false;
  if Assigned(fMelody) then
    fMelody.Stop;
  FreeAndNil(fMelody);
  FreeAndNil(fMelodyData);
  if Assigned(fVideo) then
    fVideo.Stop;
  fVideo := nil;
end;

// the notes that are sung in the minute that is heard, as tones
procedure TScreenPartyQuiz.MakeMelody;
var
  Notes: TQuizNotes;
  Samples: TQuizSamples;
  Info: TAudioFormatInfo;
  I, K, N: integer;
  A, B: real;
  Before: TSong;
  Loaded: boolean;
begin
  Notes := nil;
  Before := CurrentSong; // LoadSong makes it the current one
  Loaded := fSong.LoadSong(false);
  CurrentSong := Before;
  if Loaded and (Length(fSong.Tracks) > 0) then
    for I := 0 to High(fSong.Tracks[0].Lines) do
      for K := 0 to High(fSong.Tracks[0].Lines[I].Notes) do
        with fSong.Tracks[0].Lines[I].Notes[K] do
        begin
          if not (NoteType in [ntNormal, ntGolden]) then
            Continue; // rap and freestyle have no pitch
          A := GetTimeFromBeat(StartBeat, fSong) - fStart;
          B := GetTimeFromBeat(StartBeat + Duration, fSong) - fStart;
          if (B <= 0) or (A >= QUIZ_LONG) then
            Continue;
          N := Length(Notes);
          SetLength(Notes, N + 1);
          Notes[N].Start := Max(0, A);
          Notes[N].Stop := Min(QUIZ_LONG, B);
          Notes[N].Hz := QuizToneHz(Tone);
        end;
  fNotes := Notes;
  Samples := QuizMelody(Notes, QUIZ_LONG, RATE);
  fMelodyData := TMemoryStream.Create;
  if Length(Samples) > 0 then
    fMelodyData.WriteBuffer(Samples[0], Length(Samples) * SizeOf(SmallInt));
  fMelodyData.Position := 0;
  Info := TAudioFormatInfo.Create(1, RATE, asfS16);
  fMelody := AudioPlayback.OpenSoundBuffer(fMelodyData, Info);
  Info.Free;
end;

// music and melody from where the game is, so that they stay together
procedure TScreenPartyQuiz.Resume;
begin
  if fSong = nil then
    Exit;
  AudioPlayback.Position := fStart + fGame.Clock;
  AudioPlayback.Play;
  if Assigned(fMelody) and (fGame.Clock < QUIZ_LONG) then
  begin
    fMelody.Position := fGame.Clock;
    fMelody.Play;
  end;
  if Assigned(fVideo) then
  begin
    fVideo.Position := fSong.VideoGAP + fStart + fGame.Clock;
    fVideo.Play;
  end;
  fPlaying := true;
end;

procedure TScreenPartyQuiz.Hold;
begin
  if not fPlaying then
    Exit;
  AudioPlayback.Pause;
  if Assigned(fMelody) then
    fMelody.Pause;
  if Assigned(fVideo) then
    fVideo.Pause;
  fPlaying := false;
end;

// what is heard now: the melody, the track without the voice or the record
procedure TScreenPartyQuiz.Sound;
var
  Music, Share, Tones: single;
begin
  if fSong = nil then
    Exit;
  if fGame.Phase = qpReveal then
    fStage := qsFull
  else
    fStage := fGame.Stage(fBacking);
  Share := Ord(fStage = qsFull);
  Music := Ord(fStage <> qsMelody);
  // glide, a hard cut sounds like a mistake
  fShare := fShare + EnsureRange(Share - fShare, -Step / GLIDE, Step / GLIDE);
  fMusic := fMusic + EnsureRange(Music - fMusic, -Step / GLIDE, Step / GLIDE);
  AudioPlayback.SetVocalsBalance(fShare);
  AudioPlayback.SetVolume(fMusic * Ini.AudioVolume / 100);
  if Assigned(fMelody) then
  begin
    Tones := 1 - fMusic;
    fMelody.Volume := Tones * 0.9 * Ini.AudioVolume / 100;
  end;
end;

// ---------------------------------------------------------------- the game

procedure TScreenPartyQuiz.Finish;
begin
  CloseSong;
  Party.QuizOver(fGame.Points[0], fGame.Points[1]);
  FadeTo(@ScreenParty, SoundLib.Start);
end;

procedure TScreenPartyQuiz.Buzz(Side: integer);
begin
  if fGame.Buzz(Side) then
  begin
    Hold;
    SoundLib.Option.Play;
  end;
end;

// one controller: its shoulder buttons are the two sides; two or more: each side its own,
// and while a side chooses, only its controller moves
function TScreenPartyQuiz.ParseController(Pad: integer; Button: TPadButton; Repeated: boolean): boolean;
var
  Side: integer;
begin
  Result := false;
  if Asking or not Assigned(Joy) then
    Exit(inherited ParseController(Pad, Button, Repeated));
  Side := -1;
  if Joy.Count >= 2 then
  begin
    if Button in [pbSouth, pbWest, pbNorth, pbL1, pbR1, pbL2, pbR2] then
      Side := QuizPadSide(Pad);
  end
  else if Button = pbL1 then
    Side := 0
  else if Button = pbR1 then
    Side := 1;

  case fGame.Phase of
    qpListen:
      if Side >= 0 then
      begin
        if not Repeated then
          Buzz(Side);
        Exit(true);
      end;
    qpPick:
      if (Joy.Count >= 2) and (QuizPadSide(Pad) <> fGame.Side) then
        Exit(true) // the other side must not choose for them
      else if Button in [pbL1, pbR1, pbL2, pbR2] then
        Exit(true);
  end;
  if not Result then
    Result := inherited ParseController(Pad, Button, Repeated);
end;

procedure TScreenPartyQuiz.Key(K: cardinal);
var
  Side: integer;
begin
  Side := -1;
  if K = SDLK_A then
    Side := 0
  else if K = SDLK_L then
    Side := 1;

  case fGame.Phase of
    qpListen:
      if Side >= 0 then
        Buzz(Side)
      else if K = SDLK_ESCAPE then
        Ask(Tr('UI_QZ_STOP'), Tr('UI_QZ_STOP_INFO'), Tr('UI_QZ_STOP_YES'), ASK_STOP);
    qpPick:
      case K of
        SDLK_LEFT, SDLK_UP: fGame.Move(-1);
        SDLK_RIGHT, SDLK_DOWN: fGame.Move(1);
        SDLK_1..SDLK_4:
          begin
            fGame.Cursor := K - SDLK_1;
            fGame.Choose(fGame.Cursor);
          end;
        SDLK_RETURN, SDLK_SPACE: fGame.Choose(fGame.Cursor);
      end;
    qpReveal:
      case K of
        SDLK_RETURN, SDLK_SPACE:
          begin
            fGame.Next;
            if fGame.Phase = qpOver then
              Finish
            else
              OpenSong;
          end;
        SDLK_ESCAPE:
          Ask(Tr('UI_QZ_STOP'), Tr('UI_QZ_STOP_INFO'), Tr('UI_QZ_STOP_YES'), ASK_STOP);
      end;
  end;
end;

// the covers while choosing, ID 0..3
procedure TScreenPartyQuiz.Hovered(ID: integer);
begin
  if (fGame.Phase = qpPick) and (ID in [0..3]) then
    fGame.Cursor := ID;
end;

procedure TScreenPartyQuiz.Clicked(ID: integer);
begin
  if (fGame.Phase = qpPick) and (ID in [0..3]) then
  begin
    fGame.Cursor := ID;
    fGame.Choose(ID);
  end;
end;

procedure TScreenPartyQuiz.Answered(Tag: integer);
begin
  if Tag <> ASK_STOP then
    Exit;
  // the round does not count, another one is drawn
  CloseSong;
  Party.Redraw;
  FadeTo(@ScreenParty, SoundLib.Back);
end;

// ---------------------------------------------------------------- drawing

// Without a video the melody passes by as quiet bars, like notes without words:
// something moves, and nothing gives the song away.
procedure TScreenPartyQuiz.DrawNotes;
const
  PX = 170;        // per second
  NOW_X = 0.32;    // where the music is, part of the width
  TOP = 180;       // band of the pitch
  BOTTOM = 720;
  H = 20;
var
  I: integer;
  X, W, Y, T, Alpha: single;
begin
  if Assigned(fVideo) or not (fGame.Phase in [qpListen, qpWrong]) then
    Exit;
  T := fGame.Clock;
  for I := 0 to High(fNotes) do
  begin
    X := UIW * NOW_X + (fNotes[I].Start - T) * PX;
    W := Max(H, (fNotes[I].Stop - fNotes[I].Start) * PX - 6);
    if (X > UIW) or (X + W < 0) then
      Continue;
    // two octaves from 196 Hz, see QuizToneHz
    Y := BOTTOM - Limit01(Log2(fNotes[I].Hz / 196) / 2) * (BOTTOM - TOP);
    Alpha := 0.14;
    if (fNotes[I].Start <= T) and (fNotes[I].Stop > T) then
      Alpha := 0.45
    else if fNotes[I].Stop <= T then
      Alpha := 0.07;
    Box(X, Y - H / 2, W, H, H / 2, White, Alpha);
  end;
end;

procedure TScreenPartyQuiz.DrawVideo;
var
  Z: real;
  R: TRectCoords;
begin
  if not Assigned(fVideo) then
    Exit;
  try
    if fPlaying then
      fVideo.GetFrame(fSong.VideoGAP + AudioPlayback.Position);
  except
    fVideo := nil;
    Exit;
  end;
  Z := fGame.Zoom;
  if fGame.Phase = qpReveal then
    Z := 1;
  R.Left := 0.5 - 0.5 / Z;
  R.Right := 0.5 + 0.5 / Z;
  R.Upper := 0.5 - 0.5 / Z;
  R.Lower := 0.5 + 0.5 / Z;
  fVideo.SetFrameRange(R);
  fVideo.SetScreenPosition(0, 0, 0);
  fVideo.Width := RenderW;
  fVideo.Height := RenderH;
  fVideo.Reflection := false;
  fVideo.AspectCorrection := acoCrop;
  if fGame.Phase = qpReveal then
    fVideo.Alpha := 0.8
  else
    fVideo.Alpha := 0.45;
  fVideo.Draw;
end;

function TScreenPartyQuiz.SideTitle(N: integer): UTF8String;
begin
  Result := Party.SideNames(N);
end;

// one side at the bottom: their faces, their key and their points
procedure TScreenPartyQuiz.DrawSide(N: integer);
const
  W = 560;
  H = 236;
  Y = 776;
var
  X, FX, Size, A: single;
  I, Count, Shown: integer;
  Col, Ink: TRGB;
  P: TProfile;
  R: TRound;
  Turn: boolean;
begin
  R := Party.Round;
  X := IfThen(N = 0, UIEdge, UIW - UIEdge - W);
  Col := Party.Colors[N];
  Ink := InkOn(Col);
  A := 1;
  if fGame.IsOut(N) and (fGame.Phase in [qpListen, qpWrong]) then
    A := 0.35;
  Turn := (fGame.Phase = qpPick) and (fGame.Side = N);
  if Turn then
    FocusRing(X, Y, W, H, 26);
  Box(X, Y, W, H, 26, Col, A);

  Count := 0;
  for I := 0 to R.Size - 1 do
    Inc(Count, Ord(SideOf(R, I) = N));
  Size := Min(96, (W - 200) / Max(1, Count) - 10);
  FX := X + 28;
  Shown := 0;
  for I := 0 to R.Size - 1 do
    if SideOf(R, I) = N then
    begin
      P := TProfile(R.Who[I].Tag);
      if Assigned(P) then
        Portrait(P.Texture, FaceName(R.Who[I].Name), FX + Shown * (Size + 10), Y + 26, Size, P.Col, A)
      else
        Portrait(nil, FaceName(R.Who[I].Name), FX + Shown * (Size + 10), Y + 26, Size, Col, A);
      Inc(Shown);
    end;
  TextMid(FitText(SideTitle(N), W - 200, 30, wtBold), X + 28, Y + Size + 62, 30, wtBold, Ink, A);
  TextMid(Thousands(fGame.Points[N]), X + 28, Y + H - 40, 52, wtBlack, Ink, A);

  // the key, big: that is what everybody looks for
  if fGame.IsOut(N) and (fGame.Phase in [qpListen, qpWrong]) then
    TextMid(Tr('UI_QZ_OUT'), X + W - 40, Y + H / 2, 34, wtBold, Ink, 1, alRight)
  else
  begin
    Box(X + W - 150, Y + H / 2 - 62, 124, 124, 22, White, A);
    if Assigned(Joy) and (Joy.Count >= 2) then
    begin
      // the controller's number, with a word so that nobody takes it for a key
      TextMid(Tr('UI_QZ_PAD'), X + W - 88, Y + H / 2 - 38, 20, wtBold, Black, A, alCenter);
      TextMid(QuizKeyLabel(N), X + W - 88, Y + H / 2 + 12, 72, wtBlack, Black, A, alCenter);
    end
    else
      TextMid(QuizKeyLabel(N), X + W - 88, Y + H / 2, IfThen(Length(QuizKeyLabel(N)) > 1, 60, 80), wtBlack, Black, A, alCenter);
  end;
end;

// while the music plays: what is heard, how much it is worth
procedure TScreenPartyQuiz.DrawListen;
const
  BAR_W = 1200;
  BAR_Y = 520;
var
  X, T: single;
  S: UTF8String;
  Worth: integer;
begin
  case fStage of
    qsMelody: S := Tr('UI_QZ_MELODY');
    qsBacking: S := Tr('UI_QZ_BACKING');
  else
    S := Tr('UI_QZ_FULL');
  end;
  TextMid(S, UIW / 2, 330, 72, wtBlack, White, 1, alCenter, 0.6);
  Worth := QuizPoints(fGame.Clock);
  TextMid(Format(Tr('UI_QZ_WORTH'), [Thousands(Worth)]), UIW / 2, 420, 40, wtBold, FocusColor, 1, alCenter, 0.6);

  // the minute as a bar, with the points where it gets easier
  X := (UIW - BAR_W) / 2;
  T := Limit01(fGame.Clock / QUIZ_LONG);
  Box(X, BAR_Y, BAR_W, 14, 7, White, 0.2);
  Box(X, BAR_Y, Max(14, BAR_W * T), 14, 7, White);
  if fBacking then
    Box(X + BAR_W * QUIZ_BACKING / QUIZ_LONG - 2, BAR_Y - 10, 4, 34, 2, White, 0.6);
  Box(X + BAR_W * QUIZ_FULL / QUIZ_LONG - 2, BAR_Y - 10, 4, 34, 2, White, 0.6);

  if fGame.Phase = qpWrong then
  begin
    S := Format(Tr('UI_QZ_WRONG'), [SideTitle(fGame.Side), Ceil(fGame.Left)]);
    TextMid(FitText(S, UIW - 2 * UIEdge, 44, wtBold), UIW / 2, 640, 44, wtBold, White, 1, alCenter, 0.6);
  end
  else
    TextMid(Tr('UI_QZ_PRESS'), UIW / 2, 640, 34, wtLabel, White, 0.85, alCenter, 0.6);
end;

// four covers, the side that pressed chooses
procedure TScreenPartyQuiz.DrawChoices;
const
  GAP = 48;
var
  I: integer;
  X, Y, W: single;
  Song: TSong;
  It: TQuizItem;
begin
  It := fGame.Item;
  TextMid(FitText(Format(Tr('UI_QZ_WHICH'), [SideTitle(fGame.Side)]), UIW - 2 * UIEdge, 52, wtBlack),
    UIW / 2, 210, 52, wtBlack, White, 1, alCenter, 0.6);
  W := 4 * TILE + 3 * GAP;
  X := (UIW - W) / 2;
  Y := 290;
  for I := 0 to 3 do
  begin
    Song := Party.PlaceSong(It.Choices[I]);
    if Song = nil then
      Continue;
    if I = fGame.Cursor then
      FocusRing(X, Y, TILE, TILE, 16);
    Cover(Song, X, Y, TILE, 14);
    Box(X + 14, Y + 14, 52, 52, 12, Black, 0.6);
    TextMid(IntToStr(I + 1), X + 40, Y + 40, 32, wtBlack, White, 1, alCenter);
    TextMid(FitText(TitleOf(Song), TILE, 30, wtBold), X, Y + TILE + 36, 30, wtBold, White, 1, alLeft, 0.6);
    TextMid(FitText(Song.Artist, TILE, 26, wtLabel), X, Y + TILE + 74, 26, wtLabel, White, 0.85, alLeft, 0.6);
    Zone(X, Y, TILE, TILE + 90, I);
    X := X + TILE + GAP;
  end;
  // the time to choose
  W := 600;
  Box((UIW - W) / 2, 730, W, 10, 5, White, 0.2);
  Box((UIW - W) / 2, 730, Max(10, W * Limit01(fGame.Left / QUIZ_PICK)), 10, 5, FocusColor);
end;

// the song, who knew it
procedure TScreenPartyQuiz.DrawReveal;
const
  BIG = 420;
var
  X: single;
  S: UTF8String;
begin
  if fSong = nil then
    Exit;
  X := (UIW - BIG) / 2 - 360;
  Cover(fSong, X, 230, BIG, 18);
  X := X + BIG + 56;
  TextMid(FitText(TitleOf(fSong), UIW - UIEdge - X, 72, wtBlack), X, 340, 72, wtBlack, White, 1, alLeft, 0.6);
  TextMid(FitText(fSong.Artist, UIW - UIEdge - X, 40, wtLabel), X, 410, 40, wtLabel, White, 1, alLeft, 0.6);
  if fGame.Winner >= 0 then
    S := Format(Tr('UI_QZ_KNEW'), [SideTitle(fGame.Winner), Thousands(fGame.Gained)])
  else
    S := Tr('UI_QZ_NOBODY');
  TextMid(FitText(S, UIW - UIEdge - X, 40, wtBold), X, 510, 40, wtBold, FocusColor, 1, alLeft, 0.6);
end;

procedure TScreenPartyQuiz.Paint;
var
  Was: TQuizPhase;
  Mx: integer;
begin
  if (fGame.Phase = qpOver) and (Display.NextScreen = nil) then
  begin
    Finish; // nothing to guess
    Exit;
  end;
  Was := fGame.Phase;
  if not Asking then
    fGame.Tick(Step);
  // the music stops while a side chooses and after a wrong answer, it goes on after that
  if fGame.Phase <> Was then
  begin
    fSince := SDL_GetTicks;
    if (fGame.Phase in [qpListen, qpReveal]) and not fPlaying then
      Resume
    else if (fGame.Phase in [qpPick, qpWrong]) and fPlaying then
      Hold;
    if fGame.Phase = qpReveal then
      if fGame.Winner >= 0 then
        SoundLib.Applause.Play
      else
        SoundLib.Back.Play;
  end;
  if Asking and fPlaying and (fGame.Phase = qpListen) then
    Hold
  else if not Asking and not fPlaying and (fGame.Phase in [qpListen, qpReveal]) then
    Resume;
  Sound;

  DrawVideo;
  FadeBox(0, UIH, 0.55, 0.75);
  DrawNotes;

  Mx := Max(1, fGame.Count);
  Headline(Tr('UI_PT_QUIZ'), 84);
  TextMid(Format(Tr('UI_QZ_SONG'), [Min(fGame.Current + 1, Mx), Mx]), UIW - UIEdge, 84, 32, wtBold, White, 0.85, alRight);

  case fGame.Phase of
    qpListen, qpWrong: DrawListen;
    qpPick: DrawChoices;
    qpReveal: DrawReveal;
  end;
  DrawSide(0);
  DrawSide(1);

  case fGame.Phase of
    qpPick:
      begin
        Hint(Arrows, Tr('UI_QZ_SELECT'), SDLK_LEFT);
        Hint(Tr('HUD_ENTER'), Tr('UI_QZ_TAKE'), SDLK_RETURN);
      end;
    qpReveal:
      begin
        if fGame.Current + 1 < fGame.Count then
          Hint(Tr('HUD_ENTER'), Tr('UI_QZ_NEXT'), SDLK_RETURN)
        else
          Hint(Tr('HUD_ENTER'), Tr('UI_QZ_DONE'), SDLK_RETURN);
        Hint('Esc', Tr('UI_QZ_STOP_YES'), SDLK_ESCAPE);
      end;
    qpListen:
      Hint('Esc', Tr('UI_QZ_STOP_YES'), SDLK_ESCAPE);
  end;
  DrawHints(UIEdge + 600);
end;

end.

// Part of an unofficial fork of UltraStar Deluxe, written in December 2026 by
// Claude (Anthropic's AI) under the direction of the fork's owner, see docs/CHANGES.md.
// GPL-2.0-or-later, WITHOUT ANY WARRANTY, see LICENSE.

unit UScreenSync;

{*
 * Brings sound, picture and microphones together: the game plays a few short
 * tones and listens when they come back, then the player compares a ball with
 * a click. Takes about 15 seconds.
 *}

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UMenu,
  UMusic,
  URecord,
  UTime,
  UUIScreen;

type
  TSyncStep = (syStart, syListen, syThink, syFailed, syPicture, syDone);

  TSyncMic = record
    Sound: TCaptureBuffer;
    Player: integer;
    Rate: single;           // of Data
    Data: array of single;
    Sum: double;            // of music time minus microphone time, one value per picture
    Count: integer;
    Delays: array of double; // one for every tone that was heard
    Delay: double;           // the middle one, seconds
    Good: boolean;
  end;

  TScreenSync = class(TUIScreen)
    private
      fFrom: PMenu;
      fStep: TSyncStep;
      fAuto: boolean;         // starts without a key
      fMics: array of TSyncMic;
      fThought: integer;      // tones that are evaluated
      fBack: double;          // from the game's clock to the middle of what it analyses, seconds
      fPicture: integer;      // audio/video delay, ms
      fPulse: TPulseClock;    // moves the ball
      fTestFed: double;
      fSince: cardinal;       // when the tones began; without sound they never end
      procedure Go(S: TSyncStep);
      procedure Listen;
      procedure StopListening;
      procedure Collect;
      procedure Evaluate(Tone: integer);
      procedure Finish;
      procedure Leave(Sound: TSoundEffect);
      procedure PlayFile(const Name: string; Again: boolean);
      function Position: double; // of the sound, without the delay setting
      procedure DrawListen;
      procedure DrawPicture;
    protected
      procedure Paint; override;
      procedure Key(K: cardinal); override;
      procedure Say(var S: TSpoken); override;
      function WantsPreview: boolean; override;
    public
      constructor Create; override;
      destructor Destroy; override;
      procedure Open(From: PMenu; AtOnce: boolean); // call before FadeTo
      procedure OnShow; override;
      procedure OnShowFinish; override;
  end;

implementation

uses
  UAccessibility,
  sdl2,
  Math,
  SysUtils,
  UCanvas,
  UCommon,
  UGraphic,
  UIni,
  ULog,
  UNote,
  UPath,
  UPathUtils,
  USetups,
  UTestScript;

const
  // where the tones are in game/resources/sync/tones.wav, in seconds
  Tones: array[0..7] of double = (1.20, 1.93, 2.69, 3.41, 4.18, 4.90, 5.67, 6.41);
  TONE_LENGTH = 0.03;
  LISTEN_TIME = 7.3;
  // where an echo of a tone is looked for
  EARLIEST = -0.05;
  LATEST = 0.6;
  NEEDED = 5;         // tones that have to be heard
  CLEAR_ENOUGH = 0.35;
  FRAME_WAIT = 0.008; // the game looks at the microphones once per picture
  PICTURE_LEAD = 0.046; // a screen shows something about 30 ms later, the first guess for the picture
  TEST_DELAY = 0.131;

function ToneAt(T: double): double;
begin
  if (T < 0) or (T >= TONE_LENGTH) then
    Exit(0);
  Result := (0.5 - 0.5 * Cos(2 * Pi * T / TONE_LENGTH)) * Sin(2 * Pi * (1000 * T + 5000 / TONE_LENGTH * T * T / 2));
end;

constructor TScreenSync.Create;
begin
  inherited;
  Back := bdRead;
  fFrom := @ScreenMain;
  fPulse := TPulseClock.Create;
end;

destructor TScreenSync.Destroy;
begin
  fPulse.Free;
  inherited;
end;

procedure TScreenSync.Open(From: PMenu; AtOnce: boolean);
begin
  fFrom := From;
  fAuto := AtOnce;
end;

function TScreenSync.WantsPreview: boolean;
begin
  Result := false;
end;

procedure TScreenSync.OnShow;
begin
  inherited;
  Setups.IsNew; // who is connected
  fStep := syStart;
  fPicture := Ini.AVDelay;
end;

procedure TScreenSync.OnShowFinish;
begin
  inherited;
  if fAuto then
    Go(syListen);
end;

// before the next screen opens, it may start its own music
procedure TScreenSync.Leave(Sound: TSoundEffect);
begin
  StopListening;
  AudioPlayback.Stop;
  FadeTo(fFrom, Sound);
end;

function TScreenSync.Position: double;
begin
  Result := AudioPlayback.Position + Ini.AVDelay / 1000;
end;

procedure TScreenSync.PlayFile(const Name: string; Again: boolean);
begin
  AudioPlayback.Close;
  if not AudioPlayback.Open(ResourcesPath.Append('sync').Append(Name), nil) then
  begin
    Log.LogError('Could not play ' + Name, 'TScreenSync');
    Exit;
  end;
  AudioPlayback.SetLoop(Again);
  AudioPlayback.SetVolume(Ini.AudioVolume / 100);
  AudioPlayback.Play;
end;

procedure TScreenSync.Go(S: TSyncStep);
begin
  fStep := S;
  case S of
    syListen: Listen;
    syThink:
      begin
        AudioPlayback.Stop;
        StopListening;
        fThought := 0;
      end;
    syPicture:
      begin
        fPulse.Reset;
        PlayFile('click.wav', true);
      end;
    syDone, syFailed, syStart: AudioPlayback.Stop;
  end;
end;

procedure TScreenSync.Listen;
var
  I, N, Old: integer;
  State: TBooleanDynArray;
begin
  fAuto := false;
  fMics := nil;
  SetLength(State, IMaxPlayerCount);
  AudioInputProcessor.CheckPlayersConfig(IMaxPlayerCount, State);
  for I := 0 to High(State) do
    if State[I] or (TestSinging and (I < 2)) then
    begin
      N := Length(fMics);
      SetLength(fMics, N + 1);
      fMics[N] := Default(TSyncMic);
      fMics[N].Player := I;
      fMics[N].Sound := AudioInputProcessor.Sound[I];
    end;
  if Length(fMics) = 0 then
  begin
    Go(syFailed);
    Exit;
  end;

  // every microphone is open
  Old := PlayersPlay;
  PlayersPlay := IMaxPlayerCount;
  AudioInput.CaptureStart;
  PlayersPlay := Old;
  for I := 0 to High(fMics) do
    fMics[I].Sound.StartRecording(Ceil(LISTEN_TIME + 4));
  fTestFed := 0;
  fSince := SDL_GetTicks;
  PlayFile('tones.wav', false);
end;

procedure TScreenSync.StopListening;
var
  I: integer;
begin
  for I := 0 to High(fMics) do
    fMics[I].Sound.StopRecording;
  AudioInput.CaptureStop;
end;

// what the microphones have heard up to this picture, and where the music is
procedure TScreenSync.Collect;
var
  I, K, N: integer;
  P: double;
  New: array of smallint;
begin
  P := Position;
  if TestSinging then
  begin
    // two microphones that hear everything a little later, with some noise
    N := Floor(P * 48000) - Round(fTestFed);
    SetLength(New, Max(N, 0));
    for I := 0 to High(fMics) do
    begin
      for K := 0 to High(New) do
      begin
        New[K] := Random(600) - 300;
        for N := 0 to High(Tones) do
          New[K] := New[K] + Round(5000 * ToneAt((fTestFed + K) / 48000 - TEST_DELAY - I * 0.004 - Tones[N]));
      end;
      fMics[I].Sound.Record_(New);
    end;
    fTestFed := fTestFed + Length(New);
  end;
  if P < 0.4 then
    Exit;
  for I := 0 to High(fMics) do
    with fMics[I] do
    begin
      Rate := Sound.RecordRate;
      if TestSinging then
        Rate := 48000;
      if (Rate <= 0) or (Sound.Recorded = 0) then
        Continue;
      Sum := Sum + P - Sound.Recorded / Rate;
      Inc(Count);
    end;
end;

// looks for one tone in all recordings
procedure TScreenSync.Evaluate(Tone: integer);
var
  M, I, K, L, First, Last, Best: integer;
  Half, C, Energy, Found, BestC: double;
  Pattern: array of double;
  PatternEnergy: double;
  Raw: TSmallIntDynArray;
begin
  for M := 0 to High(fMics) do
    with fMics[M] do
    begin
      if Count = 0 then
        Continue;
      if Length(Data) = 0 then
      begin
        // half the rate is enough for these tones
        Raw := Sound.Recording;
        SetLength(Data, Length(Raw) div 2);
        for I := 0 to High(Data) do
          Data[I] := (Raw[2 * I] + Raw[2 * I + 1]) / 65536;
      end;
      Half := Rate / 2;
      L := Round(TONE_LENGTH * Half);
      SetLength(Pattern, L);
      PatternEnergy := 0;
      for I := 0 to L - 1 do
      begin
        Pattern[I] := ToneAt(I / Half);
        PatternEnergy := PatternEnergy + Sqr(Pattern[I]);
      end;
      // sample I was taken at music time I / Half + Sum / Count
      First := Max(0, Round((Tones[Tone] + EARLIEST - Sum / Count) * Half));
      Last := Min(High(Data) - L, Round((Tones[Tone] + LATEST - Sum / Count) * Half));
      Best := -1;
      BestC := 0;
      for K := First to Last do
      begin
        C := 0;
        Energy := 1e-6;
        for I := 0 to L - 1 do
        begin
          C := C + Data[K + I] * Pattern[I];
          Energy := Energy + Sqr(Data[K + I]);
        end;
        C := Abs(C) / Sqrt(Energy * PatternEnergy);
        if C > BestC then
        begin
          BestC := C;
          Best := K;
        end;
      end;
      if BestC < CLEAR_ENOUGH then
        Continue;
      Found := Best / Half + Sum / Count - Tones[Tone];
      SetLength(Delays, Length(Delays) + 1);
      I := High(Delays);
      while (I > 0) and (Delays[I - 1] > Found) do
      begin
        Delays[I] := Delays[I - 1];
        Dec(I);
      end;
      Delays[I] := Found;
    end;
end;

procedure TScreenSync.Finish;
var
  M, I, Near, N: integer;
begin
  fBack := 0;
  N := 0;
  for M := 0 to High(fMics) do
    with fMics[M] do
    begin
      if Length(Delays) > 0 then
        Delay := Delays[Length(Delays) div 2];
      Near := 0;
      for I := 0 to High(Delays) do
        if Abs(Delays[I] - Delay) < 0.012 then
          Inc(Near);
      Good := Near >= NEEDED;
      Log.LogStatus(Format('Microphone %d: %.1f ms, %d of %d tones', [Player + 1, Delay * 1000, Near, Length(Tones)]), 'TScreenSync');
      if not Good then
        Continue;
      fBack := fBack + Delay + Length(Sound.AnalysisBuffer) / 2 / Rate - FRAME_WAIT;
      Inc(N);
      fPicture := Round((Delay - PICTURE_LEAD) * 100) * 10;
    end;
  if N = 0 then
  begin
    Go(syFailed);
    Exit;
  end;
  // one setting for all microphones
  fBack := fBack / N;
  if not Setups.IsNew then
    fPicture := Ini.AVDelay;
  Go(syPicture);
end;

procedure TScreenSync.Key(K: cardinal);
begin
  case K of
    SDLK_ESCAPE, SDLK_BACKSPACE:
      begin
        // asked once is enough
        if Setups.IsNew then
          Setups.Keep;
        Leave(SoundLib.Back);
      end;
    SDLK_RETURN:
      case fStep of
        syStart, syFailed: Go(syListen);
        syPicture:
          begin
            Setups.Store(fPicture, Max(0, Round(fBack * 100) * 10 - fPicture));
            Go(syDone);
          end;
        syDone: Leave(SoundLib.Start);
      end;
    SDLK_LEFT:
      if fStep = syPicture then
        fPicture := Max(-500, fPicture - 10);
    SDLK_RIGHT:
      if fStep = syPicture then
        fPicture := Min(1000, fPicture + 10);
    SDLK_R:
      if fStep in [syPicture, syDone] then
        Go(syListen);
  end;
end;

// ---------------------------------------------------------------- drawing

procedure TScreenSync.DrawListen;
var
  I: integer;
  T, Share, A: single;
begin
  T := Max(0, Position);
  Share := Limit01(T / LISTEN_TIME);
  if fStep = syThink then
    Share := 1;
  TextMid(Tr('UI_SYNC_LISTENING'), UIEdge, 400, 60, wtBlack, White);
  TextMid(Tr('UI_SYNC_QUIET'), UIEdge, 468, 34, wtLabel, White, 0.9);
  // a dot lights up with every tone
  for I := 0 to High(Tones) do
  begin
    A := 0.25;
    if (fStep = syThink) or (T > Tones[I]) then
      A := 1;
    if A = 1 then
      Box(UIEdge + I * 74, 560, 44, 44, 22, FocusColor)
    else
      Box(UIEdge + I * 74, 560, 44, 44, 22, White, A);
  end;
  Box(UIEdge, 650, UIW - 2 * UIEdge, 10, 5, White, 0.22);
  Box(UIEdge, 650, Max(10, (UIW - 2 * UIEdge) * Share), 10, 5, FocusColor);
end;

procedure TScreenSync.DrawPicture;
var
  D, X, MidY: double;
begin
  D := fPulse.Follow(PreciseTime, Position, fPicture / 1000);

  Paragraph(Tr('UI_SYNC_BALL'), UIEdge, 236, UIW - 2 * UIEdge, 38, 52, wtLabel, White);
  MidY := 590;
  Box(UIEdge, MidY - 3, UIW - 2 * UIEdge, 6, 3, White, 0.22);
  Box(UIW / 2 - 5, MidY - 130, 10, 260, 5, White);
  X := UIW / 2 + D * (UIW - 2 * UIEdge - 80);
  if not fPulse.Ready then
    // the first second finds the beat
  else if (D >= 0) and (D < 0.08) then
    Box(X - 48, MidY - 48, 96, 96, 48, White)
  else
    Box(X - 40, MidY - 40, 80, 80, 40, FocusColor);
  TextMid(Format(Tr('UI_SYNC_DELAY'), [fPicture]), UIW / 2, 800, 34, wtBold, White, 1, alCenter);
end;

// while the microphones listen nobody may speak, not even the computer
procedure TScreenSync.Say(var S: TSpoken);
begin
  case fStep of
    syStart: S.Part := Tr('UI_SYNC_INFO');
    syListen, syThink: S := Default(TSpoken);
    syFailed:
      begin
        S.Part := Tr('UI_SYNC_FAILED');
        if Length(fMics) = 0 then
          AccAppend(S.Part, Tr('UI_SYNC_NO_MIC'))
        else
          AccAppend(S.Part, Tr('UI_SYNC_FAILED_INFO'));
      end;
    syPicture: S.Part := Tr('UI_SYNC_BALL');
    syDone:
      begin
        S.Part := Tr('UI_SYNC_DONE');
        AccAppend(S.Part, Tr('UI_SYNC_DONE_INFO'));
      end;
  end;
end;

procedure TScreenSync.Paint;
var
  I: integer;
  Y: single;
begin
  case fStep of
    syListen:
      begin
        Collect;
        if Position >= LISTEN_TIME - 0.1 then
          Go(syThink)
        else if SDL_GetTicks - fSince > 14000 then
          Go(syFailed);
      end;
    syThink:
      begin
        // one tone per picture, so nothing stands still
        Evaluate(fThought);
        Inc(fThought);
        if fThought > High(Tones) then
          Finish;
      end;
  end;

  Headline(Tr('UI_SYNC'));
  case fStep of
    syStart:
      begin
        Paragraph(Tr('UI_SYNC_INFO'), UIEdge, 250, 1300, 38, 54, wtLabel, White);
        Y := 560;
        TextMid(Tr('UI_SYNC_SETUP'), UIEdge, Y, 34, wtBold, White);
        Y := Y + 60;
        if Setups.Now.Sound <> '' then
        begin
          TextMid(FitText(Setups.Now.Sound, 1300, 32, wtLabel), UIEdge, Y, 32, wtLabel, White, 0.9);
          Y := Y + 50;
        end;
        if Setups.Now.Screen <> '' then
        begin
          TextMid(FitText(Setups.Now.Screen, 1300, 32, wtLabel), UIEdge, Y, 32, wtLabel, White, 0.9);
          Y := Y + 50;
        end;
        if Setups.Now.Mics = '' then
          TextMid(Tr('UI_SYNC_NO_MIC'), UIEdge, Y, 32, wtLabel, White, 0.9)
        else
          TextMid(FitText(Setups.Now.Mics, 1300, 32, wtLabel), UIEdge, Y, 32, wtLabel, White, 0.9);
        Hint(Tr('HUD_ENTER'), Tr('UI_SYNC_GO'), SDLK_RETURN);
        Hint('Esc', Tr('UI_BACK'), SDLK_ESCAPE);
      end;
    syListen, syThink:
      begin
        DrawListen;
        Hint('Esc', Tr('UI_CANCEL'), SDLK_ESCAPE);
      end;
    syFailed:
      begin
        TextMid(Tr('UI_SYNC_FAILED'), UIEdge, 400, 60, wtBlack, White);
        if Length(fMics) = 0 then
          Paragraph(Tr('UI_SYNC_NO_MIC'), UIEdge, 500, 1300, 38, 54, wtLabel, White)
        else
          Paragraph(Tr('UI_SYNC_FAILED_INFO'), UIEdge, 500, 1300, 38, 54, wtLabel, White);
        Hint(Tr('HUD_ENTER'), Tr('UI_TRY_AGAIN'), SDLK_RETURN);
        Hint('Esc', Tr('UI_BACK'), SDLK_ESCAPE);
      end;
    syPicture:
      begin
        DrawPicture;
        Hint(Arrows, Tr('UI_SYNC_MOVE'), SDLK_RIGHT);
        Hint('R', Tr('UI_SYNC_AGAIN'), SDLK_R);
        Hint(Tr('HUD_ENTER'), Tr('UI_SYNC_FITS'), SDLK_RETURN);
        Hint('Esc', Tr('UI_CANCEL'), SDLK_ESCAPE);
      end;
    syDone:
      begin
        Tick(UIEdge, 330, 84, FocusColor);
        TextMid(Tr('UI_SYNC_DONE'), UIEdge, 490, 60, wtBlack, White);
        Paragraph(Tr('UI_SYNC_DONE_INFO'), UIEdge, 590, 1300, 38, 54, wtLabel, White);
        Y := 750;
        for I := 0 to High(fMics) do
          if not fMics[I].Good then
          begin
            TextMid(Format(Tr('UI_SYNC_DEAF'), [fMics[I].Player + 1]), UIEdge, Y, 32, wtLabel, White, 0.9);
            Y := Y + 48;
          end;
        TextMid(Format(Tr('UI_SYNC_VALUES'), [Ini.AVDelay, Ini.MicDelay]), UIEdge, 930, 28, wtLabel, White, 0.8);
        Hint(Tr('HUD_ENTER'), Tr('HUD_DONE'), SDLK_RETURN);
        Hint('R', Tr('UI_SYNC_AGAIN'), SDLK_R);
      end;
  end;
  DrawHints;
end;

end.

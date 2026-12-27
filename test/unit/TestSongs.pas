// Part of an unofficial fork of UltraStar Deluxe, written in December 2026 by
// Claude (Anthropic's AI) under the direction of the fork's owner, see docs/CHANGES.md.
// GPL-2.0-or-later, WITHOUT ANY WARRANTY, see LICENSE.

unit TestSongs;

// Song files, the pitch of a voice and the points for it, the review.

{$MODE Delphi}
{$CODEPAGE UTF8}

interface

uses
  fpcunit,
  testregistry,
  Math,
  SysUtils,
  USong;

type
  TSongFileTest = class(TTestCase)
    published
      procedure ReadsHeader;
      procedure ReadsEveryKindOfNote;
      procedure CommaInTheSpeed;
      procedure WindowsLineEnds;
      procedure ByteOrderMark;
      procedure DuetHasTwoParts;
      procedure BrokenFilesAreRefused;
      procedure PreviewStart;
      procedure TimeOfABeat;
  end;

  // the ball of the sync screen
  TPulseTest = class(TTestCase)
    private
      procedure Run(Fps, Block, Faster, Gap, Stutter: double; out Slowest, Fastest, Off: double);
    published
      procedure SteadyWhileTheSoundRepeats;
      procedure SteadyWithSlowPictures;
      procedure FindsTheClickAgainAfterAGap;
  end;

  TSingingTest = class(TTestCase)
    private
      fSong: TSong;
      procedure Sing(First, Last: integer; Shift: single; Loud: integer = 12000);
      procedure Prepare(Level: integer);
    protected
      procedure TearDown; override;
    published
      procedure HearsEveryHalftone;
      procedure IgnoresQuietNoise;
      procedure PerfectIsFullPoints;
      procedure AnotherOctaveCounts;
      procedure SilenceGivesNothing;
      procedure WrongNotesGiveNothingButRapDoes;
      procedure LevelsForgiveDifferently;
      procedure GoldenNotesCountTwice;
      procedure PartsAddUpToTheTotal;
      procedure ReviewFindsTheBestAndTheWeakLine;
      procedure ReviewOfSilenceIsEmpty;
      procedure FilmOfWholePassages;
  end;

  // a microphone pulled out during a song
  TMicTest = class(TTestCase)
    published
      procedure TwinThatWasThereIsNotTheOneBack;
      procedure WindowsNumberIsNotTheKind;
      procedure UnpluggedGoesQuietAndComesBack;
      procedure TwoAlikeAreNotGuessedSilently;
  end;

implementation

uses
  Classes,
  sdl2,
  UTime,
  TestWorld,
  UBeatTimer,
  UIni,
  UMusic,
  UNote,
  UParty,
  URecord,
  UReview,
  USinging;

const
  HEAD = '#ARTIST:Somebody'#10'#MP3:song.mp3'#10'#BPM:120'#10'#GAP:1500'#10;

procedure TSongFileTest.ReadsHeader;
var
  S: TSong;
begin
  S := MakeSong('Ein schöner Titel', '#ARTIST:Björk'#10'#MP3:song.mp3'#10'#BPM:100'#10'#GAP:2500'#10'#LANGUAGE:German'#10'#YEAR:1999'#10'#GENRE:Pop'#10, ALL_KINDS);
  AssertTrue('is read', Assigned(S));
  AssertEquals('Ein schöner Titel', S.Title);
  AssertEquals('Björk', S.Artist);
  AssertEquals('German', S.Language);
  AssertEquals('Pop', S.Genre);
  AssertEquals(1999, S.Year);
  AssertEquals('four beats in the file are one', 400.0, S.BPM, 0.01);
  AssertEquals(2500.0, S.GAP, 0.01);
  AssertFalse(S.isDuet);
  S.Free;
end;

procedure TSongFileTest.ReadsEveryKindOfNote;
const
  KINDS: array[0..4] of TNoteType = (ntNormal, ntGolden, ntFreestyle, ntRap, ntRapGolden);
var
  S: TSong;
  I: integer;
begin
  S := MakeSong('Notes', HEAD, ALL_KINDS);
  AssertTrue('is read', Assigned(S));
  AssertEquals('lines', 2, Length(S.Tracks[0].Lines));
  AssertEquals('notes', 5, Length(S.Tracks[0].Lines[0].Notes));
  for I := 0 to 4 do
    AssertTrue('kind ' + IntToStr(I), S.Tracks[0].Lines[0].Notes[I].NoteType = KINDS[I]);
  with S.Tracks[0].Lines[0].Notes[1] do
  begin
    AssertEquals(4, StartBeat);
    AssertEquals(4, Duration);
    AssertEquals(2, Tone);
    AssertEquals('the space belongs to the word', ' gold', Text);
  end;
  AssertEquals('4 + 8 + 0 + 4 + 8', 24, S.Tracks[0].Lines[0].ScoreValue);
  AssertEquals(32, S.Tracks[0].ScoreValue);
  S.Free;
end;

procedure TSongFileTest.CommaInTheSpeed;
var
  S: TSong;
begin
  S := MakeSong('Comma', '#ARTIST:A'#10'#MP3:song.mp3'#10'#BPM:151,25'#10'#GAP:100'#10, ALL_KINDS);
  AssertTrue(Assigned(S));
  AssertEquals(605.0, S.BPM, 0.01);
  S.Free;
end;

procedure TSongFileTest.WindowsLineEnds;
var
  S: TSong;
begin
  S := MakeSong('CRLF', StringReplace(HEAD, #10, #13#10, [rfReplaceAll]), StringReplace(ALL_KINDS, #10, #13#10, [rfReplaceAll]));
  AssertTrue(Assigned(S));
  AssertEquals('Somebody', S.Artist);
  AssertEquals(2, Length(S.Tracks[0].Lines));
  AssertEquals(' low', S.Tracks[0].Lines[1].Notes[1].Text);
  S.Free;
end;

procedure TSongFileTest.ByteOrderMark;
var
  S: TSong;
begin
  S := MakeSong('x', '', '');
  AssertTrue('nothing in it', S = nil);
  S := MakeSong('x'#10#$EF#$BB#$BF'#TITLE:y', HEAD, ALL_KINDS);
  S.Free; // must only not crash
end;

procedure TSongFileTest.DuetHasTwoParts;
var
  S: TSong;
begin
  S := MakeSong('Duet', HEAD, 'P1'#10': 0 4 0 One'#10'- 6'#10': 8 4 0 more'#10'P2'#10': 4 4 5 Two'#10'E'#10);
  AssertTrue('is read', Assigned(S));
  AssertTrue(S.isDuet);
  AssertEquals(2, Length(S.Tracks));
  AssertEquals(2, Length(S.Tracks[0].Lines));
  AssertEquals(1, Length(S.Tracks[1].Lines));
  AssertEquals('Two', S.Tracks[1].Lines[0].Notes[0].Text);
  S.Free;
end;

procedure TSongFileTest.BrokenFilesAreRefused;
const
  NOTES: array[0..4] of string = (
    '', 'E'#10, ': 0 4'#10'E'#10, 'What is this?'#10, ': a b c d'#10'E'#10);
var
  S: TSong;
  I: integer;
begin
  S := MakeSong('No speed', '#ARTIST:A'#10'#MP3:song.mp3'#10, ALL_KINDS);
  AssertTrue('without BPM', S = nil);
  S := MakeSong('No audio', '#ARTIST:A'#10'#BPM:100'#10, ALL_KINDS);
  AssertTrue('without audio', S = nil);
  for I := 0 to High(NOTES) do
  begin
    S := MakeSong('Broken', HEAD, NOTES[I]);
    // refused, or at least nothing that can be sung in it; never a crash
    if Assigned(S) then
      AssertEquals('case ' + IntToStr(I), 0, S.Tracks[0].ScoreValue);
    S.Free;
  end;
end;

procedure TSongFileTest.PreviewStart;
var
  S: TSong;
  First, Last: real;
begin
  S := MakeSong('Preview', HEAD + '#PREVIEWSTART:61.5'#10, ALL_KINDS);
  AssertTrue(Assigned(S));
  AssertEquals(61.5, S.PreviewStart, 0.001);
  S.GetPreviewRange(200, First, Last);
  AssertEquals(61.5, First, 0.001);
  AssertTrue('ends later', Last > First);
  S.GetPreviewRange(30, First, Last);
  AssertTrue('a start behind the end of the song does not count', First < 30);
  S.Free;
end;

procedure TSongFileTest.TimeOfABeat;
var
  S: TSong;
begin
  S := MakeSong('Time', HEAD, ALL_KINDS);
  AssertEquals('the gap', 1.5, GetTimeFromBeat(0, S), 0.0001);
  AssertEquals('eight beats a second', 2.5, GetTimeFromBeat(8, S), 0.0001);
  S.Free;
end;

// ---------------------------------------------------------------- singing

const
  RATE = 44100;

type
  TTestDevice = class(TAudioInputDevice)
    public
      function Start(): boolean; override;
      function Stop(): boolean; override;
  end;

function TTestDevice.Start(): boolean;
begin
  Result := true;
end;

function TTestDevice.Stop(): boolean;
begin
  Result := true;
end;

type
  TPluggedDevice = class(TTestDevice)
    public
      Out_, Stopped: boolean; // unplugged; stopped until opened again, like SDL
      Opened: integer;
      function Start(): boolean; override;
      function Lost: boolean; override;
      function Reopen: boolean; override;
  end;

function TPluggedDevice.Start(): boolean;
begin
  Stopped := Out_;
  Result := not Out_;
end;

function TPluggedDevice.Lost: boolean;
begin
  Result := Stopped;
end;

function TPluggedDevice.Reopen: boolean;
begin
  Inc(Opened);
  Result := Start;
end;

// a voice with a few overtones, Tone 0 = C4
procedure Voice(Buffer: TCaptureBuffer; Tone: single; Loud: integer);
var
  I: integer;
  F, T: double;
begin
  F := 440 * Power(2, (Tone - 9) / 12);
  Buffer.LockAnalysisBuffer;
  Buffer.AnalysisBufferSize := Length(Buffer.AnalysisBuffer);
  for I := 0 to High(Buffer.AnalysisBuffer) do
  begin
    T := 2 * Pi * F * I / RATE;
    Buffer.AnalysisBuffer[I] := Round(Loud * (Sin(T) + 0.4 * Sin(2 * T) + 0.2 * Sin(3 * T)) / 1.6);
  end;
  Buffer.UnlockAnalysisBuffer;
end;

procedure Plug;
var
  D: TAudioInputDevice;
begin
  if Assigned(AudioInputProcessor.Sound[0].AudioFormat) then
    Exit;
  D := TTestDevice.Create;
  D.AudioFormat := TAudioFormatInfo.Create(1, RATE, asfS16);
  SetLength(D.CaptureChannel, 1);
  D.LinkCaptureBuffer(0, AudioInputProcessor.Sound[0]);
end;

procedure TSingingTest.Prepare(Level: integer);
begin
  Plug;
  OpenSettings('[Record]'#10'Threshold=10%'#10);
  if Party = nil then
    Party := TParty.Create;
  if LyricsState = nil then
    LyricsState := TLyricsState.Create;
  if fSong = nil then
    fSong := MakeSong('Sing', HEAD, ALL_KINDS);
  CurrentSong := fSong;
  Singing := Default(TSinging);
  PlayersPlay := 1;
  SetLength(Player, 1);
  Player[0] := Default(TPlayer);
  Player[0].Level := Level;
  Player[0].HighNote := -1;
  Review.Start;
end;

procedure TSingingTest.TearDown;
begin
  CurrentSong := nil;
  FreeAndNil(fSong);
end;

// Sings the beats with the right notes, Shift halftones beside them. Loud 0 = silence.
procedure TSingingTest.Sing(First, Last: integer; Shift: single; Loud: integer);
var
  B, L, N: integer;
  Tone_: single;
begin
  for B := First to Last do
  begin
    Tone_ := 0;
    for L := 0 to High(fSong.Tracks[0].Lines) do
      for N := 0 to High(fSong.Tracks[0].Lines[L].Notes) do
        with fSong.Tracks[0].Lines[L].Notes[N] do
          if (B >= StartBeat) and (B < StartBeat + Duration) then
          begin
            Tone_ := Tone;
            fSong.Tracks[0].CurrentLine := L;
          end;
    Voice(AudioInputProcessor.Sound[0], Tone_ + Shift, Loud);
    LyricsState.OldBeatD := B - 1;
    LyricsState.CurrentBeatD := B;
    NewNote(0, nil);
  end;
end;

procedure TSingingTest.HearsEveryHalftone;
var
  T: integer;
begin
  Prepare(0);
  for T := -20 to 20 do
  begin
    Voice(AudioInputProcessor.Sound[0], T, 12000);
    AudioInputProcessor.Sound[0].AnalyzeBuffer;
    AssertTrue('heard ' + IntToStr(T), AudioInputProcessor.Sound[0].ToneValid);
    AssertEquals('tone ' + IntToStr(T), (T + 24) mod 12, AudioInputProcessor.Sound[0].Tone);
  end;
end;

procedure TSingingTest.IgnoresQuietNoise;
begin
  Prepare(0);
  Voice(AudioInputProcessor.Sound[0], 5, 2000);
  AudioInputProcessor.Sound[0].AnalyzeBuffer;
  AssertFalse('6 % with a threshold of 10 %', AudioInputProcessor.Sound[0].ToneValid);
  Ini.MicThreshold := 0.03;
  AudioInputProcessor.Sound[0].AnalyzeBuffer;
  AssertTrue('more sensitive', AudioInputProcessor.Sound[0].ToneValid);
end;

procedure TSingingTest.PerfectIsFullPoints;
var
  L: integer;
begin
  for L := 0 to 2 do
  begin
    Prepare(L);
    Sing(0, 31, 0);
    AssertEquals('level ' + IntToStr(L), 9000, Player[0].ScoreTotalInt);
  end;
end;

procedure TSingingTest.AnotherOctaveCounts;
begin
  Prepare(2);
  Sing(0, 31, -12);
  AssertEquals('an octave lower', 9000, Player[0].ScoreTotalInt);
end;

procedure TSingingTest.SilenceGivesNothing;
begin
  Prepare(0);
  Sing(0, 31, 0, 0);
  AssertEquals(0, Player[0].ScoreTotalInt);
end;

procedure TSingingTest.WrongNotesGiveNothingButRapDoes;
begin
  Prepare(0);
  Sing(0, 31, 4);
  // rap 4 and golden rap 8 of 32
  AssertEquals(9000 * 12 div 32, Player[0].ScoreTotalInt);
end;

procedure TSingingTest.LevelsForgiveDifferently;
const
  // easy: two halftones beside, medium: one, hard: none
  RIGHT: array[0..2] of integer = (2, 1, 0);
var
  L, S: integer;
begin
  for L := 0 to 2 do
    for S := 0 to 3 do
    begin
      Prepare(L);
      Sing(24, 27, S);
      AssertEquals(Format('level %d, %d beside', [L, S]), S <= RIGHT[L], Player[0].ScoreTotalInt > 0);
    end;
end;

procedure TSingingTest.GoldenNotesCountTwice;
var
  Normal: integer;
begin
  Prepare(0);
  Sing(0, 3, 0);
  Normal := Player[0].ScoreTotalInt;
  AssertEquals(1125, Normal);
  Prepare(0);
  Sing(4, 7, 0);
  AssertEquals(2 * Normal, Player[0].ScoreTotalInt);
  AssertEquals('is shown as golden', 2 * Normal, Player[0].ScoreGoldenInt);
end;

procedure TSingingTest.PartsAddUpToTheTotal;
var
  I: integer;
  P: TPlayer;
begin
  RandSeed := 7;
  P := Default(TPlayer);
  for I := 1 to 5000 do
  begin
    P.ResetScores;
    P.Score := Random * 6000;
    P.ScoreGolden := Random * 3000;
    P.ScoreLine := Random * 1000;
    AssertEquals(P.ScoreTotalInt, P.ScoreInt + P.ScoreGoldenInt + P.ScoreLineInt);
  end;
end;

// 70 seconds of a sound of 20 seconds that repeats; its position moves in blocks and is a little off
procedure TPulseTest.Run(Fps, Block, Faster, Gap, Stutter: double; out Slowest, Fastest, Off: double);
var
  Pulse: TPulseClock;
  Clock, Heard, Sound, D, Last, LastClock, Speed, E: double;
begin
  RandSeed := 7;
  Pulse := TPulseClock.Create;
  Slowest := 99;
  Fastest := -99;
  Off := 0;
  Last := 0;
  LastClock := 0;
  Clock := 1000;
  while Clock < 1070 do
  begin
    Clock := Clock + (1 + (Random - 0.5) * 0.5) / Fps;
    if (Stutter > 0) and (Random(40) = 0) then
      Clock := Clock + Stutter;
    Heard := (Clock - 1000.2) * Faster; // what comes out of the speakers
    if Clock > 1030 then
      Heard := Heard - Gap;
    Sound := Max(0, Floor(Heard / Block) * Block + Random * Block);
    Sound := Sound - 20 * Floor(Sound / 20);
    D := Pulse.Follow(Clock, Sound, 0.1);
    if Pulse.Ready and (Last <> 0) then
    begin
      // the same speed on the whole way
      if (D > Last) and (Last > -0.5) then
      begin
        Speed := (D - Last) / (Clock - LastClock);
        Slowest := Min(Slowest, Speed);
        Fastest := Max(Fastest, Speed);
      end;
      E := D - (Heard - 0.1);
      E := Abs(E - Floor(E + 0.5));
      if (Clock > 1003) and ((Clock < 1030) or (Clock > 1033)) and (D > -0.5) then
        Off := Max(Off, E);
    end;
    if Pulse.Ready then
      Last := D;
    LastClock := Clock;
  end;
  Pulse.Free;
end;

procedure TPulseTest.SteadyWhileTheSoundRepeats;
var
  A, B, Off: double;
begin
  Run(60, 0.023, 1, 0, 0, A, B, Off);
  AssertTrue('slowest ' + FloatToStr(A), A > 0.999);
  AssertTrue('fastest ' + FloatToStr(B), B < 1.001);
  AssertTrue('off ' + FloatToStr(Off), Off < 0.008);
end;

procedure TPulseTest.SteadyWithSlowPictures;
var
  A, B, Off: double;
begin
  // a sound card that is a little fast, pictures that stand still for 0.15 s again and again
  Run(17, 0.046, 1.0005, 0, 0.15, A, B, Off);
  AssertTrue('slowest ' + FloatToStr(A), A > 0.999);
  AssertTrue('fastest ' + FloatToStr(B), B < 1.001);
  AssertTrue('off ' + FloatToStr(Off), Off < 0.025);
end;

procedure TPulseTest.FindsTheClickAgainAfterAGap;
var
  A, B, Off: double;
begin
  Run(60, 0.023, 1, 0.09, 0, A, B, Off);
  AssertTrue('slowest ' + FloatToStr(A), A > 0.999);
  AssertTrue('fastest ' + FloatToStr(B), B < 1.001);
  AssertTrue('off ' + FloatToStr(Off), Off < 0.008);
end;

procedure TSingingTest.ReviewFindsTheBestAndTheWeakLine;
var
  I, Good, Weak: integer;
  Notes: string;
begin
  // eight lines of two seconds
  Notes := '';
  for I := 0 to 7 do
    Notes := Notes + Format(': %d 16 %d Line %d'#10'- %d'#10, [I * 20, I, I, I * 20 + 18]);
  fSong := MakeSong('Review', HEAD, Notes + ': 160 16 3 End'#10'E'#10);
  AssertTrue(Assigned(fSong));
  Prepare(2);
  for I := 0 to 8 do
    if I = 3 then
      Sing(I * 20, I * 20 + 15, 5) // all wrong
    else if I = 6 then
      Sing(I * 20, I * 20 + 15, 0) // all right
    else
    begin
      Sing(I * 20, I * 20 + 11, 0);
      Sing(I * 20 + 12, I * 20 + 15, 5);
    end;
  AssertFalse('not while singing', Review.Has(fSong));
  Review.Finish;
  AssertTrue(Review.Has(fSong));
  Good := -1;
  Weak := -1;
  for I := 0 to High(Review.Lines[0]) do
  begin
    if Review.Lines[0][I].Rank = 1 then
      Good := Review.Lines[0][I].Index;
    if Review.Lines[0][I].Rank = -1 then
      Weak := Review.Lines[0][I].Index;
  end;
  AssertEquals('the best line', 6, Good);
  AssertEquals('the weakest line', 3, Weak);
  AssertEquals('Line 6', Review.Text(Review.Lines[0][6]));
end;

procedure TSingingTest.ReviewOfSilenceIsEmpty;
begin
  Prepare(0);
  Sing(0, 31, 0, 0);
  Review.Finish;
  AssertFalse('who does not sing does not sing badly', Review.Has(fSong));
end;

// many evenings with chance: cuts only where a line ends, no moment twice, singers take turns
procedure TSingingTest.FilmOfWholePassages;
var
  Notes, What: string;
  Round_, Crew, P, I, K, B, Short, Share2: integer;
  L: TSungLine;
  T, Len: real;
  C: TClip;
begin
  Notes := '';
  for I := 0 to 59 do
    Notes := Notes + Format(': %d 4 0 Line %d'#10'- %d'#10, [I * 8, I, I * 8 + 5]);
  fSong := MakeSong('Film', HEAD, Notes + ': 480 4 0 End'#10'E'#10);
  AssertTrue(Assigned(fSong));
  RandSeed := 3;
  for Round_ := 1 to 300 do
  begin
    Crew := 1 + Round_ mod 6;
    Prepare(1);
    PlayersPlay := Crew;
    Review.Start;
    for P := 0 to Crew - 1 do
    begin
      T := 10;
      SetLength(Review.Lines[P], 60);
      for I := 0 to 59 do
      begin
        L := Default(TSungLine);
        L.Index := I;
        L.Start := T;
        // from fast rap to slow songs
        L.Stop := T + 0.8 + (Round_ mod 5) + (I * 7 mod 10) / 10;
        T := L.Stop + 0.1 + 0.9 * Ord(I mod 3 = 2) + 8 * Ord(I mod 20 = 19);
        L.Share := Random;
        L.Heard := 1;
        Review.Lines[P][I] := L;
      end;
      Review.Lines[P][Random(60)].Rank := 1;
      repeat
        K := Random(60);
      until Review.Lines[P][K].Rank = 0;
      Review.Lines[P][K].Rank := -1;
    end;
    Review.Cut;
    What := Format('round %d', [Round_]);
    AssertTrue(What + ' has clips', Length(Review.Clips) >= 2);
    Len := 0;
    Short := 0;
    Share2 := 0; // as many from both
    for I := 0 to High(Review.Clips) do
      Share2 := Share2 + 1 - 2 * Review.Clips[I].Player;
    for I := 0 to High(Review.Clips) do
    begin
      C := Review.Clips[I];
      Len := Len + C.Upto - C.From;
      if I > 0 then
        Len := Len - CLIP_FADE;
      AssertTrue(What + ' begins with a line', Abs(C.Start - Review.Lines[C.Player][C.First].Start) < 0.001);
      AssertTrue(What + ' ends with a line', Abs(C.Stop - Review.Lines[C.Player][C.Last].Stop) < 0.001);
      AssertTrue(What + ' first word after the fade', C.Start - C.From > CLIP_FADE);
      AssertTrue(What + ' last word before the fade', C.Upto - CLIP_FADE > C.Stop);
      AssertTrue(What + ' not too long', C.Stop - C.Start <= 13);
      if C.Stop - C.Start < 5 then
        Inc(Short);
      for K := 0 to I - 1 do
        AssertTrue(What + ' no moment twice', (C.Start > Review.Clips[K].Stop) or (C.Stop < Review.Clips[K].Start));
      if (I > 0) and (Crew = 2) and (Share2 = 0) then
        AssertTrue(What + ' takes turns', C.Player <> Review.Clips[I - 1].Player);
    end;
    AssertEquals(What + ' no scraps', 0, Short);
    AssertTrue(What + ' the best at the end', Review.Clips[High(Review.Clips)].Kind = ckBest);
    AssertTrue(Format('%s: %.1f s', [What, Len]), (Len > 30) and (Len < 61));
    for B := 0 to High(Review.Clips) do
    begin
      C := Review.Clips[B];
      AssertEquals(What, C.First, Review.LineAt(C.Player, C, C.From));
      AssertEquals(What, C.Last, Review.LineAt(C.Player, C, C.Upto));
    end;
    Review.Drop;
  end;
  PlayersPlay := 1;
end;

procedure TMicTest.WindowsNumberIsNotTheKind;
begin
  AssertEquals('Mikrofon (USB Microphone)', MicKind('Mikrofon (2- USB Microphone)'));
  AssertEquals('Mikrofon (USB Microphone)', MicKind('Mikrofon (USB Microphone)'));
  AssertEquals('Mic (Headset)', MicKind('Mic (12- Headset)'));
  AssertEquals('Line (2 mics)', MicKind('Line (2 mics)'));
  AssertEquals('Microphone', MicKind('Microphone'));
end;

procedure TMicTest.UnpluggedGoesQuietAndComesBack;
var
  D: TPluggedDevice;
  B: TCaptureBuffer;
  Before: array of TAudioInputDevice;
begin
  Before := Copy(AudioInputProcessor.DeviceList);
  B := TCaptureBuffer.Create;
  D := TPluggedDevice.Create;
  try
    D.AudioFormat := TAudioFormatInfo.Create(1, RATE, asfS16);
    SetLength(D.CaptureChannel, 1);
    D.LinkCaptureBuffer(0, B);
    AudioInputProcessor.DeviceList := [TAudioInputDevice(D)];
    D.Start;
    Voice(B, 0, 12000);

    AudioInputProcessor.WatchMics;
    AssertFalse('plugged in', D.WasLost);

    D.Out_ := true;
    D.Stopped := true;
    AudioInputProcessor.LastTry := int64(SDL_GetTicks) - 5000;
    AudioInputProcessor.WatchMics;
    AssertTrue('seen', D.WasLost);
    AssertTrue('the old tone is gone', B.MaxSampleVolume = 0);
    AssertEquals('tried once', 1, D.Opened);
    AudioInputProcessor.WatchMics;
    AssertEquals('not again within a second', 1, D.Opened);

    D.Out_ := false;
    AudioInputProcessor.WatchMics;
    AssertTrue('stays quiet until it is opened again', D.WasLost);
    AudioInputProcessor.LastTry := int64(SDL_GetTicks) - 5000;
    AudioInputProcessor.WatchMics;
    AssertEquals('opened again', 2, D.Opened);
    AssertFalse('back', D.WasLost);
    AssertFalse(D.Stopped);
  finally
    AudioInputProcessor.DeviceList := Before;
    D.Free;
    B.Free;
  end;
end;

procedure TMicTest.TwoAlikeAreNotGuessedSilently;
var
  Free_, Gone: TStringList;
  Guess: boolean;
begin
  Free_ := TStringList.Create;
  Gone := TStringList.Create;
  try
    // one came back on another port: sure
    Free_.Add('Mic (3- USB)');
    Gone.Add('Mic (2- USB)');
    AssertEquals('Mic (3- USB)', PairAlike('Mic (2- USB)', Free_, Gone, Guess));
    AssertFalse(Guess);

    // both came back with new numbers: in order, and said so
    Free_.Clear;
    Gone.Clear;
    Free_.Add('Mic (4- USB)');
    Free_.Add('Mic (3- USB)');
    Gone.Add('Mic (USB)');
    Gone.Add('Mic (2- USB)');
    AssertEquals('Mic (4- USB)', PairAlike('Mic (USB)', Free_, Gone, Guess));
    AssertTrue(Guess);
    AssertEquals('Mic (3- USB)', PairAlike('Mic (2- USB)', Free_, Gone, Guess));
    AssertTrue(Guess);

    // only one of two is back yet: wait for the other
    Free_.Delete(0);
    AssertEquals('', PairAlike('Mic (USB)', Free_, Gone, Guess));

    // nothing new
    Free_.Clear;
    AssertEquals('', PairAlike('Mic (USB)', Free_, Gone, Guess));
  finally
    Free_.Free;
    Gone.Free;
  end;
end;

procedure TMicTest.TwinThatWasThereIsNotTheOneBack;
var
  Now_, Used, Free_: TStringList;
begin
  Now_ := TStringList.Create;
  Used := TStringList.Create;
  Free_ := TStringList.Create;
  try
    // a second microphone of the same kind is plugged in, but nobody sings into it
    Used.Add('Mic (USB)');
    Now_.Add('Mic (2- USB)');
    Now_.Add('Speakers (Realtek)');
    FreeAlike('Mic (USB)', Now_, Used, 'Mic (2- USB)'#10'Speakers (Realtek)'#10, Free_);
    AssertEquals('the unused one is no replacement', 0, Free_.Count);

    // the real one comes back with a new number
    Now_.Add('Mic (3- USB)');
    FreeAlike('Mic (USB)', Now_, Used, 'Mic (2- USB)'#10'Speakers (Realtek)'#10, Free_);
    AssertEquals(1, Free_.Count);
    AssertEquals('Mic (3- USB)', Free_[0]);
  finally
    Now_.Free;
    Used.Free;
    Free_.Free;
  end;
end;

initialization
  RegisterTests([TSongFileTest, TPulseTest, TSingingTest, TMicTest]);

end.

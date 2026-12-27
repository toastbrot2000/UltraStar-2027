// Part of an unofficial fork of UltraStar Deluxe, written in December 2026 by
// Claude (Anthropic's AI) under the direction of the fork's owner, see CHANGES.md.
// GPL-2.0-or-later, WITHOUT ANY WARRANTY, see LICENSE.

unit UPartyQuiz;

{*
 * "Guess the song", a party round without singing: the rules, without sound
 * or pictures, so that they can be tested. UScreenPartyQuiz plays it.
 *
 * Two sides. A song plays and gets easier to recognise: first only its
 * melody, then the track without the voice, then the record. Whoever knows
 * it presses their key, the music stops and four covers appear. Right: the
 * side gets points, more the faster it was. Wrong: the side is out for this
 * song and the music goes on. Three songs.
 *}

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UPartyRules;

type
  TQuizPhase = (
    qpListen,  // the music plays, both may press
    qpPick,    // one side chooses a cover, the music waits
    qpWrong,   // that was wrong: a short count before the music goes on
    qpReveal,  // the song is shown
    qpOver     // all songs were played
  );

  TQuizStage = (
    qsMelody,  // only the notes, as tones
    qsBacking, // the track without the voice
    qsFull     // the record
  );

  TQuizItem = record
    Song: integer;                    // place in the songs of the party
    Choices: array[0..3] of integer;  // places in the songs of the party, Song is one of them
    Right: integer;                   // 0..3
  end;
  TQuizItems = array of TQuizItem;

  // a note of the melody, in seconds from the start of what is heard
  TQuizNote = record
    Start, Stop: real;
    Hz: real;
  end;
  TQuizNotes = array of TQuizNote;
  TQuizSamples = array of SmallInt;

  TQuizGame = class
    private
      fItems: TQuizItems;
      fCurrent: integer;
      fPhase: TQuizPhase;
      fClock: real;       // seconds of music heard in this song
      fLeft: real;        // seconds left to choose, or of the count after a wrong one
      fOut: array[0..1] of boolean;
      fSide: integer;     // who pressed, -1 = nobody
      fPicked: integer;   // cover chosen last, -1 = none
      fWinner: integer;   // who knew this song, -1 = nobody
      fGained: integer;
      procedure Reveal(Winner: integer);
    public
      Points: array[0..1] of integer;
      Cursor: integer;    // the cover that is selected while choosing
      procedure Start(const Items: TQuizItems);
      procedure Tick(Seconds: real);
      function Buzz(Side: integer): boolean; // false: not now, or that side is out
      procedure Move(Dir: integer);
      procedure Choose(Choice: integer);
      procedure Next;                         // after the song was shown
      function Item: TQuizItem;
      function Stage(Backing: boolean): TQuizStage; // Backing: the song has a track without the voice
      function Zoom: real;                    // of the video: QUIZ_ZOOM at the start, 1 at the end
      function IsOut(Side: integer): boolean;
      property Phase: TQuizPhase read fPhase;
      property Current: integer read fCurrent;
      property Clock: real read fClock;
      property Left: real read fLeft;
      property Side: integer read fSide;
      property Picked: integer read fPicked;
      property Winner: integer read fWinner;
      property Gained: integer read fGained;
      function Count: integer;
  end;

const
  QUIZ_SONGS = 3;
  QUIZ_LONG = 60;      // seconds of music at most
  QUIZ_BACKING = 15;   // from here the track without the voice
  QUIZ_FULL = 30;      // from here the record
  QUIZ_PICK = 8;       // seconds to choose
  QUIZ_COUNT = 3;      // seconds before the music goes on after a wrong one
  QUIZ_MAX = 1000;     // points for knowing it at once
  QUIZ_MIN = 200;      // points for knowing it at the very end
  QUIZ_ZOOM = 6;

// Songs the guests know (sung on this computer before) that were not sung
// at this party, each with three others that are close in time. Never two
// versions of one song among the four. Fewer than QUIZ_SONGS: it cannot be played.
// Keys: one per song, songs with the same key are versions of one song.
function PickQuiz(const Songs: array of TPartySong; const Keys: array of UTF8String): TQuizItems;
// what knowing it after so many seconds of music is worth
function QuizPoints(Clock: real): integer;
// the same title, whatever is written around it: lower case, without brackets and "feat."
function QuizKey(const Title: UTF8String): UTF8String;
// the pitch of a note (0 = C4), moved by octaves into a range that is pleasant to hear
function QuizToneHz(Tone: integer): real;
// the melody as soft tones, mono, 16 bit; Seconds long
function QuizMelody(const Notes: TQuizNotes; Seconds: real; Rate: integer): TQuizSamples;

implementation

uses
  Math,
  SysUtils;

function QuizPoints(Clock: real): integer;
begin
  Result := Round((QUIZ_MAX - (QUIZ_MAX - QUIZ_MIN) * EnsureRange(Clock / QUIZ_LONG, 0, 1)) / 10) * 10;
end;

function QuizToneHz(Tone: integer): real;
begin
  Result := 261.63 * Power(2, Tone / 12);
  while Result < 196 do
    Result := Result * 2;
  while Result >= 784 do
    Result := Result / 2;
end;

function QuizMelody(const Notes: TQuizNotes; Seconds: real; Rate: integer): TQuizSamples;
const
  ATTACK = 0.012;  // seconds; without it every note clicks
  RELEASE = 0.06;
  LOUD = 0.32;
var
  I, K, First, Last: integer;
  T, Len, Env, Phase, Step, V: real;
begin
  SetLength(Result, Max(0, Round(Seconds * Rate)));
  for I := 0 to High(Result) do
    Result[I] := 0;
  for I := 0 to High(Notes) do
  begin
    Len := Notes[I].Stop - Notes[I].Start;
    if (Len <= 0) or (Notes[I].Hz <= 0) then
      Continue;
    First := Max(0, Round(Notes[I].Start * Rate));
    Last := Min(High(Result), Round((Notes[I].Stop + RELEASE) * Rate));
    Phase := 0;
    Step := 2 * Pi * Notes[I].Hz / Rate;
    for K := First to Last do
    begin
      T := K / Rate - Notes[I].Start;
      if T < ATTACK then
        Env := T / ATTACK
      else if T < Len then
        Env := 1 - 0.25 * Min(1, (T - ATTACK) / 0.4) // a little softer while it is held
      else
        Env := 0.75 * Max(0, 1 - (T - Len) / RELEASE);
      // a round tone with a bit of its octave, like a soft organ
      V := LOUD * Env * (Sin(Phase) + 0.25 * Sin(2 * Phase)) / 1.25;
      Phase := Phase + Step;
      Result[K] := EnsureRange(Result[K] + Round(V * 32767), -32767, 32767);
    end;
  end;
end;

function QuizKey(const Title: UTF8String): UTF8String;
var
  I, Depth: integer;
  S: UTF8String;
begin
  S := LowerCase(Title);
  I := Pos(' feat.', S);
  if I > 0 then
    S := Copy(S, 1, I - 1);
  I := Pos(' ft.', S);
  if I > 0 then
    S := Copy(S, 1, I - 1);
  Result := '';
  Depth := 0;
  for I := 1 to Length(S) do
    case S[I] of
      '(', '[': Inc(Depth);
      ')', ']': Depth := Max(0, Depth - 1);
      'a'..'z', '0'..'9', #128..#255:
        if Depth = 0 then
          Result := Result + S[I];
    end;
end;

function PickQuiz(const Songs: array of TPartySong; const Keys: array of UTF8String): TQuizItems;
var
  I, K, N, Need, Best, Tries: integer;
  Cand, Order: array of integer;
  Taken: array of UTF8String;
  Cost, BestCost: real;
  T: integer;
  Item: TQuizItem;
  Same: boolean;

  function KeyOf(Place: integer): UTF8String;
  begin
    Result := '';
    if Place <= High(Keys) then
      Result := Keys[Place];
    if Result = '' then
      Result := '#' + IntToStr(Place); // nothing known: a song of its own
  end;

  function InTaken(const Key: UTF8String): boolean;
  var
    M: integer;
  begin
    Result := false;
    for M := 0 to High(Taken) do
      Result := Result or (Taken[M] = Key);
  end;

begin
  Result := nil;
  // known songs, the best known first, in any order among equal ones
  for Need := KNOWN_TIMES downto 1 do
  begin
    Cand := nil;
    for I := 0 to High(Songs) do
      if not Songs[I].Used and (Songs[I].Times >= Need) then
      begin
        SetLength(Cand, Length(Cand) + 1);
        Cand[High(Cand)] := I;
      end;
    if Length(Cand) >= QUIZ_SONGS then
      Break;
  end;
  for I := High(Cand) downto 1 do
  begin
    K := Random(I + 1);
    T := Cand[I];
    Cand[I] := Cand[K];
    Cand[K] := T;
  end;

  Taken := nil;
  for I := 0 to High(Cand) do
  begin
    if Length(Result) = QUIZ_SONGS then
      Break;
    if InTaken(KeyOf(Cand[I])) then
      Continue;
    SetLength(Taken, Length(Taken) + 1);
    Taken[High(Taken)] := KeyOf(Cand[I]);
    SetLength(Result, Length(Result) + 1);
    Result[High(Result)].Song := Cand[I];
  end;
  if Length(Result) < QUIZ_SONGS then
    Exit(nil);

  // three others for each, close in time, never the same song twice on the screen
  for N := 0 to High(Result) do
  begin
    Item := Result[N];
    SetLength(Order, 1);
    Order[0] := Item.Song;
    for Tries := 1 to 3 do
    begin
      Best := -1;
      BestCost := MaxDouble;
      for I := 0 to High(Songs) do
      begin
        if I = Item.Song then
          Continue;
        // a flag, not MaxDouble: where real has more digits (Linux on x86_64)
        // a comparison with that constant is never true
        Same := false;
        for K := 0 to High(Order) do
          Same := Same or (KeyOf(Order[K]) = KeyOf(I));
        if Same then
          Continue;
        if (Songs[I].Year > 0) and (Songs[Item.Song].Year > 0) then
          Cost := Abs(Songs[I].Year - Songs[Item.Song].Year)
        else
          Cost := 15;
        // not the same artist as the right one: then the cover alone would tell
        if (Songs[I].Artist <> '') and (Songs[I].Artist = Songs[Item.Song].Artist) then
          Cost := Cost + 40;
        // not the answer of another of the songs: seen as wrong once, it would be ruled out there
        for K := 0 to High(Result) do
          if (K <> N) and (KeyOf(Result[K].Song) = KeyOf(I)) then
            Cost := Cost + 100;
        Cost := Cost + Random * 12;
        if Cost < BestCost then
        begin
          BestCost := Cost;
          Best := I;
        end;
      end;
      if Best < 0 then
        Exit(nil); // fewer than four different songs
      SetLength(Order, Length(Order) + 1);
      Order[High(Order)] := Best;
    end;
    Item.Right := Random(4);
    K := 1;
    for I := 0 to 3 do
      if I = Item.Right then
        Item.Choices[I] := Item.Song
      else
      begin
        Item.Choices[I] := Order[K];
        Inc(K);
      end;
    Result[N] := Item;
  end;
end;

{ TQuizGame }

procedure TQuizGame.Start(const Items: TQuizItems);
begin
  fItems := Copy(Items);
  fCurrent := 0;
  Points[0] := 0;
  Points[1] := 0;
  fPhase := qpOver;
  if Length(fItems) = 0 then
    Exit;
  fPhase := qpListen;
  fClock := 0;
  fOut[0] := false;
  fOut[1] := false;
  fSide := -1;
  fPicked := -1;
  fWinner := -1;
  fGained := 0;
end;

function TQuizGame.Count: integer;
begin
  Result := Length(fItems);
end;

function TQuizGame.Item: TQuizItem;
begin
  Result := fItems[Min(fCurrent, High(fItems))];
end;

function TQuizGame.IsOut(Side: integer): boolean;
begin
  Result := fOut[Side];
end;

procedure TQuizGame.Tick(Seconds: real);
begin
  case fPhase of
    qpListen:
      begin
        fClock := fClock + Seconds;
        if fClock >= QUIZ_LONG then
        begin
          fClock := QUIZ_LONG;
          Reveal(-1);
        end;
      end;
    qpPick:
      begin
        fLeft := fLeft - Seconds;
        if fLeft <= 0 then
          Choose(-1); // time is up: as if wrong
      end;
    qpWrong:
      begin
        fLeft := fLeft - Seconds;
        if fLeft <= 0 then
        begin
          fPhase := qpListen;
          fSide := -1;
        end;
      end;
  end;
end;

function TQuizGame.Buzz(Side: integer): boolean;
begin
  Result := (fPhase = qpListen) and (Side in [0, 1]) and not fOut[Side];
  if not Result then
    Exit;
  fSide := Side;
  fPhase := qpPick;
  fLeft := QUIZ_PICK;
  Cursor := 0;
  fPicked := -1;
end;

procedure TQuizGame.Move(Dir: integer);
begin
  if fPhase = qpPick then
    Cursor := EnsureRange(Cursor + Dir, 0, 3);
end;

procedure TQuizGame.Choose(Choice: integer);
begin
  if fPhase <> qpPick then
    Exit;
  fPicked := Choice;
  if Choice = Item.Right then
  begin
    fGained := QuizPoints(fClock);
    Inc(Points[fSide], fGained);
    Reveal(fSide);
    Exit;
  end;
  fOut[fSide] := true;
  if fOut[0] and fOut[1] then
    Reveal(-1)
  else
  begin
    fPhase := qpWrong;
    fLeft := QUIZ_COUNT;
  end;
end;

procedure TQuizGame.Reveal(Winner: integer);
begin
  fWinner := Winner;
  if Winner < 0 then
    fGained := 0;
  fPhase := qpReveal;
end;

procedure TQuizGame.Next;
begin
  if fPhase <> qpReveal then
    Exit;
  Inc(fCurrent);
  if fCurrent >= Length(fItems) then
  begin
    fPhase := qpOver;
    Exit;
  end;
  fPhase := qpListen;
  fClock := 0;
  fOut[0] := false;
  fOut[1] := false;
  fSide := -1;
  fPicked := -1;
  fWinner := -1;
  fGained := 0;
end;

function TQuizGame.Stage(Backing: boolean): TQuizStage;
begin
  if fClock >= QUIZ_FULL then
    Result := qsFull
  else if Backing and (fClock >= QUIZ_BACKING) then
    Result := qsBacking
  else
    Result := qsMelody;
end;

function TQuizGame.Zoom: real;
var
  T: real;
begin
  // pulls back slowly, faster at the end
  T := EnsureRange(fClock / QUIZ_LONG, 0, 1);
  Result := 1 + (QUIZ_ZOOM - 1) * Sqr(1 - T);
end;

end.

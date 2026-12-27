// Part of an unofficial fork of UltraStar Deluxe, written in December 2026 by
// Claude (Anthropic's AI) under the direction of the fork's owner, see CHANGES.md.
// GPL-2.0-or-later, WITHOUT ANY WARRANTY, see LICENSE.

unit TestPartyQuiz;

// Guess the song: which songs, the course of one song, and where it comes in a party.

{$MODE Delphi}

interface

uses
  fpcunit,
  testregistry,
  Math,
  SysUtils,
  UPartyRules,
  UPartyQuiz;

type
  TPartyQuizTest = class(TTestCase)
    private
      Songs: array of TPartySong;
      Keys: array of UTF8String;
      procedure MakeSongs(N: integer);
      function Items: TQuizItems;
    protected
      procedure SetUp; override;
    published
      procedure KnownSongsNotSungTonight;
      procedure NeverTwoVersionsOnScreen;
      procedure AnswersAreNotWrongElsewhere;
      procedure TooFewSongs;
      procedure KeysIgnoreBracketsAndFeat;
      procedure PointsFallWithTime;
      procedure RightAnswer;
      procedure WrongAnswerGoesOn;
      procedure BothWrong;
      procedure TimeUpWhileChoosing;
      procedure NobodyKnowsIt;
      procedure GetsEasier;
      procedure ThreeSongsThenOver;
      procedure OncePerPartyInTheMiddle;
      procedure TryItAsSecondRound;
      procedure SidesAreEven;
      procedure QuizTakesNoTurn;
      procedure FasterSideWins;
      procedure NobodyGuessedNoStars;
      procedure TonesStayPleasant;
      procedure MelodyHasItsNotesOnly;
  end;

implementation

procedure TPartyQuizTest.SetUp;
begin
  RandSeed := 2027;
  MakeSongs(40);
end;

procedure TPartyQuizTest.MakeSongs(N: integer);
var
  I: integer;
begin
  SetLength(Songs, N);
  SetLength(Keys, N);
  for I := 0 to N - 1 do
  begin
    Songs[I] := Default(TPartySong);
    Songs[I].Index := I;
    Songs[I].Artist := 'Artist ' + IntToStr(I mod 13);
    Songs[I].Year := 1960 + (I * 7) mod 60;
    Songs[I].Times := I mod 4;
    Keys[I] := 'song' + IntToStr(I);
  end;
end;

function TPartyQuizTest.Items: TQuizItems;
var
  I, K: integer;
begin
  SetLength(Result, QUIZ_SONGS);
  for I := 0 to QUIZ_SONGS - 1 do
  begin
    Result[I].Song := I * 4;
    Result[I].Right := I mod 4;
    for K := 0 to 3 do
      Result[I].Choices[K] := I * 4 + (K - Result[I].Right + 4) mod 4;
  end;
end;

procedure TPartyQuizTest.KnownSongsNotSungTonight;
var
  T, I, K, N: integer;
  Q: TQuizItems;
begin
  for I := 0 to High(Songs) do
    Songs[I].Used := I mod 5 = 0;
  for T := 1 to 200 do
  begin
    Q := PickQuiz(Songs, Keys);
    AssertEquals(QUIZ_SONGS, Length(Q));
    for I := 0 to High(Q) do
    begin
      AssertFalse('sung tonight', Songs[Q[I].Song].Used);
      AssertTrue('known', Songs[Q[I].Song].Times >= KNOWN_TIMES);
      AssertEquals('the right one is where it says', Q[I].Song, Q[I].Choices[Q[I].Right]);
      N := 0;
      for K := 0 to 3 do
        Inc(N, Ord(Q[I].Choices[K] = Q[I].Song));
      AssertEquals('once among the four', 1, N);
      for K := 0 to I - 1 do
        AssertFalse('the same song twice', Q[K].Song = Q[I].Song);
    end;
  end;
end;

procedure TPartyQuizTest.NeverTwoVersionsOnScreen;
var
  T, I, K, M: integer;
  Q: TQuizItems;
begin
  // every song exists twice: a live version and the studio one
  for I := 0 to High(Keys) do
    Keys[I] := 'song' + IntToStr(I div 2);
  for T := 1 to 200 do
  begin
    Q := PickQuiz(Songs, Keys);
    AssertEquals(QUIZ_SONGS, Length(Q));
    for I := 0 to High(Q) do
    begin
      for K := 0 to 3 do
        for M := K + 1 to 3 do
          AssertFalse('two versions', Keys[Q[I].Choices[K]] = Keys[Q[I].Choices[M]]);
      for K := 0 to I - 1 do
        AssertFalse('the same song again', Keys[Q[K].Song] = Keys[Q[I].Song]);
    end;
  end;
end;

procedure TPartyQuizTest.AnswersAreNotWrongElsewhere;
var
  T, I, K, M: integer;
  Q: TQuizItems;
begin
  for T := 1 to 200 do
  begin
    Q := PickQuiz(Songs, Keys);
    AssertEquals(QUIZ_SONGS, Length(Q));
    for I := 0 to High(Q) do
      for M := 0 to High(Q) do
        if M <> I then
          for K := 0 to 3 do
            AssertFalse('the answer of another song shown as wrong', Q[I].Choices[K] = Q[M].Song);
  end;
end;

procedure TPartyQuizTest.TooFewSongs;
var
  I: integer;
begin
  MakeSongs(5);
  for I := 0 to High(Songs) do
    Songs[I].Times := 0;
  AssertEquals('nobody knows any', 0, Length(PickQuiz(Songs, Keys)));
  MakeSongs(3);
  for I := 0 to High(Songs) do
    Songs[I].Times := 5;
  AssertEquals('fewer than four to choose from', 0, Length(PickQuiz(Songs, Keys)));
  MakeSongs(4);
  for I := 0 to High(Songs) do
    Songs[I].Times := 5;
  AssertEquals('four are enough', QUIZ_SONGS, Length(PickQuiz(Songs, Keys)));
end;

procedure TPartyQuizTest.KeysIgnoreBracketsAndFeat;
begin
  AssertEquals(QuizKey('Hello'), QuizKey('hello (Live)'));
  AssertEquals(QuizKey('Hello'), QuizKey('Hello [Acoustic Version]'));
  AssertEquals(QuizKey('Señorita'), QuizKey('Señorita feat. Somebody'));
  AssertFalse(QuizKey('Hello') = QuizKey('Hello Again'));
end;

procedure TPartyQuizTest.PointsFallWithTime;
var
  T: integer;
begin
  AssertEquals(QUIZ_MAX, QuizPoints(0));
  AssertEquals(QUIZ_MIN, QuizPoints(QUIZ_LONG));
  for T := 1 to QUIZ_LONG do
    AssertTrue(QuizPoints(T) <= QuizPoints(T - 1));
end;

procedure TPartyQuizTest.RightAnswer;
var
  G: TQuizGame;
begin
  G := TQuizGame.Create;
  try
    G.Start(Items);
    G.Tick(10);
    AssertTrue(G.Buzz(1));
    AssertTrue(G.Phase = qpPick);
    AssertFalse('the other side waits', G.Buzz(0));
    G.Tick(3);
    AssertEquals('the music waits while choosing', 10, Round(G.Clock));
    G.Choose(G.Item.Right);
    AssertTrue(G.Phase = qpReveal);
    AssertEquals(1, G.Winner);
    AssertEquals(QuizPoints(10), G.Points[1]);
    AssertEquals(0, G.Points[0]);
  finally
    G.Free;
  end;
end;

procedure TPartyQuizTest.WrongAnswerGoesOn;
var
  G: TQuizGame;
begin
  G := TQuizGame.Create;
  try
    G.Start(Items);
    G.Tick(5);
    G.Buzz(0);
    G.Choose((G.Item.Right + 1) mod 4);
    AssertTrue(G.Phase = qpWrong);
    AssertTrue(G.IsOut(0));
    G.Tick(QUIZ_COUNT - 0.5);
    AssertTrue('still counting', G.Phase = qpWrong);
    G.Tick(1);
    AssertTrue('music again', G.Phase = qpListen);
    AssertFalse('out for this song', G.Buzz(0));
    AssertTrue(G.Buzz(1));
    G.Choose(G.Item.Right);
    AssertEquals(1, G.Winner);
    G.Next;
    AssertFalse('in again with the next song', G.IsOut(0));
  finally
    G.Free;
  end;
end;

procedure TPartyQuizTest.BothWrong;
var
  G: TQuizGame;
begin
  G := TQuizGame.Create;
  try
    G.Start(Items);
    G.Buzz(0);
    G.Choose((G.Item.Right + 1) mod 4);
    G.Tick(QUIZ_COUNT + 0.1);
    G.Buzz(1);
    G.Choose((G.Item.Right + 2) mod 4);
    AssertTrue(G.Phase = qpReveal);
    AssertEquals(-1, G.Winner);
    AssertEquals(0, G.Points[0] + G.Points[1]);
  finally
    G.Free;
  end;
end;

procedure TPartyQuizTest.TimeUpWhileChoosing;
var
  G: TQuizGame;
begin
  G := TQuizGame.Create;
  try
    G.Start(Items);
    G.Buzz(1);
    G.Tick(QUIZ_PICK + 0.1);
    AssertTrue('as if wrong', G.IsOut(1));
    AssertTrue(G.Phase = qpWrong);
  finally
    G.Free;
  end;
end;

procedure TPartyQuizTest.NobodyKnowsIt;
var
  G: TQuizGame;
  I: integer;
begin
  G := TQuizGame.Create;
  try
    G.Start(Items);
    for I := 1 to 70 do
      G.Tick(1);
    AssertTrue(G.Phase = qpReveal);
    AssertEquals(-1, G.Winner);
  finally
    G.Free;
  end;
end;

procedure TPartyQuizTest.GetsEasier;
var
  G: TQuizGame;
begin
  G := TQuizGame.Create;
  try
    G.Start(Items);
    AssertTrue(G.Stage(true) = qsMelody);
    AssertEquals(QUIZ_ZOOM, Round(G.Zoom));
    G.Tick(QUIZ_BACKING + 1);
    AssertTrue(G.Stage(true) = qsBacking);
    AssertTrue('without a track without the voice: still the melody', G.Stage(false) = qsMelody);
    G.Tick(QUIZ_FULL - QUIZ_BACKING);
    AssertTrue(G.Stage(true) = qsFull);
    AssertTrue(G.Stage(false) = qsFull);
    AssertTrue(G.Zoom < QUIZ_ZOOM / 2);
    G.Tick(QUIZ_LONG);
    AssertEquals(1, Round(G.Zoom));
  finally
    G.Free;
  end;
end;

procedure TPartyQuizTest.ThreeSongsThenOver;
var
  G: TQuizGame;
  I: integer;
begin
  G := TQuizGame.Create;
  try
    G.Start(Items);
    for I := 1 to QUIZ_SONGS do
    begin
      AssertEquals(I - 1, G.Current);
      G.Buzz(I mod 2);
      G.Choose(G.Item.Right);
      G.Next;
    end;
    AssertTrue(G.Phase = qpOver);
  finally
    G.Free;
  end;
end;

// ---------------------------------------------------------------- in a party

procedure Guests(R: TPartyRules; N: integer);
var
  I: integer;
begin
  R.Clear;
  for I := 1 to N do
    R.Add('Guest ' + IntToStr(I), pointer(PtrInt(I)));
end;

procedure PlayOne(R: TPartyRules; out X: TRound);
var
  P: array[0..MAX_CREW-1] of integer;
  I: integer;
begin
  X := R.Draw;
  R.DrawEvent(X);
  for I := 0 to High(P) do
    P[I] := Random(100) * 100;
  R.Book(X, R.Judge(X, P));
end;

procedure TPartyQuizTest.OncePerPartyInTheMiddle;
var
  R: TPartyRules;
  N, T, Quizzes, Before, Total, Parties, With_: integer;
  X: TRound;
begin
  R := TPartyRules.Create;
  try
    R.Mics := 2;
    Parties := 0;
    With_ := 0;
    for N := 2 to 8 do
      for T := 1 to 60 do
      begin
        Guests(R, N);
        R.Goal := GoalFor(N, T mod 3);
        R.QuizReady := true;
        Quizzes := 0;
        Before := -1;
        while R.RoundsLeft > 0 do
        begin
          PlayOne(R, X);
          if X.Kind = rkQuiz then
          begin
            Inc(Quizzes);
            Before := R.Played - 1;
            AssertTrue('not the first two rounds', Before >= 2);
            AssertFalse('not the last one', X.Last);
            AssertTrue('two rounds after it at least', R.RoundsLeft >= 2);
          end;
        end;
        Total := R.Played;
        AssertTrue(Format('at most once, %d guests', [N]), Quizzes <= 1);
        if Quizzes = 1 then
          AssertTrue('in the first two thirds', Before <= Total * 2 div 3 + 1);
        Inc(Parties);
        Inc(With_, Quizzes);
      end;
    WriteLn(Format('guess the song: in %d of %d parties', [With_, Parties]));
    AssertTrue('in most parties', With_ * 10 >= Parties * 7);

    // without songs for it, never
    Guests(R, 4);
    R.Goal := GoalFor(4, 1);
    R.QuizReady := false;
    while R.RoundsLeft > 0 do
    begin
      PlayOne(R, X);
      AssertFalse(X.Kind = rkQuiz);
    end;
  finally
    R.Free;
  end;
end;

procedure TPartyQuizTest.TryItAsSecondRound;
var
  R: TPartyRules;
  X: TRound;
  N: integer;
begin
  R := TPartyRules.Create;
  try
    R.Mics := 2;
    for N := 2 to 6 do
    begin
      Guests(R, N);
      R.Goal := GoalFor(N, 1);
      R.QuizReady := true;
      R.TryQuiz := true;
      PlayOne(R, X);
      AssertFalse('not the first round', X.Kind = rkQuiz);
      PlayOne(R, X);
      AssertTrue(Format('the second round, %d guests', [N]), X.Kind = rkQuiz);
    end;
    // a new party is as usual again
    Guests(R, 4);
    AssertFalse(R.TryQuiz);
  finally
    R.Free;
  end;
end;

procedure TPartyQuizTest.SidesAreEven;
var
  R: TPartyRules;
  N, I, K: integer;
  X: TRound;
  Count: array[0..1] of integer;
begin
  R := TPartyRules.Create;
  try
    R.Mics := 2;
    for N := 2 to 8 do
    begin
      Guests(R, N);
      R.Goal := GoalFor(N, 1);
      R.Forced := Ord(rkQuiz);
      X := R.Draw;
      AssertTrue(X.Kind = rkQuiz);
      AssertEquals('everybody plays', N, X.Size);
      Count[0] := 0;
      Count[1] := 0;
      for I := 0 to X.Size - 1 do
      begin
        Inc(Count[SideOf(X, I)]);
        for K := 0 to I - 1 do
          AssertFalse('twice', X.Who[K] = X.Who[I]);
      end;
      AssertTrue(Format('even sides with %d', [N]), Abs(Count[0] - Count[1]) <= 1);
      AssertTrue('the left side is not smaller', Count[0] >= Count[1]);
    end;
  finally
    R.Free;
  end;
end;

procedure TPartyQuizTest.QuizTakesNoTurn;
var
  R: TPartyRules;
  I, Turns: integer;
  X: TRound;
begin
  R := TPartyRules.Create;
  try
    R.Mics := 2;
    Guests(R, 5);
    R.Goal := GoalFor(5, 1);
    Turns := R.RoundsLeft;
    R.Forced := Ord(rkQuiz);
    PlayOne(R, X);
    AssertTrue(X.Kind = rkQuiz);
    AssertEquals('rounds left', Turns, R.RoundsLeft);
    for I := 0 to High(R.Guests) do
    begin
      AssertEquals('no turn', 0, R.Guests[I].Turns);
      AssertEquals('nobody chose a song', 0, R.Guests[I].Chose);
      AssertTrue('stars for everybody', R.Guests[I].Stars >= 1);
    end;
    R.Undo;
    for I := 0 to High(R.Guests) do
      AssertEquals('taken back', 0, R.Guests[I].Stars);
  finally
    R.Free;
  end;
end;

procedure TPartyQuizTest.FasterSideWins;
var
  R: TPartyRules;
  X: TRound;
  Res: TRoundResult;
  I: integer;
begin
  R := TPartyRules.Create;
  try
    R.Mics := 2;
    Guests(R, 4);
    R.Goal := GoalFor(4, 1);
    R.Forced := Ord(rkQuiz);
    X := R.Draw;
    Res := R.Judge(X, [1800, 900]);
    AssertEquals(0, Res.Winner);
    AssertEquals(2, Res.Stars[0]);
    AssertEquals(1, Res.Stars[1]);
    R.Book(X, Res);
    for I := 0 to X.Size - 1 do
      AssertEquals(IfThen(SideOf(X, I) = 0, 2, 1), X.Who[I].Stars);
    Res := R.Judge(X, [1000, 1000]);
    AssertEquals('a draw', -1, Res.Winner);
  finally
    R.Free;
  end;
end;

// 0:0 gives nobody a star, a draw with points gives everybody one
procedure TPartyQuizTest.NobodyGuessedNoStars;
var
  R: TPartyRules;
  X: TRound;
  Res: TRoundResult;
  I: integer;
begin
  R := TPartyRules.Create;
  try
    R.Mics := 2;
    Guests(R, 4);
    R.Goal := GoalFor(4, 1);
    R.Forced := Ord(rkQuiz);
    X := R.Draw;
    Res := R.Judge(X, [0, 0]);
    AssertEquals(-1, Res.Winner);
    AssertEquals(0, Res.Stars[0]);
    AssertEquals(0, Res.Stars[1]);
    R.Book(X, Res);
    for I := 0 to X.Size - 1 do
      AssertEquals(0, X.Who[I].Stars);
    Res := R.Judge(X, [1000, 1000]);
    AssertEquals(2, Res.Stars[0]);
    AssertEquals(2, Res.Stars[1]);
  finally
    R.Free;
  end;
end;

// every pitch is moved by octaves between G3 and G5, the note itself stays
procedure TPartyQuizTest.TonesStayPleasant;
var
  T: integer;
  Hz, Steps: real;
begin
  AssertEquals('C4', 261.63, QuizToneHz(0), 0.01);
  AssertEquals('A4', 440, QuizToneHz(9), 0.1);
  for T := -40 to 40 do
  begin
    Hz := QuizToneHz(T);
    AssertTrue('not too low', Hz >= 196);
    AssertTrue('not too high', Hz < 784);
    Steps := 12 * Log2(Hz / 261.63);
    AssertEquals('the same note', 0, Frac(Abs(Steps - T) / 12 + 0.0001), 0.001);
  end;
end;

// silence before, between and after the notes, sound while they are held, never clipped
procedure TPartyQuizTest.MelodyHasItsNotesOnly;
const
  RATE = 8000;
var
  N: TQuizNotes;
  S: TQuizSamples;

  function Loudest(A, B: real): integer;
  var
    I: integer;
  begin
    Result := 0;
    for I := Round(A * RATE) to Round(B * RATE) - 1 do
      Result := Max(Result, Abs(S[I]));
  end;

begin
  SetLength(N, 2);
  N[0].Start := 1;
  N[0].Stop := 1.5;
  N[0].Hz := 440;
  N[1].Start := 2;
  N[1].Stop := 2.5;
  N[1].Hz := QuizToneHz(4);
  S := QuizMelody(N, 4, RATE);
  AssertEquals('as long as asked', 4 * RATE, Length(S));
  AssertEquals('quiet before', 0, Loudest(0, 0.99));
  AssertTrue('a tone', Loudest(1.1, 1.4) > 5000);
  AssertEquals('quiet between', 0, Loudest(1.6, 1.99));
  AssertTrue('the second tone', Loudest(2.1, 2.4) > 5000);
  AssertEquals('quiet after', 0, Loudest(2.6, 4));
  AssertTrue('not clipped', Loudest(0, 4) < 32767);
  AssertEquals('nothing to play', 0, Length(QuizMelody(nil, 0, RATE)));
end;

initialization
  RegisterTest(TPartyQuizTest);

end.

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

unit UScreenResults;

{*
 * The points after a song. One or two singers share the screen along a slanted
 * line, the winner gets the larger part. More singers get one stripe each.
 * Below are the three best players of the song.
 *}

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UCommon,
  UIni,
  UMenu,
  UProfiles,
  USong,
  UUIScreen;

type
  TScreenResults = class(TUIScreen)
    private
      fSong: TSong;
      fRound: integer;         // medley: shown song, the last one is the total
      fSaved: boolean;         // this song has high scores
      fTop: TSongScores;       // best score of every player
      fBefore: array[0..IMaxPlayerCount-1] of integer; // best score until now, -1 = none
      fFirstEver: boolean;     // nobody had sung the song
      fShown: boolean; // the fade is over, now things may move
      fSince: cardinal;        // start of counting up
      function Medley: boolean;
      function IsTotal: boolean;
      function ColorOf(P: integer): TRGB;
      function Counted: single;
      function Rating(P: integer): UTF8String;
      function Remark(P: integer): UTF8String;
      procedure ShowRound(I: integer);
      procedure LoadTop;
      function Personal(P: integer): boolean;
      function Phase(Start, Time: integer): single;
      procedure Sparks(X, Y: single; const Col: TRGB);
      procedure DrawTitle(X, Y, MaxW: single; const Col: TRGB);
      procedure DrawFace(P: integer; X, Y, Size: single);
      procedure DrawSide(P: integer; X, Y, W: single; Big, Tie: boolean);
      procedure DrawTwo;
      procedure DrawStripes;
      procedure DrawTop;
    protected
      procedure Paint; override;
      procedure Key(K: cardinal); override;
      procedure Say(var S: TSpoken); override;
      function BackSong: TSong; override;
      function WantsPreview: boolean; override;
    public
      Again: boolean; // back from the review, nothing counts up
      constructor Create; override;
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
  UCompanion,
  UGraphic,
  ULanguage,
  UMusic,
  UNote,
  UReview,
  USinging,
  USongs;

const
  COUNT_TIME = 900;
  SEEN = 5000; // everything has come to rest
  TOP_Y = 822;

// ---------------------------------------------------------------- screen

constructor TScreenResults.Create;
begin
  inherited;
  Back := bdRead;
end;

function TScreenResults.Medley: boolean;
begin
  Result := Singing.Medley;
end;

function TScreenResults.IsTotal: boolean;
begin
  Result := Medley and (fRound = High(PlaylistMedley.Stats));
end;

function TScreenResults.BackSong: TSong;
begin
  Result := fSong;
end;

function TScreenResults.WantsPreview: boolean;
begin
  Result := true;
end;

procedure TScreenResults.OnShow;
var
  I, K: integer;
  All: TSongScores;
  Old: boolean;
begin
  inherited;
  fSong := CurrentSong;
  fSaved := not Medley and not Singing.RapIsFree;
  fFirstEver := true;
  for I := 0 to High(fBefore) do
    fBefore[I] := -1;
  if fSaved then
  begin
    All := Profiles.ScoresOf(fSong, false);
    for I := 0 to High(All) do
    begin
      Old := true;
      for K := 0 to High(RoundRows) do
        Old := Old and ((RoundRows[K] = 0) or (RoundRows[K] <> All[I].Row));
      if not Old then
        Continue;
      fFirstEver := false;
      if Assigned(All[I].Profile) then
        for K := 0 to PlayersPlay - 1 do
          if Singers[K] = All[I].Profile then
            fBefore[K] := Max(fBefore[K], All[I].Score);
    end;
    LoadTop;
  end;
  fShown := Again;
  ShowRound(High(PlaylistMedley.Stats));
  if Again then
    fSince := SDL_GetTicks - SEEN;
end;

procedure TScreenResults.OnShowFinish;
begin
  inherited;
  fShown := true;
  if not Again then
    fSince := SDL_GetTicks;
  Again := false;
end;

procedure TScreenResults.LoadTop;
begin
  fTop := Profiles.ScoresOf(fSong, true);
end;

procedure TScreenResults.ShowRound(I: integer);
var
  P: integer;
begin
  fRound := EnsureRange(I, 0, Max(0, High(PlaylistMedley.Stats)));
  fSince := SDL_GetTicks;
  if Medley then
  begin
    for P := 0 to Min(PlayersPlay, Length(PlaylistMedley.Stats[fRound].Player)) - 1 do
      Player[P] := PlaylistMedley.Stats[fRound].Player[P];
    if not IsTotal and (fRound <= High(PlaylistMedley.Song)) then
      fSong := CatSongs.Song[PlaylistMedley.Song[fRound]];
  end;
  Preview.Choose(fSong);
end;

procedure TScreenResults.Key(K: cardinal);
var
  N: integer;
begin
  // the first key only finishes the counting
  if Counted < 1 then
  begin
    fSince := SDL_GetTicks - COUNT_TIME;
    if K in [SDLK_RETURN, SDLK_ESCAPE, SDLK_SPACE, SDLK_BACKSPACE] then
      Exit;
  end;
  case K of
    SDLK_RETURN, SDLK_ESCAPE, SDLK_BACKSPACE:
      if Companion.Live then
        FadeTo(@ScreenUpNext, SoundLib.Back)
      else
        FadeTo(@ScreenSongs, SoundLib.Back);
    SDLK_A:
      begin
        if Medley then
          PlaylistMedley.NumMedleySongs := Length(PlaylistMedley.Song);
        ScreenPlayers.From := @ScreenSongs;
        ScreenPlayers.Open(false);
        FadeTo(@ScreenPlayers, SoundLib.Start);
      end;
    SDLK_R:
      if Review.Has(fSong) then
        FadeTo(@ScreenReview, SoundLib.Start);
    SDLK_H:
      if not IsTotal then
      begin
        ScreenHighScores.Open(fSong, @ScreenSongs);
        FadeTo(@ScreenHighScores, SoundLib.Start);
      end;
    SDLK_F1:
      begin
        ScreenKeys.Open(@ScreenResults);
        FadeTo(@ScreenKeys, SoundLib.Start);
      end;
    SDLK_LEFT, SDLK_RIGHT:
      if Medley then
      begin
        N := Length(PlaylistMedley.Stats);
        ShowRound((fRound + IfThen(K = SDLK_LEFT, N - 1, 1)) mod N);
        AudioPlayback.PlaySound(SoundLib.Option);
      end;
  end;
end;

// ---------------------------------------------------------------- texts

function TScreenResults.Counted: single;
begin
  if not fShown then
    Exit(0);
  Result := Limit01((SDL_GetTicks - fSince) / COUNT_TIME);
end;

// 0..1 from a moment after the start on, 1 without movement
function TScreenResults.Phase(Start, Time: integer): single;
begin
  if Ini.Calm then
    Exit(1);
  if not fShown then
    Exit(0);
  Result := Limit01((integer(SDL_GetTicks - fSince) - Start) / Time);
end;

function TScreenResults.ColorOf(P: integer): TRGB;
begin
  Result := GetPlayerColor(Ini.PlayerColor[P]);
end;

function TScreenResults.Rating(P: integer): UTF8String;
const
  Names: array[0..7] of string = ('TONE_DEAF', 'AMATEUR', 'WANNABE', 'HOPEFUL', 'RISING_STAR', 'LEAD_SINGER', 'SUPERSTAR', 'ULTRASTAR');
  Limits: array[0..6] of integer = (2010, 4010, 5010, 6010, 7510, 8510, 9010);
var
  I: integer;
begin
  if Player[P].ScoreTotalInt = 0 then
    Result := Tr('UI_NO_POINTS')
  else
  begin
    I := 0;
    while (I <= High(Limits)) and (Player[P].ScoreTotalInt >= Limits[I]) do
      Inc(I);
    Result := Tr('SING_SCORE_' + Names[I]);
    if fSaved and (Singers[P] = nil) then
      Result := Result + Tr('UI_NOT_SAVED_TOO');
  end;
end;

// better than ever before
function TScreenResults.Personal(P: integer): boolean;
begin
  Result := fSaved and ScreenSing.SungToEnd and Assigned(Singers[P]) and (fBefore[P] >= 0) and (Player[P].ScoreTotalInt > fBefore[P]);
end;

function TScreenResults.Remark(P: integer): UTF8String;
var
  I, Best, Second: integer;
begin
  Result := '';
  Best := 0;
  Second := 0;
  for I := 0 to PlayersPlay - 1 do
    if Player[I].ScoreTotalInt > Best then
    begin
      Second := Best;
      Best := Player[I].ScoreTotalInt;
    end
    else
      Second := Max(Second, Player[I].ScoreTotalInt);
  if Best = 0 then
  begin
    if P = 0 then
      Result := Tr('UI_HEARD_NOTHING');
    Exit;
  end;
  if Player[P].ScoreTotalInt = 0 then
    Exit;
  if not ScreenSing.SungToEnd then
    Exit; // nothing was saved
  if fSaved and Assigned(Singers[P]) and not fFirstEver and (Player[P].ScoreTotalInt > fBefore[P]) then
  begin
    if fBefore[P] < 0 then
      Result := Tr('UI_FIRST_OWN')
    else
      Result := Format(Tr('UI_NEW_BEST'), [Thousands(Player[P].ScoreTotalInt - fBefore[P])]);
  end
  else if (PlayersPlay > 1) and (Best = Second) and (Player[P].ScoreTotalInt = Best) then
    Result := Tr('UI_TIE')
  else if fSaved and fFirstEver and Assigned(Singers[P]) and (Player[P].ScoreTotalInt = Best) then
    Result := Tr('UI_FIRST_SCORE');
end;

// ---------------------------------------------------------------- drawing

procedure TScreenResults.DrawTitle(X, Y, MaxW: single; const Col: TRGB);
var
  Shadow: single;
begin
  if not Medley then
  begin
    SongChip(fSong, X, Y, MaxW, Col);
    Exit;
  end;
  Shadow := 0;
  if IsTotal then
    TextMid(Tr('SING_TOTAL'), X, Y + 42, 44, wtBold, Col, 1, alLeft, Shadow)
  else
  begin
    SongChip(fSong, X, Y, MaxW - 110, Col);
    TextMid(Format('%d/%d', [fRound + 1, Length(PlaylistMedley.Stats) - 1]),
      X + 106 + Min(MaxW - 216, Max(TextW(TitleOf(fSong), 30), TextW(fSong.Artist, 30))) + 30, Y + 24, 30, wtLabel, Col, 0.8, alLeft, Shadow);
  end;
end;

// a few stars fly off once
procedure TScreenResults.Sparks(X, Y: single; const Col: TRGB);
const
  N = 14;
var
  I: integer;
  T, Angle, Way: single;
begin
  T := Phase(COUNT_TIME, 900);
  if (T <= 0) or (T >= 1) then
    Exit;
  for I := 0 to N - 1 do
  begin
    Angle := 2 * Pi * (I + 0.37 * (I mod 3)) / N;
    Way := (150 + 46 * (I mod 4)) * EaseOut(T);
    Star(X + Cos(Angle) * Way * 1.5, Y + Sin(Angle) * Way * 0.8, 18 + 12 * (I mod 3), Col, 1 - T * T);
  end;
end;

procedure TScreenResults.DrawFace(P: integer; X, Y, Size: single);
var
  Col, Ink: TRGB;
  R: single;
begin
  Col := ColorOf(P);
  Ink := InkOn(Col);
  if Assigned(Singers[P]) and Assigned(Singers[P].Texture) then
  begin
    R := Size * 0.055;
    Box(X - R, Y - R, Size + 2 * R, Size + 2 * R, Size * 0.22 + R, Ink);
    Portrait(Singers[P].Texture, '', X, Y, Size, Col);
  end
  else
    Portrait(nil, FaceName(Player[P].Name), X, Y, Size, Ink);
end;

// name, points and rating of one singer
procedure TScreenResults.DrawSide(P: integer; X, Y, W: single; Big, Tie: boolean);
var
  Col: TRGB;
  Face, NameSize, Points, RowX, A: single;
  Text: UTF8String;

  // the next thing in the row, or at the start of a new row
  procedure Place(Width: single);
  begin
    if (RowX > X) and (RowX + Width > X + W) then
    begin
      RowX := X;
      Y := Y + 70;
    end;
  end;

begin
  Col := InkOn(ColorOf(P));
  Face := IfThen(Big, 112, 88);
  NameSize := IfThen(Big, 76, 54);
  DrawFace(P, X, Y, Face);
  TextMid(FitText(Player[P].Name, W - Face - 24, NameSize, wtBlack), X + Face + 24, Y + Face / 2, NameSize, wtBlack, Col);
  Y := Y + Face;

  Text := Thousands(Round(Player[P].ScoreTotalInt * EaseOut(Counted)));
  Points := 170;
  if Big then
    Points := IfThen(Tie, 210, IfThen(Player[P].ScoreTotalInt > 9999, 240, 300));
  // the size does not change while the points count up
  while (Points > 90) and (TextW(Thousands(Player[P].ScoreTotalInt), Points, wtBlack) > W) do
    Points := Points - 6;
  TextMid(Text, X - Points * 0.03, Y + 30 + Points * 0.36, Points, wtBlack, Col);
  Y := Y + 30 + Points * 0.76 + IfThen(Big, 66, 54);

  RowX := X;
  Text := Rating(P);
  TextMid(Text, RowX, Y, 44, wtBold, Col);
  RowX := RowX + TextW(Text, 44, wtBold) + 34;
  Text := Remark(P);
  if Text <> '' then
  begin
    Place(TextW(Text, 30) + 44);
    A := EaseOut(Phase(COUNT_TIME, 260));
    if Personal(P) then
      Sparks(RowX + (TextW(Text, 30) + 44) / 2, Y, Col);
    Box(RowX, Y - 28, TextW(Text, 30) + 44, 56, 16, Black, 0.5 * A);
    TextMid(Text, RowX + 22, Y, 30, wtLabel, White, A);
    RowX := RowX + TextW(Text, 30) + 44 + 34;
  end;
  if Player[P].ScoreTotalInt > 0 then
  begin
    Text := Format(Tr('UI_POINT_PARTS'), [Thousands(Player[P].ScoreInt), Thousands(Player[P].ScoreGoldenInt), Thousands(Player[P].ScoreLineInt)]);
    Place(TextW(Text, 28));
    TextMid(Text, RowX, Y, 28, wtLabel, Col);
  end;
end;

procedure TScreenResults.DrawTwo;
var
  A, B, Best: integer;
  Cut, Line, Lean: single;
  Tie, Solo: boolean;
  Size: single;
begin
  Solo := PlayersPlay = 1;
  A := Player[0].ScoreTotalInt;
  B := 0;
  if not Solo then
    B := Player[1].ScoreTotalInt;
  Tie := not Solo and (A = B);
  Best := Max(1, Max(A, B));
  if Solo then
    Cut := UIW * 0.63
  else if Tie then
    Cut := UIW / 2
  else
    Cut := EnsureRange(UIW * (0.5 + (A - B) / Best * 1.35) + IfThen(A > B, 30, -60), 711, UIW - 711);

  // the line swings over and the points pull it to the side of the winner
  Lean := 1 - 2.4 * (1 - EaseOut(Phase(0, 620)));
  Line := Cut;
  if not Solo then
    Line := UIW / 2 + (Cut - UIW / 2) * EaseOut(Phase(0, COUNT_TIME))
  else
    Line := Cut * (0.2 + 0.8 * EaseOut(Phase(0, 620)));
  if not Solo then
  begin
    Box(-2, -2, UIW + 4, UIH + 4, 0, ColorOf(1));
    if MixDistance(ColorOf(0), ColorOf(1)) < 0.2 then
      Slant(Line + 8, Black, 0.5, Lean);
  end
  else
  begin
    Size := UIW - Cut - 125 - 60 - UIEdge;
    if not IsTotal then
      Cover(fSong, UIW - UIEdge - Size, 150, Size, 20);
  end;
  Slant(Line, ColorOf(0), 1, Lean);

  DrawTitle(UIEdge, 48, Cut - 60, InkOn(ColorOf(0)));
  DrawSide(0, UIEdge, IfThen(Solo or (A >= B), 184, 330), Cut - 190, Solo or (A >= B), Tie);
  if not Solo then
    DrawSide(1, Cut + IfThen(B >= A, 100, 110), IfThen(B >= A, 184, 330), UIW - UIEdge - Cut - 110, B >= A, Tie);
end;

procedure TScreenResults.DrawStripes;
var
  I, K, Place: integer;
  W, X, Size, Room: single;
  Col: TRGB;
  Text: UTF8String;

  procedure Part(const Name: string; Points: integer; Y: single);
  begin
    TextMid(Thousands(Points), X, Y, 26, wtBold, Col);
    TextMid(Tr(Name), X + TextW(Thousands(Points), 26, wtBold) + 12, Y, 26, wtLabel, Col);
  end;

begin
  W := UIW / PlayersPlay;
  for I := 0 to PlayersPlay - 1 do
    Box(Round(I * W / UIPixel) * UIPixel, -2, W + 4, UIH + 4, 0, ColorOf(I));
  for I := 0 to PlayersPlay - 1 do
  begin
    X := I * W + 34;
    Room := W - 56;
    if I = 0 then
    begin
      // not at the edge of the screen, some televisions cut it off
      X := IfThen(PlayersPlay = 3, UIEdge, 56);
      Room := W - 22 - X;
    end;
    Col := InkOn(ColorOf(I));
    DrawFace(I, X, 178, 120);
    Place := 1;
    for K := 0 to PlayersPlay - 1 do
      if Player[K].ScoreTotalInt > Player[I].ScoreTotalInt then
        Inc(Place);
    if Player[I].ScoreTotalInt > 0 then
      TextMid(IntToStr(Place) + '.', X + 144, 238, 72, wtBlack, Col, EaseOut(Phase(COUNT_TIME, 300)));
    TextMid(FitText(Player[I].Name, Room, 42, wtBold), X, 344, 42, wtBold, Col);
    Size := IfThen(Place = 1, 104, 64);
    while (Size > 40) and (TextW(Thousands(Player[I].ScoreTotalInt), Size, wtBlack) > Room) do
      Size := Size - 4;
    TextMid(Thousands(Round(Player[I].ScoreTotalInt * EaseOut(Counted))), X, 424, Size, wtBlack, Col);
    Size := 32;
    Text := Rating(I);
    while (Size > 24) and (TextW(Text, Size, wtBold) > Room) do
      Size := Size - 1;
    TextMid(FitText(Text, Room, Size, wtBold), X, 496, Size, wtBold, Col);
    if Player[I].ScoreTotalInt > 0 then
    begin
      Part('UI_NOTES', Player[I].ScoreInt, 560);
      Part('UI_GOLDEN', Player[I].ScoreGoldenInt, 600);
      Part('UI_LINES', Player[I].ScoreLineInt, 640);
    end;
    Text := Remark(I);
    if Text <> '' then
    begin
      Size := 26;
      while (Size > 20) and (TextW(Text, Size) > Room - 24) do
        Size := Size - 1;
      Text := FitText(Text, Room - 24, Size, wtLabel);
      Box(X - 8, 690, TextW(Text, Size) + 36, 52, 16, Black, 0.5);
      TextMid(Text, X + 10, 716, Size, wtLabel, White);
    end;
  end;
  // the title lies over several colors
  Box(0, 0, UIW, 150, 0, Black, 0.56);
  DrawTitle(UIEdge, 33, UIW - 2 * UIEdge, White);
end;

// the best three players; who sang just now and is not among them takes the last place
procedure TScreenResults.DrawTop;
var
  I, K, N, Rank, Own: integer;
  X, W, TextX: single;
  S: TSongScore;

  function IsNew(N: integer): boolean;
  var
    P: integer;
  begin
    Result := false;
    for P := 0 to High(RoundRows) do
      Result := Result or ((RoundRows[P] <> 0) and (RoundRows[P] = fTop[N].Row));
  end;

begin
  Own := -1;
  for I := High(fTop) downto 0 do
    if IsNew(I) then
      Own := I;
  W := (UIW - 2 * UIEdge - 24 - 24) / 3;
  for I := 0 to 2 do
  begin
    X := UIEdge + 12 + I * (W + 12);
    N := I;
    if (I = 2) and (Own > 2) then
      N := Own;
    if N > High(fTop) then
    begin
      TextMid(IntToStr(I + 1), X + 24, TOP_Y + 58, 32, wtBold, White);
      TextMid(Tr('UI_FREE'), X + 66, TOP_Y + 58, 28, wtLabel, White);
      Continue;
    end;
    S := fTop[N];
    Rank := N;
    for K := N - 1 downto 0 do
      if fTop[K].Score = S.Score then
        Rank := K;
    if IsNew(N) then
      Box(X, TOP_Y + 12, W * EaseOut(Phase(COUNT_TIME, 320)), 92, 18, White, 0.16 * Phase(COUNT_TIME, 120));
    TextMid(IntToStr(Rank + 1), X + 24, TOP_Y + 58, 32, wtBold, White);
    TextX := X + 24 + Max(24, TextW(IntToStr(Rank + 1), 32, wtBold)) + 18;
    if Assigned(S.Profile) then
      Portrait(S.Profile.Texture, FaceName(S.Profile.Name), TextX, TOP_Y + 24, 68, S.Profile.Col)
    else
      Portrait(nil, FaceName(S.Name), TextX, TOP_Y + 24, 68, RGB($474747));
    TextX := TextX + 86;
    TextMid(Thousands(S.Score), X + W - 24, TOP_Y + 58, 38, wtBold, White, 1, alRight);
    TextMid(FitText(S.Name, X + W - 48 - TextW(Thousands(S.Score), 38, wtBold) - TextX, 28, wtBold), TextX, TOP_Y + 41, 28, wtBold, White);
    TextMid(DateText(S.Date), TextX, TOP_Y + 76, 26, wtLabel, White, 0.9);
    LevelBars(TextX + TextW(DateText(S.Date), 26) + 16, TOP_Y + 85, S.Level, White);
  end;
end;

procedure TScreenResults.Say(var S: TSpoken);
var
  I: integer;
  Text: UTF8String;
begin
  S.Place := Tr('ACC_RESULTS');
  if IsTotal then
    S.Part := Tr('SING_TOTAL')
  else
    S.Part := AccBy(TitleOf(fSong), fSong.Artist);
  for I := 0 to PlayersPlay - 1 do
  begin
    Text := Player[I].Name;
    if Player[I].ScoreTotalInt > 0 then
      AccAppend(Text, Format(Tr('ACC_POINTS'), [Player[I].ScoreTotalInt]), ': ');
    AccAppend(Text, Rating(I), ', ');
    AccAppend(Text, Remark(I));
    AccAppend(S.Focus, Text);
    if Player[I].ScoreTotalInt > 0 then
      AccAppend(S.More, Player[I].Name + ': ' + Format(Tr('UI_NOTES') + ' %d, ' + Tr('UI_GOLDEN') + ' %d, ' + Tr('UI_LINES') + ' %d',
        [Player[I].ScoreInt, Player[I].ScoreGoldenInt, Player[I].ScoreLineInt]));
  end;
  if fSaved then
    for I := 0 to Min(2, High(fTop)) do
      AccAppend(S.More, IntToStr(I + 1) + ', ' + fTop[I].Name + ': ' + Format(Tr('ACC_POINTS'), [fTop[I].Score]));
end;

procedure TScreenResults.Paint;
var
  High_: single;
begin
  if PlayersPlay <= 2 then
    DrawTwo
  else
    DrawStripes;
  High_ := TOP_Y - 6;
  if not fSaved then
    High_ := 932;
  Box(UIEdge, High_, UIW - 2 * UIEdge, 1040 - High_, 28, Black, 0.56);
  if fSaved then
    DrawTop;

  if Companion.Live then
    Hint(Tr('HUD_ENTER'), Tr('UI_NEXT_TITLE'), SDLK_RETURN)
  else
    Hint(Tr('HUD_ENTER'), Tr('UI_CHOOSE_SONG'), SDLK_RETURN);
  if Review.Has(fSong) then
    Hint('R', Tr('UI_REVIEW'), SDLK_R);
  Hint('A', Tr('UI_SING_AGAIN'), SDLK_A);
  if not IsTotal then
    Hint('H', Tr('UI_ALL_SCORES'), SDLK_H);
  if Medley then
    Hint(Arrows, Tr('UI_EACH_SONG'), SDLK_RIGHT);
  DrawHints(UIEdge + 36);
end;

end.

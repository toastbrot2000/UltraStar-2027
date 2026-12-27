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

unit UUIScreen;

{*
 * Base of all screens in the new look: the song behind everything, button
 * hints, mouse areas, questions, panels with a list. A screen only has to say
 * what it shows (Paint) and what a key does (Key).
 *}

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UCanvas,
  UCommon,
  UJoystick,
  UMenu,
  UMusic,
  URenderer,
  USong,
  UUnicodeUtils;

type
  TBackdrop = (
    bdBrowse, // video, dark at the bottom
    bdMenu,   // video, dark on the left
    bdRead    // blurred cover
  );

  THint = record
    Cap, Text: UTF8String;
    Key: cardinal;
    Pad: integer; // the controller button that does the same, see NO_BUTTON
  end;

  TUIScreen = class(TMenu)
    private
      fZones: array of record
        X1, Y1, X2, Y2: single;
        ID: integer;
      end;
      fZoneCount: integer;
      fHints: array of THint;
      fHintCount: integer;
      fLastDraw: cardinal;
      fAskTitle, fAskText, fAskYes: UTF8String;
      fAskTag: integer; // -1 = no question
      fAskNo: boolean;  // Cancel has the focus
      fMouseX, fMouseY: integer;
      fTyping: boolean;
      fSkipText: cardinal; // the letter that opened the field is not typed into it
      fBoard: boolean;     // the letters for a controller are open
      fBoardX, fBoardY: integer;
      fBoardBig: boolean;
      fHead, fPanel, fRow: UTF8String; // what was drawn last, to be read aloud
      procedure ChooseButtons;
      procedure DrawBoard;
      procedure BoardButton(Button: TPadButton);
      procedure DrawAsk;
      function GetAsking: boolean;
      procedure SetTyping(On_: boolean);
    protected
      Step: single;    // seconds since the last picture
      Shown: cardinal; // when the screen appeared
      Back: TBackdrop;
      LettersWait: boolean; // the letters open only when asked for

      function BoardTop: single; // where the letters for a controller begin, or the end of the screen
      procedure Paint; virtual; abstract;
      procedure Key(K: cardinal); virtual;
      procedure Typed(Ch: UCS4Char); virtual;
      procedure Clicked(ID: integer); virtual;
      procedure Hovered(ID: integer); virtual;
      procedure Wheel(Dir: integer); virtual;
      procedure Answered(Tag: integer); virtual; // the question was answered with yes
      procedure Refused(Tag: integer); virtual;
      // for a screen reader: S has the headline, the open panel and its selected row
      procedure Say(var S: TSpoken); virtual;
      function BackSong: TSong; virtual;
      function WantsPreview: boolean; virtual; // keeps the music of the selected song

      procedure Zone(X, Y, W, H: single; ID: integer); // the last one is on top
      procedure Hint(const Cap, Text: UTF8String; HintKey: cardinal);
      procedure DrawHints(Left: single = 0); // at the right edge, or from Left on
      procedure Ask(const Title, Info, Yes: UTF8String; Tag: integer);
      procedure Headline(const S: UTF8String; Y: single = 84);
      procedure SongAtRight(Song: TSong);
      procedure FocusRing(X, Y, W, H, Radius: single; Gap: single = 4; Width: single = 6);
      function Panel(const Title: UTF8String; Rows: integer; RowH: single; const Info: UTF8String = ''): single; // Y of the first row
      procedure PanelRow(Y, RowH: single; Selected: boolean; const Text, Value: UTF8String; ID: integer);
      property Typing: boolean read fTyping write SetTyping;
    public
      property Asking: boolean read GetAsking;
      constructor Create; override;
      procedure OnShow; override;
      procedure OnHide; override;
      function Draw: boolean; override;
      function ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean): boolean; override;
      function ParseMouse(MouseButton: integer; BtnDown: boolean; X, Y: integer): boolean; override;
      function ParseController(Pad: integer; Button: TPadButton; Repeated: boolean): boolean; override;
      procedure Describe(var S: TSpoken); override;
  end;

  // sound and video of the song that is selected
  TPreview = class
    private
      fSong: TSong;
      fSince: cardinal;
      fEnd: real;
      fSound, fSilent, fTriedVideo: boolean;
      fVideo: IVideo;
      fVideoSince: cardinal;
      fClock: cardinal;
      fClockStart: real;
      procedure OpenSound;
      procedure OpenVideo;
    public
      procedure Choose(Song: TSong);  // starts after a moment
      procedure Silent(Song: TSong);  // video without sound, for the main menu
      procedure Stop;
      procedure Forget(Song: TSong);
      procedure Tick;
      function VideoAlpha: single;
      procedure DrawVideo;
      property Song: TSong read fSong;
  end;

const
  PANEL_W = 640;
  ASK_SYNC = 99; // the question about a new sound setup
  NO_BUTTON = -1; // needs a keyboard
  LevelNames: array[0..2] of string = ('UI_EASY', 'UI_MEDIUM', 'UI_HARD');

var
  Preview: TPreview;
  SongColor, FocusColor: TRGB; // glide to the colors of the song on screen

procedure Backdrop(Kind: TBackdrop; Song: TSong; Step: single); // starts the UI, EndUI has to follow
procedure StageLight(const Col: TRGB; Alpha: single); // from the lower left
function Arrows: UTF8String;   // left and right, as the name of keys
function ArrowsUp: UTF8String; // up and down
function SongsText(N: integer): UTF8String; // 1 song, 2 songs
function Tr(const ID: string): UTF8String;
function Thousands(N: integer): UTF8String;
function TitleOf(Song: TSong): UTF8String; // without [DUET]
function ShiftHeld: boolean;
function CtrlHeld: boolean;
// a key, or the button of the controller that is in use; returns the width
function Cap(const Key: UTF8String; Button: TPadButton; X, MidY: single; Alpha: single = 1): single;
function CapW(const Key: UTF8String; Button: TPadButton): single;
procedure Cover(Song: TSong; X, Y, Size, Radius: single; Alpha: single = 1);
procedure SongChip(Song: TSong; X, Y, MaxW: single; const Col: TRGB; Alpha: single = 1);
// breaks the lines, returns how many there are
function Paragraph(const S: UTF8String; X, Y, MaxW, Size, LineH: single; Weight: TWeight; const Col: TRGB; Alpha: single = 1): integer;
procedure Tick(X, Y, Size: single; const Col: TRGB; Alpha: single = 1);
procedure LevelBars(X, Y: single; Level: integer; const Col: TRGB; Alpha: single = 1);
function FaceName(Name: UTF8String): UTF8String;
function DateText(Date: int64): UTF8String; // 'Today' or the date, '' = unknown
procedure AddLetter(var S: UTF8String; Ch: UCS4Char; MaxLength: integer);
procedure RemoveLetter(var S: UTF8String);
function FitEnd(S: UTF8String; MaxW, Size: single; Weight: TWeight): UTF8String; // what fits while somebody types

implementation

uses
  UAccessibility,
  UProfiles,
  USetups,
  sdl2,
  Classes,
  Math,
  SysUtils,
  DateUtils,
  UDisplay,
  UGraphic,
  UIni,
  ULanguage,
  ULog,
  UMain,
  UPath,
  UPathUtils,
  UPlatform,
  USongArt;

const
  SOUND_DELAY = 350;
  PREVIEW_FADE = 3;      // seconds
  PREVIEW_SHARE = 0.7;   // of the volume while singing
  VIDEO_DELAY = 800;
  HINT_KEY = 1000000; // zone numbers of the button hints
  ASK_YES = HINT_KEY - 1;
  ASK_NO = HINT_KEY - 2;

  // letters for a controller
  BOARD_COLS = 10;
  BOARD_ROWS = 4;
  BOARD: array[0..BOARD_ROWS - 1, 0..BOARD_COLS - 1] of integer = (
    ($41, $42, $43, $44, $45, $46, $47, $48, $49, $4A),
    ($4B, $4C, $4D, $4E, $4F, $50, $51, $52, $53, $54),
    ($55, $56, $57, $58, $59, $5A, $C4, $D6, $DC, $DF),
    ($31, $32, $33, $34, $35, $36, $37, $38, $39, $30));

var
  PadShift: boolean = false; // L2 goes back like Shift and Tab
  BackNow, BackOld: TSongArt;
  BackSince: cardinal = 0;
  TintTex, LeftTex: TTexture;

function Arrows: UTF8String;
begin
  Result := UTF8Encode(WideString(WideChar($2190)) + ' ' + WideString(WideChar($2192)));
end;

function ArrowsUp: UTF8String;
begin
  Result := UTF8Encode(WideString(WideChar($2191)) + ' ' + WideString(WideChar($2193)));
end;

function SongsText(N: integer): UTF8String;
begin
  if N = 1 then
    Result := Tr('UI_SONG_ONE')
  else
    Result := Format(Tr('UI_SONGS_N'), [N]);
end;

function Tr(const ID: string): UTF8String;
begin
  Result := Language.Translate(ID);
end;

function Thousands(N: integer): UTF8String;
begin
  Result := IntToStr(N);
  if N >= 1000 then
    Insert(Tr('HUD_THOUSANDS'), Result, Length(Result) - 2);
end;

function TitleOf(Song: TSong): UTF8String;
begin
  Result := StringReplace(Song.Title, ' [DUET]', '', [rfIgnoreCase]);
  Result := StringReplace(Result, ' (DUET)', '', [rfIgnoreCase]);
end;

function ShiftHeld: boolean;
begin
  Result := PadShift or ((SDL_GetModState and (KMOD_LSHIFT or KMOD_RSHIFT)) <> 0);
end;

function CtrlHeld: boolean;
begin
  Result := (SDL_GetModState and (KMOD_LCTRL or KMOD_RCTRL)) <> 0;
end;

function PadWord(Button: TPadButton): UTF8String;

  function Either(const Xbox, PlayStation: UTF8String): UTF8String;
  begin
    Result := PlayStation;
    if LastInputDevice = idXbox then
      Result := Xbox;
  end;

begin
  Result := '';
  case Button of
    pbShare:   Result := Either('View', 'Share');
    pbOptions: Result := Either('Menu', 'Options');
    pbL2, pbR2: Result := Either('LT RT', 'L2 R2');
  end;
end;

function CapW(const Key: UTF8String; Button: TPadButton): single;
begin
  if LastInputDevice = idKeyboard then
    Result := KeyCapW(Key)
  else if PadWord(Button) <> '' then
    Result := KeyCapW(PadWord(Button))
  else if Button in [pbSouth, pbEast, pbWest, pbNorth] then
    Result := 48
  else
    Result := KeyCapW(Key);
end;

function Cap(const Key: UTF8String; Button: TPadButton; X, MidY: single; Alpha: single): single;
const
  R = 2;
var
  S: TShape;
  MidX, D: single;
begin
  Result := CapW(Key, Button);
  if (LastInputDevice = idKeyboard) or not (Button in [pbSouth, pbEast, pbWest, pbNorth, pbShare, pbOptions, pbL2, pbR2]) then
  begin
    KeyCap(Key, X, MidY, Alpha);
    Exit;
  end;
  // round like the buttons, the symbol inside
  S := Shape(X, MidY - 24, Result, 48, 24, White, 0);
  S.Border := 3;
  S.BorderR := 1;
  S.BorderG := 1;
  S.BorderB := 1;
  S.BorderAlpha := Alpha;
  Renderer.DrawShape(S);
  MidX := X + Result / 2;
  if PadWord(Button) <> '' then
    TextMid(PadWord(Button), MidX, MidY, 22, wtBold, White, Alpha, alCenter)
  else if LastInputDevice = idXbox then
    case Button of
      pbSouth: TextMid('A', MidX, MidY, 26, wtBold, White, Alpha, alCenter);
      pbEast:  TextMid('B', MidX, MidY, 26, wtBold, White, Alpha, alCenter);
      pbWest:  TextMid('X', MidX, MidY, 26, wtBold, White, Alpha, alCenter);
      pbNorth: TextMid('Y', MidX, MidY, 26, wtBold, White, Alpha, alCenter);
    end
  else
    case Button of
      pbSouth:
        begin
          D := 8.5;
          Stroke(MidX - D, MidY - D, MidX + D, MidY + D, R, White, Alpha);
          Stroke(MidX - D, MidY + D, MidX + D, MidY - D, R, White, Alpha);
        end;
      pbNorth:
        begin
          Stroke(MidX, MidY - 11, MidX + 11, MidY + 7, R, White, Alpha);
          Stroke(MidX + 11, MidY + 7, MidX - 11, MidY + 7, R, White, Alpha);
          Stroke(MidX - 11, MidY + 7, MidX, MidY - 11, R, White, Alpha);
        end;
      pbEast, pbWest:
        begin
          D := IfThen(Button = pbEast, 11, 9.5);
          S := Shape(MidX - D, MidY - D, 2 * D, 2 * D, IfThen(Button = pbEast, D, 2), White, 0);
          S.Border := 4;
          S.BorderR := 1;
          S.BorderG := 1;
          S.BorderB := 1;
          S.BorderAlpha := Alpha;
          Renderer.DrawShape(S);
        end;
    end;
end;

// the first letter, and a second one if it is not the only player with that letter
function FaceName(Name: UTF8String): UTF8String;
var
  I, K: integer;
  Own, Other: UCS4String;
  Rivals: array of UCS4String;
  Differs: boolean;
begin
  Result := '?';
  Name := Trim(Name);
  if Name = '' then
    Exit;
  Own := UTF8ToUCS4String(UTF8Encode(WideLowerCase(UTF8Decode(Name)))); // ends with a zero
  SetLength(Rivals, 0);
  for I := 0 to Profiles.Count - 1 do
  begin
    Other := UTF8ToUCS4String(UTF8Encode(WideLowerCase(UTF8Decode(Trim(Profiles[I].Name)))));
    if (Length(Other) > 1) and (Other[0] = Own[0]) and (UCS4ToUTF8String(Other) <> UCS4ToUTF8String(Own)) then
    begin
      SetLength(Rivals, Length(Rivals) + 1);
      Rivals[High(Rivals)] := Other;
    end;
  end;
  Result := UTF8UpperCase(UCS4ToUTF8String(Own[0]));
  if Length(Rivals) = 0 then
    Exit;
  for K := 1 to Length(Own) - 2 do
  begin
    Differs := Own[K] > 32;
    for I := 0 to High(Rivals) do
      Differs := Differs and ((K >= Length(Rivals[I]) - 1) or (Rivals[I][K] <> Own[K]));
    if Differs then
      Exit(Result + UCS4ToUTF8String(Own[K]));
  end;
  if Length(Own) > 2 then
    Result := Result + UCS4ToUTF8String(Own[1]);
end;

function DateText(Date: int64): UTF8String;
var
  Day: TDateTime;
begin
  Result := '';
  if Date <= 0 then
    Exit;
  Day := UnixToDateTime(Date);
  if Trunc(Day) = Trunc(Now) then
    Result := Tr('UI_TODAY')
  else
    Result := Format(Tr('UI_DATE'), [DayOf(Day), Tr('UI_MONTH_' + IntToStr(MonthOf(Day))), YearOf(Day)]);
end;

procedure AddLetter(var S: UTF8String; Ch: UCS4Char; MaxLength: integer);
var
  Chars: UCS4String;
begin
  if (Ch < 32) or (Ch = 127) then
    Exit;
  // these strings end with a zero
  Chars := UTF8ToUCS4String(S);
  if Length(Chars) > MaxLength then
    Exit;
  S := TrimLeft(S + UCS4ToUTF8String(Ch));
end;

procedure RemoveLetter(var S: UTF8String);
var
  N: integer;
begin
  N := Length(S);
  while (N > 1) and (Ord(S[N]) and $C0 = $80) do
    Dec(N);
  SetLength(S, Max(0, N - 1));
end;

function FitEnd(S: UTF8String; MaxW, Size: single; Weight: TWeight): UTF8String;
begin
  while (S <> '') and (TextW(S, Size, Weight) > MaxW) do
    UTF8Delete(S, 1, 1);
  Result := S;
end;

procedure Cover(Song: TSong; X, Y, Size, Radius: single; Alpha: single);
var
  Art: TSongArt;
  Fade: single;
begin
  Art := ArtOf(Song);
  Fade := 0;
  if Assigned(Art.Thumb) then
    Fade := Limit01((SDL_GetTicks - Art.Since) / 160)
  else
    Art.Missed;
  if Fade < 1 then
  begin
    Box(X, Y, Size, Size, Radius, MixRGB(Black, Art.Color, 0.55), Alpha);
    if Art.Ready then
      Portrait(nil, TitleOf(Song), X, Y, Size, MixRGB(Black, Art.Color, 0.55), Alpha);
  end;
  if Fade > 0 then
    Picture(Art.Thumb, X, Y, Size, Size, Radius, Alpha * Fade);
end;

procedure SongChip(Song: TSong; X, Y, MaxW: single; const Col: TRGB; Alpha: single);
var
  Shadow: single;
begin
  Shadow := 0.8;
  if Luminance(Col) < 0.5 then
    Shadow := 0;
  Cover(Song, X, Y, 84, 10, Alpha);
  TextMid(FitText(TitleOf(Song), MaxW - 106, 30, wtLabel), X + 106, Y + 24, 30, wtLabel, Col, Alpha, alLeft, Shadow);
  TextMid(FitText(Song.Artist, MaxW - 106, 30, wtLabel), X + 106, Y + 60, 30, wtLabel, Col, Alpha, alLeft, Shadow);
end;

function Paragraph(const S: UTF8String; X, Y, MaxW, Size, LineH: single; Weight: TWeight; const Col: TRGB; Alpha: single): integer;
var
  Words: TStringList;
  Line: UTF8String;
  I: integer;
begin
  Words := TStringList.Create;
  try
    Words.StrictDelimiter := true;
    Words.Delimiter := ' ';
    Words.QuoteChar := #0;
    Words.DelimitedText := S;
    Line := '';
    Result := 1;
    for I := 0 to Words.Count - 1 do
    begin
      if (Line <> '') and (TextW(Line + ' ' + Words[I], Size, Weight) > MaxW) then
      begin
        TextAt(Line, X, Y, Size, Weight, Col, Alpha);
        Y := Y + LineH;
        Inc(Result);
        Line := '';
      end;
      if Line <> '' then
        Line := Line + ' ';
      Line := Line + Words[I];
    end;
    TextAt(Line, X, Y, Size, Weight, Col, Alpha);
  finally
    Words.Free;
  end;
end;

procedure Tick(X, Y, Size: single; const Col: TRGB; Alpha: single);
begin
  Stroke(X + 0.15 * Size, Y + 0.55 * Size, X + 0.4 * Size, Y + 0.8 * Size, Size * 0.085, Col, Alpha);
  Stroke(X + 0.4 * Size, Y + 0.8 * Size, X + 0.85 * Size, Y + 0.22 * Size, Size * 0.085, Col, Alpha);
end;

procedure LevelBars(X, Y: single; Level: integer; const Col: TRGB; Alpha: single);
const
  H: array[0..2] of single = (9, 15, 22);
var
  I: integer;
  A: single;
begin
  for I := 0 to 2 do
  begin
    A := 0.3;
    if I <= Level then
      A := 1;
    Box(X + I * 11, Y - H[I], 7, H[I], 2, Col, A * Alpha);
  end;
end;

// ---------------------------------------------------------------- preview

procedure TPreview.Choose(Song: TSong);
begin
  if (Song = fSong) and not fSilent then
    Exit;
  Stop;
  fSong := Song;
  fSince := SDL_GetTicks;
end;

procedure TPreview.Silent(Song: TSong);
begin
  Stop;
  fSong := Song;
  fSilent := true;
  fSince := SDL_GetTicks;
end;

procedure TPreview.Stop;
begin
  // cutting it off at full volume clicks; whoever plays next opens a new sound
  if fSound then
    AudioPlayback.Fade(0.08, 0);
  fSound := false;
  fSong := nil;
  fSilent := false;
  fTriedVideo := false;
  fEnd := 0;
  if Assigned(fVideo) then
    fVideo.Stop;
  fVideo := nil;
end;

procedure TPreview.Forget(Song: TSong);
begin
  if fSong = Song then
    Stop;
end;

procedure TPreview.OpenSound;
var
  Start: real;
begin
  if Ini.AudioVolume = 0 then
    Exit; // as soon as it is louder
  fSound := true;
  if not Assigned(fSong.Audio) then
    Exit;
  AudioPlayback.Close;
  if not AudioPlayback.Open(fSong.Path.Append(fSong.Audio), nil) then
    Exit;
  fSong.GetPreviewRange(AudioPlayback.Length, Start, fEnd);
  AudioPlayback.Position := Start;
  AudioPlayback.SetVolume(0);
  AudioPlayback.FadeIn(PREVIEW_FADE, PREVIEW_SHARE * Ini.AudioVolume / 100);
end;

procedure TPreview.OpenVideo;
var
  Name: IPath;
begin
  fTriedVideo := true;
  if not Ini.VideoEnabled or not Assigned(fSong.Video) or fSong.Video.IsUnset then
    Exit;
  Name := fSong.Path.Append(fSong.Video);
  if not Name.IsFile then
    Exit;
  fVideo := VideoPlayback.Open(Name);
  if fVideo = nil then
    Exit;
  fClock := SDL_GetTicks;
  if fSilent then
    fClockStart := 40
  else if Ini.AudioVolume = 0 then
    fClockStart := 30
  else
    fClockStart := fSong.VideoGAP + AudioPlayback.Position;
  fVideo.Position := fClockStart;
  fVideo.Play;
  fVideoSince := SDL_GetTicks;
end;

procedure TPreview.Tick;
var
  Now: cardinal;
begin
  if fSong = nil then
    Exit;
  Now := SDL_GetTicks;
  if not fSound and not fSilent and (Now - fSince >= SOUND_DELAY) then
    OpenSound;
  if not fTriedVideo and (Now - fSince >= VIDEO_DELAY) then
    OpenVideo;
  if fSound and (fEnd > 0) and (AudioPlayback.Position >= fEnd) then
  begin
    AudioPlayback.Fade(0.5, 0);
    fEnd := 0;
  end;
end;

function TPreview.VideoAlpha: single;
begin
  Result := 0;
  if Assigned(fVideo) then
    Result := Limit01((SDL_GetTicks - fVideoSince) / 320);
end;

procedure TPreview.DrawVideo;
var
  Time: real;
begin
  if not Assigned(fVideo) then
    Exit;
  Time := fClockStart + (SDL_GetTicks - fClock) / 1000;
  if fSound and not AudioPlayback.Finished and (fEnd > 0) then
    Time := fSong.VideoGAP + AudioPlayback.Position;
  try
    fVideo.GetFrame(Time);
  except
    fVideo := nil;
    Exit;
  end;
  fVideo.SetScreenPosition(0, 0, 0);
  fVideo.Width := RenderW;
  fVideo.Height := RenderH;
  fVideo.Reflection := false;
  fVideo.AspectCorrection := acoCrop;
  fVideo.Alpha := VideoAlpha;
  fVideo.Draw;
end;

// ---------------------------------------------------------------- backdrop

procedure Soften(Art: TSongArt; Alpha: single);
begin
  if Art = nil then
    Exit;
  if Assigned(Art.Soft) then
    Picture(Art.Soft, 0, 0, UIW, UIH, 0, Alpha, 1)
  else
    Box(0, 0, UIW, UIH, 0, MixRGB(Black, Art.Color, 0.4), Alpha);
end;

procedure LoadTint;

  function Load(const Name: string): TTexture;
  begin
    Result := Renderer.LoadTexture(Platform.GetGameSharedPath.Append('ui').Append(Name), TEXTURE_TYPE_TRANSPARENT, 0);
  end;

begin
  if Assigned(TintTex) then
    Exit;
  TintTex := Load('tint.png');
  LeftTex := Load('left.png');
end;

procedure TintBox(Texture: TTexture; const Col: TRGB; Alpha: single);
var
  S: TShape;
begin
  if not Assigned(Texture) or Texture.IsEmpty then
    Exit;
  S := Shape(0, 0, UIW, UIH, 0, Col, Alpha);
  S.Texture := Texture;
  Renderer.DrawShape(S);
end;

procedure ChooseBack(Song: TSong);
var
  Art: TSongArt;
begin
  if Song = nil then
    Exit;
  Art := ArtOf(Song);
  if (Art <> BackNow) and Art.Ready then
  begin
    BackOld := BackNow;
    BackNow := Art;
    BackSince := SDL_GetTicks;
    if BackOld = nil then
    begin
      SongColor := Art.Color;
      FocusColor := Art.Focus;
    end;
  end;
end;

procedure StageLight(const Col: TRGB; Alpha: single);
begin
  TintBox(TintTex, Col, Alpha);
end;

procedure Backdrop(Kind: TBackdrop; Song: TSong; Step: single);
var
  T: single;
begin
  ChooseBack(Song);
  if BackNow <> nil then
  begin
    T := Limit01(Step * 9);
    SongColor := MixRGB(SongColor, BackNow.Color, T);
    FocusColor := MixRGB(FocusColor, BackNow.Focus, T);
  end;

  Renderer.SetClearColor(0, 0, 0, 1);
  Renderer.ClearFrameBuffer(CLEAR_COLOR or CLEAR_DEPTH);
  Renderer.DepthTest := false;
  BeginUI;
  T := Limit01((SDL_GetTicks - BackSince) / 320);
  if T < 1 then
    Soften(BackOld, 1);
  Soften(BackNow, T);
  if (Kind <> bdRead) and (Preview.Song = Song) and (Preview.VideoAlpha > 0) then
  begin
    EndUI;
    Renderer.DepthTest := false;
    Preview.DrawVideo;
    Renderer.DepthTest := false;
    BeginUI;
  end;
  case Kind of
    bdBrowse:
      begin
        TintBox(TintTex, MixRGB(Black, SongColor, 0.78), 1);
        FadeBox(0, 0.16 * UIH, 0.5, 0.1);
        FadeBox(0.16 * UIH, 0.32 * UIH, 0.1, 0.46);
        FadeBox(0.32 * UIH, 0.5 * UIH, 0.46, 0.74);
        FadeBox(0.5 * UIH, UIH, 0.74, 0.92);
      end;
    bdMenu:
      begin
        TintBox(TintTex, MixRGB(Black, SongColor, 0.7), 1);
        TintBox(LeftTex, Black, 1);
        FadeBox(0.76 * UIH, UIH, 0, 0.7); // for the button hints
      end;
    bdRead:
      begin
        Box(0, 0, UIW, UIH, 0, Black, 0.4);
        TintBox(TintTex, MixRGB(Black, SongColor, 0.6), 0.8);
        FadeBox(0, UIH, 0.25, 0.5);
      end;
  end;
end;

// ---------------------------------------------------------------- screen

constructor TUIScreen.Create;
begin
  inherited;
  fAskTag := -1;
end;

procedure TUIScreen.OnShow;
begin
  inherited;
  Shown := SDL_GetTicks;
  fLastDraw := Shown;
  fAskTag := -1;
  LoadTint;
end;

procedure TUIScreen.OnHide;
var
  Next: TMenu;
begin
  inherited;
  Typing := false;
  Next := nil;
  if Assigned(Display.NextScreen) then
    Next := Display.NextScreen^;
  if not (Next is TUIScreen) or not TUIScreen(Next).WantsPreview then
    Preview.Stop;
end;

function TUIScreen.BackSong: TSong;
begin
  Result := nil;
end;

function TUIScreen.WantsPreview: boolean;
begin
  Result := false;
end;

function TUIScreen.Draw: boolean;
var
  Now: cardinal;
begin
  Result := true;
  Now := SDL_GetTicks;
  Step := Min(0.1, (Now - fLastDraw) / 1000);
  fLastDraw := Now;
  SongArtTick;
  if Display.CurrentScreen^ = Self then
    Preview.Tick;
  Backdrop(Back, BackSong, Step);

  fZoneCount := 0;
  fHintCount := 0;
  fHead := '';
  fPanel := '';
  fRow := '';
  Paint;
  if fTyping and fBoard and (LastInputDevice <> idKeyboard) then
    DrawBoard;
  if Asking then
    DrawAsk;
  EndUI;
  Renderer.DepthTest := true;
end;

procedure TUIScreen.Zone(X, Y, W, H: single; ID: integer);
begin
  if fZoneCount >= Length(fZones) then
    SetLength(fZones, fZoneCount + 64);
  fZones[fZoneCount].X1 := X;
  fZones[fZoneCount].Y1 := Y;
  fZones[fZoneCount].X2 := X + W;
  fZones[fZoneCount].Y2 := Y + H;
  fZones[fZoneCount].ID := ID;
  Inc(fZoneCount);
end;

procedure TUIScreen.Hint(const Cap, Text: UTF8String; HintKey: cardinal);
begin
  if fHintCount >= Length(fHints) then
    SetLength(fHints, fHintCount + 8);
  fHints[fHintCount].Cap := Cap;
  fHints[fHintCount].Text := Text;
  fHints[fHintCount].Key := HintKey;
  Inc(fHintCount);
end;

// The controller buttons for the keys on screen. The four most used keys have
// the same button everywhere, the others take what is free.
procedure TUIScreen.ChooseButtons;
const
  Free: array[0..3] of TPadButton = (pbWest, pbNorth, pbShare, pbOptions);
var
  I, K: integer;
  Taken: set of TPadButton;

  function Usual(HintKey: cardinal): integer;
  begin
    case HintKey of
      SDLK_RETURN: Result := Ord(pbSouth);
      SDLK_ESCAPE: Result := Ord(pbEast);
      SDLK_R: Result := Ord(pbWest);
      SDLK_J, SDLK_A: Result := Ord(pbNorth);
      SDLK_P: Result := Ord(pbShare);
      SDLK_M: Result := Ord(pbOptions);
      SDLK_TAB: Result := Ord(pbR2);
      SDLK_LEFT: Result := Ord(pbLeft);
      SDLK_RIGHT: Result := Ord(pbRight);
      SDLK_UP: Result := Ord(pbUp);
      SDLK_DOWN: Result := Ord(pbDown);
      else Result := NO_BUTTON;
    end;
  end;

begin
  Taken := [];
  for I := 0 to fHintCount - 1 do
  begin
    fHints[I].Pad := Usual(fHints[I].Key);
    if fHints[I].Pad <> NO_BUTTON then
      Include(Taken, TPadButton(fHints[I].Pad));
  end;
  if fTyping then
    Include(Taken, pbNorth); // opens the letters
  for I := 0 to fHintCount - 1 do
    if (fHints[I].Pad = NO_BUTTON) and ((fHints[I].Key < SDLK_F1) or (fHints[I].Key > SDLK_F12)) then
      for K := 0 to High(Free) do
        if not (Free[K] in Taken) then
        begin
          fHints[I].Pad := Ord(Free[K]);
          Include(Taken, Free[K]);
          Break;
        end;
end;

procedure TUIScreen.DrawHints(Left: single);
var
  I: integer;
  X, W, MidY, Size, Gap: single;

  // without those that only a keyboard has
  function Seen(K: integer): boolean;
  begin
    Result := (LastInputDevice = idKeyboard) or (fHints[K].Pad <> NO_BUTTON);
  end;

  function Button(K: integer): TPadButton;
  begin
    Result := TPadButton(Max(0, fHints[K].Pad));
  end;

  function Width: single;
  var
    K: integer;
  begin
    Result := -Gap;
    for K := 0 to fHintCount - 1 do
      if Seen(K) then
        Result := Result + Gap + CapW(fHints[K].Cap, Button(K)) + 14 + TextW(fHints[K].Text, Size);
  end;

begin
  ChooseButtons;
  if fTyping and (LastInputDevice <> idKeyboard) then
  begin
    if fBoard then
      Exit; // the letters bring their own hints
    Hint('', Tr('UI_LETTERS'), 0);
    fHints[fHintCount - 1].Pad := Ord(pbNorth);
  end;
  Size := 28;
  Gap := 44;
  MidY := 1030;
  X := Left;
  if Left = 0 then
  begin
    // long words on a narrow screen
    if Width > UIW - 2 * UIEdge - 260 then
    begin
      Size := 26;
      Gap := 30;
    end;
    while (Size > 20) and (Width > UIW - 2 * UIEdge) do
    begin
      Size := Size - 1;
      Gap := Gap - 2;
    end;
    X := UIW - UIEdge - Width;
  end
  else
    MidY := 994;
  for I := 0 to fHintCount - 1 do
  begin
    if not Seen(I) then
      Continue;
    W := Cap(fHints[I].Cap, Button(I), X, MidY);
    TextMid(fHints[I].Text, X + W + 14, MidY, Size, wtLabel, White);
    Zone(X - 10, MidY - 32, W + 34 + TextW(fHints[I].Text, Size), 64, HINT_KEY + I);
    X := X + W + 14 + TextW(fHints[I].Text, Size) + Gap;
  end;
end;

// ---------------------------------------------------------------- letters for a controller

function TUIScreen.BoardTop: single;
begin
  Result := UIH;
  if fTyping and fBoard and (LastInputDevice <> idKeyboard) then
    Result := UIH - BOARD_ROWS * 76 - 150;
end;

procedure TUIScreen.DrawBoard;
const
  KEY_W = 104;
  KEY_H = 76;
  H = BOARD_ROWS * KEY_H + 150;
var
  X0, Y0, X: single;
  C, R: integer;
  S: UTF8String;

  procedure Show(Button: TPadButton; const Text: UTF8String);
  begin
    X := X + Cap('', Button, X, UIH - 50) + 14;
    TextMid(Text, X, UIH - 50, 28, wtLabel, White);
    X := X + TextW(Text, 28) + 44;
  end;

begin
  Box(-2, UIH - H, UIW + 4, H + 4, 0, Black, 0.92);
  X0 := (UIW - BOARD_COLS * KEY_W) / 2;
  Y0 := UIH - H + 34;
  for R := 0 to BOARD_ROWS - 1 do
    for C := 0 to BOARD_COLS - 1 do
    begin
      S := UCS4ToUTF8String(UCS4Char(BOARD[R, C]));
      if (R = fBoardY) and (C = fBoardX) then
      begin
        Box(X0 + C * KEY_W + 4, Y0 + R * KEY_H + 4, KEY_W - 8, KEY_H - 8, 16, White);
        TextMid(S, X0 + (C + 0.5) * KEY_W, Y0 + (R + 0.5) * KEY_H, 44, wtBold, Black, 1, alCenter);
      end
      else
        TextMid(S, X0 + (C + 0.5) * KEY_W, Y0 + (R + 0.5) * KEY_H, 40, wtBold, White, 1, alCenter);
    end;
  X := X0;
  Show(pbSouth, Tr('UI_LETTER_TYPE'));
  Show(pbWest, Tr('UI_LETTER_DELETE'));
  Show(pbNorth, Tr('UI_LETTER_SPACE'));
  Show(pbOptions, Tr('HUD_DONE'));
end;

procedure TUIScreen.BoardButton(Button: TPadButton);
var
  Ch: integer;
begin
  case Button of
    pbLeft: fBoardX := (fBoardX + BOARD_COLS - 1) mod BOARD_COLS;
    pbRight: fBoardX := (fBoardX + 1) mod BOARD_COLS;
    pbUp: fBoardY := (fBoardY + BOARD_ROWS - 1) mod BOARD_ROWS;
    pbDown: fBoardY := (fBoardY + 1) mod BOARD_ROWS;
    pbSouth:
      begin
        Ch := BOARD[fBoardY, fBoardX];
        // the first letter of a word is a capital one
        if not fBoardBig and (Ch >= $41) and (Ch < $DF) then
          Ch := Ch + 32;
        fBoardBig := false;
        Typed(Ch);
      end;
    pbNorth:
      begin
        fBoardBig := true;
        Typed(32);
      end;
    pbWest: Key(SDLK_BACKSPACE);
    pbOptions, pbEast: fBoard := false;
  end;
end;

// Return, Escape and the directions are keys like any other, see PadDefaultKey
function TUIScreen.ParseController(Pad: integer; Button: TPadButton; Repeated: boolean): boolean;
var
  I: integer;
begin
  Result := false;
  if Asking then
    Exit;
  if fTyping and fBoard then
  begin
    Result := true;
    if not Repeated or (Button in [pbLeft, pbRight, pbUp, pbDown]) then
      BoardButton(Button);
    Exit;
  end;
  if Repeated then
    Exit;
  if fTyping and (Button = pbNorth) then
  begin
    fBoard := true;
    Exit(true);
  end;
  if Button in [pbL2, pbR2] then
  begin
    PadShift := Button = pbL2;
    ParseInput(SDLK_TAB, 0, true);
    PadShift := false;
    Exit(true);
  end;
  if Button in [pbWest, pbNorth, pbShare, pbOptions] then
    for I := 0 to fHintCount - 1 do
      if (fHints[I].Pad = Ord(Button)) and (fHints[I].Key <> 0) then
      begin
        PushPadKey(fHints[I].Key);
        Exit(true);
      end;
end;

procedure TUIScreen.Headline(const S: UTF8String; Y: single);
begin
  fHead := S;
  TextMid(S, UIEdge, Y + 38, 76, wtBlack, White);
end;

procedure TUIScreen.SongAtRight(Song: TSong);
var
  X: single;
begin
  X := UIW - UIEdge - 96;
  Cover(Song, X, 84, 96, 12);
  TextMid(FitText(TitleOf(Song), 560, 30, wtLabel), X - 24, 113, 30, wtLabel, White, 1, alRight);
  TextMid(FitText(Song.Artist, 560, 30, wtLabel), X - 24, 151, 30, wtLabel, White, 1, alRight);
end;

procedure TUIScreen.FocusRing(X, Y, W, H, Radius, Gap, Width: single);
begin
  Box(X - Gap - Width, Y - Gap - Width, W + 2 * (Gap + Width), H + 2 * (Gap + Width), Radius + Gap + Width, FocusColor);
  Box(X - Gap, Y - Gap, W + 2 * Gap, H + 2 * Gap, Radius + Gap, Black);
end;

function TUIScreen.Panel(const Title: UTF8String; Rows: integer; RowH: single; const Info: UTF8String): single;
var
  H, X, Top: single;
begin
  H := 34 + 64 + Rows * RowH + 34;
  if Info <> '' then
    H := H + 80;
  X := UIW - UIEdge - PANEL_W;
  Top := Min(UIH - 120, BoardTop - 20) - H;
  fPanel := Title;
  Box(X, Top, PANEL_W, H, 28, Black);
  Zone(X, Top, PANEL_W, H, -1);
  TextMid(FitText(Title, PANEL_W - 68, 44, wtBold), X + 34, Top + 34 + 22, 44, wtBold, White);
  Result := Top + 34 + 64;
  if Info <> '' then
  begin
    Paragraph(Info, X + 34, Result + 28, PANEL_W - 68, 28, 36, wtLabel, White, 0.85);
    Result := Result + 80;
  end;
end;

procedure TUIScreen.PanelRow(Y, RowH: single; Selected: boolean; const Text, Value: UTF8String; ID: integer);
var
  X, W: single;
  Col: TRGB;
begin
  X := UIW - UIEdge - PANEL_W + 34;
  Col := White;
  if Selected then
  begin
    Box(X, Y, PANEL_W - 68, RowH, 16, White);
    Col := Black;
    fRow := Text;
    AccAppend(fRow, Value, ': ');
  end;
  W := 0;
  if Value <> '' then
  begin
    W := TextW(Value, 30, wtLabel) + 20;
    TextMid(Value, X + PANEL_W - 68 - 22, Y + RowH / 2, 30, wtLabel, Col, 1, alRight);
  end;
  TextMid(FitText(Text, PANEL_W - 68 - 44 - W, 34, wtLabel), X + 22, Y + RowH / 2, 34, wtLabel, Col);
  Zone(X, Y, PANEL_W - 68, RowH, ID);
end;

// ---------------------------------------------------------------- questions

procedure TUIScreen.Ask(const Title, Info, Yes: UTF8String; Tag: integer);
begin
  fAskTitle := Title;
  fAskText := Info;
  fAskYes := Yes;
  fAskTag := Tag;
  fAskNo := Tag <> ASK_SYNC; // the others take something away
end;

function TUIScreen.GetAsking: boolean;
begin
  Result := fAskTag >= 0;
end;

procedure TUIScreen.DrawAsk;
const
  W = 920;
  H = 400;
var
  X, Y: single;

  procedure Btn(const Text: UTF8String; Selected: boolean; ID: integer);
  var
    BW: single;
  begin
    BW := TextW(Text, 34, wtLabel) + 68;
    if Selected then
      Box(X, Y + 274, BW, 76, 20, White)
    else
      Box(X, Y + 274, BW, 76, 20, White, 0.15);
    if Selected then
      TextMid(Text, X + 34, Y + 312, 34, wtLabel, Black)
    else
      TextMid(Text, X + 34, Y + 312, 34, wtLabel, White);
    Zone(X, Y + 274, BW, 76, ID);
    X := X + BW + 18;
  end;

begin
  fZoneCount := 0;
  Box(0, 0, UIW, UIH, 0, Black, 0.6);
  X := (UIW - W) / 2;
  Y := (UIH - H) / 2;
  Box(X, Y, W, H, 36, Black);
  X := X + 56;
  TextMid(FitText(fAskTitle, W - 112, 56, wtBlack), X, Y + 84, 56, wtBlack, White);
  Paragraph(fAskText, X, Y + 162, W - 112, 34, 46, wtLabel, White, 0.9);
  Btn(fAskYes, not fAskNo, ASK_YES);
  Btn(Tr('UI_CANCEL'), fAskNo, ASK_NO);
end;

// ---------------------------------------------------------------- read aloud

procedure TUIScreen.Say(var S: TSpoken);
begin
  // a screen that says nothing itself
  if S.Focus = '' then
    AccAppend(S.Part, Tr('ACC_NOT_YET'));
end;

procedure TUIScreen.Describe(var S: TSpoken);
var
  I: integer;
  Keys, Name: UTF8String;
begin
  Keys := '';
  if Asking then
  begin
    S.Place := fAskTitle;
    S.Part := fAskText;
    S.Focus := fAskYes;
    if fAskNo then
      S.Focus := Tr('UI_CANCEL');
    Exit;
  end;
  S.Place := fHead;
  S.Part := fPanel;
  S.Focus := fRow;
  Say(S);
  if fTyping and fBoard and (LastInputDevice <> idKeyboard) then
  begin
    AccAppend(S.Part, S.Focus);
    S.Focus := UCS4ToUTF8String(UCS4Char(BOARD[fBoardY, fBoardX]));
  end;
  for I := 0 to fHintCount - 1 do
    if fHints[I].Cap <> '' then
    begin
      Name := fHints[I].Cap;
      if (Name = Arrows) or (Name = ArrowsUp) then
        Name := Tr('UI_CAP_ARROWS');
      AccAppend(Keys, Name + ': ' + fHints[I].Text, ', ');
    end;
  AccAppend(S.More, Keys);
end;

// ---------------------------------------------------------------- input

procedure TUIScreen.SetTyping(On_: boolean);
begin
  if On_ and not fTyping then
    fSkipText := SDL_GetTicks;
  if On_ <> fTyping then
  begin
    SetTextInput(On_);
    fBoard := On_ and not LettersWait;
    fBoardBig := true;
    fBoardX := 0;
    fBoardY := 0;
  end;
  fTyping := On_;
end;

procedure TUIScreen.Key(K: cardinal);
begin
end;

procedure TUIScreen.Typed(Ch: UCS4Char);
begin
end;

procedure TUIScreen.Clicked(ID: integer);
begin
end;

procedure TUIScreen.Hovered(ID: integer);
begin
end;

procedure TUIScreen.Wheel(Dir: integer);
begin
end;

procedure TUIScreen.Refused(Tag: integer);
begin
  // asked only once
  if Tag = ASK_SYNC then
    Setups.Keep;
end;

procedure TUIScreen.Answered(Tag: integer);
begin
end;

function TUIScreen.ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean): boolean;
var
  Tag: integer;
begin
  Result := true;
  if not PressedDown then
    Exit;
  if CharCode <> 0 then
  begin
    if fTyping and not Asking and ((fSkipText = 0) or (SDL_GetTicks - fSkipText > 100)) then
      Typed(CharCode);
    fSkipText := 0;
    Exit;
  end;
  if PressedKey = 0 then
    Exit;
  if (fSkipText <> 0) and (SDL_GetTicks <> fSkipText) then
    fSkipText := 0;
  if not Asking then
  begin
    Key(PressedKey);
    Exit;
  end;
  case PressedKey of
    SDLK_LEFT: fAskNo := false;
    SDLK_RIGHT: fAskNo := true;
    SDLK_ESCAPE, SDLK_BACKSPACE:
      begin
        Tag := fAskTag;
        fAskTag := -1;
        Refused(Tag);
      end;
    SDLK_RETURN:
      begin
        Tag := fAskTag;
        fAskTag := -1;
        if fAskNo then
          Refused(Tag)
        else
          Answered(Tag);
      end;
  end;
end;

function TUIScreen.ParseMouse(MouseButton: integer; BtnDown: boolean; X, Y: integer): boolean;
var
  MX, MY: single;
  I, ID: integer;
  Moved: boolean;
begin
  Result := true;
  if BtnDown and (MouseButton = SDL_BUTTON_RIGHT) then
    Exit(ParseInput(SDLK_ESCAPE, 0, true));
  if BtnDown and ((MouseButton = SDL_BUTTON_WHEELUP) or (MouseButton = SDL_BUTTON_WHEELDOWN)) then
  begin
    if not Asking then
      Wheel(IfThen(MouseButton = SDL_BUTTON_WHEELUP, -1, 1));
    Exit;
  end;
  Moved := (X <> fMouseX) or (Y <> fMouseY);
  fMouseX := X;
  fMouseY := Y;
  MX := X / ScreenW * UIW;
  MY := Y / ScreenH * UIH;
  ID := -1;
  for I := fZoneCount - 1 downto 0 do
    if (MX >= fZones[I].X1) and (MX < fZones[I].X2) and (MY >= fZones[I].Y1) and (MY < fZones[I].Y2) then
    begin
      ID := fZones[I].ID;
      Break;
    end;
  if ID < 0 then
    Exit;
  if BtnDown and (MouseButton = SDL_BUTTON_LEFT) then
  begin
    if ID >= HINT_KEY then
      Exit(ParseInput(fHints[ID - HINT_KEY].Key, 0, true));
    if (ID = ASK_YES) or (ID = ASK_NO) then
    begin
      fAskNo := ID = ASK_NO;
      Exit(ParseInput(SDLK_RETURN, 0, true));
    end;
    Clicked(ID);
  end
  else if Moved and (MouseButton = 0) then
  begin
    if (ID = ASK_YES) or (ID = ASK_NO) then
      fAskNo := ID = ASK_NO
    else if ID < HINT_KEY then
      Hovered(ID);
  end;
end;

initialization
  Preview := TPreview.Create;
  SongColor := RGB($4a78b0);
  FocusColor := Readable(SongColor);

finalization
  Preview.Free;

end.

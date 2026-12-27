{* UltraStar Deluxe - Karaoke Game
 *
 * Accessibility support: speech output via NVDA (nvdaControllerClient.dll)
 * with SAPI as fallback when no screen reader is running.
 *
 * The game draws everything itself with OpenGL, so screen readers cannot
 * see anything. Once per frame this unit asks the screen in front what it
 * shows (TMenu.Describe) and speaks what has changed.
 *
 * The speech output is by arminmoradi96, taken over from UltraStar Community
 * Edition, commits f676ba85 and c88429c2 (pull request #601, first UltraStar
 * Deluxe #1539), GPL-2.0-or-later. How the screens are described was written
 * anew for this fork in December 2026 by Claude (Anthropic's AI) under the
 * direction of the fork's owner, see docs/CHANGES.md.
 *
 * This program is free software; you can redistribute it and/or
 * modify it under the terms of the GNU General Public License
 * as published by the Free Software Foundation; either version 2
 * of the License, or (at your option) any later version.
 *}

unit UAccessibility;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UMenu;

{ On while a screen reader runs, or with the switch -screenreader. Never with
  -noscreenreader. Without it nothing of this unit does anything. }
function AccessibilityEnabled: boolean;

{ Once, as soon as the texts are loaded: says that the game is starting. }
procedure AccStart;

{ Once per frame after drawing. }
procedure AccTick;

{ F2 reads the screen again, with its keys. True if the key was used. }
function AccKey(Key: cardinal): boolean;

{ Before the program ends. }
procedure AccStop;

{ Speaks Text. If Interrupt is true, speech in progress is cancelled first. }
procedure AccSpeak(const Text: UTF8String; Interrupt: boolean = true);

{ What has to be said when a screen looked like Old and looks like New now. }
function AccChange(const Old, New: TSpoken): UTF8String;
{ Everything about a screen }
function AccAll(const S: TSpoken): UTF8String;

{ Adds a part to a text, without a second full stop after a question mark }
procedure AccAppend(var S: UTF8String; const Part: UTF8String; const Sep: UTF8String = '. ');
{ "Rock, 3 of 16" }
function AccNth(const Text: UTF8String; N, Total: integer): UTF8String;
{ The rows that a list shows after scrolling from row Old to row New, only those that
  were not there before. Old = -1: all of them }
procedure AccFresh(Old, New, Rows, Total: integer; out First, Last: integer);
{ "Title by Artist" }
function AccBy(const Title, Artist: UTF8String): UTF8String;

implementation

uses
  {$IFDEF MSWINDOWS}
  Windows,
  ComObj,
  Variants,
  {$ENDIF}
  sdl2,
  SysUtils,
  UCommandLine,
  UCountIn,
  UDisplay,
  UGraphic,
  UIni,
  ULanguage,
  ULog,
  UMain,
  UPopup;

const
  CHECK_TIME = 2000; // ms between two looks for a screen reader

var
  Enabled:   boolean = false;
  Welcomed:  boolean = false;  // the key for help was named
  NextCheck: cardinal = 0;
  Last:      TSpoken;

{$IFDEF MSWINDOWS}
type
  TNvdaTestIfRunning = function: longword; stdcall;
  TNvdaSpeakText     = function(Text: PWideChar): longword; stdcall;
  TNvdaCancelSpeech  = function: longword; stdcall;
  TNvdaBraille       = function(Text: PWideChar): longword; stdcall;

var
  NvdaLib:          HMODULE = 0;
  NvdaLoadTried:    boolean = false;
  NvdaTestIfRunning: TNvdaTestIfRunning = nil;
  NvdaSpeakText:    TNvdaSpeakText = nil;
  NvdaCancelSpeech: TNvdaCancelSpeech = nil;
  NvdaBraille:      TNvdaBraille = nil;

  Sapi:             OleVariant;
  SapiTried:        boolean = false;
  SapiLanguage:     string = '';

// test scripts run unseen and unheard beside a game in use
function Hidden: boolean;
begin
  Result := SysUtils.GetEnvironmentVariable('USDX_HIDDEN') <> '';
end;

procedure LoadNvda;
begin
  if NvdaLoadTried then
    Exit;
  NvdaLoadTried := true;
  NvdaLib := LoadLibraryW(PWideChar(UnicodeString(ExtractFilePath(ExpandFileName(ParamStr(0))) + 'nvdaControllerClient.dll')));
  if NvdaLib = 0 then
  begin
    Log.LogWarn('nvdaControllerClient.dll not found, using SAPI only', 'UAccessibility');
    Exit;
  end;
  NvdaTestIfRunning := TNvdaTestIfRunning(GetProcAddress(NvdaLib, 'nvdaController_testIfRunning'));
  NvdaSpeakText     := TNvdaSpeakText(GetProcAddress(NvdaLib, 'nvdaController_speakText'));
  NvdaCancelSpeech  := TNvdaCancelSpeech(GetProcAddress(NvdaLib, 'nvdaController_cancelSpeech'));
  NvdaBraille       := TNvdaBraille(GetProcAddress(NvdaLib, 'nvdaController_brailleMessage'));
  Log.LogStatus('NVDA controller client loaded', 'UAccessibility');
end;

function SpeakNvda(const W: WideString; Interrupt: boolean): boolean;
begin
  Result := false;
  if Hidden then
    Exit;
  LoadNvda;
  if not (Assigned(NvdaTestIfRunning) and Assigned(NvdaSpeakText)) then
    Exit;
  if NvdaTestIfRunning() <> 0 then
    Exit;
  if Interrupt and Assigned(NvdaCancelSpeech) then
    NvdaCancelSpeech();
  if W = '' then
    Exit(true); // only silence
  Result := NvdaSpeakText(PWideChar(W)) = 0;
  if Result and Assigned(NvdaBraille) then
    NvdaBraille(PWideChar(W));
end;

// a voice that speaks the language of the game, if Windows has one
procedure ChooseVoice;
var
  Voices: OleVariant;
  Wanted: string;
begin
  if Ini = nil then
    Exit;
  Wanted := ILanguage[Ini.Language];
  if Wanted = SapiLanguage then
    Exit;
  SapiLanguage := Wanted;
  try
    if SameText(Wanted, 'German') then
      Voices := Sapi.GetVoices('Language=407', '')
    else
      Voices := Sapi.GetVoices('Language=409', '');
    if Voices.Count > 0 then
      Sapi.Voice := Voices.Item(0);
  except
    on E: Exception do
      Log.LogWarn('No voice for ' + Wanted + ': ' + E.Message, 'UAccessibility');
  end;
end;

procedure SpeakSapi(const W: WideString; Interrupt: boolean);
const
  SVSFlagsAsync        = 1;
  SVSFPurgeBeforeSpeak = 2;
var
  Flags: integer;
begin
  if not SapiTried then
  begin
    SapiTried := true;
    try
      Sapi := CreateOleObject('SAPI.SpVoice');
      if Hidden then
        Sapi.Volume := 0;
    except
      on E: Exception do
      begin
        Sapi := Unassigned;
        Log.LogWarn('SAPI not available: ' + E.Message, 'UAccessibility');
      end;
    end;
  end;
  if VarIsEmpty(Sapi) then
    Exit;
  ChooseVoice;
  Flags := SVSFlagsAsync;
  if Interrupt then
    Flags := Flags or SVSFPurgeBeforeSpeak;
  try
    Sapi.Speak(W, Flags);
  except
    // never let speech output break the game
    on E: Exception do
      Log.LogWarn('SAPI: ' + E.Message, 'UAccessibility');
  end;
end;

// NVDA, JAWS and others tell Windows that they are running
function ReaderRuns: boolean;
const
  SPI_GETSCREENREADER_ = $0046;
var
  Runs: LongBool;
begin
  Runs := false;
  Result := SystemParametersInfoW(SPI_GETSCREENREADER_, 0, @Runs, 0) and Runs;
end;
{$ENDIF}

function AccessibilityEnabled: boolean;
begin
  Result := Enabled;
end;

procedure Output(const Text: UTF8String; Interrupt: boolean);
{$IFDEF MSWINDOWS}
var
  W: WideString;
begin
  W := UTF8Decode(Text);
  if not SpeakNvda(W, Interrupt) then
    SpeakSapi(W, Interrupt);
end;
{$ELSE}
begin
end;
{$ENDIF}

procedure AccSpeak(const Text: UTF8String; Interrupt: boolean);
begin
  if not Enabled or (Trim(Text) = '') then
    Exit;
  // test scripts read it there
  if Assigned(Params) and not Params.TestScript.IsUnset then
    Log.LogStatus('Speak: ' + Text, 'UAccessibility');
  Output(Text, Interrupt);
end;

// ---------------------------------------------------------------- texts

procedure AccAppend(var S: UTF8String; const Part, Sep: UTF8String);
var
  P: UTF8String;
begin
  P := Trim(Part);
  if P = '' then
    Exit;
  if S = '' then
    S := P
  else if (Trim(Sep) <> '') and (S[Length(S)] in ['.', '?', '!', ':', ',']) then
    S := S + ' ' + P // don't double punctuation like "beenden?."
  else
    S := S + Sep + P;
end;

function AccNth(const Text: UTF8String; N, Total: integer): UTF8String;
begin
  Result := Text;
  AccAppend(Result, Format(Language.Translate('UI_N_OF_M'), [N, Total]), ', ');
end;

procedure AccFresh(Old, New, Rows, Total: integer; out First, Last: integer);
begin
  First := New;
  Last := New + Rows - 1;
  if Last > Total - 1 then
    Last := Total - 1;
  if Old < 0 then
    Exit;
  if (New > Old) and (Old + Rows > First) then
    First := Old + Rows
  else if (New < Old) and (Old - 1 < Last) then
    Last := Old - 1;
end;

function AccBy(const Title, Artist: UTF8String): UTF8String;
begin
  Result := Format(Language.Translate('ACC_BY'), [Title, Artist]);
end;

function AccChange(const Old, New: TSpoken): UTF8String;
begin
  Result := '';
  // from the outside in: whoever comes to a new place wants to know all of it
  if New.Place <> Old.Place then
    AccAppend(Result, New.Place);
  if (New.Place <> Old.Place) or (New.Part <> Old.Part) then
    AccAppend(Result, New.Part);
  if (New.Place <> Old.Place) or (New.Part <> Old.Part) or (New.Focus <> Old.Focus) then
    AccAppend(Result, New.Focus);
end;

function AccAll(const S: TSpoken): UTF8String;
begin
  Result := '';
  AccAppend(Result, S.Place);
  AccAppend(Result, S.Part);
  AccAppend(Result, S.Focus);
  AccAppend(Result, S.Note);
  AccAppend(Result, S.More);
end;

// ---------------------------------------------------------------- the game

procedure Check;
var
  Wanted: boolean;
begin
  if (NextCheck <> 0) and (SDL_GetTicks < NextCheck) then
    Exit;
  NextCheck := SDL_GetTicks + CHECK_TIME;
  Wanted := false;
  {$IFDEF MSWINDOWS}
  Wanted := FindCmdLineSwitch('screenreader', true) or (not Hidden and ReaderRuns);
  {$ENDIF}
  if FindCmdLineSwitch('noscreenreader', true) then
    Wanted := false;
  if Wanted and not Enabled then
    Last := Default(TSpoken); // begins with the whole screen
  Enabled := Wanted;
end;

procedure AccStart;
begin
  Check;
  AccSpeak(Language.Translate('ACC_LOADING'));
end;

// what is in front now; false while one screen fades into the next
function InFront(out S: TSpoken): boolean;
begin
  S := Default(TSpoken);
  Result := Assigned(Display) and Assigned(Display.CurrentScreen) and Assigned(Display.CurrentScreen^) and
    not Assigned(Display.NextScreen);
  if not Result then
    Exit;
  if PopupVisible then
  begin
    S.Place := Popup.Title;
    S.Part := Popup.Text;
    S.Focus := 'OK';
  end
  else
    Display.CurrentScreen^.Describe(S);
end;

procedure AccTick;
var
  S: TSpoken;
  Text: UTF8String;
begin
  Check;
  if not Enabled then
    Exit;
  try
    if not InFront(S) then
      Exit;
    Text := AccChange(Last, S);
    if (Text <> '') and not Welcomed then
    begin
      Welcomed := true;
      AccAppend(Text, Language.Translate('ACC_HELP'));
    end;
    if Text <> '' then
      AccSpeak(Text)
    else if (S.Place = '') and (Last.Place <> '') then
      Output('', true); // somebody sings now
    if S.Note <> Last.Note then
      AccSpeak(S.Note, Text = '');
    Last := S;
    if (Display.CurrentScreen = @ScreenSing) and not ScreenSing.Paused and not PopupVisible then
      CountInTick;
  except
    // accessibility must never crash the game
    on E: Exception do
      Log.LogWarn('AccTick: ' + E.Message, 'UAccessibility');
  end;
end;

function AccKey(Key: cardinal): boolean;
var
  S: TSpoken;
begin
  Result := Enabled and (Key = SDLK_F2);
  if not Result then
    Exit;
  try
    if InFront(S) then
      AccSpeak(AccAll(S));
  except
    on E: Exception do
      Log.LogWarn('AccKey: ' + E.Message, 'UAccessibility');
  end;
end;

procedure AccStop;
begin
  Enabled := false;
  {$IFDEF MSWINDOWS}
  Sapi := Unassigned;
  if NvdaLib <> 0 then
    FreeLibrary(NvdaLib);
  NvdaLib := 0;
  NvdaTestIfRunning := nil;
  {$ENDIF}
end;

end.

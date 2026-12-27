// Changed in December 2026 for an unofficial fork of UltraStar Deluxe, see docs/CHANGES.md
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
 *
 * You should have received a copy of the GNU General Public License
 * along with this program; see the file COPYING. If not, write to
 * the Free Software Foundation, Inc., 51 Franklin Street, Fifth Floor,
 * Boston, MA 02110-1301, USA.
 *
 *}

unit UScreenSingController;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UCommon,
  UIni,
  UJoystick,
  UMenu,
  UMusic,
  UPath,
  URenderer,
  UScreenSingView,
  USongs,
  UTime,
  sdl2,
  SysUtils,
  UText;

type
  TMusicSyncSource = class(TSyncSource)
    function GetClock(): real; override;
  end;

type
  TScreenSingController = class(TMenu)
  private
    StartNote:              TPos;
    fCountIn: boolean;
    fStartTime, fFirstNote: real;

    procedure LoadNextSong();
    procedure SongError();
    procedure ResetLinesAndLyrics();
    procedure CalculateStartTime;
    procedure SaveLocalScores;
    procedure ResetAllScores;
  public
    LyricsShift: integer; // ms the lyrics were moved by hand
    CheckPlayerConfigOnNextSong: boolean;
    Paused:     boolean; //pause Mod
    NumEmptySentences: array [0..1] of integer;
    // views
    fShowBackground: boolean;

    fCurrentVideo: IVideo;
    fVideoClip:    IVideo;
    fMusicSync: TMusicSyncSource;

    MedleyStart, MedleyEnd: real;

    //the song was sung to the end
    SungToEnd: boolean;
    // lyrics time until which the voices are still heard after the music ended, -1 = not ending
    TailEnd: real;
    TailTicks: cardinal; // and the latest moment by the wall clock, if the lyrics clock stood still

    // what a round in a party hides
    NotesVisible, LyricsVisible: boolean;

    // names
    PlayerNames: array [1..IMaxPlayerCount] of UTF8String;

    Tex_Background: TTexture;
    Tex_BackgroundAspectRatio: single;
    // controls both background image and video
    BackgroundAspectCorrection: TAspectCorrection;
    FadeOut: boolean;

    constructor Create; override;
    destructor Destroy; override;
    procedure OnShow; override;
    procedure OnShowFinish; override;
    procedure OnHide; override;
    function Draw: boolean; override;

    function ParseController(Pad: integer; Button: TPadButton; Repeated: boolean): boolean; override;
    function ParseInput(PressedKey: cardinal; CharCode: UCS4Char;
      PressedDown: boolean): boolean; override;

    function FinishedMusic: boolean;

    procedure Finish; virtual;
    procedure Pause; // toggle pause
    function CanSkipIntro: boolean;
    procedure SkipIntro;
    procedure Restart;
    procedure Leave;
    procedure OtherSong;
    procedure NextBackground;
    procedure ShiftLyrics(Ms: integer);
    function ParseMouse(MouseButton: integer; BtnDown: boolean; X, Y: integer): boolean; override;
    procedure UpdateMedleyStats(medley_end: boolean);
    procedure OnSentenceEnd(Track: integer; SentenceIndex: cardinal);     // for linebonus + singbar
    procedure Describe(var S: TSpoken); override;
    property CountIn: boolean read fCountIn write fCountIn;
    property FirstNote: real read fFirstNote;
  end;

var screenSingViewRef: TScreenSingView;
    TotalTime:              real;

implementation

uses
  UAccessibility,
  UCompanion,
  UProfiles,
  UCommandLine,
  UDatabase,
  UDisplay,
  UPopup,
  UGraphic,
  ULanguage,
  ULog,
  UNote,
  URecord,
  UReview,
  USinging,
  UParty,
  USong,
  UUnicodeUtils,
  Classes,
  Math;

const
  MINIMUM_START_TIME = 3;

// method for input parsing. if false is returned, getnextwindow
// should be checked to know the next window to load;

function TScreenSingController.ParseInput(PressedKey: Cardinal; CharCode: UCS4Char;
  PressedDown: boolean): boolean;
var
  SDL_ModState: word;
  ResumeAfterHelp: boolean;
  NewPosition:  real;
begin
  Result := true;
  if (PressedDown) then
  begin // key down

    SDL_ModState := SDL_GetModState and (KMOD_LSHIFT + KMOD_RSHIFT
    + KMOD_LCTRL + KMOD_RCTRL + KMOD_LALT  + KMOD_RALT);
    if (SDL_ModState = KMOD_RSHIFT) then
      SDL_ModState := KMOD_LSHIFT;

    // the pause menu gets the keys first
    if Paused and (SDL_ModState = 0) and screenSingViewRef.Hud.ParseKey(PressedKey) then
      Exit;

    case PressedKey of
      SDLK_R:
        if not Singing.Medley then
          Restart;

      // video or picture
      SDLK_V: NextBackground;

      SDLK_S: SkipIntro;

      // the pause menu offers to end the song
      SDLK_P, SDLK_SPACE, SDLK_ESCAPE, SDLK_BACKSPACE: Pause;

      SDLK_K:
      begin
        if not Party.OwnsVocals then
          AudioPlayback.ToggleKaraoke;
      end;

      SDLK_RIGHT:
      begin
        if ((SDL_ModState and KMOD_LCTRL) <> 0) and not Party.Running then
        begin
          NewPosition := AudioPlayback.Position + 5.0;
          AudioPlayback.SetPosition(NewPosition);
          LyricsState.SetCurrentTime(NewPosition);
          LyricsState.UpdateBeats();
          if (Assigned(fCurrentVideo)) then
            fCurrentVideo.Position := CurrentSong.VideoGAP + NewPosition;
        end;
      end;

      SDLK_LEFT:
      begin
        if (SDL_ModState = KMOD_LCTRL) and not Party.Running then // seek 5 seconds backward and reset scores to avoid cheating
        begin
        ResetAllScores;

        // do not seek to before the point where the song (or medley part) started
        if Singing.Medley then
          NewPosition := Max(AudioPlayback.Position - 5.0, MedleyStart)
        else
          NewPosition := Max(AudioPlayback.Position - 5.0, fStartTime);
        AudioPlayback.SetPosition(NewPosition);
        // the countdown hides itself after the first note
        fCountIn := fStartTime < CurrentSong.Start;
        LyricsState.SetCurrentTime(NewPosition);
        LyricsState.UpdateBeats();
        ResetLinesAndLyrics;
        Sing(Self); // go to the line at the new position, also while paused
        if (Assigned(fCurrentVideo)) then
          fCurrentVideo.Position := CurrentSong.VideoGAP + Max(NewPosition, CurrentSong.Start);
        end;
      end;

      SDLK_F1,
      SDLK_TAB:
      begin
        ResumeAfterHelp := not Paused;
        if ResumeAfterHelp then
          Pause;
        screenSingViewRef.Hud.ShowKeys(ResumeAfterHelp);
      end;
    end;
  end;
end;

function TScreenSingController.ParseController(Pad: integer; Button: TPadButton; Repeated: boolean): boolean;
begin
  Result := not Repeated and (Button in [pbOptions, pbSouth]) and not (Paused and (Button = pbSouth));
  if not Result then
    Exit;
  if Button = pbSouth then
    PushPadKey(SDLK_S)
  else
    PushPadKey(SDLK_ESCAPE);
end;

// switches between video and picture
procedure TScreenSingController.NextBackground;
begin
  if Assigned(fCurrentVideo) then
    fCurrentVideo := nil
  else if Assigned(fVideoClip) then
  begin
    fCurrentVideo := fVideoClip;
    fCurrentVideo.SetAspectCorrection(BackgroundAspectCorrection);
    fCurrentVideo.Position := CurrentSong.VideoGAP + AudioPlayback.Position;
  end;
  fShowBackground := not Assigned(fCurrentVideo);
end;

// points back to zero, for everybody
procedure TScreenSingController.ResetAllScores;
var
  I: integer;
begin
  for I := 0 to High(Player) do
  begin
    Player[I].ResetScores;
    Player[I].ScoreLast := 0;
    Player[I].LastSentencePerfect := false;
  end;
  screenSingViewRef.Hud.Restarted;
end;

procedure TScreenSingController.Restart;
begin
  AudioPlayback.SetPosition(fStartTime);
  if (fStartTime < CurrentSong.Start) then
    fCountIn := true;
  if (Assigned(fCurrentVideo)) then
    fCurrentVideo.Position := CurrentSong.VideoGAP + CurrentSong.Start;
  LyricsState.SetCurrentTime(fStartTime);
  LyricsState.UpdateBeats();
  ResetLinesAndLyrics;
  ResetAllScores;
  Review.Clear;
end;

function TScreenSingController.CanSkipIntro: boolean;
begin
  Result := screenSingViewRef.Hud.NextStart - AudioPlayback.Position > 6;
end;

procedure TScreenSingController.SkipIntro;
begin
  if not CanSkipIntro then
    Exit;
  AudioPlayback.SetPosition(screenSingViewRef.Hud.NextStart - 5);
  screenSingViewRef.Hud.Skipped := true;
end;

// ends the song and shows the points
procedure TScreenSingController.Leave;
begin
  if Singing.Medley then
    PlaylistMedley.NumMedleySongs := PlaylistMedley.CurrentMedleySong;

  Finish;
  FadeOut := true;
  AudioPlayback.PlaySound(SoundLib.Back);
end;

// back to the song selection without points
procedure TScreenSingController.OtherSong;
begin
  AudioInput.CaptureStop;
  Review.Drop;
  AudioPlayback.Stop;
  AudioPlayback.SetSyncSource(nil);
  LyricsState.Stop();
  LyricsState.SetSyncSource(nil);
  FadeOut := true;
  AudioPlayback.PlaySound(SoundLib.Back);
  if Party.Running then
    Party.SongDropped
  else
    Display.FadeTo(@ScreenSongs);
end;

// positive = the lyrics come later
procedure TScreenSingController.ShiftLyrics(Ms: integer);
begin
  LyricsShift := LyricsShift + Ms;
  CurrentSong.GAP := CurrentSong.GAP + Ms;
  LyricsState.StartTime := CurrentSong.GAP;
end;

function TScreenSingController.ParseMouse(MouseButton: integer; BtnDown: boolean; X, Y: integer): boolean;
begin
  Result := true;
  if Paused then
    Result := screenSingViewRef.Hud.ParseMouse(X, Y, BtnDown and (MouseButton = SDL_BUTTON_LEFT));
end;

// Nothing by itself while somebody sings, only the pause menu and in a party
// the short notices that everybody else reads. Whoever asks
// hears how long it takes and the points so far.
procedure TScreenSingController.Describe(var S: TSpoken);
var
  I, Left: integer;
begin
  screenSingViewRef.Hud.Describe(S);
  Left := Max(0, Round(LyricsState.TotalTime - LyricsState.GetCurrentTime));
  AccAppend(S.More, AccBy(CurrentSong.Title, CurrentSong.Artist));
  AccAppend(S.More, Format(Language.Translate('ACC_LEFT'), [Left div 60, Left mod 60]));
  // a round in a party may hide them
  if not Party.Running then
    for I := 0 to Min(PlayersPlay, Length(Player)) - 1 do
      AccAppend(S.More, Player[I].Name + ': ' + Format(Language.Translate('ACC_POINTS'), [Player[I].ScoreTotalInt]));
end;

procedure TScreenSingController.Pause;
begin
  screenSingViewRef.Hud.Paused(not Paused);
  if (not Paused) then  // enable pause
  begin
    // pause time
    Paused := true;

    LyricsState.Pause();

    // pause music
      AudioPlayback.Pause;

    // pause video
    if (fCurrentVideo <> nil) then
      fCurrentVideo.Pause;

  end
  else              // disable pause
  begin
    LyricsState.Start();

    // play music
      AudioPlayback.Play;

    // video
    if (fCurrentVideo <> nil) then
      fCurrentVideo.Pause;

    Paused := false;
  end;

end;

// empty lines for every player
procedure ResetSingTemp;
var
  Count: integer;
begin
  SetLength(CurrentSong.Tracks, Length(Player));
  for Count := 0 to High(Player) do
  begin
    SetLength(CurrentSong.Tracks[Count].Lines, 1);
    SetLength(CurrentSong.Tracks[Count].Lines[0].Notes, 0);
    CurrentSong.Tracks[Count].Lines[0].Lyric := '';
    Player[Count].Score := 0;
    Player[Count].LengthNote := 0;
    Player[Count].HighNote := -1;
  end;
end;

constructor TScreenSingController.Create;
begin
  inherited Create;
  ScreenSing := self;
  screenSingViewRef := TScreenSingView.Create();
  CheckPlayerConfigOnNextSong := true;
  // fill the screen
  BackgroundAspectCorrection := acoCrop;
end;

destructor TScreenSingController.Destroy;
begin
  FreeAndNil(screenSingViewRef);
  fMusicSync.Free;
  Tex_Background.Free;
  inherited;
end;

procedure TScreenSingController.OnShow;
var
  I: integer;
begin
  inherited;

  Log.LogStatus('Begin', 'OnShow');

  FadeOut := false;

  Companion.Prepare;

  //the song was sung to the end
  SungToEnd := false;
  FillChar(RoundRows, SizeOf(RoundRows), 0);

  NotesVisible := true;
  LyricsVisible := true;
  if Party.Running then
    Party.BeforeSinging;

  // prepare players
  SetLength(Player, PlayersPlay);
  for I := 1 to PlayersPlay do
    PlayerNames[I] := Player[I - 1].Name;

  //Reset Player Medley stats
  if Singing.Medley then
  begin
    PlaylistMedley.CurrentMedleySong:=1;

    PlaylistMedley.NumPlayer := PlayersPlay;
    SetLength(PlaylistMedley.Stats, 0);
  end;

  if Singing.Medley then
    CatSongs.Selected := PlaylistMedley.Song[PlaylistMedley.CurrentMedleySong-1];

  CurrentSong := CatSongs.Song[CatSongs.Selected];

  // deactivate pause
  Paused := false;

  LoadNextSong();

  Log.LogStatus('End', 'OnShow');
end;

procedure TScreenSingController.onShowFinish;
var
  PlayerIndex: integer;
begin

  // clear the scores of all players
  for PlayerIndex := 0 to High(Player) do
    with Player[PlayerIndex] do
    begin
      ResetScores;

      ScoreLast      := 0;

      LastSentencePerfect := false;

      Track          := 0;
      if CurrentSong.isDuet then
      begin
        if Singing.SwapParts then
          Track := (PlayerIndex + 1) mod 2
        else
          Track := PlayerIndex mod 2;
      end;
    end;

  // prepare music
  // Important: AudioPlayback must not be initialized in onShow() as TScreenSong
  // uses stops AudioPlayback in onHide() which interferes with TScreenSings onShow.

  if (not Assigned(CurrentSong.Karaoke)) or (CurrentSong.Karaoke = PATH_NONE) then
    AudioPlayback.Open(CurrentSong.Path.Append(CurrentSong.Audio), nil)
  else
    AudioPlayback.Open(CurrentSong.Path.Append(CurrentSong.Audio), CurrentSong.Path.Append(CurrentSong.Karaoke));
  // opening sets the voice of the record back to the setting; a party round may want less,
  // from the first moment and before the song fades in
  if Party.Running then
    Party.SongOpened;

  if Singing.Medley then
    AudioPlayback.SetVolume(0.1)
  else
    AudioPlayback.SetVolume(Ini.AudioVolume / 100);
  //AudioPlayback.Position := CurrentSong.Start;
    if ((fStartTime < CurrentSong.Start) and (fStartTime > 0)) then
      AudioPlayback.StartTime := CurrentSong.Start;
  AudioPlayback.Position := LyricsState.GetCurrentTime();

  // set time
  if (CurrentSong.Finish > 0) then
    LyricsState.TotalTime := CurrentSong.Finish / 1000
  else
  begin
    LyricsState.TotalTime := AudioPlayback.Length;
  end;

  LyricsState.UpdateBeats();

  // synchronize music
  AudioPlayback.SetSyncSource(nil);

  // synchronize lyrics (do not set this before AudioPlayback is initialized)
  LyricsState.SetSyncSource(fMusicSync);

  // start lyrics
  LyricsState.Start(true);

  // start music
  if Singing.Medley then
    AudioPlayback.FadeIn(CurrentSong.Medley.FadeIn_time, Ini.AudioVolume / 100)
  else
    AudioPlayback.Play();

  Review.Start;

  // start timer
  CountSkipTimeSet;

end;

procedure TScreenSingController.SongError();
var
  I, len:  integer;

begin
  if not Singing.Medley then
  begin
    // error loading song -> go back to previous screen and show some error message
    Display.AbortScreenChange;

    // single song mode -> there is no screen to go back to, quit
    if Params.Song.IsSet then
    begin
      ExitCode := 1;
      Display.Quit;
      Exit;
    end;

    if (Length(CurrentSong.LastError) > 0) then
      Popup.Error(Format(Language.Translate(CurrentSong.LastError), [CurrentSong.ErrorLineNo]))
    else
      Popup.Error(Language.Translate('ERROR_CORRUPT_SONG'));
    // FIXME: do we need this?
    CurrentSong.Path := CatSongs.Song[CatSongs.Selected].Path;
    Exit;
  end
  else
  begin
    if (PlaylistMedley.CurrentMedleySong<PlaylistMedley.NumMedleySongs) then
    begin
      //Error Loading Song in Medley Mode -> skip actual Medley Song an go on if possible
      len := Length(PlaylistMedley.Song);
      for I := PlaylistMedley.CurrentMedleySong - 1 to len - 2 do
        PlaylistMedley.Song[I] := PlaylistMedley.Song[I+1];

      SetLength(PlaylistMedley.Song, Len-1);
      Dec(PlaylistMedley.NumMedleySongs);
      LoadNextSong;
      Exit;
    end
    else
    begin
      if (PlaylistMedley.NumMedleySongs=1) then
      begin
        //Error Loading Song in Medley Mode -> Go back to Song Screen and Show some Error Message
        Display.AbortScreenChange;

        if (Length(CurrentSong.LastError) > 0) then
          Popup.Error(Format(Language.Translate(CurrentSong.LastError), [CurrentSong.ErrorLineNo]))
        else
          Popup.Error(Language.Translate('ERROR_CORRUPT_SONG'));

        // FIXME: do we need this?
        CurrentSong.Path := CatSongs.Song[CatSongs.Selected].Path;
        if Party.Running then
          Party.SongFailed;
        Exit;
      end
      else
      begin
        //Error Loading Song in Medley Mode -> Finish actual round
        len := Length(PlaylistMedley.Song);
        SetLength(PlaylistMedley.Song, len-1);
        Dec(PlaylistMedley.NumMedleySongs);
        Finish;
        Exit;
      end;
    end;
  end;
end;

procedure TScreenSingController.LoadNextSong();
var
  Index:      integer;
  VideoFile:  IPath;
  BgFile:     IPath;
  success:    boolean;
  Heard:      boolean; // the audio file can be played
  AudioEnd:   real;

begin
  // background texture (garbage disposal)
  FreeAndNil(Tex_Background);

  // reset video playback engine
  // OnHide is not called between medley songs, so the previous clip has to be dropped here
  fVideoClip := nil;
  fCurrentVideo := nil;

  // FIXME: sets path and filename to ''
  ResetSingTemp;

  PlaylistMedley.ApplausePlayed := false;

  if Singing.Medley then
  begin
    if length(PlaylistMedley.Song) >= PlaylistMedley.CurrentMedleySong then
    begin
      CatSongs.Selected := PlaylistMedley.Song[PlaylistMedley.CurrentMedleySong-1];
    end
    else
    begin
      SongError;
      Exit;
    end;
  end;

  CurrentSong := CatSongs.Song[CatSongs.Selected];
  Heard := true;
  // a preview opens the song without its track without vocals
  if (not Assigned(AudioPlayback)) or (AudioPlayback.Length = 0) or (CurrentSong.Path.Append(CurrentSong.Audio).ToNative <> AudioPlayback.GetFileName)
    or (Assigned(CurrentSong.Karaoke) and (CurrentSong.Karaoke <> PATH_NONE) and not AudioPlayback.HasInstrumentalTrack) then
  begin
    if (not Assigned(CurrentSong.Karaoke)) or (CurrentSong.Karaoke = PATH_NONE) then
      Heard := AudioPlayback.Open(CurrentSong.Path.Append(CurrentSong.Audio), nil)
    else
      Heard := AudioPlayback.Open(CurrentSong.Path.Append(CurrentSong.Audio), CurrentSong.Path.Append(CurrentSong.Karaoke));
  end;

  AudioEnd := 0;
  if Assigned(AudioPlayback) then
    AudioEnd := AudioPlayback.Length; // unfortunately only works when the song is already playing

  if (CurrentSong.Finish > 0) and (CurrentSong.Finish / 1000 < AudioEnd) then
    AudioEnd := CurrentSong.Finish / 1000;

  success := false;
  // FIXME: bad style, put the try-except into loadsong() and not here
  try
    success := CurrentSong.Analyse(false, Singing.SwapParts, Singing.RapIsFree, true, AudioEnd, true); // and CurrentSong.LoadSong();
  except
    on E: EInOutError do Log.LogWarn(E.Message, 'TScreenSing.LoadNextSong');
  end;

  if success and not Heard then
  begin
    CurrentSong.LastError := 'ERROR_CORRUPT_SONG_AUDIO';
    success := false;
  end;

  // a party has its own part of the song
  if success and Party.Running then
    success := Party.CutSong(CurrentSong);
  if (not success) then
  begin
    SongError();
    Exit;
  end;

  if Singing.Medley then
  begin
    if (CurrentSong.Medley.Source < msCalculated) or (Length(CurrentSong.Tracks) = 0) then
    begin
      SongError();
      Exit;
    end;

    if Length(CurrentSong.Tracks[0].Lines) = 0 then
    begin
      SongError();
      Exit;
    end;
  end;

  CalculateStartTime;
  if (fStartTime < CurrentSong.Start) then
  begin
    fCountIn := true;
    AudioPlayback.Position := fStartTime;
    if (fStartTime > 0) then
      AudioPlayback.StartTime := CurrentSong.Start;
  end
  else
    fCountIn := false;

  // Set up Medley timings
  if Singing.Medley then
  begin
    CurrentSong.SetMedleyMode();

    //medley start and end timestamps
    StartNote := FindNote(CurrentSong.Medley.StartBeat - round(CurrentSong.BPM*CurrentSong.Medley.FadeIn_time/60));
    MedleyStart := GetTimeFromBeat(CurrentSong.Tracks[0].Lines[StartNote.line].Notes[0].StartBeat);

    //check Medley-Start
    if (MedleyStart+CurrentSong.Medley.FadeIn_time*0.5>GetTimeFromBeat(CurrentSong.Medley.StartBeat)) then
      MedleyStart := GetTimeFromBeat(CurrentSong.Medley.StartBeat) - CurrentSong.Medley.FadeIn_time;
    if MedleyStart<0 then
      MedleyStart := 0;

    MedleyEnd := GetTimeFromBeat(CurrentSong.Medley.EndBeat) + CurrentSong.Medley.FadeOut_time;
  end;

  // video, picture or the cover
  fShowBackground := false;
  VideoFile := CurrentSong.Path.Append(CurrentSong.Video);
  if Ini.VideoEnabled and CurrentSong.Video.IsSet() and VideoFile.IsFile then
  begin
    fVideoClip := VideoPlayback.Open(VideoFile);
    if (fVideoClip <> nil) then
    begin
      fCurrentVideo := fVideoClip;
      fCurrentVideo.SetAspectCorrection(BackgroundAspectCorrection);
      if Singing.Medley then
        fCurrentVideo.Position := CurrentSong.VideoGAP + MedleyStart
      else
        fCurrentVideo.Position := CurrentSong.VideoGAP + CurrentSong.Start;
      fCurrentVideo.Play;
    end;
  end;

  if (CurrentSong.Background.IsSet) then
  begin
    BgFile := CurrentSong.Path.Append(CurrentSong.Background);
    try
      Tex_Background := Renderer.LoadTexture(BgFile);
      Tex_BackgroundAspectRatio := Tex_Background.W / Tex_Background.H;
    except
      Log.LogError('Background could not be loaded: ' + BgFile.ToNative);
      FreeAndNil(Tex_Background);
    end;
  end
  else
    FreeAndNil(Tex_Background);
  fShowBackground := fCurrentVideo = nil;

  // prepare lyrics timer
  LyricsState.Reset();

  if Singing.Medley then
  begin
    LyricsState.SetCurrentTime(MedleyStart);
    LyricsState.StartTime := CurrentSong.Gap;
    LyricsState.TotalTime := MedleyEnd;
  end
  else
  begin
    LyricsState.SetCurrentTime(fStartTime);
    LyricsState.StartTime := CurrentSong.Gap;
    if CurrentSong.Finish > 0 then
      LyricsState.TotalTime := CurrentSong.Finish / 1000
    else
      LyricsState.TotalTime := AudioPlayback.Length;
  end;

  LyricsState.UpdateBeats();

  // prepare and start voice-capture
  AudioInput.CaptureStart;

  // set position of line bonus - line bonus end
  // set number of empty sentences for line bonus
  NumEmptySentences[0] := 0;
  NumEmptySentences[1] := 0;

  if (CurrentSong.isDuet) and (PlayersPlay <> 1) then
  begin
    for Index := Low(CurrentSong.Tracks[1].Lines) to High(CurrentSong.Tracks[1].Lines) do
      if CurrentSong.Tracks[1].Lines[Index].ScoreValue = 0 then
        Inc(NumEmptySentences[1]);

    for Index := Low(CurrentSong.Tracks[0].Lines) to High(CurrentSong.Tracks[0].Lines) do
      if CurrentSong.Tracks[0].Lines[Index].ScoreValue = 0 then
        Inc(NumEmptySentences[0]);
  end
  else
  begin
    for Index := Low(CurrentSong.Tracks[0].Lines) to High(CurrentSong.Tracks[0].Lines) do
      if CurrentSong.Tracks[0].Lines[Index].ScoreValue = 0 then
        Inc(NumEmptySentences[0]);
  end;

  LyricsShift := 0;
  screenSingViewRef.Hud.SongLoaded;

  if Singing.Medley and (PlaylistMedley.CurrentMedleySong>1) then
    onShowFinish;
end;

// Forces the notes (lines) and lyrics to reset to the start of the song
procedure TScreenSingController.ResetLinesAndLyrics();
var
  i1: integer;

begin
  for i1 := 0 to High(CurrentSong.Tracks) do
  begin
    CurrentSong.Tracks[i1].CurrentLine := 0;
    NewSentence(i1); // also removes the sung notes
  end;
end;

procedure TScreenSingController.CalculateStartTime;
var
  I, StartBeat: integer;
begin
  StartBeat := MaxInt;
  for I := Low(CurrentSong.Tracks) to High(CurrentSong.Tracks) do
    StartBeat := Min(StartBeat, CurrentSong.Tracks[I].Lines[0].Notes[0].StartBeat);
  fFirstNote := (CurrentSong.GAP / 1000) + ((StartBeat * 60) / CurrentSong.BPM);
  if ((fFirstNote - CurrentSong.Start) < MINIMUM_START_TIME) then
    fStartTime := fFirstNote - MINIMUM_START_TIME
  else
    fStartTime := CurrentSong.Start;
end;

procedure TScreenSingController.OnHide;
begin
  // close video files
  fVideoClip := nil;
  fCurrentVideo := nil;

  // background texture
  FreeAndNil(Tex_Background);
end;

function TScreenSingController.Draw: boolean;
begin
  Result := screenSingViewRef.Draw();
end;

function TScreenSingController.FinishedMusic: boolean;
begin
  Result := AudioPlayback.Finished;
end;

procedure TScreenSingController.Finish;
var
  I, J:     integer;
  len, num: integer;

begin
  Log.LogStatus('TScreenSingController.Finish', 'TScreenSingController.Finish');
  AudioInput.CaptureStop;
  Review.Finish;
  AudioPlayback.Stop;
  AudioPlayback.SetSyncSource(nil);

  if not Singing.Medley and SungToEnd then
    SaveLocalScores;

  LyricsState.Stop();
  LyricsState.SetSyncSource(nil);


  if Singing.Medley then
  begin
    if not FadeOut then
    begin
      if Length(PlaylistMedley.Stats) = 0 then
        UpdateMedleyStats(false);

      for I := 0 to PlayersPlay - 1 do
        PlaylistMedley.Stats[Length(PlaylistMedley.Stats) - 1].Player[I] := Player[I];

      Inc(PlaylistMedley.CurrentMedleySong);
      if PlaylistMedley.CurrentMedleySong <= PlaylistMedley.NumMedleySongs then
      begin
        LoadNextSong;
      end
      else
      begin
        //build sums
        len := Length(PlaylistMedley.Stats);
        num := PlaylistMedley.NumPlayer;

        SetLength(PlaylistMedley.Stats, len + 1);
        SetLength(PlaylistMedley.Stats[len].Player, num);
        for I := 0 to num - 1 do
        begin
          PlaylistMedley.Stats[len].Player[I].Name := PlaylistMedley.Stats[0].Player[I].Name;
          PlaylistMedley.Stats[len].Player[I].Level := PlaylistMedley.Stats[0].Player[I].Level;
          PlaylistMedley.Stats[len].Player[I].TeamID := PlaylistMedley.Stats[0].Player[I].TeamID;
          PlaylistMedley.Stats[len].Player[I].PlayerID := PlaylistMedley.Stats[0].Player[I].PlayerID;
          PlaylistMedley.Stats[len].Player[I].HighNote := -1;
          PlaylistMedley.Stats[len].Player[I].LengthNote := 0;
          SetLength(PlaylistMedley.Stats[len].Player[I].Note, 0);
          PlaylistMedley.Stats[len].Player[I].ResetScores;
        end;

        for J := 0 to len - 1 do
        begin
          for I := 0 to num - 1 do
          begin
            PlaylistMedley.Stats[len].Player[I].Score :=
              PlaylistMedley.Stats[len].Player[I].Score +
              PlaylistMedley.Stats[J].Player[I].Score;

            PlaylistMedley.Stats[len].Player[I].ScoreLine :=
              PlaylistMedley.Stats[len].Player[I].ScoreLine +
              PlaylistMedley.Stats[J].Player[I].ScoreLine;

            PlaylistMedley.Stats[len].Player[I].ScoreGolden :=
              PlaylistMedley.Stats[len].Player[I].ScoreGolden +
              PlaylistMedley.Stats[J].Player[I].ScoreGolden;
          end; //of for I
        end; //of for J

        //build mean on sum
        for I := 0 to num - 1 do
        begin
          PlaylistMedley.Stats[len].Player[I].Score := round(
            PlaylistMedley.Stats[len].Player[I].Score / len);

          PlaylistMedley.Stats[len].Player[I].ScoreLine := round(
            PlaylistMedley.Stats[len].Player[I].ScoreLine / len);

          PlaylistMedley.Stats[len].Player[I].ScoreGolden := round(
            PlaylistMedley.Stats[len].Player[I].ScoreGolden / len);
        end;

        if Party.Running then
          for I := 0 to num - 1 do
            Player[I] := PlaylistMedley.Stats[len].Player[I];

        if Party.Running then
          Party.SongSung
        else
          Display.FadeTo(@ScreenResults);
        FadeOut := true;
      end;
    end;
  end
  else
  begin
    SetLength(PlaylistMedley.Stats, 1);
    SetLength(PlaylistMedley.Stats[0].Player, PlayersPlay);
    for I := 0 to PlayersPlay - 1 do
      PlaylistMedley.Stats[0].Player[I] := Player[I];

    PlaylistMedley.Stats[0].SongArtist := CurrentSong.Artist;
    PlaylistMedley.Stats[0].SongTitle := CurrentSong.Title;

    if not FadeOut then
    begin
      // single song mode -> quit instead of showing the score screen
      if Params.Song.IsSet then
      begin
        Display.Quit;
      end
      else
        Display.FadeTo(@ScreenResults);
    end;

    FadeOut := true;
  end;

end;

procedure TScreenSingController.OnSentenceEnd(Track: integer; SentenceIndex: cardinal); //ToDo: split and redo
var
  PlayerIndex: byte;
  CurrentPlayer: PPLayer;
  CurrentScore: real;
  Line:      PLine;
  LinePerfection: real;  // perfection of singing performance on the current line
  Rating:    integer;
  LineScore: real;
  LineBonus: real;
  MaxSongScore: integer; // max. points for the song (without line bonus)
  MaxLineScore: real;    // max. points for the current line
const
  // TODO: move this to a better place
  MAX_LINE_RATING = 8;        // max. rating for singing performance
begin
  Line := @CurrentSong.Tracks[Track].Lines[SentenceIndex];

  // check for empty sentence
  if Line.ScoreValue <= 0 then
    Exit;

  // set max song score
  MaxSongScore := MAX_SONG_SCORE - MAX_SONG_LINE_BONUS;

  // Note: ScoreValue is the sum of all note values of the song
  MaxLineScore := MaxSongScore * (Line.ScoreValue / CurrentSong.Tracks[Track].ScoreValue);

  for PlayerIndex := 0 to High(Player) do
  begin
    if (not CurrentSong.isDuet) or (PlayerIndex mod 2 = Track) or (PlayersPlay = 1)then
    begin
      CurrentPlayer := @Player[PlayerIndex];
      CurrentScore  := CurrentPlayer.Score + CurrentPlayer.ScoreGolden;

      // line bonus

      // points for this line
      LineScore := CurrentScore - CurrentPlayer.ScoreLast;

      // check for lines with low points
      if MaxLineScore <= 2 then
        LinePerfection := 1
      else
        // determine LinePerfection
        // Note: the "+2" extra points are a little bonus so the player does not
        // have to be that perfect to reach the bonus steps.
        LinePerfection := LineScore / (MaxLineScore - 2);

      // clamp LinePerfection to range [0..1]
      if LinePerfection < 0 then
        LinePerfection := 0
      else if LinePerfection > 1 then
        LinePerfection := 1;

      // line-bonus points (same for each line, no matter how long the line is)
      LineBonus := MAX_SONG_LINE_BONUS / (Length(CurrentSong.Tracks[Track].Lines) -
        NumEmptySentences[Track]);
      // apply line-bonus
      CurrentPlayer.ScoreLine :=
        CurrentPlayer.ScoreLine + LineBonus * LinePerfection;

      Rating := Round(LinePerfection * MAX_LINE_RATING);
      screenSingViewRef.Hud.LineDone(PlayerIndex, Rating, LinePerfection >= 1);

      // refresh last score
      CurrentPlayer.ScoreLast := CurrentScore;
    end;
  end;

end;

function TMusicSyncSource.GetClock(): real;
begin
  Result := AudioPlayback.Position;
end;

procedure TScreenSingController.UpdateMedleyStats(medley_end: boolean);   //TODO: view or controller? unsure
var
  len, num, I : integer;

begin
  len := Length(PlaylistMedley.Stats);
  num := PlaylistMedley.NumPlayer;

  if (PlaylistMedley.CurrentMedleySong > len) and
    (PlaylistMedley.CurrentMedleySong <= PlaylistMedley.NumMedleySongs) then
  begin
    inc(len);
    SetLength(PlaylistMedley.Stats, len);
    SetLength(PlaylistMedley.Stats[len - 1].Player, num);
    PlaylistMedley.Stats[len-1].SongArtist := CurrentSong.Artist;
    PlaylistMedley.Stats[len-1].SongTitle := CurrentSong.Title;
  end;

  if PlaylistMedley.CurrentMedleySong <= PlaylistMedley.NumMedleySongs then
    for I := 0 to num - 1 do
      PlaylistMedley.Stats[len - 1].Player[I] := Player[I];

  if medley_end and not PlaylistMedley.ApplausePlayed and
    (PlaylistMedley.CurrentMedleySong<=PlaylistMedley.NumMedleySongs) then
  begin
    PlaylistMedley.ApplausePlayed:=true;

    AudioPlayback.Fade(CurrentSong.Medley.FadeOut_time, 0.1);
    AudioPlayback.PlaySound(SoundLib.Applause);
  end;
end;

procedure TScreenSingController.SaveLocalScores;
var
  I: integer;
  Sung: boolean;
  Score: integer;
begin
  Sung := false;
  FillChar(RoundRows, SizeOf(RoundRows), 0);

  if ScreenSing.SungToEnd then
  begin
    for I := 0 to PlayersPlay - 1 do
    begin
      Score := Round(Player[I].ScoreTotalInt);
      if Score > 0 then
      begin
        // the scores of guests are not saved
        if Assigned(Singers[I]) then
          RoundRows[I] := Profiles.AddScore(CurrentSong, Player[I].Level, Length(CurrentSong.Tracks), 1 shl Player[I].Track, Singers[I], Player[I].Name, Score);
        Sung := true;
      end;
    end;
  end;

  if Sung then
  begin
    DataBase.WriteScore(CurrentSong);
    Profiles.ForgetStats;
  end;
end;

end.

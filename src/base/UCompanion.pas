// Part of an unofficial fork of UltraStar Deluxe, written in December 2026 by
// Claude (Anthropic's AI) under the direction of the fork's owner, see docs/CHANGES.md.
// GPL-2.0-or-later, WITHOUT ANY WARRANTY, see LICENSE.

unit UCompanion;

{*
 * The second screen: a page in a browser window on another display. The crowd
 * looks for songs there, queues them and controls the game while somebody sings.
 *
 * A small web server in its own threads answers only this computer. It never
 * touches the game: it hands out texts that the main thread has prepared and
 * leaves commands for Tick, which the main loop calls for every picture.
 *}

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  Classes,
  SyncObjs,
  fpjson,
  UProfiles,
  USong;

type
  TQueued = class
    ID: integer;
    Song: integer;             // see TCompanion.SongOf
    Singers: array of integer; // numbers of the profiles, 0 = guest
    Swap: boolean;             // duet: mic 1 sings the second part
    function Singer(I: integer): TProfile; // nil = guest
  end;

  TCompanion = class
    private
      fServer: TThread;
      fLock: TCriticalSection;
      // shared with the server, only inside the lock
      fCommands: TStringList;
      fTaken, fDone: integer;   // numbers of commands
      fState, fLibrary: RawByteString;
      fCovers, fFaces: TStringList; // files: number = index, number=file
      fSeen: QWord;             // last sign of life of the page
      // main thread
      fNumbers: TStringList;    // song file -> number, stays the same when songs are added
      fFolders: TStringList;    // folder -> number
      fSongs: array of TSong;   // by number, nil = gone
      fDirty: boolean;
      fVersion: integer;
      fNextID: integer;
      fPending: TQueued;        // starts when the singing screen opens
      fMessage: UTF8String;
      fMessageID: integer;
      fMics: integer;
      fWasSinging: boolean;
      fOpen: boolean;           // open the page as soon as the server answers
      fNextState, fNextLook: QWord;
      fBrowserAsked: QWord;
      fKnown: UTF8String;       // playlists and language the page was told about
      fHover: integer;          // song below the mouse on the page, -1 = none
      fWanted: integer;         // start this one as soon as the screen has changed, SHOW_NEXT = show the queue
      fWantedUntil: QWord;
      fMenuSong: TSong;         // the same song while the main menu plays it
      procedure Rebuild;
      procedure BuildState;
      procedure Say(const Text: UTF8String);
      procedure Look;
      procedure Listen;
      procedure Want(ID: integer);
      procedure StartWanted;
      procedure TurnOn;
      function Extras: UTF8String;
      function Find(ID: integer): integer;
      function NumberInFolder(const Folder: UTF8String): integer; // -1 = none
      procedure SingersFrom(O: TJSONObject; Q: TQueued);
      procedure Drop(I: integer);
    public
      Queue: TList; // of TQueued
      constructor Create;
      destructor Destroy; override;
      procedure Tick;          // every picture
      procedure SongsChanged;  // the song objects may be new or gone
      function Live: boolean;  // somebody has the page open
      function IsOn: boolean;
      function Next: TQueued;  // nil = empty
      function SongOf(Q: TQueued): TSong;
      function Hovered: TSong; // the page wants to hear it, nil = nothing
      procedure Start(Q: TQueued);
      procedure Prepare;       // called by the singing screen before it loads the song
      procedure OpenPage;
      procedure Run(const Line: UTF8String); // a command of the page
      // for the phones, see UPhone
      procedure Refresh;       // the list of songs is up to date afterwards
      function Dirty: boolean;
      function Version: integer;
      function SongCount: integer;
      function SongAt(N: integer): TSong; // nil = gone
      function CoverOf(N: integer): UTF8String; // also from other threads, '' = none
      function CanStart: boolean;
  end;

var
  Companion: TCompanion = nil;

implementation

uses
  {$IFDEF MSWINDOWS}
  process,
  {$ENDIF}
  sdl2,
  Math,
  SysUtils,
  fphttpserver,
  httpdefs,
  UWebServer,
  jsonparser,
  UCanvas,
  UCommon,
  UDisplay,
  UGraphic,
  UIni,
  ULanguage,
  ULog,
  UMain,
  UMenu,
  UMusic,
  UNote,
  UParty,
  USinging,
  UPath,
  UPlatform,
  UPlaylist,
  UScreenMain,
  UScreenPlayers,
  UScreenSingController,
  UScreenSongs,
  USongs,
  UUIScreen;

const
  FIRST_PORT = 8027;
  PORTS = 20;
  STOP_WAIT_MS = 3000;  // connections still open when the game quits
  LIVE_MS = 4000;
  SHOW_NEXT = -1;

// missing in the Pascal header
function SDL_OpenURL(Url: PAnsiChar): integer; cdecl; external SDL_LibName;

type
  TPageServer = class(TWebServer)
    private
      fOwner: TCompanion;
    protected
      procedure Request(Req: TFPHTTPConnectionRequest; Res: TFPHTTPConnectionResponse); override;
    public
      Root: UTF8String;
  end;

// ---------------------------------------------------------------- server

procedure TPageServer.Request(Req: TFPHTTPConnectionRequest; Res: TFPHTTPConnectionResponse);
var
  Url: string;
  Name: UTF8String;
  Body: RawByteString;
  Number, I, Mine: integer;
  Deadline: QWord;
  Ready: boolean;
begin
  Url := Req.URL;
  I := Pos('?', Url);
  if I > 0 then
    SetLength(Url, I - 1);
  Res.SetCustomHeader('X-Content-Type-Options', 'nosniff');
  Res.SetCustomHeader('Connection', 'close');

  // another website must not reach the game through the browser
  if (Req.Host <> '127.0.0.1:' + IntToStr(Port)) and (Req.Host <> 'localhost:' + IntToStr(Port)) then
  begin
    Res.Code := 403;
    Exit;
  end;

  if Url = '/' then
  begin
    Res.SetCustomHeader('Content-Security-Policy',
      'default-src ''self''; img-src ''self'' data:; script-src ''self'' ''unsafe-inline''; style-src ''self'' ''unsafe-inline''; frame-ancestors ''none''');
    SendFile(Res, Root + 'companion/index.html', 'text/html; charset=utf-8', 'max-age=0');
  end
  else if Url = '/font' then
    SendFile(Res, Root + 'fonts/Archivo/Archivo.ttf', 'font/ttf', 'max-age=86400')
  else if (Url = '/state') or (Url = '/songs') then
  begin
    fOwner.fLock.Acquire;
    try
      if Url = '/state' then
        Body := fOwner.fState
      else
        Body := fOwner.fLibrary;
      fOwner.fSeen := GetTickCount64;
    finally
      fOwner.fLock.Release;
    end;
    Res.ContentType := 'application/json';
    Res.SetCustomHeader('Cache-Control', 'no-store');
    Res.Content := Body;
  end
  else if (Copy(Url, 1, 7) = '/cover/') or (Copy(Url, 1, 6) = '/face/') then
  begin
    Name := '';
    fOwner.fLock.Acquire;
    try
      if Url[2] = 'c' then
      begin
        Number := StrToIntDef(Copy(Url, 8, 10), -1);
        if (Number >= 0) and (Number < fOwner.fCovers.Count) then
          Name := fOwner.fCovers[Number];
      end
      else
        Name := fOwner.fFaces.Values[Copy(Url, 7, 10)];
    finally
      fOwner.fLock.Release;
    end;
    SendFile(Res, Name, KindOf(Name), 'max-age=3600');
  end
  // the header cannot come from another website without asking first
  else if (Url = '/do') and (Req.Method = 'POST') and (Req.GetCustomHeader('X-UltraStar') = '1') then
  begin
    fOwner.fLock.Acquire;
    try
      fOwner.fCommands.Add(Req.Content);
      Inc(fOwner.fTaken);
      Mine := fOwner.fTaken;
      fOwner.fSeen := GetTickCount64;
    finally
      fOwner.fLock.Release;
    end;
    // the answer is what the game looks like afterwards
    Deadline := GetTickCount64 + 1500;
    repeat
      Sleep(10);
      fOwner.fLock.Acquire;
      try
        Ready := fOwner.fDone >= Mine;
        Body := fOwner.fState;
      finally
        fOwner.fLock.Release;
      end;
    until Ready or Terminated or (GetTickCount64 > Deadline);
    Res.ContentType := 'application/json';
    Res.Content := Body;
  end
  else
    Res.Code := 404;
end;

// ---------------------------------------------------------------- queue

function TQueued.Singer(I: integer): TProfile;
begin
  Result := nil;
  if (I >= 0) and (I <= High(Singers)) and (Singers[I] > 0) then
    Result := Profiles.ByID(Singers[I]);
end;

constructor TCompanion.Create;

  function Sorted: TStringList;
  begin
    Result := TStringList.Create;
    Result.CaseSensitive := true;
    Result.UseLocale := false;
    Result.Sorted := true;
  end;

begin
  Queue := TList.Create;
  fLock := TCriticalSection.Create;
  fCommands := TStringList.Create;
  fCovers := TStringList.Create;
  fFaces := TStringList.Create;
  fNumbers := Sorted;
  fFolders := Sorted;
  fState := '{}';
  fLibrary := '[]';
  fDirty := true;
  fHover := -1;
end;

// nothing of the second screen runs before somebody asks for it
procedure TCompanion.TurnOn;
var
  P: IPath;
begin
  if Assigned(fServer) or not IsOn then
    Exit;
  // the page may be in front while somebody sings
  SDL_SetHint('SDL_VIDEO_MINIMIZE_ON_FOCUS_LOSS', '0');
  SDL_SetHint('SDL_JOYSTICK_ALLOW_BACKGROUND_EVENTS', '1');
  fServer := TPageServer.Create('TCompanion', 'USDX_COMPANION_PORT', FIRST_PORT, PORTS);
  TPageServer(fServer).fOwner := Self;
  TPageServer(fServer).Bind := '127.0.0.1'; // nobody else in the network
  TPageServer(fServer).MaxBody := 65536;
  TPageServer(fServer).SocketTimeout := 10000; // a page that hangs cannot hold up quitting
  P := Platform.GetGameSharedPath.AppendPathDelim;
  TPageServer(fServer).Root := P.ToUTF8;
  fServer.Start;
end;

destructor TCompanion.Destroy;
var
  I: integer;
begin
  if Assigned(fServer) then
  begin
    TPageServer(fServer).Stop(STOP_WAIT_MS);
    fServer.Free;
  end;
  for I := 0 to Queue.Count - 1 do
    TQueued(Queue[I]).Free;
  fPending.Free;
  Queue.Free;
  fCommands.Free;
  fCovers.Free;
  fFaces.Free;
  fNumbers.Free;
  fFolders.Free;
  fLock.Free;
  inherited;
end;

function TCompanion.IsOn: boolean;
begin
  Result := Ini.SecondScreen > 0;
end;

function TCompanion.Live: boolean;
begin
  fLock.Acquire;
  try
    Result := (fSeen > 0) and (GetTickCount64 - fSeen < LIVE_MS);
  finally
    fLock.Release;
  end;
end;

function TCompanion.Next: TQueued;
begin
  Result := nil;
  if Queue.Count > 0 then
    Result := TQueued(Queue[0]);
end;

function TCompanion.Find(ID: integer): integer;
var
  I: integer;
begin
  Result := -1;
  for I := 0 to Queue.Count - 1 do
    if TQueued(Queue[I]).ID = ID then
      Exit(I);
end;

procedure TCompanion.Drop(I: integer);
begin
  TQueued(Queue[I]).Free;
  Queue.Delete(I);
end;

procedure TCompanion.Say(const Text: UTF8String);
begin
  fMessage := Text;
  Inc(fMessageID);
end;

// ---------------------------------------------------------------- library

procedure TCompanion.SongsChanged;
begin
  fMenuSong := nil;
  SetLength(fSongs, 0);
  fDirty := true;
end;

// the name of the song's folder, a song is found by it
function FolderOf(Song: TSong): UTF8String;
begin
  Result := Song.Path.RemovePathDelim.GetName.ToUTF8;
end;

procedure TCompanion.Rebuild;
var
  I, N: integer;
  Song: TSong;
  Key, Name: UTF8String;
  P: IPath;
  All, Views, Groups, Members: TJSONArray;
  O, Whole, View, Group: TJSONObject;
  Stat: TSongStat;
  V: TView;
  Lists: TSongGroups;
  K: integer;
  Began: QWord;
  Covers: TStringList;
  Text: RawByteString;
begin
  Began := GetTickCount64;
  fDirty := false;
  Inc(fVersion);
  fFolders.Clear;
  SetLength(fSongs, 0);
  fKnown := Extras;
  Whole := TJSONObject.Create;
  All := TJSONArray.Create;
  Whole.Add('songs', All);
  Covers := TStringList.Create;
  try
    for I := 0 to Songs.SongList.Count - 1 do
    begin
      Song := TSong(Songs.SongList[I]);
      P := Song.Path.Append(Song.FileName);
      Key := P.ToUTF8;
      if fNumbers.Find(Key, N) then
        N := PtrInt(fNumbers.Objects[N])
      else
      begin
        N := fNumbers.Count;
        fNumbers.AddObject(Key, TObject(PtrInt(N)));
      end;
      while Length(fSongs) < fNumbers.Count do
      begin
        SetLength(fSongs, Length(fSongs) + 1);
        fSongs[High(fSongs)] := nil;
      end;
      while Covers.Count < fNumbers.Count do
        Covers.Add('');
      fSongs[N] := Song;
      fFolders.AddObject(LowerCase(FolderOf(Song)), TObject(PtrInt(N)));
      Name := '';
      if Assigned(Song.Cover) and Song.Cover.IsSet then
      begin
        P := Song.Path.Append(Song.Cover);
        Name := P.ToUTF8;
      end;
      Covers[N] := Name;

      O := TJSONObject.Create;
      All.Add(O);
      O.Add('id', N);
      O.Add('a', Song.Artist);
      O.Add('t', TitleOf(Song));
      O.Add('y', Song.Year);
      O.Add('c', Ord(Name <> ''));
      if Song.isDuet then
        O.Add('d', 1);
      Stat := Profiles.StatOf(Song);
      if Assigned(Stat) then
        O.Add('n', Stat.Times);
      // found by the search as well, as in the game
      O.Add('k', Song.EditionASCII + ' ' + Song.LanguageASCII + ' ' + Song.GenreASCII);
    end;

    // the same views as in the song selection
    Views := TJSONArray.Create;
    Whole.Add('views', Views);
    for V := Low(V) to High(V) do
    begin
      View := TJSONObject.Create;
      Views.Add(View);
      View.Add('name', ViewName(V));
      Groups := TJSONArray.Create;
      View.Add('groups', Groups);
      if Assigned(ScreenSongs) then
      begin
        Lists := ScreenSongs.GroupsOf(V);
        for I := 0 to High(Lists) do
        begin
          Group := TJSONObject.Create;
          Groups.Add(Group);
          Group.Add('name', Lists[I].Name);
          Members := TJSONArray.Create;
          Group.Add('songs', Members);
          for K := 0 to High(Lists[I].Songs) do
          begin
            Song := CatSongs.Song[Lists[I].Songs[K]];
            P := Song.Path.Append(Song.FileName);
            if fNumbers.Find(P.ToUTF8, N) then
              Members.Add(PtrInt(fNumbers.Objects[N]));
          end;
        end;
      end;
    end;
    Text := Whole.AsJSON;
    Log.LogInfo(Format('%d songs for the second screen in %d ms', [All.Count, GetTickCount64 - Began]), 'TCompanion');
    fLock.Acquire;
    try
      fCovers.Assign(Covers);
      fLibrary := Text;
    finally
      fLock.Release;
    end;
  finally
    Covers.Free;
    Whole.Free;
  end;
end;

function TCompanion.SongOf(Q: TQueued): TSong;
begin
  Result := nil;
  if Q = nil then
    Exit;
  if fDirty then
    Rebuild;
  if (Q.Song >= 0) and (Q.Song <= High(fSongs)) then
    Result := fSongs[Q.Song];
end;

procedure TCompanion.Refresh;
begin
  if fDirty then
    Rebuild;
end;

function TCompanion.Dirty: boolean;
begin
  Result := fDirty;
end;

function TCompanion.Version: integer;
begin
  Result := fVersion;
end;

function TCompanion.SongCount: integer;
begin
  Result := Length(fSongs);
end;

function TCompanion.SongAt(N: integer): TSong;
begin
  Result := nil;
  if fDirty then
    Rebuild;
  if (N >= 0) and (N <= High(fSongs)) then
    Result := fSongs[N];
end;

function TCompanion.CoverOf(N: integer): UTF8String;
begin
  Result := '';
  fLock.Acquire;
  try
    if (N >= 0) and (N < fCovers.Count) then
      Result := fCovers[N];
  finally
    fLock.Release;
  end;
end;

function TCompanion.Hovered: TSong;
begin
  Result := nil;
  if (fHover < 0) or not Live then
    Exit;
  if fDirty then
    Rebuild;
  if fHover <= High(fSongs) then
    Result := fSongs[fHover];
end;

// everything that changes what Rebuild writes, apart from songs and scores
function TCompanion.Extras: UTF8String;
var
  I: integer;
begin
  Result := IntToStr(Ini.Language);
  for I := 0 to High(PlaylistMan.Playlists) do
    with PlaylistMan.Playlists[I] do
      Result := Result + #1 + Name + #2 + IntToStr(Length(Items)) + BoolToStr(FixedOrder, '+', '-');
end;

function TCompanion.NumberInFolder(const Folder: UTF8String): integer;
var
  I: integer;
begin
  Result := -1;
  if (Folder <> '') and fFolders.Find(LowerCase(Folder), I) then
    Result := PtrInt(fFolders.Objects[I]);
end;

// ---------------------------------------------------------------- what the page shows

// a party has its own order
function IsParty: boolean;
begin
  Result := Party.Running;
end;

// the game waits for somebody to choose, nothing is lost by leaving the screen
function MayLeave: boolean;
var
  S: PMenu;
begin
  S := Display.CurrentScreen;
  if IsParty or PopupVisible or ((S^ is TUIScreen) and TUIScreen(S^).Asking) then
    Exit(false);
  Result := (Display.NextScreen = nil) and
    ((S = @ScreenMain) or (S = @ScreenSongs) or (S = @ScreenUpNext) or (S = @ScreenResults) or (S = @ScreenReview) or (S = @ScreenPlayers) or
     (S = @ScreenHighScores) or (S = @ScreenStatMain) or (S = @ScreenKeys));
end;

function IsSinging: boolean;
begin
  Result := (Display.CurrentScreen = @ScreenSing) and (Display.NextScreen = nil) and not ScreenSing.FadeOut;
end;

function TCompanion.CanStart: boolean;
begin
  Result := MayLeave;
end;

function Hex(const C: TRGB): string;
begin
  Result := '#' + IntToHex(Round(Limit01(C.R) * 255), 2) + IntToHex(Round(Limit01(C.G) * 255), 2) +
    IntToHex(Round(Limit01(C.B) * 255), 2);
end;

procedure TCompanion.BuildState;
var
  O, Part, Item: TJSONObject;
  List, Who: TJSONArray;
  S: PMenu;
  Name: string;
  I, K: integer;
  P: TProfile;
  Q: TQueued;
  Faces: TStringList;
  Text: RawByteString;
begin
  if fDirty then
    Rebuild;
  O := TJSONObject.Create;
  Faces := TStringList.Create;
  try
    S := Display.CurrentScreen;
    if Assigned(Display.NextScreen) then
      S := Display.NextScreen;
    Name := 'busy';
    if S = @ScreenSing then
      Name := 'sing'
    else if (S = @ScreenResults) or (S = @ScreenReview) then
      Name := 'results'
    else if MayLeave or Assigned(Display.NextScreen) then
      Name := 'idle';
    if IsParty then
      Name := 'party';
    O.Add('screen', Name);
    O.Add('upnext', S = @ScreenUpNext);
    O.Add('lang', ILanguage[Ini.Language]);
    O.Add('version', fVersion);
    O.Add('focus', Hex(FocusColor));
    O.Add('mics', fMics);
    O.Add('message', fMessage);
    O.Add('messageId', fMessageID);

    if ((Name = 'sing') or (Name = 'results')) and Assigned(CurrentSong) and not Assigned(Display.NextScreen) then
    begin
      Part := TJSONObject.Create;
      O.Add('now', Part);
      Part.Add('a', CurrentSong.Artist);
      Part.Add('t', TitleOf(CurrentSong));
      Part.Add('song', NumberInFolder(FolderOf(CurrentSong)));
      Who := TJSONArray.Create;
      Part.Add('who', Who);
      for I := 0 to Min(PlayersPlay, Length(Player)) - 1 do
      begin
        Item := TJSONObject.Create;
        Who.Add(Item);
        Item.Add('name', Player[I].Name);
        if Assigned(Singers[I]) then
          Item.Add('id', Singers[I].ID);
        if Name = 'results' then
          Item.Add('score', Player[I].ScoreTotalInt);
      end;
      if IsSinging then
      begin
        Part.Add('pos', Max(0, Round(LyricsState.GetCurrentTime)));
        Part.Add('len', Max(0, Round(LyricsState.TotalTime)));
        Part.Add('paused', ScreenSing.Paused);
        Part.Add('skip', not ScreenSing.Paused and ScreenSing.CanSkipIntro);
      end;
    end;

    List := TJSONArray.Create;
    O.Add('queue', List);
    for I := 0 to Queue.Count - 1 do
    begin
      Q := TQueued(Queue[I]);
      Item := TJSONObject.Create;
      List.Add(Item);
      Item.Add('q', Q.ID);
      Item.Add('song', Q.Song);
      Item.Add('swap', Q.Swap);
      Who := TJSONArray.Create;
      Item.Add('who', Who);
      for K := 0 to High(Q.Singers) do
        if Assigned(Q.Singer(K)) then
          Who.Add(Q.Singers[K])
        else
          Who.Add(0);
    end;

    List := TJSONArray.Create;
    O.Add('people', List);
    for I := 0 to Profiles.Count - 1 do
    begin
      P := Profiles[I];
      Item := TJSONObject.Create;
      List.Add(Item);
      Item.Add('id', P.ID);
      Item.Add('name', P.Name);
      Item.Add('face', FaceName(P.Name));
      Item.Add('color', Hex(P.Col));
      Item.Add('ink', Hex(InkOn(P.Col)));
      if P.PictureFile <> '' then
      begin
        Item.Add('pic', P.Picture);
        Faces.Values[IntToStr(P.ID)] := P.PictureFile;
      end;
    end;

    Text := O.AsJSON;
    fLock.Acquire;
    try
      fState := Text;
      fFaces.Assign(Faces);
    finally
      fLock.Release;
    end;
  finally
    Faces.Free;
    O.Free;
  end;
end;

// ---------------------------------------------------------------- commands

procedure TCompanion.SingersFrom(O: TJSONObject; Q: TQueued);
var
  D: TJSONData;
  I, N: integer;
begin
  SetLength(Q.Singers, 0);
  Q.Swap := O.Get('swap', false);
  D := O.Find('who');
  if D is TJSONArray then
    for I := 0 to Min(D.Count, IMaxPlayerCount) - 1 do
    begin
      N := TJSONArray(D).Integers[I];
      if (N > 0) and (Profiles.ByID(N) = nil) then
        N := 0;
      SetLength(Q.Singers, Length(Q.Singers) + 1);
      Q.Singers[High(Q.Singers)] := N;
    end;
  if Length(Q.Singers) = 0 then
  begin
    SetLength(Q.Singers, 1);
    Q.Singers[0] := 0;
  end;
end;

procedure TCompanion.Start(Q: TQueued);
begin
  if (Q = nil) or not MayLeave then
    Exit;
  if SongOf(Q) = nil then
  begin
    Say(Language.Translate('UI_NEXT_GONE'));
    Drop(Queue.IndexOf(Q));
    Exit;
  end;
  fHover := -1;
  Queue.Remove(Q);
  FreeAndNil(fPending);
  fPending := Q;
  // the screen that is left still shows the last singers, see Prepare
  Display.CurrentScreen^.FadeTo(@ScreenSing, SoundLib.Start);
end;

// the first click counts, also while the screens still change
procedure TCompanion.Want(ID: integer);
begin
  if (Display.CurrentScreen = @ScreenSing) and not Assigned(Display.NextScreen) then
    Exit;
  if (Display.NextScreen = @ScreenSing) or (fWanted > 0) then
    Exit;
  fWanted := ID;
  fWantedUntil := GetTickCount64 + 2500;
  StartWanted;
end;

procedure TCompanion.StartWanted;
var
  I: integer;
begin
  if fWanted = 0 then
    Exit;
  I := Find(fWanted);
  if (GetTickCount64 > fWantedUntil) or ((fWanted <> SHOW_NEXT) and (I < 0)) then
    fWanted := 0
  else if MayLeave then
  begin
    if fWanted <> SHOW_NEXT then
      Start(TQueued(Queue[I]))
    else if Display.CurrentScreen <> @ScreenUpNext then
      Display.CurrentScreen^.FadeTo(@ScreenUpNext, SoundLib.Back);
    fWanted := 0;
  end;
end;

procedure TCompanion.Prepare;
var
  Song: TSong;
  I, Count: integer;
begin
  if fPending = nil then
    Exit;
  Song := SongOf(fPending);
  for I := 0 to High(CatSongs.Song) do
    if CatSongs.Song[I] = Song then
      CatSongs.Selected := I;
  Singing := Default(TSinging);
  Singing.SwapParts := Assigned(Song) and Song.isDuet and fPending.Swap;

  Count := MicCount;
  for I := 0 to High(Singers) do
    Singers[I] := nil;
  if Count = 0 then
  begin
    SingerCount := 1; // without a microphone nobody gets points
    Singers[0] := fPending.Singer(0);
  end
  else
  begin
    SingerCount := EnsureRange(Length(fPending.Singers), 1, Count);
    if SingerCount = 5 then
      SingerCount := 4; // there is no layout for five
    for I := 0 to SingerCount - 1 do
      Singers[I] := fPending.Singer(I);
  end;
  ApplySingers;
  if Count > 0 then
    SaveSingers;
  Profiles.SungNow;
  FreeAndNil(fPending);
end;

procedure TCompanion.Run(const Line: UTF8String);
var
  Data: TJSONData;
  O: TJSONObject;
  Cmd: string;
  Q: TQueued;
  I, N: integer;
begin
  Data := GetJSON(Line);
  try
    if not (Data is TJSONObject) then
      Exit;
    O := TJSONObject(Data);
    Cmd := O.Get('cmd', '');
    I := Find(O.Get('q', -1));

    if Cmd = 'add' then
    begin
      if fDirty then
        Rebuild;
      N := O.Get('song', -1);
      if (N < 0) or (N > High(fSongs)) or (fSongs[N] = nil) then
        Exit;
      Q := TQueued.Create;
      Inc(fNextID);
      Q.ID := fNextID;
      Q.Song := N;
      SingersFrom(O, Q);
      if O.Get('first', false) then
        Queue.Insert(0, Q)
      else
        Queue.Add(Q);
      if (Display.CurrentScreen = @ScreenMain) and MayLeave then
        ScreenMain.FadeTo(@ScreenUpNext);
    end
    else if Cmd = 'singers' then
    begin
      if I >= 0 then
        SingersFrom(O, TQueued(Queue[I]));
    end
    else if Cmd = 'move' then
    begin
      if I >= 0 then
        Queue.Move(I, EnsureRange(O.Get('to', 0), 0, Queue.Count - 1));
    end
    else if Cmd = 'remove' then
    begin
      if I >= 0 then
        Drop(I);
    end
    else if Cmd = 'start' then
    begin
      // somebody may click while the screens still change
      if I >= 0 then
        Want(TQueued(Queue[I]).ID);
    end
    else if Cmd = 'pause' then
    begin
      // says what it wants, two clicks in a row must not cancel each other
      // also in a party: the keyboard may do it there too
      if IsSinging and (ScreenSing.Paused <> O.Get('on', true)) then
        ScreenSing.Pause;
    end
    else if Cmd = 'skip' then
    begin
      if IsSinging and not ScreenSing.Paused then
        ScreenSing.SkipIntro;
    end
    else if Cmd = 'stop' then
    begin
      if IsSinging and not Party.Running then
        ScreenSing.Leave;
    end
    else if Cmd = 'next' then // shows on the big screen what comes next
      Want(SHOW_NEXT)
    else if Cmd = 'hover' then
    begin
      // a mouse that was left somewhere during a song must not count afterwards
      fHover := -1;
      if (Display.CurrentScreen = @ScreenMain) or (Display.CurrentScreen = @ScreenUpNext) then
        fHover := O.Get('song', -1);
    end;
  finally
    Data.Free;
  end;
end;

procedure TCompanion.Tick;
var
  Line: RawByteString;
  Had: boolean;
  Time: QWord;
begin
  if (fServer = nil) or (Display = nil) or (ScreenUpNext = nil) then
    Exit;
  if fOpen and (TPageServer(fServer).Port > 0) then
    OpenPage;
  Time := GetTickCount64;
  if Time >= fNextLook then
  begin
    fNextLook := Time + 1500;
    Look;
  end;

  // how often a song was sung changes with every song
  if fWasSinging and (Display.CurrentScreen <> @ScreenSing) then
    fDirty := true;
  fWasSinging := Display.CurrentScreen = @ScreenSing;
  Listen;
  StartWanted;

  repeat
    fLock.Acquire;
    try
      Had := fCommands.Count > 0;
      if Had then
      begin
        Line := fCommands[0];
        fCommands.Delete(0);
      end;
    finally
      fLock.Release;
    end;
    if Had then
    begin
      try
        Run(Line);
      except
        on E: Exception do
          Log.LogWarn('Command from the second screen: ' + E.Message, 'TCompanion');
      end;
      BuildState;
      fLock.Acquire;
      Inc(fDone);
      fLock.Release;
    end;
  until not Had;

  if (Time >= fNextState) and (Live or (fVersion = 0)) then
  begin
    fNextState := Time + 300;
    BuildState;
  end;
end;

// ---------------------------------------------------------------- display

procedure TCompanion.Look;
begin
  fMics := MicCount;
  if fKnown <> Extras then
    fDirty := true;
end;

// the main menu plays the song below the mouse, see also TScreenUpNext.BackSong
procedure TCompanion.Listen;
var
  Song: TSong;
begin
  if (Display.CurrentScreen <> @ScreenMain) or Assigned(Display.NextScreen) then
  begin
    fMenuSong := nil;
    Exit;
  end;
  Song := Hovered;
  if Song = fMenuSong then
    Exit;
  fMenuSong := Song;
  if Assigned(Song) then
  begin
    Preview.Choose(Song);
  end
  else
  begin
    Song := RandomVideoSong;
    if Assigned(Song) then
      Preview.Silent(Song)
    else
      Preview.Stop;
  end;
end;

{$IFDEF MSWINDOWS}
function FindBrowser: string;
const
  Names: array[0..1] of string = ('Microsoft\Edge\Application\msedge.exe', 'Google\Chrome\Application\chrome.exe');
  Places: array[0..2] of string = ('ProgramFiles(x86)', 'ProgramW6432', 'LOCALAPPDATA');
var
  A, B: integer;
begin
  for A := 0 to High(Names) do
    for B := 0 to High(Places) do
    begin
      Result := SysUtils.GetEnvironmentVariable(Places[B]) + '\' + Names[A];
      if FileExists(Result) then
        Exit;
    end;
  Result := '';
end;

// its own window without address bar, on a display where the game is not
function OpenWindow(const Url: string): boolean;
var
  P: TProcess;
  Home: IPath;
  I, Here: integer;
  R: TSDL_Rect;
begin
  Result := false;
  if FindBrowser = '' then
    Exit;
  Here := SDL_GetWindowDisplayIndex(Screen);
  R := Default(TSDL_Rect);
  for I := SDL_GetNumVideoDisplays - 1 downto 0 do
    if (I <> Here) or (SDL_GetNumVideoDisplays = 1) then
      SDL_GetDisplayBounds(I, @R);
  Home := Platform.GetGameUserPath.Append('browser');
  P := TProcess.Create(nil);
  try
    try
      P.Executable := FindBrowser;
      P.Parameters.Add('--app=' + Url + '?window');
      P.Parameters.Add('--user-data-dir=' + Home.ToNative);
      P.Parameters.Add('--no-first-run');
      P.Parameters.Add('--no-default-browser-check');
      P.Parameters.Add(Format('--window-position=%d,%d', [R.x + 40, R.y + 40]));
      P.Parameters.Add(Format('--window-size=%d,%d', [Max(900, R.w - 80), Max(600, R.h - 80)]));
      P.Parameters.Add('--start-maximized');
      P.Execute;
      Result := true;
    except
      on E: Exception do
        Log.LogWarn('Could not open the browser: ' + E.Message, 'TCompanion');
    end;
  finally
    P.Free;
  end;
end;
{$ENDIF}

procedure TCompanion.OpenPage;
var
  Url: string;
begin
  TurnOn;
  if fServer = nil then
    Exit;
  fOpen := TPageServer(fServer).Port = 0;
  if fOpen or (SysUtils.GetEnvironmentVariable('USDX_HIDDEN') <> '') then
    Exit;
  // the window needs a moment to report
  if (fBrowserAsked > 0) and (GetTickCount64 - fBrowserAsked < 5000) then
    Exit;
  fBrowserAsked := GetTickCount64;
  Url := Format('http://127.0.0.1:%d/', [TPageServer(fServer).Port]);
  {$IFDEF MSWINDOWS}
  if OpenWindow(Url) then
    Exit;
  {$ENDIF}
  SDL_OpenURL(PAnsiChar(Url));
end;

end.

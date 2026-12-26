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

unit USongArt;

{*
 * Cover, color and blurred background of a song. A second thread loads and
 * shrinks the covers, so that moving through hundreds of songs never waits.
 * The small ones are kept on disk (cache/covers), from the second start on
 * they are all there before the menu opens. The folder can be deleted.
 * The color is the strongest hue of the cover, see "Colors" in docs/DESIGN.md.
 *}

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UCommon,
  URenderer,
  USong;

const
  ThumbSize = 256;
  SoftSize = 64;

type
  TSongArt = class
    private
      fFile: UTF8String;
      fState: (asNew, asQueued, asDecoded, asReady);
      fThumbData, fSoftData: array of byte;
      fUsed: cardinal;
      fWarm: boolean;  // waits in the second queue
      fMissed: boolean; // was drawn before it was there
    public
      Color, Focus: TRGB;
      Thumb: TTexture; // nil until loaded or without cover
      Soft: TTexture;  // blurred, fills the screen
      Since: cardinal; // when the cover appeared, 0 = it was always there
      constructor Create;
      destructor Destroy; override;
      function Ready: boolean;
      procedure Missed;
  end;

// Never nil. Loading starts with the first call.
function ArtOf(Song: TSong): TSongArt;
// loads a cover when there is nothing better to do, so that it is there before it is seen
procedure SongArtWarm(Song: TSong);
// waits for the covers, but not longer than that
procedure SongArtWait(MaxTime: cardinal);
// call once per frame: gives loaded covers to the graphics card
procedure SongArtTick;
// waits until the cover is there
procedure SongArtFinish(Art: TSongArt);
procedure SongArtFree;
// the small copy of a cover on disk, '' when there is none yet; any thread
function SmallCover(const FileName: UTF8String): UTF8String;

implementation

uses
  sdl2,
  SDL2_image,
  Classes,
  Math,
  SyncObjs,
  SysUtils,
  UCanvas,
  UGraphic,
  UImage,
  ULog,
  UPath,
  UPathUtils,
  UPlatform;

const
  MAX_THUMBS = 900; // of 350 kB each; more are thrown away, the ones not used for longest first
  UPLOAD_TIME = 3;  // ms in one frame
  CACHE_QUALITY = 92;
  DEFAULT_COLOR = $4a78b0;

type
  TLoader = class(TThread)
    protected
      procedure Execute; override;
  end;

var
  Arts: TStringList = nil;
  Pending: TList = nil;      // newest request last, it is loaded first
  Warm: TList = nil;         // only when nothing is pending
  WarmSince: cardinal = 0;
  Lock: TCriticalSection = nil;
  Work: TEvent = nil;
  Loaders: array of TLoader;
  TickCount: cardinal = 0;
  UploadTime: cardinal = UPLOAD_TIME;
  CacheDir: UnicodeString = ''; // with a slash at the end, empty = no cache
  InCache: TStringList = nil;    // files that belong to a song

// three box blurs are close to a gaussian blur
procedure Blur(var Data: array of byte; Size, Radius: integer);
var
  Tmp: array of byte;
  Pass: integer;

  procedure Run(const Src: array of byte; var Dst: array of byte; Step, LineStep: integer);
  var
    L, N, Ch, Sum, K: integer;
  begin
    for L := 0 to Size - 1 do
      for Ch := 0 to 2 do
      begin
        Sum := 0;
        for K := -Radius to Radius do
          Inc(Sum, Src[L * LineStep + EnsureRange(K, 0, Size - 1) * Step + Ch]);
        for N := 0 to Size - 1 do
        begin
          Dst[L * LineStep + N * Step + Ch] := Sum div (2 * Radius + 1);
          Inc(Sum, Src[L * LineStep + Min(N + Radius + 1, Size - 1) * Step + Ch]
                 - Src[L * LineStep + Max(N - Radius, 0) * Step + Ch]);
        end;
      end;
  end;

begin
  SetLength(Tmp, Length(Data));
  for Pass := 1 to 3 do
  begin
    Run(Data, Tmp, 3, Size * 3);
    Run(Tmp, Data, Size * 3, 3);
  end;
end;

procedure FindColor(Art: TSongArt);
var
  Bins: array[0..17] of array[0..3] of double;
  Cols: array[0..2] of double;
  Cell: array[0..2] of integer;
  X, Y, I, J, K, Best, Step: integer;
  Mx, Mn, C, H, W, F: double;
begin
  FillChar(Bins, SizeOf(Bins), 0);
  Step := ThumbSize div 16;
  for Y := 0 to 15 do
    for X := 0 to 15 do
    begin
      FillChar(Cell, SizeOf(Cell), 0);
      for J := 0 to Step - 1 do
        for I := 0 to Step - 1 do
          for K := 0 to 2 do
            Inc(Cell[K], Art.fThumbData[((Y * Step + J) * ThumbSize + X * Step + I) * 3 + K]);
      for K := 0 to 2 do
        Cols[K] := Cell[K] / (Step * Step);
      Mx := Max(Cols[0], Max(Cols[1], Cols[2]));
      Mn := Min(Cols[0], Min(Cols[1], Cols[2]));
      C := Mx - Mn;
      if (C < 28) or (Mx < 50) then
        Continue;
      if Mx = Cols[0] then
        H := (Cols[1] - Cols[2]) / C + 6
      else if Mx = Cols[1] then
        H := (Cols[2] - Cols[0]) / C + 2
      else
        H := (Cols[0] - Cols[1]) / C + 4;
      W := C * C / Mx;
      I := Floor(H * 3) mod 18;
      for K := 0 to 2 do
        Bins[I][K] := Bins[I][K] + Cols[K] * W;
      Bins[I][3] := Bins[I][3] + W;
    end;

  Best := 0;
  for I := 1 to High(Bins) do
    if Bins[I][3] > Bins[Best][3] then
      Best := I;
  if Bins[Best][3] < 400 then
    Exit;
  for K := 0 to 2 do
    Cols[K] := Bins[Best][K] / Bins[Best][3];
  F := Min(1.9, 205 / Max(Cols[0], Max(Cols[1], Cols[2])));
  Art.Color.R := Min(1, Cols[0] * F / 255);
  Art.Color.G := Min(1, Cols[1] * F / 255);
  Art.Color.B := Min(1, Cols[2] * F / 255);
  Art.Focus := Readable(Art.Color);
end;

procedure CopyPixels(Surface: PSDL_Surface; var Data: array of byte; Size: integer);
var
  Y: integer;
begin
  for Y := 0 to Size - 1 do
    Move((PByte(Surface^.pixels) + Y * Surface^.pitch)^, Data[Y * Size * 3], Size * 3);
end;

// changes with the place, the date and the size of the picture
function CacheName(const FileName: UTF8String): UnicodeString;
var
  Rec: TUnicodeSearchRec;
  Text: UTF8String;
  Hash: QWord;
  I: integer;
begin
  Result := '';
  if (CacheDir = '') or (FindFirst(UTF8Decode(FileName), faAnyFile, Rec) <> 0) then
    Exit;
  Text := FileName + '|' + UTF8String(IntToStr(Rec.Time)) + '|' + UTF8String(IntToStr(Rec.Size));
  FindClose(Rec);
  {$PUSH}{$Q-}{$R-}
  Hash := QWord($cbf29ce484222325);
  for I := 1 to Length(Text) do
    Hash := (Hash xor Ord(Text[I])) * QWord($100000001b3);
  {$POP}
  Result := UnicodeString(IntToHex(Hash, 16)) + '.jpg';
end;

function SmallCover(const FileName: UTF8String): UTF8String;
var
  Name: UnicodeString;
begin
  Result := '';
  if (FileName = '') or (CacheDir = '') then
    Exit;
  Name := CacheName(FileName);
  if (Name <> '') and FileExists(CacheDir + Name) then
    Result := UTF8Encode(CacheDir + Name);
end;

procedure SaveToCache(Img: PSDL_Surface; const Name: UnicodeString);
var
  Temp: UnicodeString;
begin
  Temp := CacheDir + Name + '.tmp';
  if (IMG_SaveJPG(Img, PAnsiChar(UTF8Encode(Temp)), CACHE_QUALITY) <> 0) or not RenameFile(Temp, CacheDir + Name) then
    DeleteFile(Temp);
end;

procedure Decode(Art: TSongArt);
var
  Raw, Img: PSDL_Surface;
  From: TSDL_Rect;
  Side: integer;
  Small: UnicodeString;
  IsSmall: boolean;
begin
  Raw := nil;
  Small := CacheName(Art.fFile);
  if Small <> '' then
  begin
    Lock.Enter;
    InCache.Add(string(Small));
    Lock.Leave;
    if FileExists(CacheDir + Small) then
      Raw := IMG_Load(PAnsiChar(UTF8Encode(CacheDir + Small)));
    if (Raw <> nil) and ((Raw^.w <> ThumbSize) or (Raw^.h <> ThumbSize)) then
    begin
      SDL_FreeSurface(Raw);
      Raw := nil;
    end;
  end;
  IsSmall := Raw <> nil;
  if not IsSmall then
    Raw := IMG_Load(PChar(Art.fFile));
  if Raw = nil then
    Exit;
  Side := Min(Raw^.w, Raw^.h);
  Img := SDL_CreateRGBSurfaceWithFormat(0, Side, Side, 24, SDL_PIXELFORMAT_RGB24);
  if Img <> nil then
  begin
    From.x := (Raw^.w - Side) div 2;
    From.y := (Raw^.h - Side) div 2;
    From.w := Side;
    From.h := Side;
    SDL_UpperBlit(Raw, @From, Img, nil);
  end;
  SDL_FreeSurface(Raw);
  if Img = nil then
    Exit;
  if Side <> ThumbSize then
    ScaleImage(Img, ThumbSize, ThumbSize);
  if Img^.w = ThumbSize then
  begin
    if (Small <> '') and not IsSmall then
      SaveToCache(Img, Small);
    SetLength(Art.fThumbData, ThumbSize * ThumbSize * 3);
    CopyPixels(Img, Art.fThumbData, ThumbSize);
    FindColor(Art);
    ScaleImage(Img, SoftSize, SoftSize);
    if Img^.w = SoftSize then
    begin
      SetLength(Art.fSoftData, SoftSize * SoftSize * 3);
      CopyPixels(Img, Art.fSoftData, SoftSize);
      Blur(Art.fSoftData, SoftSize, 2);
    end;
  end;
  SDL_FreeSurface(Img);
end;

procedure TLoader.Execute;
var
  Art: TSongArt;
begin
  while not Terminated do
  begin
    Art := nil;
    Lock.Enter;
    if Pending.Count > 0 then
    begin
      Art := TSongArt(Pending.Last);
      Pending.Delete(Pending.Count - 1);
    end
    else if Warm.Count > 0 then
    begin
      Art := TSongArt(Warm.Last);
      Warm.Delete(Warm.Count - 1);
    end;
    if Pending.Count + Warm.Count > 0 then
      Work.SetEvent; // the next thread
    Lock.Leave;
    if Art = nil then
    begin
      Work.WaitFor(200);
      Continue;
    end;
    try
      Decode(Art);
    except
      // a broken picture counts as no cover
      Art.fThumbData := nil;
      Art.fSoftData := nil;
    end;
    Lock.Enter;
    Art.fState := asDecoded;
    Lock.Leave;
  end;
end;

constructor TSongArt.Create;
begin
  inherited;
  Color := RGB(DEFAULT_COLOR);
  Focus := Readable(Color);
end;

destructor TSongArt.Destroy;
begin
  Thumb.Free;
  Soft.Free;
  inherited;
end;

function TSongArt.Ready: boolean;
begin
  Result := fState = asReady;
end;

procedure TSongArt.Missed;
begin
  fMissed := true;
end;

procedure OpenCache;
var
  Dir: IPath;
begin
  InCache := TStringList.Create;
  InCache.Sorted := true;
  InCache.Duplicates := dupIgnore;
  Dir := Platform.GetGameUserPath.Append('cache').Append('covers');
  if Dir.IsDirectory or Dir.CreateDirectory(true) then
    CacheDir := Dir.ToWide + PathDelim
  else
    Log.LogWarn('No folder for small covers: ' + Dir.ToNative, 'USongArt');
end;

// small covers of songs that are gone or got another cover
procedure CleanCache;
var
  Rec: TUnicodeSearchRec;
begin
  // with that many songs only a part of the covers was used until now
  if (CacheDir = '') or (InCache.Count = 0) or (Arts.Count > MAX_THUMBS) then
    Exit;
  if FindFirst(CacheDir + '*.jpg', faAnyFile, Rec) = 0 then
  begin
    repeat
      if InCache.IndexOf(string(Rec.Name)) < 0 then
        DeleteFile(CacheDir + Rec.Name);
    until FindNext(Rec) <> 0;
    FindClose(Rec);
  end;
end;

procedure Start;
var
  I: integer;
begin
  if Arts <> nil then
    Exit;
  Arts := TStringList.Create;
  Arts.CaseSensitive := true;
  Arts.UseLocale := false;
  Arts.Sorted := true;
  Pending := TList.Create;
  Lock := TCriticalSection.Create;
  Work := TEvent.Create(nil, false, false, '');
  Warm := TList.Create;
  IMG_Init(IMG_INIT_JPG or IMG_INIT_PNG or IMG_INIT_WEBP); // the threads must not do this at the same time
  OpenCache;
  SetLength(Loaders, EnsureRange(TThread.ProcessorCount - 2, 1, 8));
  for I := 0 to High(Loaders) do
  begin
    Loaders[I] := TLoader.Create(true);
    {$IFDEF MSWINDOWS}
    Loaders[I].Priority := tpLower;
    {$ENDIF}
    Loaders[I].Start;
  end;
end;

function Find(Song: TSong): TSongArt;
var
  Name: UTF8String;
  I: integer;
begin
  Start;
  Name := '';
  if Assigned(Song) and Assigned(Song.Cover) and Song.Cover.IsSet then
    Name := Song.Path.Append(Song.Cover).ToUTF8;
  if Arts.Find(Name, I) then
    Result := TSongArt(Arts.Objects[I])
  else
  begin
    Result := TSongArt.Create;
    Result.fFile := Name;
    if Name = '' then
      Result.fState := asReady;
    Arts.AddObject(Name, Result);
  end;
end;

function ArtOf(Song: TSong): TSongArt;
begin
  Result := Find(Song);
  Result.fUsed := TickCount;
  if (Result.fState = asNew) or Result.fWarm then
  begin
    Lock.Enter;
    // a thread may have it already
    if (Result.fState = asNew) or (Warm.Remove(Result) >= 0) then
    begin
      Result.fState := asQueued;
      Pending.Add(Result);
    end;
    Lock.Leave;
    Result.fWarm := false;
    Work.SetEvent;
  end;
end;

procedure SongArtWarm(Song: TSong);
var
  Art: TSongArt;
begin
  Art := Find(Song);
  if (Art.fState <> asNew) or (Arts.Count > MAX_THUMBS) then
    Exit;
  Art.fState := asQueued;
  Art.fWarm := true;
  Lock.Enter;
  if Warm.Count = 0 then
    WarmSince := SDL_GetTicks;
  Warm.Insert(0, Art);
  Lock.Leave;
  Work.SetEvent;
end;

procedure Upload(Art: TSongArt);
begin
  if Length(Art.fThumbData) > 0 then
    Art.Thumb := Renderer.CreateTexture(PChar(@Art.fThumbData[0]), Path(Art.fFile), ThumbSize, ThumbSize, TEXTURE_TYPE_PLAIN);
  if (Length(Art.fSoftData) > 0) and (Art.Soft = nil) then
    Art.Soft := Renderer.CreateTexture(PChar(@Art.fSoftData[0]), Path(Art.fFile), SoftSize, SoftSize, TEXTURE_TYPE_PLAIN, false);
  Art.fThumbData := nil;
  Art.fSoftData := nil;
  Art.Since := 0;
  if Art.fMissed then
    Art.Since := SDL_GetTicks;
  Art.fMissed := false;
  Art.fWarm := false;
  Art.fState := asReady;
end;

procedure SongArtTick;
var
  I, Pass, Count, Oldest, Waiting: integer;
  Began: cardinal;
  Art: TSongArt;
begin
  if Arts = nil then
    Exit;
  Inc(TickCount);
  Began := SDL_GetTicks;
  Count := 0;
  Oldest := -1;
  Waiting := 0;
  // what is on screen goes first
  for Pass := 0 to 1 do
    for I := 0 to Arts.Count - 1 do
    begin
      Art := TSongArt(Arts.Objects[I]);
      if (Art.fState <> asDecoded) or ((Pass = 0) and (Art.fUsed + 2 < TickCount)) then
        Continue;
      if SDL_GetTicks - Began < UploadTime then
      begin
        ReadBarrier; // the thread wrote the pictures before the state
        Upload(Art);
      end;
    end;
  for I := 0 to Arts.Count - 1 do
  begin
    Art := TSongArt(Arts.Objects[I]);
    Inc(Waiting, Ord(Art.fState in [asQueued, asDecoded]));
    if Assigned(Art.Thumb) then
    begin
      Inc(Count);
      if (Oldest < 0) or (Art.fUsed < TSongArt(Arts.Objects[Oldest]).fUsed) then
        Oldest := I;
    end;
  end;
  if (Count > MAX_THUMBS) and (TSongArt(Arts.Objects[Oldest]).fUsed < TickCount - 2) then
  begin
    // color and blurred picture stay
    Art := TSongArt(Arts.Objects[Oldest]);
    FreeAndNil(Art.Thumb);
    Art.fState := asNew;
  end;
  if (WarmSince <> 0) and (Waiting = 0) then
  begin
    Log.LogStatus(Format('%d covers ready after %d ms', [Count, SDL_GetTicks - WarmSince]), 'USongArt');
    WarmSince := 0;
    CleanCache;
  end;
end;

procedure SongArtWait(MaxTime: cardinal);
var
  Began: cardinal;
begin
  Began := SDL_GetTicks;
  UploadTime := 25;
  while (WarmSince <> 0) and (SDL_GetTicks - Began < MaxTime) do
  begin
    SongArtTick;
    ScreenLoading.RefreshProgress;
    SDL_Delay(1);
  end;
  UploadTime := UPLOAD_TIME;
end;

procedure SongArtFinish(Art: TSongArt);
var
  Deadline: cardinal;
begin
  Deadline := SDL_GetTicks + 1000;
  while (Art.fState = asQueued) and (SDL_GetTicks < Deadline) do
    SDL_Delay(1);
  if Art.fState = asDecoded then
    Upload(Art);
end;

procedure SongArtFree;
var
  I: integer;
begin
  if Arts = nil then
    Exit;
  for I := 0 to High(Loaders) do
    Loaders[I].Terminate;
  for I := 0 to High(Loaders) do
  begin
    Loaders[I].WaitFor; // looks every 200 ms
    Loaders[I].Free;
  end;
  Loaders := nil;
  for I := 0 to Arts.Count - 1 do
    Arts.Objects[I].Free;
  FreeAndNil(Arts);
  FreeAndNil(Pending);
  FreeAndNil(Warm);
  FreeAndNil(InCache);
  FreeAndNil(Work);
  FreeAndNil(Lock);
end;

end.

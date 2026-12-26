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
 * $URL: svn://basisbit@svn.code.sf.net/p/ultrastardx/svn/trunk/src/base/USongs.pas $
 * $Id: USongs.pas 3103 2014-11-22 23:21:19Z k-m_schindler $
 *}

unit USongs;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

{$IFDEF DARWIN}
  {$IFDEF DEBUG}
    {$DEFINE USE_PSEUDO_THREAD}
  {$ENDIF}
{$ENDIF}

uses
  SysUtils,
  Classes,
  {$IFDEF MSWINDOWS}
    Windows,
  {$ELSE}
    {$IFNDEF DARWIN}
    syscall,
    {$ENDIF}
    baseunix,
    UnixType,
  {$ENDIF}
  UPlatform,
  ULog,
  UCommon,
  {$IFDEF USE_PSEUDO_THREAD}
  PseudoThread,
  {$ENDIF}
  UPath,
  UPlaylist,
  USong,
  UIni;

type
  {$IFDEF USE_PSEUDO_THREAD}
  TSongs = class(TPseudoThread)
  {$ELSE}
  TSongs = class(TThread)
  {$ENDIF}
  private
    fParseSongDirectory: boolean;
    fProcessing:         boolean;
    fDiscoveringDirectories: boolean;
    fDiscoveryDirCount:  integer;
    fDiscoveryDirsScanned: integer;
    fTotalSongsToLoad:   integer;
    fSongsLoaded:        integer;
    function CollectSongFiles: TPathDynArray;
    procedure LoadSongFiles;
    procedure int_LoadSongList;
    function LoadSongFromFile(const FilePath: IPath): TSong;
    procedure UpdateDiscoveryProgress(SongsFound: integer; Force: boolean = false);
    procedure UpdateSongLoadingProgress(Force: boolean = false);
  protected
    procedure Execute; override;
  public
    SongList: TList;            // array of songs

    Selected: integer;        // selected song index
    constructor Create();
    destructor  Destroy(); override;

    procedure ReloadSongList;   // reload all songs (main thread only)
  procedure FindFilesByExtension(const Dir: IPath; const Ext: IPath; Recursive: Boolean; var Files: TPathDynArray);
    procedure Sort(Order: TSortingType);
  end;

  // all songs in the order of Ini.Sorting; playlists and scores know a song by its index
  TCatSongs = class
    Song:       array of TSong;
    Selected:   integer;

    procedure SortSongs();
    procedure Refresh; // after a change of Songs or of the order
  end;

var
  Songs:    TSongs;    // all songs
  CatSongs: TCatSongs; // the same in order

implementation

uses
  StrUtils,
  SDL2,
  UCommandLine,
  UGraphic,
  UMain,
  UPathUtils,
  UNote,
  UFilesystem,
  UUnicodeUtils;

var
  LastLoadingEventPumpTicks: cardinal = 0;

procedure PumpLoadingEvents;
const
  LoadingEventPumpIntervalMs = 50;
var
  Event: TSDL_Event;
  NowTicks: cardinal;
begin
  NowTicks := SDL_GetTicks;
  if (LastLoadingEventPumpTicks <> 0) and (NowTicks - LastLoadingEventPumpTicks < LoadingEventPumpIntervalMs) then
    Exit;

  while SDL_PollEvent(@Event) <> 0 do
    ;

  LastLoadingEventPumpTicks := NowTicks;
end;

function CollectDirectories(const StartDir: IPath; Recursive: Boolean; Owner: TSongs = nil): TPathDynArray;
var
  Iter: IFileIterator;
  FileInfo: TFileInfo;
  FileName: IPath;
  SubDirs: TPathDynArray;
  SubDirCount, SubDirIdx: Integer;
begin
  SetLength(Result, 1);
  Result[0] := StartDir;
  if Assigned(Owner) then
  begin
    Inc(Owner.fDiscoveryDirCount);
    Owner.UpdateDiscoveryProgress(0);
    PumpLoadingEvents;
  end;
  if not Recursive then
    Exit;

  Iter := FileSystem.FileFind(StartDir.Append('*'), faDirectory);
  while Iter.HasNext do
  begin
    FileInfo := Iter.Next;
    FileName := FileInfo.Name;
    if ((FileInfo.Attr and faDirectory) <> 0) and
       (not FileName.Equals('.')) and
       (not FileName.Equals('..')) and
       (not FileName.Equals('')) then
    begin
      Log.LogDebug('Recursing: ' + StartDir.Append(FileName).ToWide, 'TSongs.FindFilesByExtension');
      SubDirs := CollectDirectories(StartDir.Append(FileName), true, Owner);
      SubDirCount := Length(SubDirs);
      if SubDirCount > 0 then
      begin
        SetLength(Result, Length(Result) + SubDirCount);
        for SubDirIdx := 0 to SubDirCount - 1 do
          Result[High(Result) - SubDirCount + 1 + SubDirIdx] := SubDirs[SubDirIdx];
      end;
    end;
  end;
end;

constructor TSongs.Create();
begin
  // do not start thread BEFORE initialization (suspended = true)
  inherited Create(true);
  Self.FreeOnTerminate := true;

  SongList           := TList.Create();

  // until it is fixed, simply load the song-list
  int_LoadSongList();
end;

destructor TSongs.Destroy();
begin
  FreeAndNil(SongList);

  inherited;
end;

procedure TSongs.Execute();
begin
{$IFDEF USE_PSEUDO_THREAD}
  int_LoadSongList();
{$ELSE}
  fParseSongDirectory := true;

  while not terminated do
  begin

    if fParseSongDirectory then
    begin
      Log.LogStatus('Calling int_LoadSongList', 'TSongs.Execute');
      int_LoadSongList();
    end;

    Suspend();
  end;
{$ENDIF}
end;

procedure TSongs.LoadSongFiles;
var
  I: integer;
  SongFiles: TPathDynArray;
begin
  fDiscoveringDirectories := false;
  fDiscoveryDirCount := 0;
  fDiscoveryDirsScanned := 0;
  fSongsLoaded := 0;
  fTotalSongsToLoad := 0;
  if Assigned(ScreenLoading) then
  begin
    ScreenLoading.SetDiscoveryProgress(0, 0, 0);
    ScreenLoading.SetSongLoadingProgress(0, 0);
    ScreenLoading.RefreshProgress(true);
  end;

  SongFiles := CollectSongFiles;

  fTotalSongsToLoad := Length(SongFiles);
  UpdateDiscoveryProgress(fTotalSongsToLoad, true);
  UpdateSongLoadingProgress(true);

  for I := 0 to High(SongFiles) do
  begin
    LoadSongFromFile(SongFiles[I]);
    Inc(fSongsLoaded);
    UpdateSongLoadingProgress;
    PumpLoadingEvents;
  end;

  if fTotalSongsToLoad > 0 then
    UpdateSongLoadingProgress(true);
end;

procedure TSongs.int_LoadSongList;
begin
  try
    fProcessing := true;

    Log.LogStatus('Searching For Songs', 'SongList');

    LoadSongFiles;

    if assigned(CatSongs) then
      CatSongs.Refresh;

  finally
    Log.LogStatus('Search Complete', 'SongList');

    fParseSongDirectory := false;
    fProcessing         := false;
  end;
end;


// CatSongs and ScreenSong have to be rebuilt afterwards, see
// UGraphic.ReloadSongsIfRequested.
procedure TSongs.ReloadSongList;
var
  I: integer;
begin
  Log.LogStatus('Reloading songs', 'TSongs.ReloadSongList');

  // category buttons are only referenced by CatSongs (not by SongList)
  if Assigned(CatSongs) then
  begin
    for I := 0 to High(CatSongs.Song) do
      if Assigned(CatSongs.Song[I]) and CatSongs.Song[I].Main then
        CatSongs.Song[I].Free;
    SetLength(CatSongs.Song, 0);
  end;

  for I := 0 to SongList.Count - 1 do
    TSong(SongList[I]).Free;
  SongList.Clear;
  CurrentSong := nil;

  fProcessing := true;
  try
    LoadSongFiles;
    if Assigned(CatSongs) then
      CatSongs.Refresh;
  finally
    fProcessing := false;
  end;

  Log.LogStatus(Format('%d songs loaded', [SongList.Count]), 'TSongs.ReloadSongList');
end;

// texts that come with songs and are no song files: licence, readme, credits
function IsNoSong(const FileName: IPath): boolean;
var
  N: string;
begin
  N := LowerCase(FileName.ToUTF8);
  Result := (N = 'license.txt') or (N = 'licence.txt') or (N = 'readme.txt') or (N = 'credits.txt');
end;

procedure TSongs.FindFilesByExtension(const Dir: IPath; const Ext: IPath; Recursive: Boolean; var Files: TPathDynArray);
var
  DirList: TPathDynArray;
  DirIndex: Integer;
  Iter: IFileIterator;
  FileInfo: TFileInfo;
  FileName: IPath;
begin
  if Recursive then
    DirList := CollectDirectories(Dir, true, Self)
  else
  begin
    SetLength(DirList, 1);
    DirList[0] := Dir;
  end;

  for DirIndex := 0 to High(DirList) do
  begin
    Iter := FileSystem.FileFind(DirList[DirIndex].Append('*.txt'), 0);
    while Iter.HasNext do
    begin
      FileInfo := Iter.Next;
      FileName := FileInfo.Name;
      if ((FileInfo.Attr and faDirectory) = 0) and Ext.Equals(FileName.GetExtension(), true) and not IsNoSong(FileName) then
      begin
        Log.LogDebug('Found file ' + DirList[DirIndex].Append(FileName).ToWide, 'TSongs.FindFilesByExtension');
        SetLength(Files, Length(Files) + 1);
        Files[High(Files)] := DirList[DirIndex].Append(FileName);
        PumpLoadingEvents;
      end;
    end;
  end;
end;

function TSongs.CollectSongFiles: TPathDynArray;
var
  DirIndex, FileIndex, AppendIndex, AdditionalCount, ScanIndex: integer;
  DirList: TPathDynArray;
  AllDirs: TPathDynArray;
  DirFiles: TPathDynArray;
  Extension: IPath;
  DirPath: IPath;
begin
  SetLength(Result, 0);
  SetLength(AllDirs, 0);

  // -song: load only the given file instead of scanning the song folders
  if Params.Song.IsSet then
  begin
    SetLength(Result, 1);
    Result[0] := Params.Song;
    Exit;
  end;

  if SongPaths = nil then
    Exit;

  Extension := Path('.txt');
  fDiscoveringDirectories := true;
  UpdateDiscoveryProgress(0, true);

  for DirIndex := 0 to SongPaths.Count - 1 do
  begin
    DirPath := SongPaths[DirIndex] as IPath;
    Log.LogDebug('Searching directory ' + DirPath.ToWide + ' for txt files', 'TSongs.CollectSongFiles');
    DirList := CollectDirectories(DirPath, true, Self);
    AdditionalCount := Length(DirList);
    if AdditionalCount > 0 then
    begin
      AppendIndex := Length(AllDirs);
      SetLength(AllDirs, AppendIndex + AdditionalCount);
      for FileIndex := 0 to AdditionalCount - 1 do
        AllDirs[AppendIndex + FileIndex] := DirList[FileIndex];
    end;
  end;

  fDiscoveringDirectories := false;
  fDiscoveryDirCount := Length(AllDirs);
  fDiscoveryDirsScanned := 0;
  UpdateDiscoveryProgress(0, true);

  for ScanIndex := 0 to High(AllDirs) do
  begin
    SetLength(DirFiles, 0);
    FindFilesByExtension(AllDirs[ScanIndex], Extension, false, DirFiles);
    AdditionalCount := Length(DirFiles);
    if AdditionalCount > 0 then
    begin
      AppendIndex := Length(Result);
      SetLength(Result, AppendIndex + AdditionalCount);
      for FileIndex := 0 to AdditionalCount - 1 do
        Result[AppendIndex + FileIndex] := DirFiles[FileIndex];
    end;

    Inc(fDiscoveryDirsScanned);
    UpdateDiscoveryProgress(Length(Result));
    PumpLoadingEvents;
    SetLength(DirFiles, 0);
  end;
end;

function TSongs.LoadSongFromFile(const FilePath: IPath): TSong;
begin
  Result := TSong.Create(FilePath);

  if Result.Analyse(false, false, false, false, 0, Params.CheckSongs) then
    SongList.Add(Result)
  else
  begin
    Log.LogError('AnalyseFile failed for "' + FilePath.ToNative + '".');
    FreeAndNil(Result);
  end;
end;

procedure TSongs.UpdateDiscoveryProgress(SongsFound: integer; Force: boolean = false);
var
  Percent: integer;
  FilesNeeded: integer;
begin
  if not Assigned(ScreenLoading) then
    Exit;

  if fDiscoveringDirectories then
  begin
    FilesNeeded := 0;
    Percent := 0;
    while (Percent < 99) and (fDiscoveryDirCount >= FilesNeeded + 5 * (Percent + 1)) do
    begin
      Inc(Percent);
      Inc(FilesNeeded, 5 * Percent);
    end;
    ScreenLoading.SetDiscoveryProgress(Percent, 200, SongsFound);
  end
  else if fDiscoveryDirCount > 0 then
    ScreenLoading.SetDiscoveryProgress(fDiscoveryDirCount + fDiscoveryDirsScanned, fDiscoveryDirCount * 2, SongsFound)
  else
    ScreenLoading.SetDiscoveryProgress(0, 100, SongsFound);

  if Force then
    ScreenLoading.RefreshProgress(true);
end;

procedure TSongs.UpdateSongLoadingProgress(Force: boolean = false);
begin
  if not Assigned(ScreenLoading) then
    Exit;

  ScreenLoading.SetSongLoadingProgress(fSongsLoaded, fTotalSongsToLoad);
  if Force then
    ScreenLoading.RefreshProgress(true);
end;

(*
 * Comparison functions for sorting
 *)

function CompareByEdition(Song1, Song2: Pointer): integer;
begin
  Result := UTF8CompareText(TSong(Song1).Edition, TSong(Song2).Edition);
end;

function CompareByGenre(Song1, Song2: Pointer): integer;
begin
  Result := UTF8CompareText(TSong(Song1).Genre, TSong(Song2).Genre);
end;

function CompareByTitle(Song1, Song2: Pointer): integer;
begin
  Result := UTF8CompareText(TSong(Song1).Title, TSong(Song2).Title);
end;

function CompareByArtist(Song1, Song2: Pointer): integer;
begin
  Result := UTF8CompareText(TSong(Song1).Artist, TSong(Song2).Artist);
end;

function CompareByFolder(Song1, Song2: Pointer): integer;
begin
  Result := UTF8CompareText(TSong(Song1).Folder, TSong(Song2).Folder);
end;

function CompareByLanguage(Song1, Song2: Pointer): integer;
begin
  Result := UTF8CompareText(TSong(Song1).Language, TSong(Song2).Language);
end;

function CompareByYear(Song1, Song2: Pointer): integer;
begin
  if (TSong(Song1).Year > TSong(Song2).Year) then
    Result := 1
  else
    Result := 0;
end;

function CompareByYearReversed(Song1, Song2: Pointer): integer;
begin
  if (TSong(Song1).Year < TSong(Song2).Year) then
    Result := 1
  else
    Result := 0;
end;

procedure TSongs.Sort(Order: TSortingType);
var
  CompareFunc: TListSortCompare;
begin
  // FIXME: what is the difference between artist and artist2, etc.?
  case Order of
    sEdition: // by edition
      CompareFunc := CompareByEdition;
    sGenre: // by genre
      CompareFunc := CompareByGenre;
    sTitle: // by title
      CompareFunc := CompareByTitle;
    sArtist: // by artist
      CompareFunc := CompareByArtist;
    sFolder: // by folder
      CompareFunc := CompareByFolder;
    sArtist2: // by artist2
      CompareFunc := CompareByArtist;
    sLanguage: // by Language
      CompareFunc := CompareByLanguage;
    sYear: // by Year
      CompareFunc := CompareByYear;
    sYearReversed: //by year reversed
      CompareFunc := CompareByYearReversed;
    sDecade: // by Decade
      CompareFunc := CompareByYear;
    else
      Log.LogCritical('Unsupported comparison', 'TSongs.Sort');
      Exit; // suppress warning
  end; // case

  // Note: Do not use TList.Sort() as it uses QuickSort which is instable.
  // For example, if a list is sorted by title first and
  // by artist afterwards, the songs of an artist will not be sorted by title anymore.
  // The stable MergeSort guarantees to maintain this order. 
  MergeSort(SongList, CompareFunc);
end;

procedure TCatSongs.SortSongs();
begin
  case TSortingType(Ini.Sorting) of
    sEdition: begin
        Songs.Sort(sTitle);
        Songs.Sort(sArtist);
        Songs.Sort(sEdition);
      end;
    sGenre: begin
        Songs.Sort(sTitle);
        Songs.Sort(sArtist);
        Songs.Sort(sGenre);
      end;
    sLanguage: begin
        Songs.Sort(sTitle);
        Songs.Sort(sArtist);
        Songs.Sort(sLanguage);
      end;
    sFolder: begin
        Songs.Sort(sTitle);
        Songs.Sort(sArtist);
        Songs.Sort(sFolder);
      end;
    sTitle: begin
        Songs.Sort(sTitle);
      end;
    sArtist: begin
        Songs.Sort(sTitle);
        Songs.Sort(sArtist);
      end;
    sArtist2: begin
        Songs.Sort(sTitle);
        Songs.Sort(sArtist2);
      end;
    sYear: begin
        Songs.Sort(sTitle);
        Songs.Sort(sArtist);
        Songs.Sort(sYear);
      end;
    sYearReversed: begin
        Songs.Sort(sTitle);
        Songs.Sort(sArtist);
        Songs.Sort(sYearReversed);
    end;
    sDecade: begin
        Songs.Sort(sTitle);
        Songs.Sort(sArtist);
        Songs.Sort(sYear);
      end;
  end; // case
end;

procedure TCatSongs.Refresh;
var
  I: integer;
begin
  SortSongs;
  SetLength(Song, Songs.SongList.Count);
  for I := 0 to High(Song) do
    Song[I] := TSong(Songs.SongList[I]);
end;

end.

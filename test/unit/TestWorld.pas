// Part of an unofficial fork of UltraStar Deluxe, written in December 2026 by
// Claude (Anthropic's AI) under the direction of the fork's owner, see docs/CHANGES.md.
// GPL-2.0-or-later, WITHOUT ANY WARRANTY, see LICENSE.

unit TestWorld;

// The parts of the game that work without a window: language, settings,
// scores, players, songs. Everything is in build/unit-tests/world, nothing
// of the user is read or written.

{$MODE Delphi}
{$CODEPAGE UTF8}

interface

uses
  UPath,
  USong;

const
  // one line with every kind of note, a second one with normal notes
  ALL_KINDS =
    ': 0 4 0 La'#10 +
    '* 4 4 2  gold'#10 +
    'F 8 4 4  free'#10 +
    'R 12 4 0  rap'#10 +
    'G 16 4 0  star'#10 +
    '- 22'#10 +
    ': 24 4 12 High'#10 +
    ': 28 4 5  low'#10 +
    'E'#10;

// an empty folder for a test
function Fresh(const Name: string): string;
procedure WriteText(const FileName, Text: string);
function ReadText(const FileName: string): string;

// opens settings from this text, the file is config.ini in a fresh folder
procedure OpenSettings(const Text: string);
function SettingsFile: string;

// a new, empty score file with no players
procedure OpenScores;
procedure CloseScores;
function ScoreFile: string;

// writes a song and reads it as the game does, nil = the game refuses it
function MakeSong(const Title, Header, Notes: string): TSong;

implementation

uses
  Classes,
  SysUtils,
  UCommandLine,
  UDataBase,
  UIni,
  ULanguage,
  ULog,
  UPathUtils,
  UProfiles,
  USongs;

const
  ROOT = 'build/unit-tests/world/';

var
  Folder: string;
  Count: integer = 0;

function Fresh(const Name: string): string;
begin
  Inc(Count);
  Result := Folder + Format('%.3d-%s', [Count, Name]) + PathDelim;
  if not ForceDirectories(Result) then
    raise Exception.Create('cannot make ' + Result);
end;

procedure WriteText(const FileName, Text: string);
var
  F: TFileStream;
begin
  F := TFileStream.Create(FileName, fmCreate);
  try
    if Text <> '' then
      F.WriteBuffer(Text[1], Length(Text));
  finally
    F.Free;
  end;
end;

function ReadText(const FileName: string): string;
var
  F: TFileStream;
begin
  F := TFileStream.Create(FileName, fmOpenRead or fmShareDenyNone);
  try
    SetLength(Result, F.Size);
    if Result <> '' then
      F.ReadBuffer(Result[1], Length(Result));
  finally
    F.Free;
  end;
end;

procedure OpenSettings(const Text: string);
var
  Name: string;
begin
  Name := Fresh('settings') + 'config.ini';
  WriteText(Name, Text);
  SongPaths := TInterfaceList.Create;
  Params.ConfigFile := Path(Name);
  FreeAndNil(Ini);
  Ini := TIni.Create;
  Ini.Load;
end;

function SettingsFile: string;
begin
  Result := Ini.Filename.ToNative;
end;

procedure CloseScores;
begin
  FreeAndNil(Profiles);
  FillChar(Singers, SizeOf(Singers), 0);
  FreeAndNil(DataBase);
end;

procedure OpenScores;
begin
  CloseScores;
  DataBase := TDataBaseSystem.Create;
  DataBase.Init(Path(Fresh('scores') + 'Ultrastar.db'));
  Profiles := TProfiles.Create;
end;

function ScoreFile: string;
begin
  Result := DataBase.Filename.ToNative;
end;

function MakeSong(const Title, Header, Notes: string): TSong;
var
  Dir, Name: string;
begin
  Dir := Fresh('song');
  // the game wants an audio file to be there, it is not opened
  WriteText(Dir + 'song.mp3', 'x');
  Name := Dir + 'song.txt';
  WriteText(Name, '#TITLE:' + Title + #10 + Header + Notes);
  Result := TSong.Create(Path(Name));
  if not Result.Analyse(false, false, false, false, 0, true) then
    FreeAndNil(Result);
end;

procedure Clean(const Dir: string);
var
  F: TSearchRec;
begin
  if FindFirst(Dir + '*', faAnyFile, F) = 0 then
  repeat
    if (F.Name = '.') or (F.Name = '..') then
      Continue;
    if F.Attr and faDirectory <> 0 then
    begin
      Clean(Dir + F.Name + PathDelim);
      RemoveDir(Dir + F.Name);
    end
    else
      DeleteFile(Dir + F.Name);
  until FindNext(F) <> 0;
  FindClose(F);
end;

initialization
  // as the game does it at the start
  SetMultiByteConversionCodePage(CP_UTF8);
  SetMultiByteFileSystemCodePage(CP_UTF8);
  SetMultiByteRTLFileSystemCodePage(CP_UTF8);
  DefaultFormatSettings.ThousandSeparator := ',';
  DefaultFormatSettings.DecimalSeparator := '.';
  Folder := ExpandFileName(ROOT);
  ForceDirectories(Folder);
  Clean(Folder);
  Params := TCMDParams.Create;
  LanguagesPath := Path(ExpandFileName('game/languages')).AppendPathDelim;
  Language := TLanguage.Create;
  CatSongs := TCatSongs.Create;
  OpenSettings('[Game]'#10'Language=English'#10);

end.

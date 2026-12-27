// Part of an unofficial fork of UltraStar Deluxe, written in December 2026 by
// Claude (Anthropic's AI) under the direction of the fork's owner, see docs/CHANGES.md.
// GPL-2.0-or-later, WITHOUT ANY WARRANTY, see LICENSE.

unit TestData;

// What must never get lost: scores, players, playlists and settings. And the texts.

{$MODE Delphi}
{$CODEPAGE UTF8}

interface

uses
  fpcunit,
  testregistry,
  Classes,
  Math,
  SysUtils;

type
  TScoresTest = class(TTestCase)
    protected
      procedure TearDown; override;
    published
      procedure OldScoresGetPlayers;
      procedure VeryOldFile;
      procedure OpeningTwiceChangesNothing;
      procedure NewScoreIsThere;
      procedure OneEntryPerPlayer;
      procedure MergingKeepsTheScores;
      procedure HidingKeepsTheScores;
      procedure NamesWithOddLetters;
      procedure PartyPointsAreKeptApart;
      procedure LettersTellPlayersApart;
      procedure DamagedFileIsKeptAndReplaced;
      procedure DamageInTheMiddle;
      procedure BusyFileStopsNothing;
      procedure FileThatCannotBeOpened;
  end;

  TSettingsTest = class(TTestCase)
    published
      procedure DefaultsWithoutAFile;
      procedure OldFileIsUnderstood;
      procedure NonsenseBecomesSomethingUsable;
      procedure WhatIsSavedComesBack;
      procedure SavingKeepsForeignLines;
      procedure Sensitivity;
      procedure MicrophoneThatIsNotPluggedInKeepsItsPlace;
      procedure SongFolders;
      procedure FolderAroundOtherFolders;
      procedure CommandLineIsOnlyForOnce;
  end;

  TPlaylistTest = class(TTestCase)
    protected
      procedure SetUp; override;
      procedure TearDown; override;
    published
      procedure ReadsAndWrites;
      procedure ArtistsWithOddLetters;
      procedure HandWrittenLists;
      procedure MissingSongsKeepTheirLine;
      procedure WholeLibraryMissing;
      procedure ReturningSongKeepsItsPlace;
      procedure TwoWithTheSameName;
      procedure Deleting;
      procedure NamesThatAreNoFileNames;
      procedure ReloadingKeepsTheSongs;
      procedure FolderThatCannotBeWritten;
  end;

  TLanguageTest = class(TTestCase)
    private
      function Keys(const Name: string): TStringList;
    published
      procedure BothLanguagesHaveTheSameTexts;
      procedure PlaceholdersMatch;
      procedure EveryTextOfTheProgramExists;
      procedure NoTextIsUnused;
  end;

implementation

uses
  SQLiteTable3,
  TestWorld,
  UDataBase,
  UIni,
  UPath,
  UPathUtils,
  UPlaylist,
  UPartyScores,
  UProfiles,
  UUIScreen,
  USong,
  USongs;

// ---------------------------------------------------------------- scores

procedure TScoresTest.TearDown;
begin
  CloseScores;
end;

// another program writes into the score file while the results are shown
procedure TScoresTest.BusyFileStopsNothing;
var
  Other: TSQLiteDatabase;
  S: TSong;
  P: TProfile;
begin
  OpenScores;
  S := MakeSong('Busy', '#ARTIST:Somebody'#10'#MP3:song.mp3'#10'#BPM:120'#10'#GAP:0'#10, ': 0 4 0 la'#10'E'#10);
  P := TProfile.Create;
  P.Name := 'Anna';
  Profiles.Add(P);
  AssertTrue(Profiles.AddScore(S, 1, 1, 1, P, 'Anna', 5000) > 0);
  DataBase.DB.SetTimeout(100);
  Other := TSQLiteDatabase.Create(ScoreFile);
  try
    Other.ExecSQL('BEGIN EXCLUSIVE');
    AssertEquals(0, Length(Profiles.ScoresOf(S, false)));
    AssertEquals(0, Length(Profiles.BestSongs(P, 3)));
    AssertEquals(-1, Profiles.UsualScore(P));
    AssertTrue(Profiles.StatOf(S) = nil);
    Other.ExecSQL('ROLLBACK');
  finally
    Other.Free;
  end;
  Profiles.ForgetStats;
  AssertEquals('all there again', 1, Length(Profiles.ScoresOf(S, false)));
  AssertTrue(Profiles.StatOf(S) <> nil);
end;

// the message was freed although it belongs to SQLite, that ended the game without a word
procedure TScoresTest.FileThatCannotBeOpened;
var
  DB: TSQLiteDatabase;
begin
  DB := nil;
  try
    DB := TSQLiteDatabase.Create(GetTempDir); // a folder
    Fail('opened a folder');
  except
    on E: ESQLiteException do
      AssertTrue(E.Message, Pos('Failed to open', E.Message) > 0);
  end;
  DB.Free;
end;

function Count(const What: string): integer;
begin
  Result := DataBase.DB.GetTableValue('SELECT COUNT(*) FROM ' + What);
end;

procedure Open(const FileName: string);
begin
  CloseScores;
  DataBase := TDataBaseSystem.Create;
  DataBase.Init(Path(FileName));
  Profiles := TProfiles.Create;
end;

// as version 1.3 of the game writes it
procedure WriteOld(const FileName: string);
var
  D: TSQLiteDatabase;
  I: integer;
begin
  D := TSQLiteDatabase.Create(FileName);
  try
    D.ExecSQL('CREATE TABLE [us_statistics_info] ([ResetTime] INTEGER);');
    D.ExecSQL('INSERT INTO [us_statistics_info] VALUES (1000);');
    D.ExecSQL('CREATE TABLE [us_scores] ([SongID] INTEGER NOT NULL, [Difficulty] INTEGER NOT NULL, [Player] TEXT NOT NULL, [Score] INTEGER NOT NULL, [Date] INTEGER NULL);');
    D.ExecSQL('CREATE TABLE [us_songs] ([ID] INTEGER PRIMARY KEY, [Artist] TEXT NOT NULL, [Title] TEXT NOT NULL, [TimesPlayed] INTEGER NOT NULL, [Rating] INTEGER NULL, [VideoRatioAspect] INTEGER NULL);');
    D.ExecSQL('INSERT INTO [us_songs] VALUES (1, ''First Band'', ''Early Song'', 7, NULL, NULL);');
    D.ExecSQL('INSERT INTO [us_songs] VALUES (2, ''Second Band'', ''Later Song'', 3, NULL, NULL);');
    for I := 1 to 5 do
      D.ExecSQL('INSERT INTO [us_scores] VALUES (1, 1, ''Anna'', ?, ?);', [I * 1000, 1600000000 + I]);
    D.ExecSQL('INSERT INTO [us_scores] VALUES (2, 0, ''anna '', 6500, 1600000100);');
    D.ExecSQL('INSERT INTO [us_scores] VALUES (2, 2, ''Bert'', 9100, NULL);');
    D.ExecSQL('INSERT INTO [us_scores] VALUES (2, 2, ''Player1'', 4200, 1600000200);');
    D.ExecSQL('PRAGMA user_version = 1;');
  finally
    D.Free;
  end;
end;

procedure TScoresTest.OldScoresGetPlayers;
var
  Name: string;
  S: TSong;
  List: TSongScores;
begin
  Name := Fresh('old') + 'Ultrastar.db';
  WriteOld(Name);
  Open(Name);
  AssertEquals('no score is lost', 8, Count('us_scores'));
  AssertEquals('sum of the points', 1000 + 2000 + 3000 + 4000 + 5000 + 6500 + 9100 + 4200, integer(DataBase.DB.GetTableValue('SELECT SUM([Score]) FROM us_scores')));
  AssertEquals('Anna and anna are one, Player1 is nobody', 2, Profiles.Count);
  AssertEquals(6, Profiles.Find('ANNA').Songs);
  AssertEquals(1, Profiles.Find('Bert').Songs);
  AssertTrue(Profiles.Find('Player1') = nil);
  AssertTrue('a copy of the old file is kept', FileExists(Name + '.before-profiles'));

  S := TSong.Create;
  S.Artist := 'Second Band';
  S.Title := 'Later Song';
  List := Profiles.ScoresOf(S, false);
  AssertEquals(3, Length(List));
  AssertEquals(9100, List[0].Score);
  AssertEquals('Bert', List[0].Name);
  AssertEquals('the guest is in the list', 'Player1', List[2].Name);
  AssertEquals(3, Profiles.StatOf(S).Times);
  AssertEquals(9100, Profiles.StatOf(S).Best);
  S.Free;
end;

procedure TScoresTest.VeryOldFile;
var
  Name: string;
  D: TSQLiteDatabase;
begin
  Name := Fresh('101') + 'Ultrastar.db';
  D := TSQLiteDatabase.Create(Name);
  D.ExecSQL('CREATE TABLE [US_Scores] ([SongID] INT(11) NOT NULL, [Difficulty] INT(1) NOT NULL, [Player] VARCHAR(150) NOT NULL, [Score] INT(5) NOT NULL);');
  D.ExecSQL('CREATE TABLE [US_Songs] ([ID] INTEGER PRIMARY KEY, [Artist] VARCHAR(255) NOT NULL, [Title] VARCHAR(255) NOT NULL, [TimesPlayed] int(5) NOT NULL);');
  D.ExecSQL('INSERT INTO [US_Songs] VALUES (1, ''Queen'', ''Innuendo'', 2);');
  D.ExecSQL('INSERT INTO [US_Scores] VALUES (1, 1, ''Carl'', 5100);');
  D.ExecSQL('INSERT INTO [US_Scores] VALUES (1, 2, ''Dora'', 6100);');
  D.Free;
  Open(Name);
  AssertEquals(2, Count('us_scores'));
  AssertEquals(2, Profiles.Count);
  AssertTrue(Assigned(Profiles.Find('Carl')));
end;

procedure TScoresTest.OpeningTwiceChangesNothing;
var
  Name, Before: string;

  function All: string;
  var
    T: TSQLiteUniTable;
    I: integer;
  begin
    Result := '';
    T := DataBase.DB.GetUniTable('SELECT [SongID], [Player], [Score], [ProfileID] FROM us_scores ORDER BY [rowid]');
    while not T.EOF do
    begin
      for I := 0 to 3 do
        Result := Result + T.Fields[I] + '|';
      T.Next;
    end;
    T.Free;
  end;

begin
  Name := Fresh('twice') + 'Ultrastar.db';
  WriteOld(Name);
  Open(Name);
  Before := All;
  Open(Name);
  AssertEquals(Before, All);
  AssertEquals(2, Profiles.Count);
end;

function AddPlayer(const Name: UTF8String): TProfile;
begin
  Result := TProfile.Create;
  Result.Name := Name;
  Result.Color := Profiles.FreeColor;
  Profiles.Add(Result);
end;

function TheSong(const Artist, Title: UTF8String): TSong;
begin
  Result := TSong.Create;
  Result.Artist := Artist;
  Result.Title := Title;
end;

procedure TScoresTest.NewScoreIsThere;
var
  P: TProfile;
  S: TSong;
  List: TSongScores;
  Name: string;
begin
  OpenScores;
  P := AddPlayer('Eva');
  S := TheSong('A', 'B');
  AssertTrue(Profiles.AddScore(S, 1, 1, 1, P, 'Eva', 7777) > 0);
  Name := ScoreFile;
  Open(Name); // as after the next start
  List := Profiles.ScoresOf(S, false);
  AssertEquals(1, Length(List));
  AssertEquals(7777, List[0].Score);
  AssertTrue('belongs to Eva', List[0].Profile = Profiles.Find('Eva'));
  AssertEquals(1, Profiles.Find('Eva').Songs);
  S.Free;
end;

procedure TScoresTest.OneEntryPerPlayer;
var
  A, B: TProfile;
  S: TSong;
  List: TSongScores;
begin
  OpenScores;
  A := AddPlayer('A');
  B := AddPlayer('B');
  S := TheSong('A', 'B');
  Profiles.AddScore(S, 1, 1, 1, A, 'A', 3000);
  Profiles.AddScore(S, 1, 1, 1, A, 'A', 8000);
  Profiles.AddScore(S, 1, 1, 1, B, 'B', 5000);
  AssertEquals(3, Length(Profiles.ScoresOf(S, false)));
  List := Profiles.ScoresOf(S, true);
  AssertEquals(2, Length(List));
  AssertEquals(8000, List[0].Score);
  AssertEquals(5000, List[1].Score);
  S.Free;
end;

procedure TScoresTest.MergingKeepsTheScores;
var
  A, B: TProfile;
  S: TSong;
begin
  OpenScores;
  A := AddPlayer('Lisa');
  B := AddPlayer('Lissa');
  S := TheSong('A', 'B');
  Profiles.AddScore(S, 1, 1, 1, A, 'Lisa', 3000);
  Profiles.AddScore(S, 1, 1, 1, B, 'Lissa', 4000);
  Profiles.Merge(B, A);
  AssertEquals(1, Profiles.Count);
  AssertEquals(2, A.Songs);
  AssertEquals(2, Count('us_scores'));
  AssertEquals(1, Length(Profiles.ScoresOf(S, true)));
  S.Free;
end;

procedure TScoresTest.HidingKeepsTheScores;
var
  S: TSong;
begin
  OpenScores;
  S := TheSong('A', 'B');
  Profiles.AddScore(S, 1, 1, 1, AddPlayer('Gone'), 'Gone', 3000);
  Profiles.Hide(Profiles.Find('Gone'));
  AssertEquals(0, Profiles.Count);
  AssertEquals(1, Count('us_scores'));
  AssertEquals(1, Profiles.HiddenCount);
  AssertEquals(1, Profiles.ShowHidden);
  AssertTrue(Assigned(Profiles.Find('Gone')));
  AssertEquals(1, Profiles.Find('Gone').Songs);
  S.Free;
end;

procedure TScoresTest.DamagedFileIsKeptAndReplaced;
var
  Dir: string;
  F: TSearchRec;
begin
  CloseScores;
  Dir := Fresh('scores');
  WriteText(Dir + 'Ultrastar.db', StringOfChar('x', 5000));
  Open(Dir + 'Ultrastar.db');
  AssertEquals('starts again with an empty one', 0, Count('us_scores'));
  AssertTrue('and says so', DataBase.Damaged <> '');
  AssertEquals('the old one is still there', 0, FindFirst(Dir + '*.damaged', faAnyFile, F));
  FindClose(F);
end;

procedure TScoresTest.DamageInTheMiddle;
var
  Name, Text: string;
  I: integer;
begin
  OpenScores;
  for I := 1 to 200 do
    AddPlayer('Somebody number ' + IntToStr(I));
  Name := ScoreFile;
  CloseScores;
  // the first page stays, so it still looks like a fine file
  Text := ReadText(Name);
  AssertTrue('more than one page', Length(Text) > 8192);
  for I := 4097 to Length(Text) do
    Text[I] := 'x';
  WriteText(Name, Text);
  Open(Name);
  AssertEquals(0, Count('us_scores'));
  AssertTrue(DataBase.Damaged <> '');
  AssertTrue('kept', FileExists(DataBase.Damaged));
end;

procedure TScoresTest.LettersTellPlayersApart;
const
  NAMES: array[0..5] of UTF8String = ('Fiona', 'klara', 'Kenny', 'klüngel', 'Jo', 'Jon');
var
  I: integer;
  Name: string;
begin
  OpenScores;
  for I := 0 to High(NAMES) do
    AddPlayer(NAMES[I]);
  Name := ScoreFile;
  Open(Name);
  AssertEquals('F', FaceName('Fiona'));
  AssertEquals('Ka', FaceName('klara'));
  AssertEquals('Ke', FaceName(' Kenny '));
  AssertEquals('Kü', FaceName('klüngel'));
  AssertEquals('Jn', FaceName('Jon'));
  AssertEquals('one name begins like the other', 'Jo', FaceName('Jo'));
  AssertEquals('?', FaceName(' '));
end;

// Points of party rounds go to a table of their own and change nothing of the high scores.
procedure TScoresTest.PartyPointsAreKeptApart;
var
  Name: string;
  S: TPartyScore;
  Before: integer;
begin
  CloseScores;
  AddPartyScore(Default(TPartyScore)); // without a score file nothing happens, and nothing fails

  Name := Fresh('party') + 'Ultrastar.db';
  WriteOld(Name);
  Open(Name);
  Before := Count('us_scores');
  AssertFalse(DataBase.DB.TableExists(PARTY_TABLE));
  S := Default(TPartyScore);
  S.Party := 1797900000;
  S.Round := 3;
  S.Kind := 'team';
  S.Twist := 'backup';
  S.Name := 'Anna';
  S.ProfileID := -1;
  S.Points := 7200;
  S.Target := 14000;
  S.Made := 1;
  S.Lines := '8,7,3';
  AddPartyScore(S);
  AddPartyScore(S);
  AssertTrue('the file was copied first', FileExists(Name + '.before-party-scores'));
  AssertEquals(2, Count(PARTY_TABLE));
  AssertEquals('8,7,3', string(DataBase.DB.GetTableString('SELECT [Lines] FROM [' + PARTY_TABLE + '] LIMIT 1')));
  AssertEquals('high scores stay as they were', Before, Count('us_scores'));
  AssertEquals('nobody usually gets more or less', 2, Profiles.Count);

  // opened again, the table is there and the copy is not made twice
  DeleteFile(Name + '.before-party-scores');
  Open(Name);
  AddPartyScore(S);
  AssertEquals(3, Count(PARTY_TABLE));
  AssertFalse(FileExists(Name + '.before-party-scores'));
end;

procedure TScoresTest.NamesWithOddLetters;
const
  NAMES: array[0..3] of UTF8String = ('Jürgen ß', 'O''Neill', '"; DROP TABLE us_scores; --', '日本');
var
  I: integer;
  Name: string;
begin
  OpenScores;
  for I := 0 to High(NAMES) do
    AddPlayer(NAMES[I]);
  Name := ScoreFile;
  Open(Name);
  for I := 0 to High(NAMES) do
    AssertTrue(NAMES[I], Assigned(Profiles.Find(NAMES[I])));
  AssertEquals(0, Count('us_scores'));
end;

// ---------------------------------------------------------------- settings

procedure TSettingsTest.DefaultsWithoutAFile;
begin
  OpenSettings('');
  AssertTrue('full screen', Ini.FullScreen);
  AssertEquals(100, Ini.AudioVolume);
  AssertEquals(0.1, Ini.MicThreshold, 0.0001);
  AssertEquals(0, Ini.AVDelay);
  AssertEquals(60, Ini.MaxFramerate);
  AssertFalse(Ini.Calm);
end;

procedure TSettingsTest.OldFileIsUnderstood;
begin
  OpenSettings(
    '[Game]'#10'Language=German'#10'AVDelay=100'#10'MicDelay=80'#10 +
    '[Graphics]'#10'FullScreen=Borderless'#10'Resolution=1280x720'#10 +
    '[Sound]'#10'AudioVolume=90'#10'SfxVolume=60'#10 +
    '[Advanced]'#10'EffectSing=Off'#10 +
    '[Record]'#10'Threshold=20%'#10'MicBoost=+6dB'#10);
  AssertEquals('German', ILanguage[Ini.Language]);
  AssertEquals(100, Ini.AVDelay);
  AssertEquals(80, Ini.MicDelay);
  AssertTrue(Ini.FullScreen);
  AssertEquals(1280, Ini.WindowW);
  AssertEquals(90, Ini.AudioVolume);
  AssertEquals(60, Ini.SfxVolume);
  AssertTrue('effects off is calm now', Ini.Calm);
  AssertEquals('the boost is in the threshold', 0.1, Ini.MicThreshold, 0.0001);
end;

procedure TSettingsTest.NonsenseBecomesSomethingUsable;
begin
  OpenSettings(
    '[Game]'#10'Language=Klingon'#10'AVDelay=999999'#10'MicDelay=-5'#10'Players=many'#10 +
    '[Graphics]'#10'Resolution=big'#10'MaxFramerate=0'#10'Display=77'#10 +
    '[Sound]'#10'AudioVolume=1000'#10'SfxVolume=-3'#10 +
    '[Record]'#10'Threshold=loud'#10 +
    '[Party]'#10'Length=9'#10 +
    'a line without a section ='#10'====='#10);
  AssertEquals('English', ILanguage[Ini.Language]);
  AssertTrue(Ini.AVDelay <= 2000);
  AssertEquals(0, Ini.MicDelay);
  AssertEquals(1280, Ini.WindowW);
  AssertTrue(Ini.MaxFramerate >= 10);
  AssertEquals(0, Ini.Display);
  AssertEquals(100, Ini.AudioVolume);
  AssertEquals(0, Ini.SfxVolume);
  AssertEquals(0.1, Ini.MicThreshold, 0.0001);
  AssertEquals(2, Ini.PartyLength);
end;

procedure Reopen;
var
  Text: string;
begin
  Text := ReadText(SettingsFile);
  OpenSettings(Text);
end;

procedure TSettingsTest.WhatIsSavedComesBack;
var
  I: integer;
begin
  OpenSettings('');
  Ini.AVDelay := -35;
  Ini.MicDelay := 115;
  Ini.AudioVolume := 45;
  Ini.SfxVolume := 15;
  Ini.Calm := true;
  Ini.FullScreen := false;
  for I := 0 to High(ILanguage) do
    if ILanguage[I] = 'German' then
      Ini.Language := I;
  Ini.Save;
  Reopen;
  AssertEquals(-35, Ini.AVDelay);
  AssertEquals(115, Ini.MicDelay);
  AssertEquals(45, Ini.AudioVolume);
  AssertEquals(15, Ini.SfxVolume);
  AssertTrue(Ini.Calm);
  AssertFalse(Ini.FullScreen);
  AssertEquals('German', ILanguage[Ini.Language]);
end;

procedure TSettingsTest.SavingKeepsForeignLines;
var
  Text: string;
begin
  OpenSettings('[Game]'#10'Tabs=Off'#10'[Jukebox]'#10'Old=1'#10'[KeyBindings]'#10'Mine=5'#10);
  Ini.Save;
  Text := ReadText(SettingsFile);
  AssertTrue('a setting of the old game', Pos('Tabs=Off', Text) > 0);
  AssertTrue('a section of the old game', Pos('Old=1', Text) > 0);
  AssertTrue(Pos('Mine=5', Text) > 0);
end;

procedure TSettingsTest.Sensitivity;
var
  I, Before: integer;
begin
  OpenSettings('');
  Before := -1;
  for I := 1 to 9 do
  begin
    Ini.SetSensitivity(I);
    if Ini.GetSensitivity = Before then
      Break; // the last step
    Before := Ini.GetSensitivity;
    AssertEquals('the step that was set', I, Before);
    Ini.Save;
    Reopen;
    AssertEquals('and after a start', I, Ini.GetSensitivity);
  end;
  AssertTrue('a few steps', Before >= 3);
end;

procedure TSettingsTest.MicrophoneThatIsNotPluggedInKeepsItsPlace;
const
  MICS = '[Record]'#10'DeviceName[1]=USB Mic A'#10'Input[1]=0'#10'Latency[1]=-1'#10'Channel1[1]=1'#10 +
    'DeviceName[2]=USB Mic B'#10'Latency[2]=20'#10'Channel1[2]=2'#10'Channel2[2]=3'#10;
begin
  OpenSettings(MICS);
  AssertEquals(2, Length(Ini.InputDeviceConfig));
  Ini.Save;
  Reopen;
  AssertEquals(2, Length(Ini.InputDeviceConfig));
  AssertEquals('USB Mic A', Ini.InputDeviceConfig[0].Name);
  AssertEquals(1, Ini.InputDeviceConfig[0].ChannelToPlayerMap[0]);
  AssertEquals('USB Mic B', Ini.InputDeviceConfig[1].Name);
  AssertEquals(20, Ini.InputDeviceConfig[1].Latency);
  AssertEquals(2, Ini.InputDeviceConfig[1].ChannelToPlayerMap[0]);
  AssertEquals(3, Ini.InputDeviceConfig[1].ChannelToPlayerMap[1]);
end;

procedure TSettingsTest.SongFolders;
var
  A, B: string;
begin
  A := Fresh('songs-a');
  B := Fresh('songs b äöü');
  OpenSettings('[Directories]'#10'SongDir1=' + A + #10);
  AssertEquals(1, SongPaths.Count);
  AssertTrue('a new one', Ini.AddSongFolder(Path(B)));
  AssertFalse('not twice', Ini.AddSongFolder(Path(B)));
  AssertEquals(2, SongPaths.Count);
  Reopen;
  AssertEquals('after a start', 2, SongPaths.Count);
  AssertTrue(Ini.OwnSongFolder(1));
  AssertTrue(Ini.RemoveSongFolder(1));
  AssertEquals(1, SongPaths.Count);
  Reopen;
  AssertEquals('is gone', 1, SongPaths.Count);
  AssertTrue('the folder itself stays', DirectoryExists(B));
end;

procedure TSettingsTest.FolderAroundOtherFolders;
var
  All, A, B: string;
begin
  All := Fresh('all');
  A := All + 'a';
  B := All + 'b';
  ForceDirectories(A);
  ForceDirectories(B);
  OpenSettings('[Directories]'#10'SongDir1=' + A + #10'SongDir2=' + B + #10);
  AssertEquals(2, SongPaths.Count);
  AssertTrue(Ini.AddSongFolder(Path(All)));
  AssertEquals('both are inside, no song twice', 1, SongPaths.Count);
  AssertFalse('is there already', Ini.AddSongFolder(Path(A)));
  AssertTrue(Ini.RemoveSongFolder(0));
  AssertEquals('both are back', 2, SongPaths.Count);
end;

procedure TSettingsTest.CommandLineIsOnlyForOnce;
begin
  OpenSettings('[Graphics]'#10'FullScreen=Borderless'#10'Resolution=1280x720'#10);
  Ini.ScreenOnce := true;
  Ini.FullScreen := false;
  Ini.WindowResized(1000, 700);
  Ini.SaveWindow;
  Ini.Save;
  Reopen;
  AssertTrue(Ini.FullScreen);
  AssertEquals('the size of the window is kept', 1000, Ini.WindowW);
end;

// ---------------------------------------------------------------- playlists

procedure TPlaylistTest.SetUp;
var
  I: integer;
begin
  PlaylistPath := Path(Fresh('playlists'));
  SetLength(CatSongs.Song, 3);
  for I := 0 to 2 do
    CatSongs.Song[I] := TheSong('Artist ' + IntToStr(I), 'Title: ' + IntToStr(I));
end;

procedure TPlaylistTest.TearDown;
var
  I: integer;
begin
  for I := 0 to High(CatSongs.Song) do
    CatSongs.Song[I].Free;
  SetLength(CatSongs.Song, 0);
end;

procedure TPlaylistTest.ReadsAndWrites;
var
  M: TPlayListManager;
  N: integer;
begin
  M := TPlayListManager.Create;
  AssertEquals(0, Length(M.Playlists));
  N := M.AddPlaylist('Für heute');
  M.AddItem(2, N);
  M.AddItem(0, N);
  M.Free;
  M := TPlayListManager.Create;
  AssertEquals(1, Length(M.Playlists));
  AssertEquals('Für heute', M.Playlists[0].Name);
  AssertEquals(2, Length(M.Playlists[0].Items));
  AssertEquals('a colon in the title', 2, M.Playlists[0].Items[0].SongID);
  AssertEquals(0, M.Playlists[0].Items[1].SongID);
  M.Free;
end;

// a colon or a # in the artist: the song was gone from the list after the next start
procedure TPlaylistTest.ArtistsWithOddLetters;
var
  M: TPlayListManager;
  N: integer;
begin
  CatSongs.Song[0].Artist := 'Mark 3:16';
  CatSongs.Song[1].Artist := '#Hashtag';
  M := TPlayListManager.Create;
  N := M.AddPlaylist('Odd');
  M.AddItem(0, N);
  M.AddItem(1, N);
  M.Free;
  M := TPlayListManager.Create;
  AssertEquals(2, Length(M.Playlists[0].Items));
  AssertEquals('colon', 0, M.Playlists[0].Items[0].SongID);
  AssertEquals('hash', 1, M.Playlists[0].Items[1].SongID);
  M.Free;
end;

// written by hand or by the original: "Artist: Title", maybe without a #Songs line
procedure TPlaylistTest.HandWrittenLists;
var
  M: TPlayListManager;
begin
  WriteText(PlaylistPath.ToNative + 'a.upl', '#Name: A'#10'#Songs:'#10'Artist 1:Title: 1'#10'Artist 2 : Title: 2'#10);
  WriteText(PlaylistPath.ToNative + 'b.upl', '#Name: B'#10'Artist 0 : Title: 0'#10'Artist 2:Title: 2'#10);
  M := TPlayListManager.Create;
  try
    AssertEquals(2, Length(M.Playlists));
    AssertEquals(2, Length(M.Playlists[0].Items));
    AssertEquals(1, M.Playlists[0].Items[0].SongID);
    AssertEquals(2, M.Playlists[0].Items[1].SongID);
    AssertEquals(2, Length(M.Playlists[1].Items));
    AssertEquals(0, M.Playlists[1].Items[0].SongID);
    AssertEquals(2, M.Playlists[1].Items[1].SongID);
  finally
    M.Free;
  end;
end;

procedure TPlaylistTest.MissingSongsKeepTheirLine;
var
  M: TPlayListManager;
begin
  WriteText(PlaylistPath.ToNative + 'x.upl', '#Name: X'#10'#Songs:'#10'Artist 1 : Title: 1'#10'Nobody : Nothing'#10);
  M := TPlayListManager.Create;
  AssertEquals(2, Length(M.Playlists[0].Items));
  AssertEquals(-1, M.Playlists[0].Items[1].SongID);
  M.AddItem(0, 0); // saves the list
  M.Free;
  AssertTrue(Pos('Nobody : Nothing', ReadText(PlaylistPath.ToNative + 'x.upl')) > 0);
end;

// the drive with the songs is not there (tests found by UltraStar CE, pull request #654)
procedure TPlaylistTest.WholeLibraryMissing;
const
  LIST = '#Name: X'#10'#Songs:'#10'Artist 2 : Title: 2'#10'Artist 0 : Title: 0'#10'Artist 1 : Title: 1'#10;
var
  M: TPlayListManager;
  Saved: string;
  Kept: array[0..2] of TSong;
  I: integer;
begin
  WriteText(PlaylistPath.ToNative + 'x.upl', LIST);
  for I := 0 to 2 do
    Kept[I] := CatSongs.Song[I];
  SetLength(CatSongs.Song, 0);
  M := TPlayListManager.Create;
  try
    AssertEquals(3, Length(M.Playlists[0].Items));
    AssertEquals(-1, M.Playlists[0].Items[0].SongID);
    M.SavePlayList(0);
    Saved := ReadText(PlaylistPath.ToNative + 'x.upl');
    AssertTrue('every line, in its order', Pos('Artist 2 : Title: 2', Saved) < Pos('Artist 0 : Title: 0', Saved));
    AssertTrue(Pos('Artist 1 : Title: 1', Saved) > Pos('Artist 0 : Title: 0', Saved));
    SetLength(CatSongs.Song, 3); // the drive is back
    for I := 0 to 2 do
      CatSongs.Song[I] := Kept[I];
    M.SongListReloaded;
    AssertEquals(2, M.Playlists[0].Items[0].SongID);
    AssertEquals(0, M.Playlists[0].Items[1].SongID);
    AssertEquals(1, M.Playlists[0].Items[2].SongID);
  finally
    SetLength(CatSongs.Song, 3);
    for I := 0 to 2 do
      CatSongs.Song[I] := Kept[I];
    M.Free;
  end;
end;

procedure TPlaylistTest.ReturningSongKeepsItsPlace;
var
  M: TPlayListManager;
  Kept: TSong;
begin
  WriteText(PlaylistPath.ToNative + 'x.upl', '#Name: X'#10'#Songs:'#10'Artist 0 : Title: 0'#10'Artist 1 : Title: 1'#10'Artist 2 : Title: 2'#10);
  Kept := CatSongs.Song[1];
  CatSongs.Song[1] := TheSong('Somebody', 'Else');
  M := TPlayListManager.Create;
  try
    AssertEquals(-1, M.Playlists[0].Items[1].SongID);
    M.AddItem(1, 0); // a change saves the list
    CatSongs.Song[1].Free;
    CatSongs.Song[1] := Kept;
    M.SongListReloaded;
    AssertEquals('back in the middle', 1, M.Playlists[0].Items[1].SongID);
    AssertEquals(2, M.Playlists[0].Items[2].SongID);
  finally
    M.Free;
  end;
end;

procedure TPlaylistTest.TwoWithTheSameName;
var
  M: TPlayListManager;
begin
  M := TPlayListManager.Create;
  M.AddItem(0, M.AddPlaylist('Same'));
  M.AddPlaylist('Same');
  M.Free;
  M := TPlayListManager.Create;
  AssertEquals(2, Length(M.Playlists));
  AssertEquals('the first one still has its song', 1, Length(M.Playlists[0].Items) + Length(M.Playlists[1].Items));
  M.Free;
end;

procedure TPlaylistTest.Deleting;
var
  M: TPlayListManager;
begin
  M := TPlayListManager.Create;
  M.AddPlaylist('A');
  M.AddPlaylist('B');
  M.AddPlaylist('C');
  M.DelPlaylist(1);
  AssertEquals(2, Length(M.Playlists));
  AssertEquals('C', M.Playlists[1].Name);
  M.Free;
  M := TPlayListManager.Create;
  AssertEquals(2, Length(M.Playlists));
  M.Free;
end;

procedure TPlaylistTest.NamesThatAreNoFileNames;
const
  NAMES: array[0..12] of UTF8String = ('xmas', '80s/xmas', 'a\xmas', 'Was nun?', 'Party: 2026', '*', '..', 'Ende.',
    'CON', 'nul.txt', 'Aux', 'com1', 'LPT9.upl');
var
  M: TPlayListManager;
  I, N, K: integer;
begin
  M := TPlayListManager.Create;
  for I := 0 to High(NAMES) do
  begin
    M.AddItem(I mod 3, M.AddPlaylist(NAMES[I]));
    AssertFalse(NAMES[I], M.SaveFailed);
  end;
  M.Free;
  M := TPlayListManager.Create;
  AssertEquals('none replaced another one', Length(NAMES), Length(M.Playlists));
  for I := 0 to High(NAMES) do
  begin
    N := -1;
    for K := 0 to High(M.Playlists) do
      if M.Playlists[K].Name = NAMES[I] then
        N := K;
    AssertTrue(NAMES[I], N >= 0);
    AssertEquals(NAMES[I], 1, Length(M.Playlists[N].Items));
    AssertEquals(NAMES[I], I mod 3, M.Playlists[N].Items[0].SongID);
  end;
  M.Free;
end;

procedure TPlaylistTest.FolderThatCannotBeWritten;
var
  M: TPlayListManager;
  N: integer;
  Dir: string;
begin
  M := TPlayListManager.Create;
  N := M.AddPlaylist('Kept');
  M.AddItem(0, N);
  AssertFalse(M.SaveFailed);
  AssertFalse('nothing is left beside it', FileExists(PlaylistPath.ToNative + 'Kept.tmp'));
  Dir := PlaylistPath.ToNative;
  PlaylistPath := Path(Dir + 'gone' + PathDelim);
  M.AddItem(1, N);
  AssertTrue('says that it did not work', M.SaveFailed);
  PlaylistPath := Path(Dir);
  M.Free;
  M := TPlayListManager.Create;
  AssertEquals('the old list is whole', 1, Length(M.Playlists[0].Items));
  M.Free;
end;

procedure TPlaylistTest.ReloadingKeepsTheSongs;
var
  Dir: string;
  List: TSongs;
  All: TCatSongs;
  I, Before: integer;
begin
  TearDown;
  OpenSettings('');
  Dir := Fresh('songs');
  for I := 1 to 3 do
  begin
    ForceDirectories(Dir + IntToStr(I));
    WriteText(Dir + IntToStr(I) + PathDelim + 'song.mp3', 'x');
    WriteText(Dir + IntToStr(I) + PathDelim + 'song.txt',
      '#TITLE:T' + IntToStr(I) + #10'#ARTIST:A'#10'#MP3:song.mp3'#10'#BPM:300'#10': 0 4 0 la'#10'- 8'#10': 10 4 2 la'#10'E'#10);
  end;
  SongPaths.Clear;
  SongPaths.Add(Path(Dir));
  // in the order of UGraphic
  All := CatSongs;
  CatSongs := nil;
  List := TSongs.Create;
  Songs := List;
  CatSongs := All;
  CatSongs.Refresh;
  try
    Before := Length(CatSongs.Song);
    AssertTrue('three songs at the start', Before >= 3);
    List.ReloadSongList;
    AssertEquals('and after loading them again', Before, Length(CatSongs.Song));
  finally
    Songs := nil;
    SetLength(CatSongs.Song, 0);
  end;
end;

// ---------------------------------------------------------------- texts

function TLanguageTest.Keys(const Name: string): TStringList;
var
  I: integer;
  L: string;
begin
  Result := TStringList.Create;
  Result.Text := ReadText('game/languages/' + Name + '.ini');
  for I := Result.Count - 1 downto 0 do
  begin
    L := Result[I];
    // the list of keys behind the texts is for the editor
    if L = '[config]' then
      while Result.Count > I do
        Result.Delete(I)
    else if (Pos('=', L) = 0) or (L[1] in [';', '[']) then
      Result.Delete(I)
    else
      Result[I] := Trim(Copy(L, 1, Pos('=', L) - 1)) + '=' + Trim(Copy(L, Pos('=', L) + 1, Length(L)));
  end;
end;

procedure TLanguageTest.BothLanguagesHaveTheSameTexts;
var
  E, G: TStringList;
  I: integer;
begin
  E := Keys('English');
  G := Keys('German');
  AssertTrue('there are texts', E.Count > 300);
  for I := 0 to E.Count - 1 do
    AssertTrue('German: ' + E.Names[I], G.Values[E.Names[I]] <> '');
  for I := 0 to G.Count - 1 do
    AssertTrue('English: ' + G.Names[I], E.Values[G.Names[I]] <> '');
  E.Free;
  G.Free;
end;

// a missing %s would be an error in the middle of a song
procedure TLanguageTest.PlaceholdersMatch;
var
  E, G: TStringList;
  I: integer;

  function Marks(const S: string): string;
  var
    K: integer;
  begin
    Result := '';
    K := 1;
    while K < Length(S) do
    begin
      if S[K] = '%' then
      begin
        Inc(K);
        while (K < Length(S)) and (S[K] in ['0'..'9', '.', ':']) do
          Inc(K);
        if S[K] in ['s', 'd', 'f'] then
          Result := Result + S[K];
      end;
      Inc(K);
    end;
  end;

begin
  E := Keys('English');
  G := Keys('German');
  for I := 0 to E.Count - 1 do
    AssertEquals(E.Names[I], Marks(E.ValueFromIndex[I]), Marks(G.Values[E.Names[I]]));
  E.Free;
  G.Free;
end;

// everything in quotes in the program that looks like KEY_OF_A_TEXT, also inside of a longer text
function UsedKeys: TStringList;

  procedure Words(const S: string; First, Last: integer);
  var
    I, K: integer;
  begin
    I := First;
    while I <= Last do
    begin
      K := I;
      while (K <= Last) and (S[K] in ['A'..'Z', '0'..'9', '_']) do
        Inc(K);
      if Pos('_', Copy(S, I, K - I)) > 1 then
        Result.Add(Copy(S, I, K - I));
      I := K + 1;
    end;
  end;

  procedure Scan(const Name: string);
  var
    S: string;
    I, K: integer;
  begin
    S := ReadText(Name);
    I := 1;
    while I < Length(S) do
    begin
      if S[I] = '''' then
      begin
        K := I + 1;
        while (K <= Length(S)) and not (S[K] in ['''', #10]) do
          Inc(K);
        // an apostrophe in a comment has no end in its line
        if (K <= Length(S)) and (S[K] = '''') then
        begin
          Words(S, I + 1, K - 1);
          I := K;
        end;
      end;
      Inc(I);
    end;
  end;

  procedure Folder(const Dir: string);
  var
    F: TSearchRec;
  begin
    if FindFirst(Dir + '*', faAnyFile, F) = 0 then
    repeat
      if (F.Attr and faDirectory <> 0) and (F.Name[1] <> '.') and (F.Name <> 'lib') then
        Folder(Dir + F.Name + '/')
      else if SameText(ExtractFileExt(F.Name), '.pas') then
        Scan(Dir + F.Name);
    until FindNext(F) <> 0;
    FindClose(F);
  end;

begin
  Result := TStringList.Create;
  Result.Sorted := true;
  Result.Duplicates := dupIgnore;
  Folder('src/');
end;

procedure TLanguageTest.EveryTextOfTheProgramExists;
const
  OURS: array[0..2] of string = ('UI_', 'HUD_', 'POPUP_');
var
  E, Used: TStringList;
  I, K: integer;
  Missing: string;
begin
  E := Keys('English');
  Used := UsedKeys;
  AssertTrue('texts were found', Used.Count > 300);
  Missing := '';
  for I := 0 to Used.Count - 1 do
    for K := 0 to High(OURS) do
      if (Pos(OURS[K], Used[I]) = 1) and (Used[I][Length(Used[I])] <> '_') and (E.IndexOfName(Used[I]) < 0) then
        Missing := Missing + ' ' + Used[I];
  AssertEquals('', Missing);
  E.Free;
  Used.Free;
end;

procedure TLanguageTest.NoTextIsUnused;
const
  // needed from outside of the program
  OTHERS = ' LANGUAGE ';
var
  E, Used: TStringList;
  I, K: integer;
  Unused: string;
  Found: boolean;
begin
  E := Keys('English');
  Used := UsedKeys;
  Unused := '';
  for I := 0 to E.Count - 1 do
  begin
    Found := (Used.IndexOf(E.Names[I]) >= 0) or (Pos(' ' + E.Names[I] + ' ', OTHERS) > 0);
    // 'UI_MONTH_' + number
    for K := 0 to Used.Count - 1 do
      Found := Found or ((Used[K][Length(Used[K])] = '_') and (Pos(Used[K], E.Names[I]) = 1));
    if not Found then
      Unused := Unused + ' ' + E.Names[I];
  end;
  AssertEquals('', Unused);
  E.Free;
  Used.Free;
end;

initialization
  RegisterTests([TScoresTest, TSettingsTest, TPlaylistTest, TLanguageTest]);

end.

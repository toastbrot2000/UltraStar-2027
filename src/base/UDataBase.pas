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
 * $URL: https://ultrastardx.svn.sourceforge.net/svnroot/ultrastardx/trunk/src/base/UDataBase.pas $
 * $Id: UDataBase.pas 2574 2010-07-07 19:52:32Z brunzelchen $
 *}

unit UDataBase;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  Classes,
  SQLiteTable3,
  UPath,
  USong,
  UTextEncoding;

//--------------------
//DataBaseSystem - Class including all DB methods
//--------------------
type
  TStatType = (
    stBestScores,   // Best scores
    stBestSingers,  // Best singers
    stMostSungSong, // Most sung songs
    stMostPopBand   // Most popular band
  );

  // abstract super-class for statistic results
  TStatResult = class
    public
      Typ: TStatType;
  end;

  TStatResultBestScores = class(TStatResult)
    public
      Singer:       UTF8String;
      Score:        word;
      Difficulty:   byte;
      SongArtist:   UTF8String;
      SongTitle:    UTF8String;
      Date:         int64; // Unix time
  end;

  TStatResultBestSingers = class(TStatResult)
    public
      Player:       UTF8String;
      AverageScore: word;
  end;

  TStatResultMostSungSong = class(TStatResult)
    public
      Artist:       UTF8String;
      Title:        UTF8String;
      TimesSung:    word;
  end;

  TStatResultMostPopBand = class(TStatResult)
    public
      ArtistName:   UTF8String;
      TimesSungTot: word;
  end;

  TDataBaseSystem = class
    private
      ScoreDB:      TSQLiteDatabase;
      fFilename: IPath;
      fDamaged:  string;

      function GetVersion(): integer;
      procedure SetVersion(Version: integer);
      procedure TrimTrailingNullByte(const TableName, ColumnName: string);
      procedure MigrateTextColumns;
      procedure AddProfiles;
    public
      property Filename: IPath read fFilename;
      property Damaged: string read fDamaged; // where a broken file of scores was put, '' = it was fine
      property DB: TSQLiteDatabase read ScoreDB; // nil if the file could not be opened

      destructor Destroy; override;

      procedure Init(const Filename: IPath);
      procedure ConvertFrom101To110();
      function AddScore(Song: TSong; Level, TrackCount, TrackMask: integer; const Name: UTF8String; Score: integer): int64;
      procedure WriteScore(Song: TSong);

      procedure AddSong(Song: TSong);

      function GetStats(Typ: TStatType; Count: byte; First: cardinal; Reversed: boolean): TList;
      procedure FreeStats(StatList: TList);
      function GetTotalEntrys(Typ: TStatType): cardinal;
      function GetStatReset: TDateTime;
      function FormatDate(time_stamp: integer): UTF8String;

  end;

var
  DataBase: TDataBaseSystem;

implementation

uses
  DateUtils,
  ULanguage,
  UProfiles,
  UUnicodeUtils,
  StrUtils,
  SysUtils,
  ULog;

{
 cDBVersion - history
 0 = USDX 1.01 or no Database
 01 = USDX 1.1
  2 = Trim trailing NUL bytes written into TEXT columns
  3: table us_profiles, column ProfileID in us_scores
}
const
  cDBVersion = 3;
  cUS_Scores = 'us_scores';
  cUS_Songs  = 'us_songs';
  cUS_Statistics_Info = 'us_statistics_info';

(**
 * Version 3: player profiles. Everybody who has a score gets a profile. The
 * file is copied first, and either everything is changed or nothing.
 *)
procedure TDataBaseSystem.AddProfiles;
var
  Old, Copy_: TFileStream;
begin
  if ScoreDB.GetTableValue('SELECT COUNT(*) FROM [' + cUS_Scores + ']') > 0 then
  begin
    Old := TFileStream.Create(fFilename.ToNative, fmOpenRead or fmShareDenyNone);
    try
      Copy_ := TFileStream.Create(fFilename.ToNative + '.before-profiles', fmCreate);
      try
        Copy_.CopyFrom(Old, 0);
      finally
        Copy_.Free;
      end;
    finally
      Old.Free;
    end;
  end;

  ScoreDB.ExecSQL('BEGIN');
  try
    ScoreDB.ExecSQL('CREATE TABLE IF NOT EXISTS [us_profiles] (' +
                      '[ID] INTEGER PRIMARY KEY, ' +
                      '[Name] TEXT NOT NULL, ' +
                      '[Picture] TEXT NOT NULL, ' +
                      '[Color] INTEGER NOT NULL, ' +
                      '[Level] INTEGER NOT NULL, ' +
                      '[Created] INTEGER NOT NULL, ' +
                      '[LastPlayed] INTEGER NOT NULL, ' +
                      '[Hidden] INTEGER NOT NULL DEFAULT 0' +
                    ');');
    // an avatar belongs to one player only
    ScoreDB.ExecSQL('CREATE UNIQUE INDEX IF NOT EXISTS [us_profiles_avatar] ON [us_profiles] ([Picture]) WHERE [Picture] LIKE ''set:%''');
    if not ScoreDB.ContainsColumn(cUS_Scores, 'ProfileID') then
      ScoreDB.ExecSQL('ALTER TABLE ' + cUS_Scores + ' ADD COLUMN [ProfileID] INTEGER NULL');
    ImportProfiles(ScoreDB);
    ScoreDB.ExecSQL('COMMIT');
  except
    ScoreDB.ExecSQL('ROLLBACK');
    raise;
  end;
end;

(**
 * Open database and create tables if they do not exist
 *)
procedure TDataBaseSystem.Init(const Filename: IPath);
var
  Version:            integer;
  finalizeConversion: boolean;
begin
  if Assigned(ScoreDB) then
    Exit;

  if Filename.IsFile and Filename.IsReadOnly then
    Log.LogCritical(Format(Language.Translate('SCORES_READ_ONLY'), [Filename.ToNative]), 'TDataBaseSystem.Init');

  Log.LogStatus('Initializing database: "' + Filename.ToNative + '"', 'TDataBaseSystem.Init');

  try

    // open database
    ScoreDB   := TSQLiteDatabase.Create(Filename.ToUTF8);
    ScoreDB.SetTimeout(2000); // another program may be busy with the file for a moment
    fFilename := Filename;

    Version := GetVersion();

    // add Table cUS_Statistics_Info
    // needed in the conversion from 1.01 to 1.1
    if not ScoreDB.TableExists(cUS_Statistics_Info) then
    begin
      Log.LogInfo('Outdated song database found - missing table"' + cUS_Statistics_Info + '"', 'TDataBaseSystem.Init');
      ScoreDB.ExecSQL('CREATE TABLE IF NOT EXISTS [' + cUS_Statistics_Info + '] (' +
                      '[ResetTime] INTEGER' +
                      ');');
      // insert creation timestamp
      ScoreDB.ExecSQL(Format('INSERT INTO [' + cUS_Statistics_Info + '] ' +
                             '([ResetTime]) VALUES(%d);',
                             [DateTimeToUnix(Now())]));
    end;

    // convert data from 1.01 to 1.1
    // part #1 - prearrangement
    finalizeConversion := false;
    if (Version = 0) AND ScoreDB.TableExists('US_Scores') then
    begin
      // rename old tables - to be able to insert new table structures
      ScoreDB.ExecSQL('ALTER TABLE US_Scores RENAME TO us_scores_101;');
      ScoreDB.ExecSQL('ALTER TABLE US_Songs RENAME TO us_songs_101;');
      finalizeConversion := true; // means: conversion has to be done!
    end;

    // SQLite does not handle VARCHAR(n) or INT(n) as expected.
    // Texts do not have a restricted length, no matter which type is used,
    // so use the native TEXT type. INT(n) is always INTEGER.
    // In addition, SQLiteTable3 will fail if other types than the native SQLite
    // types are used (especially FieldAsInteger). Also take care to write the
    // types in upper-case letters although SQLite does not care about this -
    // SQLiteTable3 is very sensitive in this regard.
    ScoreDB.ExecSQL('CREATE TABLE IF NOT EXISTS [' + cUS_Scores + '] (' +
                      '[SongID] INTEGER NOT NULL, ' +
                      '[Difficulty] INTEGER NOT NULL, ' +
                      '[TrackCount] INTEGER NOT NULL DEFAULT 1, ' +
                      '[TrackMask] INTEGER NOT NULL DEFAULT 1, ' +
                      '[Player] TEXT NOT NULL, ' +
                      '[Score] INTEGER NOT NULL, ' +
                      '[Date] INTEGER NULL' +
                    ');');

    ScoreDB.ExecSQL('CREATE TABLE IF NOT EXISTS [' + cUS_Songs + '] (' +
                      '[ID] INTEGER PRIMARY KEY, ' +
                      '[Artist] TEXT NOT NULL, ' +
                      '[Title] TEXT NOT NULL, ' +
                      '[TimesPlayed] INTEGER NOT NULL, ' +
                      '[Rating] INTEGER NULL' +
                    ');');

    //add column date to cUS-Scores
    if not ScoreDB.ContainsColumn(cUS_Scores, 'Date') then
    begin
      Log.LogInfo('adding column date to "' + cUS_Scores + '"', 'TDataBaseSystem.Init');
      ScoreDB.ExecSQL('ALTER TABLE ' + cUS_Scores + ' ADD COLUMN [Date] INTEGER NULL');
    end;

    // add column rating to cUS_Songs
    // just for users of nightly builds and developers!
    if not ScoreDB.ContainsColumn(cUS_Songs, 'Rating') then
    begin
      Log.LogInfo('Outdated song database found - adding column rating to "' + cUS_Songs + '"', 'TDataBaseSystem.Init');
      ScoreDB.ExecSQL('ALTER TABLE ' + cUS_Songs + ' ADD COLUMN [Rating] INTEGER NULL');
    end;

    // Store the total track count and the tracks contributing to each score.
    if not ScoreDB.ContainsColumn(cUS_Scores, 'TrackCount') then
    begin
      Log.LogInfo('adding column track count to "' + cUS_Scores + '"', 'TDataBaseSystem.Init');
      ScoreDB.ExecSQL('ALTER TABLE ' + cUS_Scores + ' ADD COLUMN [TrackCount] INTEGER NOT NULL DEFAULT 1');
    end
    else
      ScoreDB.ExecSQL('UPDATE ' + cUS_Scores + ' SET [TrackCount] = 1 WHERE [TrackCount] IS NULL');

    if not ScoreDB.ContainsColumn(cUS_Scores, 'TrackMask') then
    begin
      Log.LogInfo('adding track mask to "' + cUS_Scores + '"', 'TDataBaseSystem.Init');
      ScoreDB.ExecSQL('ALTER TABLE ' + cUS_Scores + ' ADD COLUMN [TrackMask] INTEGER NOT NULL DEFAULT 1');
    end
    else
      ScoreDB.ExecSQL('UPDATE ' + cUS_Scores + ' SET [TrackMask] = 1 WHERE [TrackMask] IS NULL');

    // convert data from previous versions
    // part #2 - accomplishment
    if finalizeConversion then
    begin
      //convert data from 1.01 to 1.1
      if ScoreDB.TableExists('us_scores_101') then
        ConvertFrom101To110();
    end;

    if (Version < 2) then
      MigrateTextColumns;

    if (Version < 3) then
      AddProfiles;

    if (Version < cDBVersion) then
      SetVersion(cDBVersion);

    // damage in the middle of the file only shows when it is read, better here than later
    ScoreDB.GetTableValue('SELECT TOTAL(LENGTH([Player]) + [Score]) FROM [' + cUS_Scores + ']');
    ScoreDB.GetTableValue('SELECT TOTAL(LENGTH([Artist]) + LENGTH([Title])) FROM [' + cUS_Songs + ']');
    ScoreDB.GetTableValue('SELECT TOTAL(LENGTH([Name])) FROM [us_profiles]');

  except
    on E: Exception do
    begin
      Log.LogError(E.Message, 'TDataBaseSystem.Init');;
      FreeAndNil(ScoreDB);
      // never throw scores away: the game goes on with an empty file, the broken one stays
      if (fDamaged = '') and ((Pos('malformed', E.Message) > 0) or (Pos('not a database', E.Message) > 0)) then
      begin
        fDamaged := Filename.ToNative() + FormatDateTime('"."yyyymmdd"-"hhnnss".damaged"', Now);
        if RenameFile(Filename.ToNative(), fDamaged) then
        begin
          Init(Filename);
          Exit;
        end;
      end;
      Log.LogCritical(E.Message, 'TDataBaseSystem.Init');
    end;
  end;

end;

procedure TDataBaseSystem.TrimTrailingNullByte(const TableName, ColumnName: string);
begin
  ScoreDB.ExecSQL(
    'UPDATE [' + TableName + '] ' +
    'SET [' + ColumnName + '] = ' +
      'CAST(substr(CAST([' + ColumnName + '] AS BLOB), 1, ' +
        'length(CAST([' + ColumnName + '] AS BLOB)) - 1) AS TEXT) ' +
    'WHERE [' + ColumnName + '] IS NOT NULL ' +
      'AND length(CAST([' + ColumnName + '] AS BLOB)) > 0 ' +
      'AND substr(CAST([' + ColumnName + '] AS BLOB), ' +
        'length(CAST([' + ColumnName + '] AS BLOB)), 1) = x''00'';');
end;

procedure TDataBaseSystem.MigrateTextColumns;
begin
  Log.LogInfo('Removing trailing NUL bytes from text columns', 'TDataBaseSystem.MigrateTextColumns');

  TrimTrailingNullByte(cUS_Scores, 'Player');

  TrimTrailingNullByte(cUS_Songs, 'Artist');
  TrimTrailingNullByte(cUS_Songs, 'Title');



end;

(**
 * Convert Database from 1.01 to 1.1
 *)
procedure TDataBaseSystem.ConvertFrom101To110();
var
  TableData:      TSQLiteUniTable;
  tempUTF8String: UTF8String;
begin
  if not ScoreDB.ContainsColumn('us_scores_101', 'Date') then
  begin
    Log.LogInfo(
      'Outdated song database found - ' +
      'begin conversion from V1.01 to V1.1', 'TDataBaseSystem.Convert101To110');

    // insert old values into new db-schemes (/tables)
    ScoreDB.ExecSQL(
      'INSERT INTO ' + cUS_Scores +
      ' ([SongID], [Difficulty], [TrackCount], [TrackMask], [Player], [Score], [Date])' +
      ' SELECT SongID, Difficulty, 1, 1, Player, Score, NULL FROM us_scores_101;');
  end else
  begin
    Log.LogInfo(
      'Outdated song database  found - ' +
      'begin conversion from V1.01 Challenge Mod to V1.1', 'TDataBaseSystem.Convert101To110');

    // insert old values into new db-schemes (/tables)
    ScoreDB.ExecSQL(
      'INSERT INTO ' + cUS_Scores +
      ' ([SongID], [Difficulty], [TrackCount], [TrackMask], [Player], [Score], [Date])' +
      ' SELECT SongID, Difficulty, 1, 1, Player, Score, Date FROM us_scores_101;');
  end;

    ScoreDB.ExecSQL(
      'INSERT INTO ' + cUS_Songs +
      ' SELECT  ID, Artist, Title, TimesPlayed, ''NULL'' FROM us_songs_101;');

    // now we have to convert all the texts for unicode support:

    // player names
    TableData := nil;
    try
      TableData := ScoreDB.GetUniTable(
        'SELECT [rowid], [Player] ' +
        'FROM [' + cUS_Scores + '];');

      // Go through all Entrys
      while (not TableData.EOF) do
      begin
        // Convert name into UTF8 and alter all entrys
        DecodeStringUTF8(TableData.FieldByName['Player'], tempUTF8String, encCP1252);
        ScoreDB.ExecSQL(
          'UPDATE [' + cUS_Scores + '] ' +
          'SET [Player] = ? ' +
          'WHERE [rowid] = ? ',
          [tempUTF8String,
          TableData.FieldAsInteger(TableData.FieldIndex['rowid'])]);

        TableData.Next;
      end; // while

    except
      on E: Exception do
        Log.LogError(E.Message, 'TDataBaseSystem.Convert101To110');
    end;

    TableData.Free;

    // song artist and song title
    TableData := nil;
    try
      TableData := ScoreDB.GetUniTable(
        'SELECT [ID], [Artist], [Title] ' +
        'FROM [' + cUS_Songs + '];');

      // Go through all Entrys
      while (not TableData.EOF) do
      begin
        // Convert Artist into UTF8 and alter all entrys
        DecodeStringUTF8(TableData.FieldByName['Artist'], tempUTF8String, encCP1252);
        //Log.LogError(TableData.FieldByName['Artist']+' -> '+tempUTF8String+' (encCP1252)');
        ScoreDB.ExecSQL(
          'UPDATE [' + cUS_Songs + '] ' +
          'SET [Artist] = ? ' +
          'WHERE [ID] = ?',
          [tempUTF8String,
          TableData.FieldAsInteger(TableData.FieldIndex['ID'])]);

        // Convert Title into UTF8 and alter all entrys
        DecodeStringUTF8(TableData.FieldByName['Title'], tempUTF8String, encCP1252);
        ScoreDB.ExecSQL(
          'UPDATE [' + cUS_Songs + '] ' +
          'SET [Title] = ? ' +
          'WHERE [ID] = ? ',
          [tempUTF8String,
          TableData.FieldAsInteger(TableData.FieldIndex['ID'])]);

        TableData.Next;
      end; // while

    except
      on E: Exception do
        Log.LogError(E.Message, 'TDataBaseSystem.Convert101To110');
    end;

    TableData.Free;

    //now drop old tables
    ScoreDB.ExecSQL('DROP TABLE us_scores_101;');
    ScoreDB.ExecSQL('DROP TABLE us_songs_101;');
end;

(**
 * Frees Database
 *)
destructor TDataBaseSystem.Destroy;
begin
  Log.LogInfo('TDataBaseSystem.Free', 'TDataBaseSystem.Destroy');
  ScoreDB.Free;
  inherited;
end;

(**
 * Format a UNIX-Timestamp into DATE (If 0 then '')
 *)
function TDataBaseSystem.FormatDate(time_stamp: integer): UTF8String;
var
  Year, Month, Day: word;
begin
  Result:='';
  try
    if time_stamp<>0 then
    begin
      DecodeDate(UnixToDateTime(time_stamp), Year, Month, Day);
      Result := Format(Language.Translate('STAT_FORMAT_DATE'), [Day, Month, Year]);
    end;
  except
    on E: EConvertError do
    Log.LogError('Error Parsing FormatString "STAT_FORMAT_DATE": ' + E.Message);
  end;
end;


(**
 * Adds one new score to DB
 *)
function TDataBaseSystem.AddScore(Song: TSong; Level, TrackCount, TrackMask: integer; const Name: UTF8String; Score: integer): int64;
var
  ID:        integer;
  TableData: TSQLiteTable;
begin
  Result := 0;
  if not Assigned(ScoreDB) then
    Exit;

  // Prevent 0 scores from being added. Callers are expected to filter these.
  //if (Score <= 0) then
  //  Exit;

  TableData := nil;

  try

    ID := ScoreDB.GetTableValue(
        'SELECT [ID] FROM [' + cUS_Songs + '] ' +
        'WHERE [Artist] = ? AND [Title] = ?',
        [Song.Artist, Song.Title]);
    if (ID = 0) then
    begin
      // Create song if it does not exist
      ScoreDB.ExecSQL(
          'INSERT INTO [' + cUS_Songs + '] ' +
          '([ID], [Artist], [Title], [TimesPlayed]) VALUES ' +
          '(NULL, ?, ?, 0);',
          [Song.Artist, Song.Title]);
      // Get song-ID
      ID := ScoreDB.GetLastInsertRowID();
    end;
    // Create new entry
    ScoreDB.ExecSQL(
      'INSERT INTO [' + cUS_Scores + '] ' +
      '([SongID], [Difficulty], [TrackCount], [TrackMask], [Player], [Score], [Date]) VALUES ' +
      '(?, ?, ?, ?, ?, ?, ?);',
      [ID, Level, TrackCount, TrackMask, Name, Score, DateTimeToUnix(Now())]);
    Result := ScoreDB.GetLastInsertRowID();

  except on E: Exception do
    Log.LogError(E.Message, 'TDataBaseSystem.AddScore');
  end;

  TableData.Free;
end;

(**
 * Counts how often a song was sung
 *)
procedure TDataBaseSystem.WriteScore(Song: TSong);
begin
  if not Assigned(ScoreDB) then
    Exit;

  try
    // songs that only guests sang have no row yet
    ScoreDB.ExecSQL(
        'INSERT INTO [' + cUS_Songs + '] ([ID], [Artist], [Title], [TimesPlayed]) ' +
        'SELECT NULL, ?, ?, 0 WHERE NOT EXISTS (SELECT 1 FROM [' + cUS_Songs + '] WHERE [Artist] = ? AND [Title] = ?);',
        [Song.Artist, Song.Title, Song.Artist, Song.Title]);
    // Increase TimesPlayed
    ScoreDB.ExecSQL(
        'UPDATE [' + cUS_Songs + '] ' +
        'SET [TimesPlayed] = [TimesPlayed] + 1 ' +
        'WHERE [Title] = ? AND [Artist] = ?;',
        [Song.Title, Song.Artist]);
  except on E: Exception do
    Log.LogError(E.Message, 'TDataBaseSystem.WriteScore');
  end;
end;


(**
 * Adds songs to DB
 *)
procedure TDataBaseSystem.AddSong(Song: TSong);
var
  ID:        integer;
  TableData: TSQLiteTable;
begin

  if not Assigned(ScoreDB) then
    Exit;

  TableData := nil;

  if (Song.Artist <> '') and (Song.Title <> '') then
  begin
  try
    ID := ScoreDB.GetTableValue(
        'SELECT [ID] FROM ['+cUS_Songs+'] ' +
        'WHERE [Artist] = ? AND [Title] = ?',
        [Song.Artist, Song.Title]);

    if (ID = 0) then
    begin
      // Create song if it does not exist
      ScoreDB.ExecSQL(
          'INSERT INTO ['+cUS_Songs+'] ' +
          '([Artist], [Title], [TimesPlayed]) VALUES ' +
          '(?, ?, 0);',
          [Song.Artist, Song.Title]);
    end;

  except on E: Exception do
    Log.LogError(E.Message, 'TDataBaseSystem.AddSong');
  end;
  end;

  TableData.Free;
end;

(*
 * Writes some stats to array.
 * Returns nil if the database is not ready or a list with zero or more statistic
 * entries.
 * Free the result-list with FreeStats() after usage to avoid memory leaks.
 *)
function TDataBaseSystem.GetStats(Typ: TStatType; Count: byte; First: cardinal; Reversed: boolean): TList;
var
  Query:     string;
  TableData: TSQLiteUniTable;
  Stat:      TStatResult;
begin
  Result := nil;

  if not Assigned(ScoreDB) then
    Exit;

  {Todo:  Add prevention that only players with enough scores are selected at type 2}

  // Create query
  case Typ of
    stBestScores: begin
      Query := 'SELECT COALESCE(p.[Name], c.[Player]), c.[Difficulty], c.[Score], s.[Artist], s.[Title], c.[Date] FROM [' + cUS_Scores + '] c ' +
               'INNER JOIN [' + cUS_Songs + '] s ON (c.[SongID] = s.[ID]) LEFT JOIN [us_profiles] p ON p.[ID] = c.[ProfileID] ORDER BY c.[Score]';
    end;
    stBestSingers: begin
      Query := 'SELECT COALESCE(p.[Name], c.[Player]), ROUND(AVG(c.[Score])) FROM [' + cUS_Scores + '] c ' +
               'LEFT JOIN [us_profiles] p ON p.[ID] = c.[ProfileID] GROUP BY 1 ORDER BY AVG(c.[Score])';
    end;
    stMostSungSong: begin
      Query := 'SELECT [Artist], [Title], [TimesPlayed] FROM [' + cUS_Songs + '] ' +
               'WHERE [TimesPlayed] > 0 ORDER BY [TimesPlayed]';
    end;
    stMostPopBand: begin
      Query := 'SELECT [Artist], SUM([TimesPlayed]) FROM [' + cUS_Songs + '] ' +
               'WHERE [TimesPlayed] > 0 GROUP BY [Artist] ORDER BY SUM([TimesPlayed])';
    end;
  end;

  // Add order direction
  Query := Query + IfThen(Reversed, ' ASC', ' DESC');

  // Add limit
  Query := Query + ' LIMIT ' + IntToStr(First) + ', ' + InttoStr(Count) + ';';

  // Execute query
  try
    TableData := ScoreDB.GetUniTable(Query);
  except
    on E: Exception do
    begin
      Log.LogError(E.Message, 'TDataBaseSystem.GetStats');
      Exit;
    end;
  end;

  Result := TList.Create;
  Stat := nil;

  // Copy result to stats array
  while not TableData.EOF do
  begin
    case Typ of
      stBestScores: begin
        Stat := TStatResultBestScores.Create;
        with TStatResultBestScores(Stat) do
        begin
          Singer := TableData.Fields[0];
          Difficulty := TableData.FieldAsInteger(1);
          Score := TableData.FieldAsInteger(2);
          SongArtist := TableData.Fields[3];
          SongTitle := TableData.Fields[4];
          Date := TableData.FieldAsInteger(5);
        end;
      end;
      stBestSingers: begin
        Stat := TStatResultBestSingers.Create;
        with TStatResultBestSingers(Stat) do
        begin
          Player := TableData.Fields[0];
          AverageScore := TableData.FieldAsInteger(1);
        end;
      end;
      stMostSungSong: begin
        Stat := TStatResultMostSungSong.Create;
        with TStatResultMostSungSong(Stat) do
        begin
          Artist := TableData.Fields[0];
          Title  := TableData.Fields[1];
          TimesSung  := TableData.FieldAsInteger(2);
        end;
      end;
      stMostPopBand: begin
        Stat := TStatResultMostPopBand.Create;
        with TStatResultMostPopBand(Stat) do
        begin
          ArtistName := TableData.Fields[0];
          TimesSungTot := TableData.FieldAsInteger(1);
        end;
      end
      else
        Log.LogCritical('Unknown stat-type', 'TDataBaseSystem.GetStats');
    end;

    Stat.Typ := Typ;
    Result.Add(Stat);

    TableData.Next;
  end;

  TableData.Free;
end;

procedure TDataBaseSystem.FreeStats(StatList: TList);
var
  Index: integer;
begin
  if (StatList = nil) then
    Exit;
  for Index := 0 to StatList.Count-1 do
    TStatResult(StatList[Index]).Free;
  StatList.Free;
end;

(**
 * Gets total number of entrys for a stats query
 *)
function TDataBaseSystem.GetTotalEntrys(Typ: TStatType): cardinal;
var
  Query: string;
begin
  Result := 0;

  if not Assigned(ScoreDB) then
    Exit;

  try
    // Create query
    case Typ of
      stBestScores:
        Query := 'SELECT COUNT([SongID]) FROM [' + cUS_Scores + '];';
      stBestSingers:
        Query := 'SELECT COUNT(DISTINCT COALESCE(p.[Name], c.[Player])) FROM [' + cUS_Scores + '] c LEFT JOIN [us_profiles] p ON p.[ID] = c.[ProfileID];';
      stMostSungSong:
        Query := 'SELECT COUNT([ID]) FROM [' + cUS_Songs + '] WHERE [TimesPlayed] > 0;';
      stMostPopBand:
        Query := 'SELECT COUNT(DISTINCT [Artist]) FROM [' + cUS_Songs + '] WHERE [TimesPlayed] > 0;';
    end;

    Result := ScoreDB.GetTableValue(Query);
  except on E: Exception do
    Log.LogError(E.Message, 'TDataBaseSystem.GetTotalEntrys');
  end;

end;

(**
 * Gets reset date of statistic data
 *)
function TDataBaseSystem.GetStatReset: TDateTime;
var
  Query: string;
begin
  Result := 0;

  if not Assigned(ScoreDB) then
    Exit;

  try
    Query := 'SELECT [ResetTime] FROM [' + cUS_Statistics_Info + '];';
    Result := UnixToDateTime(ScoreDB.GetTableValue(Query));
  except on E: Exception do
    Log.LogError(E.Message, 'TDataBaseSystem.GetStatReset');
  end;
end;

function TDataBaseSystem.GetVersion(): integer;
begin
  Result := ScoreDB.GetTableValue('PRAGMA user_version');
end;

procedure TDataBaseSystem.SetVersion(Version: integer);
begin
  ScoreDB.ExecSQL(Format('PRAGMA user_version = %d', [Version]));
end;

end.

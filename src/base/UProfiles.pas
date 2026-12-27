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

unit UProfiles;

{*
 * Player profiles: name, picture, color and difficulty are kept in the
 * database, scores belong to a profile. Who sings at the moment is in Singers.
 *}

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  Classes,
  SQLiteTable3,
  UCommon,
  UIni,
  UPath,
  URenderer,
  USong;

const
  // for GetPlayerColor, in the order they are offered
  ProfileColors: array[0..8] of integer = (1, 5, 4, 3, 7, 11, 6, 2, 16);
  GuestColor = 9;
  AvatarNames: array[0..11] of string = (
    'cat', 'dog', 'fox', 'rabbit', 'bear', 'panda', 'lion', 'gorilla', 'owl', 'parrot', 'penguin', 'frog');

type
  TProfile = class
    private
      fTexture: TTexture;
      fTextureOf: UTF8String;
    public
      ID: integer;
      Name: UTF8String;
      Picture: UTF8String; // '' = first letter, 'set:fox' or 'own:12.png'
      Color: integer;      // for GetPlayerColor
      Level: integer;      // difficulty 0..2
      LastPlayed: int64;
      Songs: integer;      // number of scores
      destructor Destroy; override;
      function Texture: TTexture; // nil without picture
      function Col: TRGB;
      function Avatar: integer;   // index in AvatarNames or -1
      function PictureFile: UTF8String; // '' without picture
  end;

  TSongScore = record
    Row: int64;
    Profile: TProfile; // nil: somebody without a profile
    Name: UTF8String;
    Score, Level: integer;
    Date: int64;
    Artist, Title: UTF8String;
  end;
  TSongScores = array of TSongScore;

  TSongStat = class
    Times: integer;    // how often the song was sung
    Best: integer;
    BestBy: UTF8String;
  end;

  TProfiles = class
    private
      fStats: TStringList;
    public
      List: TList; // the ones that are not hidden, last played first
      constructor Create;
      destructor Destroy; override;
      procedure Load;
      function Count: integer;
      function Get(I: integer): TProfile;
      function ByID(ID: integer): TProfile;
      function Find(const Name: UTF8String; Except_: TProfile = nil): TProfile; // case does not matter
      function OwnerOf(Avatar: integer): TProfile;
      function FreeColor: integer;
      procedure Add(P: TProfile); // gets its number
      procedure ToFront(P: TProfile);
      procedure Save(P: TProfile);
      procedure SungNow; // the singers come first from now on
      procedure Hide(P: TProfile);
      procedure Merge(P, Into: TProfile);
      function HiddenCount: integer;
      function ShowHidden: integer; // brings all hidden profiles back
      function BestSongs(P: TProfile; MaxCount: integer): TSongScores;
      function UsualScore(P: TProfile): integer; // of the last songs, -1 = none
      function ScoresOf(Song: TSong; OnePerPlayer: boolean): TSongScores; // most points first
      function AddScore(Song: TSong; Level, TrackCount, TrackMask: integer; P: TProfile; const Name: UTF8String; Score: integer): int64;
      function StatOf(Song: TSong): TSongStat; // nil = never sung
      procedure ForgetStats;
      property Items[I: integer]: TProfile read Get; default;
  end;

var
  Profiles: TProfiles = nil;
  Singers: array[0..IMaxPlayerCount-1] of TProfile; // nil = guest
  SingerCount: integer = 0;
  RoundRows: array[0..IMaxPlayerCount-1] of int64;  // scores saved in the last song

// hands the singers over to the game: names, colors, difficulty
procedure ApplySingers;
// the singers of the last time
procedure RestoreSingers;
procedure SaveSingers;

// one profile for every name in the scores, see TDataBaseSystem.AddProfiles
procedure ImportProfiles(DB: TSQLiteDatabase);

function AvatarDir: IPath;
function OwnPictureDir: IPath;
function AvatarTexture(I: integer): TTexture; // shared, do not free
function ProfileColor(I: integer): TRGB;      // I = place in ProfileColors
function GetPlayerColor(Color: integer): TRGB;

implementation

uses
  SysUtils,
  Math,
  DateUtils,
  UDataBase,
  ULanguage,
  ULog,
  UNote,
  UPathUtils,
  UPlatform,
  UUnicodeUtils;

const
  Fields = '[ID], [Name], [Picture], [Color], [Level], [LastPlayed]';

function AvatarDir: IPath;
begin
  Result := Platform.GetGameSharedPath.Append('avatars').Append('set');
end;

function OwnPictureDir: IPath;
begin
  Result := Platform.GetGameUserPath.Append('avatars').Append('profiles');
end;

var
  AvatarTextures: array[0..High(AvatarNames)] of TTexture;

function AvatarTexture(I: integer): TTexture;
var
  Name: IPath;
begin
  if AvatarTextures[I] = nil then
  begin
    Name := AvatarDir.Append(AvatarNames[I] + '.png');
    if Name.IsFile then
      AvatarTextures[I] := Renderer.LoadTexture(Name, TEXTURE_TYPE_TRANSPARENT, 0);
  end;
  Result := AvatarTextures[I];
end;

function ProfileColor(I: integer): TRGB;
begin
  Result := GetPlayerColor(ProfileColors[I]);
end;

// the names the game fills in when nobody types one
function IsPlaceholder(const Name: UTF8String): boolean;
begin
  Result := (Trim(Name) = '') or
    ((UTF8CompareText(Copy(Name, 1, 6), 'Player') = 0) and (StrToIntDef(Trim(Copy(Name, 7, MaxInt)), -1) >= 0));
end;

procedure ImportProfiles(DB: TSQLiteDatabase);
var
  T: TSQLiteUniTable;
  Names: TStringList; // spelled as most often
  IDs: array of int64;
  I, K: integer;
  Name: UTF8String;
  Last: int64;
begin
  Names := TStringList.Create;
  try
    T := DB.GetUniTable('SELECT [Player] FROM [us_scores] GROUP BY [Player] ORDER BY COUNT(*) DESC, [Player]');
    try
      while not T.EOF do
      begin
        Names.Add(T.FieldAsString(0));
        T.Next;
      end;
    finally
      T.Free;
    end;

    SetLength(IDs, Names.Count);
    for I := 0 to Names.Count - 1 do
    begin
      Name := Names[I];
      IDs[I] := 0;
      if IsPlaceholder(Name) then
        Continue;
      for K := 0 to I - 1 do
        if (IDs[K] <> 0) and (UTF8CompareText(Trim(Names[K]), Trim(Name)) = 0) then
          IDs[I] := IDs[K];
      if IDs[I] = 0 then
      begin
        Last := DB.GetTableValue('SELECT COALESCE(MAX([Date]), 0) FROM [us_scores] WHERE [Player] = ?', [Name]);
        DB.ExecSQL('INSERT INTO [us_profiles] ([Name], [Picture], [Color], [Level], [Created], [LastPlayed], [Hidden]) VALUES (?, '''', ?, ' +
          '(SELECT MIN(2, MAX(0, [Difficulty])) FROM [us_scores] WHERE [Player] = ? ORDER BY [Date] DESC LIMIT 1), ?, ?, 0)',
          [Trim(Name), ProfileColors[DB.GetTableValue('SELECT COUNT(*) FROM [us_profiles]') mod Length(ProfileColors)],
           Name, DateTimeToUnix(Now), Last]);
        IDs[I] := DB.GetLastInsertRowID;
      end;
      DB.ExecSQL('UPDATE [us_scores] SET [ProfileID] = ? WHERE [Player] = ?', [IDs[I], Name]);
    end;
  finally
    Names.Free;
  end;
end;

destructor TProfile.Destroy;
begin
  fTexture.Free;
  inherited;
end;

function TProfile.Texture: TTexture;
var
  Name: IPath;
begin
  if Avatar >= 0 then
    Exit(AvatarTexture(Avatar));
  if fTextureOf <> Picture then
  begin
    FreeAndNil(fTexture);
    fTextureOf := Picture;
    Name := nil;
    if Copy(Picture, 1, 4) = 'own:' then
      Name := OwnPictureDir.Append(Copy(Picture, 5, MaxInt));
    if Assigned(Name) and Name.IsFile then
      fTexture := Renderer.LoadTexture(Name, TEXTURE_TYPE_TRANSPARENT, 0);
    if Assigned(fTexture) and fTexture.IsEmpty then
      FreeAndNil(fTexture);
  end;
  Result := fTexture;
end;

function TProfile.PictureFile: UTF8String;
var
  Name: IPath;
begin
  Result := '';
  Name := nil;
  if Avatar >= 0 then
    Name := AvatarDir.Append(AvatarNames[Avatar] + '.png')
  else if Copy(Picture, 1, 4) = 'own:' then
    Name := OwnPictureDir.Append(Copy(Picture, 5, MaxInt));
  if Assigned(Name) then
    Result := Name.ToUTF8;
end;

function TProfile.Col: TRGB;
begin
  Result := GetPlayerColor(Color);
end;

function TProfile.Avatar: integer;
begin
  if Copy(Picture, 1, 4) = 'set:' then
    for Result := 0 to High(AvatarNames) do
      if AvatarNames[Result] = Copy(Picture, 5, MaxInt) then
        Exit;
  Result := -1;
end;

function GetPlayerColor(Color: integer): TRGB;
const
  // the first nine in the order of ProfileColors belong to the players, see docs/DESIGN.md
  Colors: array[1..16] of cardinal = (
    $1f5bff, // blue
    $cf1f3a, // red
    $12b57c, // green
    $ffd21f, // yellow
    $ff5f38, // orange
    $ff7ab8, // pink
    $8238f0, // violet
    $9a5b32, // brown
    $474747, // gray
    $1c3f9e, // dark blue
    $22bfe8, // sky
    $19c9c0, // cyan
    $f0431f, // flame
    $c95fe0, // orchid
    $5fd62f, // harlequin
    $b7e334  // lime
  );
begin
  if (Color < Low(Colors)) or (Color > High(Colors)) then
    Color := 1;
  Result.R := (Colors[Color] shr 16) / 255;
  Result.G := ((Colors[Color] shr 8) and $FF) / 255;
  Result.B := (Colors[Color] and $FF) / 255;
end;

constructor TProfiles.Create;
begin
  inherited;
  List := TList.Create;
  Load;
end;

destructor TProfiles.Destroy;
var
  I: integer;
begin
  ForgetStats;
  for I := 0 to High(AvatarTextures) do
    FreeAndNil(AvatarTextures[I]);
  for I := 0 to List.Count - 1 do
    Get(I).Free;
  List.Free;
  inherited;
end;

function TProfiles.Count: integer;
begin
  Result := List.Count;
end;

function TProfiles.Get(I: integer): TProfile;
begin
  Result := TProfile(List[I]);
end;

procedure TProfiles.Load;
var
  T: TSQLiteUniTable;
  P: TProfile;
  I, K: integer;
begin
  FillChar(Singers, SizeOf(Singers), 0);
  for I := 0 to List.Count - 1 do
    Get(I).Free;
  List.Clear;
  if DataBase.DB = nil then
    Exit;
  T := DataBase.DB.GetUniTable('SELECT ' + Fields + ', (SELECT COUNT(*) FROM [us_scores] WHERE [ProfileID] = [us_profiles].[ID]) ' +
    'FROM [us_profiles] WHERE [Hidden] = 0 ORDER BY [LastPlayed] DESC, 7 DESC, [Name]');
  try
    while not T.EOF do
    begin
      P := TProfile.Create;
      P.ID := T.FieldAsInteger(0);
      P.Name := T.FieldAsString(1);
      P.Picture := T.FieldAsString(2);
      P.Color := T.FieldAsInteger(3);
      P.Level := EnsureRange(T.FieldAsInteger(4), 0, 2);
      P.LastPlayed := T.FieldAsInteger(5);
      P.Songs := T.FieldAsInteger(6);
      List.Add(P);
      T.Next;
    end;
  finally
    T.Free;
  end;

  // the set had people once, they become the next free animal
  for I := 0 to List.Count - 1 do
  begin
    P := Get(I);
    if (Copy(P.Picture, 1, 4) <> 'set:') or (P.Avatar >= 0) then
      Continue;
    P.Picture := '';
    for K := 0 to High(AvatarNames) do
      if OwnerOf(K) = nil then
      begin
        P.Picture := 'set:' + AvatarNames[K];
        Break;
      end;
    Save(P);
  end;
end;

function TProfiles.ByID(ID: integer): TProfile;
var
  I: integer;
begin
  for I := 0 to Count - 1 do
    if Get(I).ID = ID then
      Exit(Get(I));
  Result := nil;
end;

function TProfiles.Find(const Name: UTF8String; Except_: TProfile): TProfile;
var
  I: integer;
begin
  for I := 0 to Count - 1 do
    if (Get(I) <> Except_) and (UTF8CompareText(Trim(Get(I).Name), Trim(Name)) = 0) then
      Exit(Get(I));
  Result := nil;
end;

function TProfiles.OwnerOf(Avatar: integer): TProfile;
var
  I: integer;
begin
  for I := 0 to Count - 1 do
    if Get(I).Avatar = Avatar then
      Exit(Get(I));
  Result := nil;
end;

// the color that the fewest players have
function TProfiles.FreeColor: integer;
var
  I, K, N, Best: integer;
begin
  Result := ProfileColors[0];
  Best := MaxInt;
  for I := 0 to High(ProfileColors) do
  begin
    N := 0;
    for K := 0 to Count - 1 do
      if Get(K).Color = ProfileColors[I] then
        Inc(N);
    if N < Best then
    begin
      Best := N;
      Result := ProfileColors[I];
    end;
  end;
end;

procedure TProfiles.Add(P: TProfile);
begin
  P.LastPlayed := DateTimeToUnix(Now);
  DataBase.DB.ExecSQL('INSERT INTO [us_profiles] ([Name], [Picture], [Color], [Level], [Created], [LastPlayed], [Hidden]) ' +
    'VALUES (?, ?, ?, ?, ?, ?, 0)', [P.Name, P.Picture, P.Color, P.Level, P.LastPlayed, P.LastPlayed]);
  P.ID := DataBase.DB.GetLastInsertRowID;
  List.Insert(0, P);
end;

procedure TProfiles.ToFront(P: TProfile);
begin
  List.Remove(P);
  List.Insert(0, P);
end;

procedure TProfiles.Save(P: TProfile);
begin
  try
    DataBase.DB.ExecSQL('UPDATE [us_profiles] SET [Name] = ?, [Picture] = ?, [Color] = ?, [Level] = ?, [LastPlayed] = ? WHERE [ID] = ?',
      [P.Name, P.Picture, P.Color, P.Level, P.LastPlayed, P.ID]);
  except
    on E: Exception do
      Log.LogError(E.Message, 'TProfiles.Save');
  end;
  ForgetStats;
end;

procedure DropSinger(P: TProfile);
var
  I: integer;
begin
  for I := 0 to High(Singers) do
    if Singers[I] = P then
      Singers[I] := nil;
end;

procedure TProfiles.Hide(P: TProfile);
begin
  // the avatar becomes free, the scores stay
  DataBase.DB.ExecSQL('UPDATE [us_profiles] SET [Hidden] = 1, [Picture] = '''' WHERE [ID] = ?', [P.ID]);
  DropSinger(P);
  List.Remove(P);
  P.Free;
  ForgetStats;
end;

function TProfiles.HiddenCount: integer;
begin
  Result := DataBase.DB.GetTableValue('SELECT COUNT(*) FROM [us_profiles] WHERE [Hidden] = 1');
end;

function TProfiles.ShowHidden: integer;
begin
  Result := HiddenCount;
  DataBase.DB.ExecSQL('UPDATE [us_profiles] SET [Hidden] = 0 WHERE [Hidden] = 1');
  Load;
  RestoreSingers;
end;

procedure TProfiles.Merge(P, Into: TProfile);
begin
  DataBase.DB.ExecSQL('BEGIN');
  try
    DataBase.DB.ExecSQL('UPDATE [us_scores] SET [ProfileID] = ?, [Player] = ? WHERE [ProfileID] = ?', [Into.ID, Into.Name, P.ID]);
    DataBase.DB.ExecSQL('DELETE FROM [us_profiles] WHERE [ID] = ?', [P.ID]);
    DataBase.DB.ExecSQL('COMMIT');
  except
    on E: Exception do
    begin
      DataBase.DB.ExecSQL('ROLLBACK');
      Log.LogError(E.Message, 'TProfiles.Merge');
      Exit;
    end;
  end;
  Into.Songs := Into.Songs + P.Songs;
  DropSinger(P);
  List.Remove(P);
  P.Free;
  ForgetStats;
end;

// nil if the file cannot be read right now: a list stays empty, the game goes on
function Query(const SQL: UTF8String; const Values: array of const): TSQLiteUniTable;
begin
  Result := nil;
  try
    Result := DataBase.DB.GetUniTable(SQL, Values);
  except
    on E: Exception do
      Log.LogError(E.Message, 'TProfiles.Query');
  end;
end;

// the middle one of the last 15 songs: one bad evening does not count much
function TProfiles.UsualScore(P: TProfile): integer;
var
  T: TSQLiteUniTable;
  List: array of integer;
  I, K, S: integer;
begin
  Result := -1;
  if (DataBase.DB = nil) or (P = nil) then
    Exit;
  List := nil;
  T := Query('SELECT [Score] FROM [us_scores] WHERE [ProfileID] = ? ORDER BY [Date] DESC LIMIT 15', [P.ID]);
  try
    while Assigned(T) and not T.EOF do
    begin
      S := T.FieldAsInteger(0);
      K := Length(List);
      SetLength(List, K + 1);
      while (K > 0) and (List[K - 1] > S) do
      begin
        List[K] := List[K - 1];
        Dec(K);
      end;
      List[K] := S;
      T.Next;
    end;
  finally
    T.Free;
  end;
  I := Length(List);
  if I > 0 then
    Result := List[I div 2];
end;

function TProfiles.BestSongs(P: TProfile; MaxCount: integer): TSongScores;
var
  T: TSQLiteUniTable;
begin
  Result := nil;
  T := Query('SELECT s.[Artist], s.[Title], MAX(c.[Score]) FROM [us_scores] c JOIN [us_songs] s ON s.[ID] = c.[SongID] ' +
    'WHERE c.[ProfileID] = ? GROUP BY c.[SongID] ORDER BY 3 DESC LIMIT ?', [P.ID, MaxCount]);
  try
    while Assigned(T) and not T.EOF do
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := Default(TSongScore);
      Result[High(Result)].Artist := T.FieldAsString(0);
      Result[High(Result)].Title := T.FieldAsString(1);
      Result[High(Result)].Score := T.FieldAsInteger(2);
      Result[High(Result)].Profile := P;
      T.Next;
    end;
  finally
    T.Free;
  end;
end;

// One list for all difficulties. With the option "one entry per player" only
// the best score of everybody is in it.
function TProfiles.ScoresOf(Song: TSong; OnePerPlayer: boolean): TSongScores;
var
  T: TSQLiteUniTable;
  S: TSongScore;
  I: integer;
  Known: boolean;
begin
  Result := nil;
  if DataBase.DB = nil then
    Exit;
  T := Query('SELECT c.[rowid], c.[ProfileID], c.[Player], c.[Score], c.[Difficulty], c.[Date], p.[Name] ' +
    'FROM [us_scores] c JOIN [us_songs] s ON s.[ID] = c.[SongID] LEFT JOIN [us_profiles] p ON p.[ID] = c.[ProfileID] ' +
    'WHERE s.[Artist] = ? AND s.[Title] = ? ORDER BY c.[Score] DESC, c.[Date]', [Song.Artist, Song.Title]);
  try
    while Assigned(T) and not T.EOF do
    begin
      S := Default(TSongScore);
      S.Row := T.FieldAsInteger(0);
      if not T.FieldIsNull(1) then
        S.Profile := ByID(T.FieldAsInteger(1));
      S.Name := T.FieldAsString(2);
      if not T.FieldIsNull(6) then
        S.Name := T.FieldAsString(6);
      S.Score := T.FieldAsInteger(3);
      S.Level := EnsureRange(T.FieldAsInteger(4), 0, 2);
      if not T.FieldIsNull(5) then
        S.Date := T.FieldAsInteger(5);
      Known := false;
      if OnePerPlayer then
        for I := 0 to High(Result) do
          Known := Known or (UTF8CompareText(Result[I].Name, S.Name) = 0);
      if not Known then
      begin
        SetLength(Result, Length(Result) + 1);
        Result[High(Result)] := S;
      end;
      T.Next;
    end;
  finally
    T.Free;
  end;
end;

function TProfiles.AddScore(Song: TSong; Level, TrackCount, TrackMask: integer; P: TProfile; const Name: UTF8String; Score: integer): int64;
begin
  Result := DataBase.AddScore(Song, Level, TrackCount, TrackMask, Name, Score);
  if Assigned(P) and (Result > 0) then
  try
    DataBase.DB.ExecSQL('UPDATE [us_scores] SET [ProfileID] = ? WHERE [rowid] = ?', [P.ID, Result]);
    Inc(P.Songs);
  except
    on E: Exception do
      Log.LogError(E.Message, 'TProfiles.AddScore');
  end;
  ForgetStats;
end;

function StatKey(const Artist, Title: UTF8String): UTF8String;
begin
  Result := Artist + #1 + Title;
end;

function TProfiles.StatOf(Song: TSong): TSongStat;
var
  T: TSQLiteUniTable;
  S: TSongStat;
  I: integer;
begin
  if fStats = nil then
  begin
    fStats := TStringList.Create;
    fStats.CaseSensitive := true;
    fStats.UseLocale := false;
    if DataBase.DB <> nil then
    begin
      // SQLite takes the other columns from the row with the highest score
      T := Query('SELECT s.[Artist], s.[Title], s.[TimesPlayed], MAX(c.[Score]), c.[Player], p.[Name] ' +
        'FROM [us_songs] s LEFT JOIN [us_scores] c ON c.[SongID] = s.[ID] LEFT JOIN [us_profiles] p ON p.[ID] = c.[ProfileID] GROUP BY s.[ID]', []);
      try
        while Assigned(T) and not T.EOF do
        begin
          S := TSongStat.Create;
          S.Times := T.FieldAsInteger(2);
          if not T.FieldIsNull(3) then
          begin
            S.Best := T.FieldAsInteger(3);
            S.BestBy := T.FieldAsString(4);
            if not T.FieldIsNull(5) then
              S.BestBy := T.FieldAsString(5);
            S.Times := Max(1, S.Times);
          end;
          if S.Times > 0 then
            fStats.AddObject(StatKey(T.FieldAsString(0), T.FieldAsString(1)), S)
          else
            S.Free;
          T.Next;
        end;
      finally
        T.Free;
      end;
    end;
    fStats.Sorted := true;
  end;
  if fStats.Find(StatKey(Song.Artist, Song.Title), I) then
    Result := TSongStat(fStats.Objects[I])
  else
    Result := nil;
end;

procedure TProfiles.ForgetStats;
var
  I: integer;
begin
  if fStats = nil then
    Exit;
  for I := 0 to fStats.Count - 1 do
    fStats.Objects[I].Free;
  FreeAndNil(fStats);
end;

procedure TProfiles.SungNow;
var
  I: integer;
begin
  for I := SingerCount - 1 downto 0 do
    if Assigned(Singers[I]) then
    begin
      Singers[I].LastPlayed := DateTimeToUnix(Now);
      Save(Singers[I]);
      ToFront(Singers[I]);
    end;
end;

procedure ApplySingers;
var
  I, K, C: integer;
  Used: set of byte;
begin
  SingerCount := EnsureRange(SingerCount, 1, IMaxPlayerCount);
  PlayersPlay := SingerCount;
  for I := 0 to High(IPlayersVals) do
    if IPlayersVals[I] = PlayersPlay then
      Ini.Players := I;
  SetLength(Player, PlayersPlay);
  Used := [];
  for I := 0 to PlayersPlay - 1 do
  begin
    if Assigned(Singers[I]) then
    begin
      Player[I].Name := Singers[I].Name;
      Player[I].Level := Singers[I].Level;
      C := Singers[I].Color;
    end
    else
    begin
      Player[I].Name := Language.Translate('HUD_GUEST');
      Player[I].Level := 1;
      C := GuestColor;
    end;
    // two singers never have the same color
    K := 0;
    while (C in Used) and (K <= High(ProfileColors)) do
    begin
      C := ProfileColors[K];
      Inc(K);
    end;
    Include(Used, C);
    Ini.Name[I] := Player[I].Name;
    Ini.PlayerColor[I] := C;
    Ini.SingColor[I] := C;
    Ini.PlayerLevel[I] := Player[I].Level;
  end;
end;

procedure SaveSingers;
var
  I: integer;
  Line: string;
begin
  Line := '';
  for I := 0 to SingerCount - 1 do
  begin
    if I > 0 then
      Line := Line + ',';
    if Assigned(Singers[I]) then
      Line := Line + IntToStr(Singers[I].ID)
    else
      Line := Line + '0';
  end;
  Ini.LastSingers := Line;
  Ini.SaveValue('Game', 'LastSingers', Line);
end;

procedure RestoreSingers;
var
  Parts: TStringList;
  I: integer;
begin
  FillChar(Singers, SizeOf(Singers), 0);
  SingerCount := 0;
  Parts := TStringList.Create;
  try
    Parts.CommaText := Ini.LastSingers;
    for I := 0 to Min(Parts.Count, IMaxPlayerCount) - 1 do
    begin
      Singers[I] := Profiles.ByID(StrToIntDef(Parts[I], 0));
      SingerCount := I + 1;
    end;
  finally
    Parts.Free;
  end;
  // the first time: the names of the old game
  if SingerCount = 0 then
  begin
    SingerCount := IPlayersVals[Ini.Players];
    for I := 0 to SingerCount - 1 do
      Singers[I] := Profiles.Find(Ini.Name[I]);
  end;
  ApplySingers;
end;

end.

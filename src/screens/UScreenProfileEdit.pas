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

unit UScreenProfileEdit;

{*
 * Edit a player or create a new one. Choices apply at once; only the name is
 * checked when leaving, because two players may not have the same one.
 *}

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UCommon,
  UMenu,
  UPath,
  UProfiles,
  USong,
  UUIScreen,
  UUnicodeUtils;

type
  TScreenProfileEdit = class(TUIScreen)
    private
      fP: TProfile;
      fFresh: boolean;
      fManage: boolean;
      fParty: boolean;       // back to the party
      fOldName: UTF8String;
      fRow, fCol: integer;
      fCenter: array[0..5, 0..13] of single; // where the items are, to move between rows
      fMerge: integer;       // selected line of the merge list, -1 = closed
      fOthers: array of TProfile;
      fBest: TSongScores;
      fBestSongs: array of TSong;
      fMessage: UTF8String;
      function ColCount(Row: integer): integer;
      function Exists: boolean; // another player has this name
      function OtherOwner(Avatar: integer): TProfile;
      procedure Save;
      procedure SetPicture(const Name: UTF8String);
      procedure UsePicture(const FileName: IPath);
      procedure Run;
      procedure Leave;
      procedure Close(P: TProfile);
      procedure OpenMerge;
      procedure ChooseFile;
      procedure DrawSide;
      procedure DrawForm;
      procedure DrawAvatars(X, Y, W: single);
    protected
      procedure Paint; override;
      procedure Key(K: cardinal); override;
      procedure Typed(Ch: UCS4Char); override;
      procedure Clicked(ID: integer); override;
      procedure Hovered(ID: integer); override;
      procedure Answered(Tag: integer); override;
      procedure Say(var S: TSpoken); override;
      function BackSong: TSong; override;
      function WantsPreview: boolean; override;
    public
      constructor Create; override;
      procedure Open(P: TProfile; Manage: boolean; ForParty: boolean = false); // nil = new player
      procedure OnShow; override;
      procedure OnHide; override;
      destructor Destroy; override;
  end;

implementation

uses
  {$IFDEF MSWINDOWS}
  Windows,
  CommDlg,
  {$ENDIF}
  UAccessibility,
  sdl2,
  SDL2_image,
  Math,
  StrUtils,
  SysUtils,
  DateUtils,
  UCanvas,
  UGraphic,
  UImage,
  UIni,
  ULog,
  UMusic,
  UPathUtils,
  URenderer,
  USongs;

const
  ROW_NAME = 0;
  ROW_COLOR = 1;
  ROW_PICTURE = 2;
  ROW_AVATARS = 3;
  AVATAR_COLS = 6;
  AV = 176;       // size of one
  AV_STEP = 250;
  MAX_NAME = 20;
  ASK_MERGE = 1;
  ASK_HIDE = 2;
  MERGE_ID = 500;
  PHOTO_SIZE = 512;
  // buttons in the picture row
  bpLetter = 0;
  bpFile = 1;
  bpMerge = 2;
  bpHide = 3;

constructor TScreenProfileEdit.Create;
begin
  inherited;
  LettersWait := true; // the name is only one of the rows
  Back := bdRead;
  fMerge := -1;
end;

destructor TScreenProfileEdit.Destroy;
begin
  if fFresh then
    fP.Free;
  inherited;
end;

function TScreenProfileEdit.BackSong: TSong;
begin
  Result := Preview.Song;
  if (Result = nil) and (CatSongs.Selected >= 0) and (CatSongs.Selected <= High(CatSongs.Song)) then
    Result := CatSongs.Song[CatSongs.Selected];
end;

function TScreenProfileEdit.WantsPreview: boolean;
begin
  Result := not fManage;
end;

procedure TScreenProfileEdit.Open(P: TProfile; Manage: boolean; ForParty: boolean);
var
  I, K: integer;
begin
  fManage := Manage;
  fParty := ForParty;
  fMerge := -1;
  fMessage := '';
  fCol := 0;
  fFresh := P = nil;
  SetLength(fBest, 0);
  SetLength(fBestSongs, 0);
  if fFresh then
  begin
    fP := TProfile.Create;
    fP.Color := Profiles.FreeColor;
    fP.Level := 1;
    fRow := ROW_NAME;
    fOldName := '';
    Exit;
  end;
  fP := P;
  fRow := ROW_AVATARS;
  if P.Avatar >= 0 then
  begin
    fRow := ROW_AVATARS + P.Avatar div AVATAR_COLS;
    fCol := P.Avatar mod AVATAR_COLS;
  end;
  fOldName := P.Name;
  fBest := Profiles.BestSongs(P, 3);
  SetLength(fBestSongs, Length(fBest));
  for I := 0 to High(fBest) do
    for K := 0 to High(CatSongs.Song) do
      if (CatSongs.Song[K].Title = fBest[I].Title) and (CatSongs.Song[K].Artist = fBest[I].Artist) then
        fBestSongs[I] := CatSongs.Song[K];
end;

procedure TScreenProfileEdit.OnShow;
begin
  inherited;
  Typing := fRow = ROW_NAME;
end;

procedure TScreenProfileEdit.OnHide;
begin
  inherited;
end;

function TScreenProfileEdit.ColCount(Row: integer): integer;
begin
  case Row of
    ROW_NAME: Result := 1;
    ROW_COLOR: Result := Length(ProfileColors) + 3;
    ROW_PICTURE: Result := IfThen(fFresh, 2, 4);
  else
    Result := AVATAR_COLS;
  end;
end;

function TScreenProfileEdit.Exists: boolean;
begin
  Result := (Trim(fP.Name) <> '') and (Profiles.Find(fP.Name, fP) <> nil);
end;

function TScreenProfileEdit.OtherOwner(Avatar: integer): TProfile;
begin
  Result := Profiles.OwnerOf(Avatar);
  if Result = fP then
    Result := nil;
end;

procedure TScreenProfileEdit.Save;
var
  Typed_: UTF8String;
begin
  if fFresh then
    Exit;
  // a name that cannot stay is not written
  Typed_ := fP.Name;
  if (Trim(fP.Name) = '') or Exists then
    fP.Name := fOldName;
  fP.Name := Trim(fP.Name);
  Profiles.Save(fP);
  fP.Name := Typed_;
end;

procedure TScreenProfileEdit.SetPicture(const Name: UTF8String);
var
  Old: UTF8String;
begin
  Old := fP.Picture;
  fP.Picture := Name;
  Save;
  // a photo nobody uses any more
  if (Copy(Old, 1, 4) = 'own:') and (Old <> Name) then
    OwnPictureDir.Append(Copy(Old, 5, MaxInt)).DeleteFile;
end;

// cuts the middle out and keeps a copy in the game folder
procedure TScreenProfileEdit.UsePicture(const FileName: IPath);
var
  Raw, Img: PSDL_Surface;
  From: TSDL_Rect;
  Side: integer;
  Name: UTF8String;
  Saved: boolean;
begin
  fMessage := Tr('UI_PICTURE_BAD');
  Raw := IMG_Load(PChar(FileName.ToUTF8));
  if Raw = nil then
    Exit;
  Side := Min(Raw^.w, Raw^.h);
  Img := SDL_CreateRGBSurfaceWithFormat(0, Side, Side, 24, SDL_PIXELFORMAT_RGB24);
  if Img = nil then
  begin
    SDL_FreeSurface(Raw);
    Exit;
  end;
  From.x := (Raw^.w - Side) div 2;
  From.y := (Raw^.h - Side) div 2;
  From.w := Side;
  From.h := Side;
  SDL_SetSurfaceBlendMode(Raw, SDL_BLENDMODE_NONE);
  SDL_UpperBlit(Raw, @From, Img, nil);
  SDL_FreeSurface(Raw);
  ScaleImage(Img, PHOTO_SIZE, PHOTO_SIZE);
  OwnPictureDir.CreateDirectory(true);
  Name := Format('%d.png', [DateTimeToUnix(Now)]);
  Saved := IMG_SavePNG(Img, PChar(OwnPictureDir.Append(Name).ToUTF8)) = 0;
  SDL_FreeSurface(Img);
  if not Saved then
    Exit;
  SetPicture('own:' + Name);
  fMessage := '';
end;

procedure TScreenProfileEdit.ChooseFile;
{$IFDEF MSWINDOWS}
var
  Dialog: TOpenFileNameW;
  Name: array[0..1023] of WideChar;
  Filter: UnicodeString;
begin
  if SysUtils.GetEnvironmentVariable('USDX_HIDDEN') <> '' then // nobody could close it
    Exit;
  FillChar(Dialog, SizeOf(Dialog), 0);
  FillChar(Name, SizeOf(Name), 0);
  Filter := UnicodeString(UTF8String(Tr('UI_PICTURES'))) + #0'*.jpg;*.jpeg;*.png;*.webp;*.bmp'#0#0;
  Dialog.lStructSize := SizeOf(Dialog);
  Dialog.hwndOwner := GetActiveWindow;
  Dialog.lpstrFilter := PWideChar(Filter);
  Dialog.lpstrFile := @Name[0];
  Dialog.nMaxFile := Length(Name);
  Dialog.Flags := OFN_FILEMUSTEXIST or OFN_HIDEREADONLY or OFN_NOCHANGEDIR or OFN_EXPLORER;
  SDL_ShowCursor(1);
  if GetOpenFileNameW(@Dialog) then
    UsePicture(Path(UTF8Encode(UnicodeString(PWideChar(@Name[0])))));
end;
{$ELSE}
begin
  fMessage := Tr('UI_PICTURE_BAD');
end;
{$ENDIF}

// ---------------------------------------------------------------- actions

procedure TScreenProfileEdit.OpenMerge;
var
  I, K, N: integer;
  T: TProfile;

  // number of equal letters at the beginning
  function Alike(P: TProfile): integer;
  var
    A, B: UTF8String;
  begin
    A := UTF8UpperCase(P.Name);
    B := UTF8UpperCase(fP.Name);
    Result := 0;
    while (Result < Length(A)) and (Result < Length(B)) and (A[Result + 1] = B[Result + 1]) do
      Inc(Result);
  end;

begin
  SetLength(fOthers, 0);
  for I := 0 to Profiles.Count - 1 do
    if Profiles[I] <> fP then
    begin
      SetLength(fOthers, Length(fOthers) + 1);
      fOthers[High(fOthers)] := Profiles[I];
    end;
  // the most similar name first
  for I := 1 to High(fOthers) do
  begin
    T := fOthers[I];
    N := Alike(T);
    K := I - 1;
    while (K >= 0) and (Alike(fOthers[K]) < N) do
    begin
      fOthers[K + 1] := fOthers[K];
      Dec(K);
    end;
    fOthers[K + 1] := T;
  end;
  if Length(fOthers) > 0 then
    fMerge := 0
  else
    fMessage := Tr('UI_MERGE_NOBODY');
end;

procedure TScreenProfileEdit.Run;
var
  I: integer;
  Owner: TProfile;
begin
  fMessage := '';
  case fRow of
    ROW_NAME:
      if Exists then
        Exit
      else if fFresh and (Trim(fP.Name) <> '') then
        Leave
      else
      begin
        fRow := ROW_AVATARS;
        fCol := 0;
      end;
    ROW_COLOR:
      begin
        if fCol <= High(ProfileColors) then
          fP.Color := ProfileColors[fCol]
        else
          fP.Level := fCol - Length(ProfileColors);
        Save;
      end;
    ROW_PICTURE:
      case fCol of
        bpLetter: SetPicture('');
        bpFile: ChooseFile;
        bpMerge: OpenMerge;
        bpHide: Ask(Format(Tr('UI_HIDE_ASK'), [fP.Name]), Tr('UI_HIDE_INFO'), Tr('UI_HIDE_YES'), ASK_HIDE);
      end;
  else
    I := (fRow - ROW_AVATARS) * AVATAR_COLS + fCol;
    Owner := OtherOwner(I);
    if Owner = nil then
      SetPicture('set:' + AvatarNames[I]);
  end;
end;

procedure TScreenProfileEdit.Answered(Tag: integer);
var
  Into: TProfile;
begin
  if Tag = ASK_HIDE then
  begin
    Profiles.Hide(fP);
    fP := nil;
    Close(nil);
  end
  else
  begin
    Into := fOthers[fMerge];
    Profiles.Merge(fP, Into);
    fP := nil;
    Close(Into);
  end;
end;

procedure TScreenProfileEdit.Close(P: TProfile);
begin
  fMerge := -1;
  if fParty then
  begin
    ScreenParty.Edited(P);
    FadeTo(@ScreenParty, SoundLib.Back);
    Exit;
  end;
  ScreenPlayers.Edited(P);
  FadeTo(@ScreenPlayers, SoundLib.Back);
end;

procedure TScreenProfileEdit.Leave;
var
  P: TProfile;
begin
  if Trim(fP.Name) = '' then
  begin
    if fFresh then
    begin
      SetPicture(''); // removes a photo
      FreeAndNil(fP);
      fFresh := false;
      Close(nil);
      Exit;
    end;
    fP.Name := fOldName;
  end;
  if Exists then
  begin
    fRow := ROW_NAME;
    fCol := 0;
    Exit;
  end;
  fP.Name := Trim(fP.Name);
  P := fP;
  if fFresh then
  begin
    fFresh := false;
    Profiles.Add(P);
  end
  else
  begin
    fOldName := P.Name;
    Save;
  end;
  Close(P);
end;

procedure TScreenProfileEdit.Typed(Ch: UCS4Char);
var
  Chars: UCS4String;
begin
  if (fRow <> ROW_NAME) or (fP = nil) or (Ch < 32) or (Ch = 127) then
    Exit;
  Chars := UTF8ToUCS4String(fP.Name);
  if Length(Chars) > MAX_NAME then
    Exit;
  SetLength(Chars, 2);
  Chars[0] := Ch;
  Chars[1] := 0;
  fP.Name := TrimLeft(fP.Name + UCS4ToUTF8String(Chars));
end;

procedure TScreenProfileEdit.Key(K: cardinal);
var
  I, Best: integer;
  X: single;
  Chars: UCS4String;
begin
  if fP = nil then
    Exit;
  if fMerge >= 0 then
  begin
    case K of
      SDLK_UP, SDLK_LEFT: fMerge := Max(0, fMerge - 1);
      SDLK_DOWN, SDLK_RIGHT: fMerge := Min(High(fOthers), fMerge + 1);
      SDLK_RETURN: Ask(Format(Tr('UI_MERGE_ASK'), [fP.Name, fOthers[fMerge].Name]),
        Format(Tr('UI_MERGE_INFO'), [fP.Name, fOthers[fMerge].Name]), Tr('UI_MERGE_YES'), ASK_MERGE);
      SDLK_ESCAPE, SDLK_BACKSPACE: fMerge := -1;
    end;
    Exit;
  end;
  case K of
    SDLK_LEFT: if fCol > 0 then Dec(fCol);
    SDLK_RIGHT: if fCol < ColCount(fRow) - 1 then Inc(fCol);
    SDLK_UP, SDLK_DOWN:
      begin
        X := fCenter[fRow, fCol];
        if K = SDLK_UP then
          fRow := Max(0, fRow - 1)
        else
          fRow := Min(ROW_AVATARS + High(AvatarNames) div AVATAR_COLS, fRow + 1);
        Best := 0;
        for I := 1 to ColCount(fRow) - 1 do
          if Abs(fCenter[fRow, I] - X) < Abs(fCenter[fRow, Best] - X) then
            Best := I;
        fCol := Best;
      end;
    SDLK_RETURN: Run;
    SDLK_BACKSPACE:
      if fRow = ROW_NAME then
      begin
        Chars := UTF8ToUCS4String(fP.Name);
        if Length(Chars) > 1 then
        begin
          SetLength(Chars, Length(Chars) - 1);
          Chars[High(Chars)] := 0;
          fP.Name := UCS4ToUTF8String(Chars);
        end;
      end
      else
        Leave;
    SDLK_ESCAPE:
      begin
        if Exists then
          fP.Name := IfThen(fFresh, '', fOldName); // takes it back
        Leave;
      end;
  end;
  Typing := (fP <> nil) and (fRow = ROW_NAME);
end;

// zones: row * 20 + column
procedure TScreenProfileEdit.Hovered(ID: integer);
begin
  if ID >= MERGE_ID then
    fMerge := Min(High(fOthers), ID - MERGE_ID)
  else if fMerge < 0 then
  begin
    // the name field keeps the keyboard until something else is clicked
    if (fRow = ROW_NAME) then
      Exit;
    if ID div 20 = ROW_NAME then
      Exit;
    fRow := ID div 20;
    fCol := ID mod 20;
  end;
end;

procedure TScreenProfileEdit.Clicked(ID: integer);
begin
  if ID >= MERGE_ID then
  begin
    fMerge := Min(High(fOthers), ID - MERGE_ID);
    Key(SDLK_RETURN);
  end
  else if fMerge >= 0 then
    fMerge := -1
  else
  begin
    fRow := ID div 20;
    fCol := ID mod 20;
    if fRow <> ROW_NAME then
      Run;
    Typing := (fP <> nil) and (fRow = ROW_NAME);
  end;
end;

// ---------------------------------------------------------------- drawing

procedure TScreenProfileEdit.DrawSide;
var
  I: integer;
  Y: single;
  S: UTF8String;
begin
  Portrait(fP.Texture, FaceName(fP.Name), UIEdge, 196, 300, fP.Col);
  if fFresh then
    Exit;
  S := Format(Tr('UI_SUNG'), [SongsText(fP.Songs)]);
  if fP.Songs = 1 then
    S := Tr('UI_SUNG_1');
  TextMid(S, UIEdge, 548, 30, wtBold, White);
  Y := 592;
  for I := 0 to High(fBest) do
  begin
    if Assigned(fBestSongs[I]) then
      Cover(fBestSongs[I], UIEdge, Y, 72, 10)
    else
      Portrait(nil, fBest[I].Title, UIEdge, Y, 72, RGB($474747));
    TextMid(FitText(StringReplace(fBest[I].Title, ' [DUET]', '', [rfIgnoreCase]), 250, 26, wtLabel), UIEdge + 88, Y + 20, 26, wtLabel, White);
    TextMid(Thousands(fBest[I].Score), UIEdge + 88, Y + 52, 26, wtBold, White);
    Y := Y + 88;
  end;
end;

procedure TScreenProfileEdit.DrawAvatars(X, Y, W: single);
var
  I: integer;
  Stride, AX, AY: single;
  Owner: TProfile;
  Col: TRGB;
  Tex: TTexture;
begin
  Stride := W / AVATAR_COLS;
  for I := 0 to High(AvatarNames) do
  begin
    AX := X + (I mod AVATAR_COLS) * Stride;
    AY := Y + (I div AVATAR_COLS) * AV_STEP;
    Owner := OtherOwner(I);
    Col := fP.Col;
    if Assigned(Owner) then
      Col := Owner.Col;
    if (fRow = ROW_AVATARS + I div AVATAR_COLS) and (fCol = I mod AVATAR_COLS) and (fMerge < 0) then
      FocusRing(AX, AY, AV, AV, 36);
    Tex := AvatarTexture(I);
    Portrait(Tex, AvatarNames[I], AX, AY, AV, Col);
    if Assigned(Owner) then
    begin
      Box(AX, AY, AV, AV, 36, Black, 0.66);
      TextMid(FitText(Owner.Name, AV + 20, 26, wtLabel), AX + AV / 2, AY + AV + 24, 26, wtLabel, White, 0.85, alCenter);
    end
    else if fP.Avatar = I then
    begin
      Box(AX + AV - 37, AY - 17, 54, 54, 27, Black);
      Box(AX + AV - 32, AY - 12, 44, 44, 22, White);
      Tick(AX + AV - 21, AY - 1, 22, Black);
      TextMid(Tr('UI_CHOSEN'), AX + AV / 2, AY + AV + 24, 26, wtLabel, White, 1, alCenter);
    end;
    fCenter[ROW_AVATARS + I div AVATAR_COLS, I mod AVATAR_COLS] := AX + AV / 2;
    Zone(AX, AY, AV, AV + 40, (ROW_AVATARS + I div AVATAR_COLS) * 20 + I mod AVATAR_COLS);
  end;
end;

procedure TScreenProfileEdit.DrawForm;
const
  Levels: array[0..2] of string = ('UI_EASY', 'UI_MEDIUM', 'UI_HARD');
  Buttons: array[0..3] of string = ('UI_LETTER', 'UI_CHOOSE_FILE', 'UI_MERGE', 'UI_HIDE');
var
  I: integer;
  X, Y, W, Gap, Sw, Size, Pad, Need, NameX: single;
  Ink: TRGB;

  function PillW(const S: UTF8String): single;
  begin
    Result := TextW(S, Size) + 2 * Pad;
  end;

  procedure Pill(const S: UTF8String; Row, Col: integer; Selected: boolean);
  var
    PW: single;
  begin
    PW := PillW(S);
    if (fRow = Row) and (fCol = Col) and (fMerge < 0) then
      FocusRing(X, Y, PW, 60, 30);
    if Selected then
    begin
      Box(X, Y, PW, 60, 30, White);
      TextMid(S, X + Pad, Y + 30, Size, wtLabel, Black);
    end
    else
    begin
      if (fRow = Row) and (fCol = Col) then
        Box(X, Y, PW, 60, 30, White, 0.22)
      else
        Box(X, Y, PW, 60, 30, White, 0.15);
      TextMid(S, X + Pad, Y + 30, Size, wtLabel, White);
    end;
    fCenter[Row, Col] := X + PW / 2;
    Zone(X, Y, PW, 60, Row * 20 + Col);
    X := X + PW + Gap;
  end;

begin
  X := 500;
  W := UIW - UIEdge - X;
  Gap := (UIW - 1440) * 0.0208 + 6;

  // name
  Y := 196;
  if (fRow = ROW_NAME) and (fMerge < 0) then
    FocusRing(X, Y, W, 92, 22);
  Box(X, Y, W, 92, 22, White, 0.15);
  NameX := X + 30;
  if fP.Name = '' then
    TextMid(Tr('UI_TYPE_NAME'), NameX + 14, Y + 46, 52, wtLabel, White, 0.75)
  else
  begin
    TextMid(fP.Name, NameX, Y + 46, 52, wtBold, White);
    NameX := NameX + TextW(fP.Name, 52, wtBold) + 8;
  end;
  if (fRow = ROW_NAME) and ((SDL_GetTicks div 550) mod 2 = 0) then
    Box(NameX, Y + 18, 5, 56, 0, FocusColor);
  fCenter[ROW_NAME, 0] := X;
  Zone(X, Y, W, 92, 0);

  // color and difficulty
  Y := 316;
  Sw := (UIW - 1440) * 0.0522 + 35;
  for I := 0 to High(ProfileColors) do
  begin
    if (fRow = ROW_COLOR) and (fCol = I) and (fMerge < 0) then
      FocusRing(X, Y + (60 - Sw) / 2, Sw, Sw, 17);
    Box(X, Y + (60 - Sw) / 2, Sw, Sw, 17, ProfileColor(I));
    Ink := InkOn(ProfileColor(I));
    if fP.Color = ProfileColors[I] then
      Tick(X + (Sw - 34) / 2, Y + 13, 34, Ink);
    fCenter[ROW_COLOR, I] := X + Sw / 2;
    Zone(X, Y, Sw, 60, ROW_COLOR * 20 + I);
    X := X + Sw + Gap;
  end;
  Size := 28;
  Pad := Gap + 8;
  repeat
    Need := TextW(Tr('UI_LEVEL'), Size) + Gap;
    for I := 0 to 2 do
      Need := Need + PillW(Tr(Levels[I])) + Gap;
    if (X + Need - Gap <= UIW - UIEdge) or (Size <= 22) then
      Break;
    Size := Size - 2;
    Pad := Max(12, Pad - 3);
  until false;
  X := Max(X, UIW - UIEdge - Need + Gap);
  TextMid(Tr('UI_LEVEL'), X, Y + 30, Size, wtLabel, White);
  X := X + TextW(Tr('UI_LEVEL'), Size) + Gap;
  for I := 0 to 2 do
    Pill(Tr(Levels[I]), ROW_COLOR, Length(ProfileColors) + I, fP.Level = I);

  // picture, merge, hide
  Y := 404;
  X := 500;
  Size := 28;
  Pad := Gap + 8;
  repeat
    Need := -Gap;
    for I := 0 to ColCount(ROW_PICTURE) - 1 do
      Need := Need + PillW(Tr(Buttons[I])) + Gap;
    if (Need <= W) or (Size <= 22) then
      Break;
    Size := Size - 2;
    Pad := Max(12, Pad - 3);
  until false;
  for I := 0 to ColCount(ROW_PICTURE) - 1 do
  begin
    if I = bpMerge then
      X := UIW - UIEdge - PillW(Tr(Buttons[bpMerge])) - Gap - PillW(Tr(Buttons[bpHide]));
    Pill(Tr(Buttons[I]), ROW_PICTURE, I, ((I = bpLetter) and (fP.Picture = '')) or ((I = bpFile) and (Copy(fP.Picture, 1, 4) = 'own:')));
  end;

  DrawAvatars(500, 508, W + (W / AVATAR_COLS - AV) * 0.5);
end;

procedure TScreenProfileEdit.Say(var S: TSpoken);
var
  I: integer;
  Owner: TProfile;
  Chosen: boolean;
begin
  if fP = nil then
    Exit;
  S.Note := fMessage;
  if fMerge >= 0 then
  begin
    S.Focus := AccNth(fOthers[fMerge].Name, fMerge + 1, Length(fOthers));
    Exit;
  end;
  Chosen := false;
  case fRow of
    ROW_NAME:
      begin
        S.Focus := fP.Name;
        if fP.Name = '' then
          S.Focus := Tr('UI_TYPE_NAME');
        if Exists then
          S.Note := Tr('UI_NAME_TAKEN');
      end;
    ROW_COLOR:
      if fCol <= High(ProfileColors) then
      begin
        S.Focus := Format(Tr('ACC_COLOR'), [fCol + 1, Length(ProfileColors)]);
        Chosen := fP.Color = ProfileColors[fCol];
      end
      else
      begin
        S.Focus := Tr('UI_LEVEL') + ': ' + Tr(LevelNames[fCol - Length(ProfileColors)]);
        Chosen := fP.Level = fCol - Length(ProfileColors);
      end;
    ROW_PICTURE:
      case fCol of
        bpLetter: S.Focus := Tr('UI_LETTER');
        bpFile: S.Focus := Tr('UI_CHOOSE_FILE');
        bpMerge: S.Focus := Tr('UI_MERGE');
        bpHide: S.Focus := Tr('UI_HIDE');
      end;
  else
    I := (fRow - ROW_AVATARS) * AVATAR_COLS + fCol;
    S.Focus := Format(Tr('ACC_PICTURE'), [I + 1, Length(AvatarNames)]);
    Owner := OtherOwner(I);
    if Assigned(Owner) then
      AccAppend(S.Focus, Format(Tr('UI_TAKEN_BY'), [Owner.Name]));
    Chosen := fP.Avatar = I;
  end;
  if Chosen then
    AccAppend(S.Focus, Tr('UI_CHOSEN'), ', ');
end;

procedure TScreenProfileEdit.Paint;
var
  I, First, Rows: integer;
  Y: single;
  Info: UTF8String;
  Owner: TProfile;
begin
  if fP = nil then
    Exit;
  if fFresh then
    Headline(Tr('UI_NEW_PLAYER'), 66)
  else
    Headline(Tr('UI_EDIT_PLAYER'), 66);
  DrawSide;
  DrawForm;

  Info := fMessage;
  Owner := nil;
  if fRow >= ROW_AVATARS then
    Owner := OtherOwner((fRow - ROW_AVATARS) * AVATAR_COLS + fCol);
  if Exists then
    Info := Tr('UI_NAME_TAKEN')
  else if Assigned(Owner) and (Info = '') then
    Info := Format(Tr('UI_TAKEN_BY'), [Owner.Name]);
  TextMid(Info, UIEdge, 1030, 28, wtLabel, White);

  if fMerge >= 0 then
  begin
    Rows := Min(6, Length(fOthers));
    First := Max(0, Min(fMerge - 2, Length(fOthers) - Rows));
    Y := Panel(Format(Tr('UI_MERGE_TITLE'), [fP.Name]), Rows, 80, Tr('UI_MERGE_HELP'));
    for I := First to First + Rows - 1 do
    begin
      PanelRow(Y, 80, I = fMerge, '', '', MERGE_ID + I);
      Portrait(fOthers[I].Texture, FaceName(fOthers[I].Name), UIW - UIEdge - PANEL_W + 50, Y + 10, 60, fOthers[I].Col);
      if I = fMerge then
        TextMid(fOthers[I].Name, UIW - UIEdge - PANEL_W + 130, Y + 40, 34, wtLabel, Black)
      else
        TextMid(fOthers[I].Name, UIW - UIEdge - PANEL_W + 130, Y + 40, 34, wtLabel, White);
      Y := Y + 80;
    end;
    Hint(Tr('HUD_ENTER'), Tr('HUD_CHOOSE'), SDLK_RETURN);
    Hint('Esc', Tr('UI_CANCEL'), SDLK_ESCAPE);
  end
  else
  begin
    if fRow = ROW_NAME then
      Hint(Tr('HUD_ENTER'), Tr('HUD_CONTINUE'), SDLK_RETURN)
    else if Owner = nil then
      Hint(Tr('HUD_ENTER'), Tr('HUD_CHOOSE'), SDLK_RETURN);
    if fFresh and (Trim(fP.Name) = '') then
      Hint('Esc', Tr('UI_CANCEL'), SDLK_ESCAPE)
    else
      Hint('Esc', Tr('HUD_DONE'), SDLK_ESCAPE);
  end;
  DrawHints;
end;

end.

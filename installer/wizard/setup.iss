; UltraStar 2027 installer. Built by build.sh, which prepares the files and passes the defines.
; Written in December 2026 by Claude (Anthropic's AI) for an unofficial fork of UltraStar Deluxe.
; GPL-2.0-or-later, WITHOUT ANY WARRANTY, see LICENSE.
;
; The installer has the game and nothing else. If the player wants them, three free
; songs are loaded from the UltraStar project, see loading.iss. A failed download
; never stops the installation.

#ifndef Version
  #error Run build.sh
#endif
#ifdef Test
  #define Name "UltraStar 2027 Test"
  #define Id "{{0E1A7A55-5D0B-4C49-9C0E-20270000FFFF}"
#else
  #define Name "UltraStar 2027"
  #define Id "{{7B8E4C1D-93A2-4F5E-8D6B-202700000001}"
#endif

[Setup]
AppId={#Id}
AppName={#Name}
AppVersion={#Version}
AppVerName={#Name} {#Version}
AppPublisher=UltraStar 2027 (unofficial fork)
AppCopyright=UltraStar Deluxe authors and contributors, GPL-2.0-or-later
AppPublisherURL=https://github.com/{#Repo}
VersionInfoVersion={#Version}
DefaultDirName={localappdata}\Programs\{#Name}
DefaultGroupName={#Name}
DisableProgramGroupPage=yes
DisableWelcomePage=no
DisableDirPage=no
; no administrator: the game writes scores and settings into its own folder
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0.17763
OutputDir={#Out}
OutputBaseFilename=UltraStar-2027-Setup-{#Version}
SetupIconFile=..\..\icons\ultrastardx.ico
UninstallDisplayIcon={app}\ultrastardx.exe
UninstallFilesDir={app}\uninstall
WizardStyle=modern dynamic
WizardSizePercent=130,115
WizardImageFile=side.png
WizardSmallImageFile=small.png
WizardImageFileDynamicDark=side.png
WizardSmallImageFileDynamicDark=small.png
Compression=lzma2/max
SolidCompression=yes
RestartApplications=no
; the language of Windows, without a question
ShowLanguageDialog=auto

[Languages]
Name: "en"; MessagesFile: "compiler:Default.isl"
Name: "de"; MessagesFile: "compiler:Languages\German.isl"

#include "texts.iss"

[InstallDelete]
; from the version before
Type: filesandordirs; Name: "{app}\languages"

[Files]
Source: "{#Stage}\game\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Dirs]
Name: "{code:SongsDir}"; Flags: uninsneveruninstall

[Icons]
Name: "{group}\{#Name}"; Filename: "{app}\ultrastardx.exe"; WorkingDir: "{app}"
Name: "{group}\{cm:IconSongs}"; Filename: "{code:SongsDir}"
Name: "{autodesktop}\{#Name}"; Filename: "{app}\ultrastardx.exe"; WorkingDir: "{app}"; Check: WantDesktop

[Run]
Filename: "{app}\ultrastardx.exe"; Description: "{cm:RunGame}"; WorkingDir: "{app}"; Flags: postinstall skipifsilent nowait
Filename: "{app}\ultrastardx.exe"; WorkingDir: "{app}"; Flags: nowait; Check: IsUpdate

[UninstallDelete]
Type: filesandordirs; Name: "{app}\cache"
Type: files; Name: "{app}\Error.log"
Type: files; Name: "{app}\update.ini"

[Code]
#include "loading.iss"

var
  SongsPage, FoldersPage, MorePage: TWizardPage;
  FreeBox, AdvancedBox, DesktopBox, UpdatesBox: TNewCheckBox;
  SongsEdit, CollectionEdit: TNewEdit;

function IsUpdate: Boolean;
begin
  Result := ExpandConstant('{param:update|0}') = '1';
end;

// there was a wizard before, so its settings stay
function Again: Boolean;
begin
  Result := FileExists(ExpandConstant('{app}\config.ini'));
end;

function SongsDir(Param: String): String;
begin
  Result := KnownSongsDir(ExpandConstant('{app}'));
  if Result = '' then
    Result := RemoveBackslashUnlessRoot(Trim(SongsEdit.Text));
end;

function WantDesktop: Boolean;
begin
  Result := DesktopBox.Checked and not IsUpdate;
end;

procedure BrowseFor(Edit: TNewEdit);
var
  Dir: String;
begin
  Dir := Edit.Text;
  if BrowseForFolder(CustomMessage('FolderPick'), Dir, True) then
    Edit.Text := Dir;
end;

procedure BrowseSongs(Sender: TObject);
begin
  BrowseFor(SongsEdit);
end;

procedure BrowseCollection(Sender: TObject);
begin
  BrowseFor(CollectionEdit);
end;

function AddFolder(Page: TWizardPage; var Y: Integer; const Text: String; OnBrowse: TNotifyEvent): TNewEdit;
var
  Button: TNewButton;
begin
  Button := TNewButton.Create(Page);
  Button.Parent := Page.Surface;
  Button.Caption := SetupMessage(msgButtonBrowse);
  Button.Width := WizardForm.CalculateButtonWidth([Button.Caption]);
  Button.Height := ScaleY(23);
  Button.Left := Page.SurfaceWidth - Button.Width;
  Button.Top := Y;
  Button.Anchors := [akTop, akRight];
  Button.OnClick := OnBrowse;
  Result := TNewEdit.Create(Page);
  Result.Parent := Page.Surface;
  Result.Top := Y;
  Result.Width := Button.Left - ScaleX(8);
  Result.Anchors := [akLeft, akTop, akRight];
  Result.Text := Text;
  Y := Y + ScaleY(36);
end;

// songs of the original game on this computer are used as well, nothing in there is changed
function FoundCollection: String;
begin
  Result := ExpandConstant('{param:collection|?}');
  if Result <> '?' then
    Exit;
  Result := ExpandConstant('{commonpf32}\UltraStar Deluxe\songs');
  if not DirExists(Result) then
    Result := ExpandConstant('{commonpf64}\UltraStar Deluxe\songs');
  if not DirExists(Result) then
    Result := '';
end;

procedure InitializeWizard;
var
  Y: Integer;
  Music: String;
begin
  InitShared;

  SongsPage := CreateCustomPage(wpWelcome, CustomMessage('SongsTitle'), CustomMessage('SongsSub'));
  Y := 0;
  FreeBox := AddBox(SongsPage, Y, CustomMessage('FreeBox'), CustomMessage('FreeInfo'), ExpandConstant('{param:extras|songs}') = 'songs');
  AddBold(SongsPage, Y, CustomMessage('OwnTitle'));
  Y := Y - ScaleY(6);
  AddText(SongsPage, Y, CustomMessage('SongsOwn'), 0);
  Y := Y + ScaleY(8);
  AdvancedBox := AddBox(SongsPage, Y, CustomMessage('AdvancedBox'), '', False);

  FoldersPage := CreateCustomPage(wpSelectDir, CustomMessage('FoldersTitle'), CustomMessage('FoldersSub'));
  Y := 0;
  AddText(FoldersPage, Y, CustomMessage('FoldersSongs'), 0);
  Music := GetShellFolderByCSIDL($000D, False);
  if Music = '' then
    Music := ExpandConstant('{userdocs}');
  SongsEdit := AddFolder(FoldersPage, Y, ExpandConstant('{param:songs|' + AddBackslash(Music) + '{#Name}\songs}'), @BrowseSongs);
  Y := Y + ScaleY(12);
  AddText(FoldersPage, Y, CustomMessage('FoldersCollection'), 0);
  CollectionEdit := AddFolder(FoldersPage, Y, FoundCollection, @BrowseCollection);

  MorePage := CreateCustomPage(FoldersPage.ID, CustomMessage('MoreTitle'), CustomMessage('MoreSub'));
  Y := 0;
  UpdatesBox := AddBox(MorePage, Y, CustomMessage('UpdatesBox'), CustomMessage('UpdatesInfo'), True);
  DesktopBox := AddBox(MorePage, Y, CustomMessage('DesktopBox'), '', ExpandConstant('{param:desktop|1}') = '1');
end;

function ShouldSkipPage(PageID: Integer): Boolean;
begin
  Result := False;
  if (PageID = wpSelectDir) or (PageID = MorePage.ID) then
    Result := not AdvancedBox.Checked
  else if PageID = FoldersPage.ID then
    Result := not AdvancedBox.Checked or Again;
end;

// never over another UltraStar: its scores and settings would be taken over or lost
function ForeignGame: Boolean;
begin
  Result := FileExists(ExpandConstant('{app}\ultrastardx.exe')) and not FileExists(ExpandConstant('{app}\update.ini'));
end;

function NextButtonClick(CurPageID: Integer): Boolean;
var
  S: String;
begin
  Result := True;
  if (CurPageID = wpSelectDir) and ForeignGame then
  begin
    MsgBox(CustomMessage('ForeignGame'), mbError, MB_OK);
    Result := False;
  end
  else if CurPageID = FoldersPage.ID then
  begin
    S := RemoveBackslashUnlessRoot(Trim(SongsEdit.Text));
    SongsEdit.Text := S;
    if (Length(S) < 4) or ((Copy(S, 2, 2) <> ':\') and (Copy(S, 1, 2) <> '\\')) then
    begin
      MsgBox(CustomMessage('BadFolder'), mbError, MB_OK);
      Result := False;
    end
    else if (Trim(CollectionEdit.Text) <> '') and not DirExists(Trim(CollectionEdit.Text)) then
    begin
      MsgBox(CustomMessage('NoCollection'), mbError, MB_OK);
      Result := False;
    end;
  end;
end;

function UpdateReadyMemo(Space, NewLine, MemoUserInfoInfo, MemoDirInfo, MemoTypeInfo, MemoComponentsInfo, MemoGroupInfo, MemoTasksInfo: String): String;
begin
  Result := MemoDirInfo + NewLine + NewLine + CustomMessage('MemoSongs') + NewLine + Space + SongsDir('') + NewLine;
  if not Again and (Trim(CollectionEdit.Text) <> '') then
    Result := Result + Space + Trim(CollectionEdit.Text) + ' ' + CustomMessage('MemoCollection') + NewLine;
  if FreeBox.Checked then
    Result := Result + NewLine + CustomMessage('MemoLoad') + NewLine + Space + CustomMessage('MemoFree') + NewLine
  // what is missing in the game then, also for whoever only clicks through
  else if not Again then
    Result := Result + NewLine + CustomMessage('MemoWithout') + NewLine + Space + CustomMessage('NoFree') + NewLine;
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  I: Integer;
  F: TFileStream;
  Exe: String;
begin
  Result := '';
  if ForeignGame then
  begin
    Result := CustomMessage('ForeignGame');
    Exit;
  end;
  // the game that has started this update is still ending
  Exe := ExpandConstant('{app}\ultrastardx.exe');
  if IsUpdate and FileExists(Exe) then
    for I := 1 to 60 do
    begin
      try
        F := TFileStream.Create(Exe, fmOpenReadWrite or fmShareExclusive);
        F.Free;
        Break;
      except
        Sleep(500);
      end;
    end;
end;

procedure Put(var L: TArrayOfString; const S: String);
begin
  SetArrayLength(L, GetArrayLength(L) + 1);
  L[GetArrayLength(L) - 1] := S;
end;

procedure WriteConfig;
var
  L: TArrayOfString;
  Songs: String;
begin
  Songs := SongsDir('');
  if not Again then
  begin
    Put(L, '[Game]');
    if ActiveLanguage = 'de' then
      Put(L, 'Language=German')
    else
      Put(L, 'Language=English');
    if UpdatesBox.Checked then
      Put(L, 'Updates=1')
    else
      Put(L, 'Updates=0');
    Put(L, '[Directories]');
    if Trim(CollectionEdit.Text) <> '' then
      Put(L, 'SongDir1=' + RemoveBackslashUnlessRoot(Trim(CollectionEdit.Text)));
    Put(L, 'SongDir2=' + Songs);
    SaveStringsToUTF8FileWithoutBOM(ExpandConstant('{app}\config.ini'), L, False);
  end;
  SaveSongsDir(ExpandConstant('{app}'), Songs);
  SaveStringToFile(ExpandConstant('{app}\update.ini'), '[Update]' + #13#10 + 'Repo={#Repo}' + #13#10, False);
end;

procedure CurStepChanged(CurStep: TSetupStep);
begin
  if CurStep <> ssPostInstall then
    Exit;
  WriteConfig;
  if FreeBox.Checked and not IsUpdate then
    LoadFree(SongsDir(''));
end;

procedure CurPageChanged(CurPageID: Integer);
begin
  if CurPageID = wpFinished then
    ShowFailed;
end;

// ---------------------------------------------------------------- uninstall

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var
  App: String;
begin
  App := ExpandConstant('{app}');
  if CurUninstallStep = usPostUninstall then
  begin
    if not UninstallSilent and (MsgBox(CustomMessage('UninstallData'), mbConfirmation, MB_YESNO or MB_DEFBUTTON2) = IDYES) then
    begin
      DeleteFile(App + '\Ultrastar.db');
      DeleteFile(App + '\config.ini');
      DeleteFile(App + '\songs-folder.txt');
      DelTree(App + '\playlists', True, True, True);
      DelTree(App + '\screenshots', True, True, True);
      DelTree(App + '\avatars', True, True, True);
    end;
    // these only go if they are empty
    RemoveDir(App + '\songs');
    RemoveDir(App + '\playlists');
    RemoveDir(App + '\screenshots');
    RemoveDir(App);
  end;
end;

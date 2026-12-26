// Pascal code for setup.iss: controls, and loading the free songs.
//
// They come from the collection of the UltraStar project, a fixed state of it,
// and every file is checked with its SHA-256, see songs.iss.

const
  SONGS_URL = 'https://raw.githubusercontent.com/UltraStar-Deluxe/songs/c9246c799050acec96a03183df4b85493d283d51/Creative%20Commons/';

var
  DownloadPage: TDownloadWizardPage;
  Aborted: Boolean;
  Failed: String;

// ---------------------------------------------------------------- controls

procedure InitShared;
begin
  DownloadPage := CreateDownloadPage(CustomMessage('LoadTitle'), CustomMessage('LoadSub'), nil);
end;

procedure AddText(Page: TWizardPage; var Y: Integer; const Text: String; Indent: Integer);
var
  T: TNewStaticText;
begin
  T := TNewStaticText.Create(Page);
  T.Parent := Page.Surface;
  T.AutoSize := False;
  T.WordWrap := True;
  T.ShowAccelChar := False;
  T.Left := ScaleX(Indent);
  T.Top := Y;
  T.Width := Page.SurfaceWidth - T.Left;
  T.Anchors := [akLeft, akTop, akRight];
  T.Caption := Text;
  T.AdjustHeight;
  Y := T.Top + T.Height + ScaleY(10);
end;

procedure AddBold(Page: TWizardPage; var Y: Integer; const Text: String);
begin
  AddText(Page, Y, Text, 0);
  TNewStaticText(Page.Surface.Controls[Page.Surface.ControlCount - 1]).Font.Style := [fsBold];
  TNewStaticText(Page.Surface.Controls[Page.Surface.ControlCount - 1]).AdjustHeight;
end;

function AddBox(Page: TWizardPage; var Y: Integer; const Text, Info: String; Checked: Boolean): TNewCheckBox;
begin
  Result := TNewCheckBox.Create(Page);
  Result.Parent := Page.Surface;
  Result.Top := Y;
  Result.Width := Page.SurfaceWidth;
  Result.Height := ScaleY(20);
  Result.Anchors := [akLeft, akTop, akRight];
  Result.Caption := Text;
  Result.Font.Style := [fsBold];
  Result.Checked := Checked;
  Y := Y + ScaleY(22);
  if Info <> '' then
    AddText(Page, Y, Info, 19)
  else
    Y := Y + ScaleY(6);
end;

// ---------------------------------------------------------------- files

// a file of its own, because the game may change config.ini
function KnownSongsDir(const App: String): String;
var
  L: TArrayOfString;
begin
  Result := '';
  if LoadStringsFromFile(App + '\songs-folder.txt', L) and (GetArrayLength(L) > 0) then
    Result := L[0];
end;

procedure SaveSongsDir(const App, Dir: String);
var
  L: TArrayOfString;
begin
  SetArrayLength(L, 1);
  L[0] := Dir;
  SaveStringsToUTF8File(App + '\songs-folder.txt', L, False);
end;

function Fetch(Url: String; const Name, Sha256: String): Boolean;
var
  Hash: String;
begin
  Result := False;
  if Aborted then
    Exit;
  Hash := Sha256;
#ifdef Test
  if ExpandConstant('{param:offline|0}') = '1' then
    Url := 'https://127.0.0.1:9/' + Name;
  if (ExpandConstant('{param:badhash|0}') = '1') and (Hash <> '') then
    Hash := '0000000000000000000000000000000000000000000000000000000000000000';
#endif
  Log('Loading ' + Url);
  DownloadPage.Clear;
  DownloadPage.Add(Url, Name, Hash);
  DownloadPage.Show;
  try
    try
      DownloadPage.Download;
      Result := True;
    except
      Aborted := DownloadPage.AbortedByUser;
      Log('Not loaded: ' + GetExceptionMessage);
    end;
  finally
    DownloadPage.Hide;
  end;
end;

// ---------------------------------------------------------------- the free songs

function CopyFolder(const From, Dest: String): Boolean;
var
  F: TFindRec;
begin
  Result := FindFirst(From + '\*', F);
  if Result then
    try
      repeat
        if F.Attributes and FILE_ATTRIBUTE_DIRECTORY = 0 then
          Result := FileCopy(From + '\' + F.Name, Dest + '\' + F.Name, False) and Result;
      until not FindNext(F);
    finally
      FindClose(F);
    end;
end;

// one file after the other; a song appears only when it is complete
function LoadSong(const Songs, Name, Files: String): Boolean;
var
  Rest, Item, Part, Dir, Url: String;
  P: Integer;
begin
  Result := True;
  if DirExists(Songs + '\' + Name) then
    Exit;
  Dir := ExpandConstant('{tmp}\song');
  DelTree(Dir, True, True, True);
  ForceDirectories(Dir);
  Url := Name;
  StringChangeEx(Url, ' ', '%20', True);
  Rest := Files;
  while Result and (Rest <> '') do
  begin
    P := Pos(' ', Rest + ' ');
    Item := Copy(Rest, 1, P - 1);
    Delete(Rest, 1, P);
    Part := Copy(Item, 1, Pos('=', Item) - 1);
    Delete(Item, 1, Pos('=', Item));
    Result := Fetch(SONGS_URL + Url + '/' + Part, Part, Item) and FileCopy(ExpandConstant('{tmp}\') + Part, Dir + '\' + Part, False);
    DeleteFile(ExpandConstant('{tmp}\') + Part);
  end;
  if Result then
  begin
    Result := ForceDirectories(Songs + '\' + Name) and CopyFolder(Dir, Songs + '\' + Name);
    if not Result then
      DelTree(Songs + '\' + Name, True, True, True);
  end;
end;

#include "songs.iss"

procedure LoadFree(const Songs: String);
begin
  if LoadFreeSongs(Songs) then
    Exit;
  Failed := #13#10 + '    ' + CustomMessage('MemoFree');
  Log('Missing: free songs');
end;

procedure ShowFailed;
begin
  if Failed <> '' then
  begin
    WizardForm.FinishedLabel.Caption := CustomMessage('FailedInfo') + #13#10 + Failed + #13#10#13#10 + CustomMessage('FailedLater');
    WizardForm.FinishedLabel.AdjustHeight;
    WizardForm.RunList.Top := WizardForm.FinishedLabel.Top + WizardForm.FinishedLabel.Height + ScaleY(12);
  end;
end;

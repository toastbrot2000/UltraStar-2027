// Part of an unofficial fork of UltraStar Deluxe, written in December 2026 by
// Claude (Anthropic's AI) under the direction of the fork's owner, see docs/CHANGES.md.
// GPL-2.0-or-later, WITHOUT ANY WARRANTY, see LICENSE.

unit UScreenUpNext;

{*
 * Between two songs of the queue: what comes next and who sings it, over the
 * video of that song. The next song waits until somebody starts it.
 *}

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UCompanion,
  UMenu,
  UQRCode,
  USong,
  UUIScreen;

type
  TScreenUpNext = class(TUIScreen)
    private
      fIdle: TSong;        // shown while the queue is empty
      fIdleSince: cardinal;
      fCode: TQRCode;      // for the phones
      fCodeOf: string;
      function PanelW: single;
      procedure DrawPhone;
      procedure DrawFaces(Q: TQueued; X, Y, Size: single; Names: boolean);
      procedure DrawNext(Q: TQueued; Song: TSong);
      procedure DrawLater;
      procedure DrawHeard(Song: TSong);
    protected
      procedure Paint; override;
      procedure Key(K: cardinal); override;
      procedure Say(var S: TSpoken); override;
      function BackSong: TSong; override;
      function WantsPreview: boolean; override;
    public
      constructor Create; override;
      procedure OnShow; override;
  end;

implementation

uses
  UAccessibility,
  sdl2,
  Math,
  SysUtils,
  UCanvas,
  UCommon,
  UDisplay,
  UGraphic,
  UMusic,
  UPhone,
  UProfiles,
  UScreenMain;

const
  IDLE_TIME = 60000;
  CODE_SIZE = 340;

constructor TScreenUpNext.Create;
begin
  inherited;
  Back := bdMenu;
end;

procedure TScreenUpNext.OnShow;
begin
  inherited;
  fIdle := nil;
end;

function TScreenUpNext.WantsPreview: boolean;
begin
  Result := true;
end;

function TScreenUpNext.BackSong: TSong;
begin
  Result := Companion.Hovered;
  if Result = nil then
    Result := Companion.SongOf(Companion.Next);
  if Assigned(Result) then
    fIdle := nil
  else
  begin
    if (fIdle = nil) or (SDL_GetTicks - fIdleSince > IDLE_TIME) then
    begin
      fIdle := RandomVideoSong;
      fIdleSince := SDL_GetTicks;
    end;
    Result := fIdle;
  end;
  // while the picture fades to the singing screen the next song must not be heard
  if Assigned(Display.NextScreen) then
    Exit;
  // sound and video as in the song selection
  if Assigned(Result) then
    Preview.Choose(Result)
  else
    Preview.Stop;
end;

procedure TScreenUpNext.Key(K: cardinal);
begin
  case K of
    SDLK_RETURN, SDLK_SPACE: Companion.Start(Companion.Next);
    SDLK_ESCAPE, SDLK_BACKSPACE: FadeTo(@ScreenMain, SoundLib.Back);
    SDLK_L: FadeTo(@ScreenSongs, SoundLib.Start);
    SDLK_F9:
      if not Companion.Live then
        Companion.OpenPage;
    SDLK_G:
      if Phone.IsOn then
        Phone.ShowHost;
    SDLK_C:
      if Phone.IsOn then
        Phone.Renew;
    SDLK_A:
      if Phone.IsOn then
        Phone.NextAddress;
  end;
end;

// room on the right for the code of the phones
function TScreenUpNext.PanelW: single;
begin
  Result := 0;
  if Phone.IsOn then
    Result := CODE_SIZE + 56;
end;

procedure TScreenUpNext.DrawPhone;
var
  Url, Line, Short, Spaced: UTF8String;
  X, Y, M, RunX: single;
  I, J, Run, N: integer;
  Host: boolean;
begin
  X := UIW - UIEdge - CODE_SIZE;
  Y := 180;
  Host := Phone.HostShown;
  if Host then
    Url := Phone.HostUrl
  else
    Url := Phone.GuestUrl;
  if Url <> fCodeOf then
  begin
    fCodeOf := Url;
    fCode := MakeQR(Url, qlMedium);
  end;

  if fCode.Size > 0 then
  begin
    // four modules of white around it, as the standard wants
    Box(X, Y, CODE_SIZE, CODE_SIZE, 14, White);
    M := CODE_SIZE / (fCode.Size + 8);
    for J := 0 to fCode.Size - 1 do
    begin
      I := 0;
      while I < fCode.Size do
      begin
        if fCode.IsDark(I, J) then
        begin
          Run := I;
          while (I < fCode.Size) and fCode.IsDark(I, J) do
            Inc(I);
          RunX := X + (Run + 4) * M;
          // a hair wider and taller, so that no seams show between the modules
          Box(RunX, Y + (J + 4) * M, (I - Run) * M + 0.6, M + 0.6, 0, RGB($000000));
        end
        else
          Inc(I);
      end;
    end;
  end
  else
    Box(X, Y, CODE_SIZE, CODE_SIZE, 14, White, 0.08);

  Y := Y + CODE_SIZE + 40;
  if Phone.Connecting then
    Line := Tr('UI_PHONE_CONNECTING')
  else if Phone.OverInternet then
  begin
    if Host then
      Line := Tr('UI_PHONE_HOST')
    else
      Line := Tr('UI_PHONE_SCAN');
  end
  else if Phone.Failed then
    Line := Tr('UI_PHONE_FAILED')
  else if Phone.Address = '' then
    Line := Tr('UI_PHONE_NO_NETWORK')
  else if not Phone.Ready then
    Line := Tr('UI_PHONE_STARTING')
  else if Host then
    Line := Tr('UI_PHONE_HOST')
  else
    Line := Tr('UI_PHONE_SCAN');
  if Host then
    TextMid(FitText(Line, CODE_SIZE, 30, wtBold), X, Y, 30, wtBold, FocusColor)
  else
    TextMid(FitText(Line, CODE_SIZE, 30, wtBold), X, Y, 30, wtBold, White);
  Y := Y + 38;
  if Host then
  begin
    Paragraph(Tr('UI_PHONE_HOST_INFO'), X, Y + 4, CODE_SIZE, 24, 30, wtLabel, White, 0.85);
    Exit;
  end;
  Short := Phone.GuestCode;
  if Short <> '' then
  begin
    // no camera, or too far from the TV: the relay's address and a code to type
    TextMid(FitText(Tr('UI_PHONE_CODE_AT'), CODE_SIZE, 24, wtLabel), X, Y, 24, wtLabel, White, 0.7);
    Y := Y + 32;
    TextMid(FitText(Phone.CodeWhere, CODE_SIZE, 26, wtBold), X, Y, 26, wtBold, White);
    Y := Y + 66;
    Spaced := '';
    for I := 1 to Length(Short) do
      Spaced := Spaced + Short[I] + ' ';
    // on white like the QR code: readable from the sofa, also over a bright video
    Box(X, Y - 42, CODE_SIZE, 84, 14, White);
    TextMid(FitText(Trim(Spaced), CODE_SIZE - 40, 60, wtBold), X + CODE_SIZE / 2, Y, 60, wtBold, RGB($000000), 1, alCenter);
    Y := Y + 58;
  end
  else if Phone.Where <> '' then
    TextMid(FitText(Phone.Where, CODE_SIZE, 24, wtLabel), X, Y, 24, wtLabel, White, 0.7);
  Y := Y + 36;
  N := Phone.Wishes.Count;
  if (Phone.Devices = 0) and Phone.OverInternet then
    Paragraph(Tr('UI_PHONE_INTERNET'), X, Y, CODE_SIZE, 22, 30, wtLabel, White)
  else if (Phone.Devices = 0) and not Phone.Connecting then
    Paragraph(Tr('UI_PHONE_FIREWALL'), X, Y, CODE_SIZE, 22, 30, wtLabel, White)
  else if N > 0 then
    TextMid(FitText(Format(Tr('UI_PHONE_WISHES'), [N]), CODE_SIZE, 26, wtBold), X, Y, 26, wtBold, FocusColor)
  else
    TextMid(FitText(Format(Tr('UI_PHONE_DEVICES'), [Phone.Devices]), CODE_SIZE, 24, wtLabel), X, Y, 24, wtLabel, White, 0.7);
end;

procedure TScreenUpNext.DrawFaces(Q: TQueued; X, Y, Size: single; Names: boolean);
var
  I: integer;
  P: TProfile;
  Name: UTF8String;
begin
  for I := 0 to High(Q.Singers) do
  begin
    P := Q.Singer(I);
    if Assigned(P) then
    begin
      Name := P.Name;
      Portrait(P.Texture, FaceName(Name), X, Y, Size, P.Col);
    end
    else
    begin
      Name := Tr('HUD_GUEST');
      Portrait(nil, Name, X, Y, Size, RGB($474747));
    end;
    if Names then
    begin
      TextMid(FitText(Name, Size + 20, 32, wtLabel), X + Size / 2, Y + Size + 34, 32, wtLabel, White, 1, alCenter, 0.8);
      X := X + Size * 1.2;
    end
    else
      X := X + Size * 1.12;
  end;
end;

procedure TScreenUpNext.DrawNext(Q: TQueued; Song: TSong);
const
  COVER_SIZE = 440;
var
  X, W, Big: single;
begin
  Cover(Song, UIEdge, 180, COVER_SIZE, 14);
  X := UIEdge + COVER_SIZE + 56;
  W := UIW - UIEdge - X - PanelW;
  Big := 92;
  while (Big > 56) and (TextW(TitleOf(Song), Big, wtBlack) > W) do
    Big := Big - 4;
  TextMid(FitText(TitleOf(Song), W, Big, wtBlack), X, 234, Big, wtBlack, White, 1, alLeft, 0.8);
  TextMid(FitText(Song.Artist, W, 40, wtLabel), X, 318, 40, wtLabel, White, 1, alLeft, 0.8);
  // six have to fit as well
  DrawFaces(Q, X, 384, Min(180, W / (1.2 * Max(1, Length(Q.Singers)))), true);
end;

procedure TScreenUpNext.DrawLater;
var
  I, N: integer;
  X, W: single;
  Q: TQueued;
  Song: TSong;
begin
  N := Min(3, Companion.Queue.Count - 1);
  if N <= 0 then
    Exit;
  TextMid(Tr('UI_NEXT_LATER'), UIEdge, 716, 32, wtBold, White, 1, alLeft, 0.8);
  if Companion.Queue.Count - 1 > N then
    TextMid(Format(Tr('UI_NEXT_MORE'), [Companion.Queue.Count - 1 - N]), UIEdge + TextW(Tr('UI_NEXT_LATER'), 32, wtBold) + 28, 716,
      28, wtLabel, White, 1, alLeft, 0.8);
  W := (UIW - 2 * UIEdge - 2 * 48) / 3;
  for I := 1 to N do
  begin
    Q := TQueued(Companion.Queue[I]);
    Song := Companion.SongOf(Q);
    if Song = nil then
      Continue;
    X := UIEdge + (I - 1) * (W + 48);
    SongChip(Song, X, 758, W, White);
    DrawFaces(Q, X + 106, 858, 60, false);
  end;
end;

// somebody listens to a song on the page
procedure TScreenUpNext.DrawHeard(Song: TSong);
begin
  TextMid(Tr('UI_NEXT_HEARD'), UIEdge, 952, 28, wtBold, White, 1, alLeft, 0.8);
  SongChip(Song, UIEdge, 976, 900, White);
end;

procedure TScreenUpNext.Say(var S: TSpoken);

  // song and singers
  function Entry(Q: TQueued): UTF8String;
  var
    Song: TSong;
    I: integer;
    Names: UTF8String;
  begin
    Result := '';
    Song := Companion.SongOf(Q);
    if Song = nil then
      Exit;
    Result := AccBy(TitleOf(Song), Song.Artist);
    Names := '';
    for I := 0 to High(Q.Singers) do
      if Assigned(Q.Singer(I)) then
        AccAppend(Names, Q.Singer(I).Name, ', ')
      else
        AccAppend(Names, Tr('HUD_GUEST'), ', ');
    AccAppend(Result, Names, ': ');
  end;

var
  I: integer;
  Code, Spaced: UTF8String;
begin
  S.Focus := Entry(Companion.Next);
  if S.Focus = '' then
  begin
    if Companion.Live then
      S.Focus := Tr('UI_NEXT_EMPTY_INFO')
    else if Phone.IsOn then
      S.Focus := Tr('UI_NEXT_PHONE')
    else
      S.Focus := Tr('UI_NEXT_CLOSED');
  end
  else if Companion.Queue.Count > 1 then
  begin
    S.More := Tr('UI_NEXT_LATER') + ':';
    for I := 1 to Min(3, Companion.Queue.Count - 1) do
      AccAppend(S.More, Entry(TQueued(Companion.Queue[I])));
    if Companion.Queue.Count > 4 then
      AccAppend(S.More, Format(Tr('UI_NEXT_MORE'), [Companion.Queue.Count - 4]));
  end;
  if not Phone.IsOn then
    Exit;
  if Phone.HostShown then
  begin
    AccAppend(S.More, Tr('UI_PHONE_HOST'));
    AccAppend(S.More, Tr('UI_PHONE_HOST_INFO'));
    Exit;
  end;
  // the code letter by letter
  Code := Phone.GuestCode;
  Spaced := '';
  for I := 1 to Length(Code) do
    AccAppend(Spaced, Code[I], ' ');
  if Spaced <> '' then
    AccAppend(S.More, Tr('UI_PHONE_CODE_AT') + ' ' + Phone.CodeWhere + ', ' + Spaced)
  else
    AccAppend(S.More, Phone.Where);
  if Phone.Wishes.Count > 0 then
    AccAppend(S.More, Format(Tr('UI_PHONE_WISHES'), [Phone.Wishes.Count]));
  AccAppend(S.More, Format(Tr('UI_PHONE_DEVICES'), [Phone.Devices]));
end;

procedure TScreenUpNext.Paint;
var
  Q: TQueued;
  Song, Heard: TSong;
begin
  Heard := Companion.Hovered;
  Q := Companion.Next;
  Song := Companion.SongOf(Q);
  if Assigned(Song) then
  begin
    Headline(Tr('UI_NEXT_TITLE'), 60);
    DrawNext(Q, Song);
    DrawLater;
    Hint(Tr('HUD_ENTER'), Tr('UI_NEXT_START'), SDLK_RETURN);
  end
  else
  begin
    Headline(Tr('UI_NEXT_EMPTY'));
    if Companion.Live then
      Paragraph(Tr('UI_NEXT_EMPTY_INFO'), UIEdge, 236, UIW - 2 * UIEdge - PanelW, 40, 54, wtLabel, White)
    else if Phone.IsOn then
      Paragraph(Tr('UI_NEXT_PHONE'), UIEdge, 236, UIW - 2 * UIEdge - PanelW, 40, 54, wtLabel, White)
    else
      Paragraph(Tr('UI_NEXT_CLOSED'), UIEdge, 236, UIW - 2 * UIEdge - PanelW, 40, 54, wtLabel, White);
  end;
  if Phone.IsOn then
    DrawPhone;
  if Assigned(Heard) and (Heard <> Song) then
    DrawHeard(Heard);
  if not Companion.Live and Companion.IsOn then
    Hint('F9', Tr('UI_NEXT_PAGE'), SDLK_F9);
  if Phone.IsOn then
  begin
    if Phone.HostShown then
      Hint('G', Tr('UI_PHONE_GUEST_CODE'), SDLK_G)
    else
      Hint('G', Tr('UI_PHONE_HOST_CODE'), SDLK_G);
    Hint('C', Tr('UI_PHONE_RENEW'), SDLK_C);
    if Phone.AddressCount > 1 then
      Hint('A', Tr('UI_PHONE_ADDRESS'), SDLK_A);
  end;
  Hint('L', Tr('UI_NEXT_HERE'), SDLK_L);
  Hint('Esc', Tr('UI_NEXT_MENU'), SDLK_ESCAPE);
  DrawHints;
end;

end.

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
 * $URL: https://ultrastardx.svn.sourceforge.net/svnroot/ultrastardx/trunk/src/base/UText.pas $
 * $Id: UText.pas 2675 2010-10-17 17:00:23Z tobigun $
 *}

unit UText;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  sdl2,
  Classes,
  UFont,
  UPath,
  ULog;

type
  PGLFont = ^TGLFont;
  TGLFont = record
    Font:     TScalableFont;
    Outlined: boolean;
    X, Y, Z:  real;
    Stretch:  real; // from fonts.ini
  end;
  TFont = record
    FontFamily: integer;
    FontStyle:  integer;
  end;

const
  ftRegular     = 0;
  ftBold        = 1;
  ftOutline     = 2;
  ftBoldHighRes = 3;
  {ftNormal   = 0;
  ftBold     = 1;
  ftOutline1 = 2;
  ftOutline2 = 3;
  ftBoldHighRes = 4;}

var
  Fonts:   array of array of TGLFont; // 1. dimension: font family, 2. dimesion: font style (regular, bold, outline, boldhighres)
  CurrentFont: TFont;
  FontFamilyNames: array of UTF8String;

procedure BuildFonts;                         // builds all fonts
procedure KillFonts;                          // deletes all font
function  TextWidth(const text: UTF8String): real; // returns text width
procedure PrintText(const text: UTF8String);    // custom GL "Print" routine
procedure ResetFont();                        // reset font settings of active font
procedure SetFontPos(X, Y: real);             // sets X and Y
procedure SetFontZ(Z: real);                  // sets Z
procedure SetFontSize(Size: real);
function GetFontSize(): real;
function GUIFamily: integer; // font of all menus

procedure SetFontFamily(FontFamily: integer); // sets active font family
procedure SetFontStyle(FontStyle: integer);   // sets active font style (regular, bold, outline, boldhighres)
procedure SetFont(Family, Style: integer); overload;   // sets active font (family + style)
procedure SetFont(Font: TFont); overload;              // sets active font (family + style)
procedure SetFontItalic(Enable: boolean);     // sets italic type letter (works for all fonts)
procedure SetFontReflection(Enable:boolean;Spacing: real); // enables/disables text reflection
procedure SetOutlineColor(R, G, B, A: single); // set outline color
procedure SetFontColor(R, G, B, A: single);


implementation

uses
  UGraphic,
  UTextEncoding,
  SysUtils,
  IniFiles,
  UCommon,
  UMain,
  UPathUtils;

var
  GUIFont: integer = -1;

const
  FONT_STYLES: array [0..3] of string = (
    'Regular', 'Bold', 'Outline', 'BoldHighRes'
  );

{**
 * Returns either Filename if it is absolute or a path relative to FontPath.
 *}
function FindFontFile(const IniPath: IPath; const Filename: string): IPath;
begin
  Result := IniPath.Append(Filename);
  // variable fonts can have settings after a '?', see UFont
  if (Filename = '') or not IniPath.Append(Copy(Filename + '?', 1, Pos('?', Filename + '?') - 1)).IsFile then
    Result := Path(Filename);
end;

(*
 * This part of the code is in his own procedure as we need the font family list
 * early on to read/write from the user's configuration file in UIni.
 *)
procedure BuildFonts;
var
  FontNameIndex, FontStyleIndex, FallbackIndex: integer;
  FontIni: TMemIniFile;
  FontSections: TStringList; // each section describes one family
  FontIniPath: IPath;
  FontFile: IPath;
  FontMaxResolution: Integer;
  FontPreCache: Integer;
  Outline: single;
  Embolden: single;
  OutlineFont: TFTScalableOutlineFont;
  SectionName: string;
  I: integer;
begin
  FontIni := nil;
  for I := 0 to FontPaths.Count - 1 do
  begin
    FontIniPath := IPath(FontPaths[I]).Append('fonts.ini');
    if FontIniPath.IsFile then
    begin
      FontIni := TMemIniFile.Create(FontIniPath.ToNative);
      break;
    end;
  end;
  if (FontIni = nil) then
    raise Exception.Create('Could not find fonts.ini file');

  FontSections := TStringList.Create;
  try
    FontIni.ReadSections(FontSections);
    SetLength(Fonts, FontSections.Count, Length(FONT_STYLES));
    SetLength(FontFamilyNames, FontSections.Count);
    for FontNameIndex := 0 to FontSections.Count-1 do
    begin
      FontFamilyNames[FontNameIndex] := FontIni.ReadString(FontSections[FontNameIndex], 'Name', '');
      for FontStyleIndex := 0 to High(FONT_STYLES) do
      begin
        SectionName := FontSections[FontNameIndex];
        FontFile := FindFontFile(FontIniPath.GetDir, FontIni.ReadString(SectionName, FONT_STYLES[FontStyleIndex] + 'File', ''));
        if (FontFile.Equals(PATH_NONE)) then
          Continue;

        FontMaxResolution := FontIni.ReadInteger(SectionName, FONT_STYLES[FontStyleIndex] + 'MaxResolution', 64);
        Embolden := FontIni.ReadFloat(SectionName, FONT_STYLES[FontStyleIndex] + 'Embolden', 0.0);
        Outline := FontIni.ReadFloat(SectionName, FONT_STYLES[FontStyleIndex] + 'Outline', 0.0);
        FontPreCache := FontIni.ReadInteger(SectionName, FONT_STYLES[FontStyleIndex] + 'PreCache', 1);

        if (FONT_STYLES[FontStyleIndex] <> 'Outline') then
        begin
          // normal (non-outlined) font
          Fonts[FontNameIndex][FontStyleIndex].Font := TFTScalableFont.Create(
            FontFile,
            FontMaxResolution,
            Embolden,
            True,
            (FontPreCache<>0)
          );
          Fonts[FontNameIndex][FontStyleIndex].Outlined := false;
        end
        else
        begin
          // outlined font
          OutlineFont := TFTScalableOutlineFont.Create(
            FontFile,
            FontMaxResolution,
            Outline,
            True,
            (FontPreCache<>0)
          );
          OutlineFont.SetOutlineColor(
            FontIni.ReadFloat(SectionName, 'OutlineColorR',  0.0),
            FontIni.ReadFloat(SectionName, 'OutlineColorG',  0.0),
            FontIni.ReadFloat(SectionName, 'OutlineColorB',  0.0),
            FontIni.ReadFloat(SectionName, 'OutlineColorA', -1.0)
          );
          Fonts[FontNameIndex][FontStyleIndex].Font := OutlineFont;
          Fonts[FontNameIndex][FontStyleIndex].Outlined := true;
        end;

        Fonts[FontNameIndex][FontStyleIndex].Font.GlyphSpacing := FontIni.ReadFloat(SectionName, FONT_STYLES[FontStyleIndex] + 'GlyphSpacing', 0.0);
        Fonts[FontNameIndex][FontStyleIndex].Font.Stretch := FontIni.ReadFloat(SectionName, FONT_STYLES[FontStyleIndex] + 'Stretch', 1.0);

        Fonts[FontNameIndex][FontStyleIndex].Stretch := Fonts[FontNameIndex][FontStyleIndex].Font.Stretch;

        for FallbackIndex := 1 to 25 do
        begin
          FontFile := FindFontFile(FontIniPath.GetDir, FontIni.ReadString(SectionName , FONT_STYLES[FontStyleIndex] + 'FallbackFile' + IntToStr(FallbackIndex), ''));
          if (FontFile.Equals(PATH_NONE)) then
            Continue;
          try
            Fonts[FontNameIndex][FontStyleIndex].Font.AddFallback(FontFile);
          except
            on E: EFontError do
              Log.LogError('Setting font fallback ''' + FontFile.ToNative() + ''' failed: ' + E.Message);
          end;
        end;
      end;
    end;
  except
    on E: EFontError do
      Log.LogCritical(E.Message, 'BuildFont');
  end;

  FontSections.Free;
  // close ini-file
  FontIni.Free;
end;


// Deletes the font
procedure KillFonts;
var
  I, J: integer;
begin
  for I := 0 to High(Fonts) do
    for J := 0 to High(Fonts[I]) do
      Fonts[I][J].Font.Free;
end;

function TextWidth(const text: UTF8String): real;
var
  Bounds: TBoundsDbl;
begin
  Bounds := Fonts[CurrentFont.FontFamily][CurrentFont.FontStyle].Font.BBox(Text, true);
  Result := Bounds.Right;
end;

// Custom GL "Print" Routine
procedure PrintText(const Text: UTF8String);
var
  GLFont: PGLFont;
begin
  // if there is no text do nothing
  if (Text = '') then
    Exit;

  GLFont := @Fonts[CurrentFont.FontFamily][CurrentFont.FontStyle];

  // draw string
  GLFont.Font.Print(Text, GLFont.X, GLFont.Y + GLFont.Font.Ascender, GLFont.Z);
end;

procedure ResetFont();
begin
  SetFontPos(0, 0);
  SetFontZ(0);
  SetFontItalic(False);
  SetFontReflection(False, 0);
  SetOutlineColor(0,0,0,-1);
end;

procedure SetFontPos(X, Y: real);
begin
  Fonts[CurrentFont.FontFamily][CurrentFont.FontStyle].X := X;
  Fonts[CurrentFont.FontFamily][CurrentFont.FontStyle].Y := Y;
end;

procedure SetFontZ(Z: real);
begin
  Fonts[CurrentFont.FontFamily][CurrentFont.FontStyle].Z := Z;
end;

procedure SetFontSize(Size: real);
begin
  with Fonts[CurrentFont.FontFamily][CurrentFont.FontStyle] do
  begin
    Font.Height := Size;
    // the old screens are 800 x 600 units on every screen, the letters must not get wider with it
    if (ScreenH > 0) and (ScreenW > 0) and (RenderH > 0) then
      Font.Stretch := Stretch * (RenderW / ScreenW) / (RenderH / ScreenH);
  end;
end;

function GUIFamily: integer;
var
  I: integer;
begin
  if GUIFont < 0 then
  begin
    GUIFont := 0;
    for I := 0 to High(FontFamilyNames) do
      if FontFamilyNames[I] = 'Archivo' then
        GUIFont := I;
  end;
  Result := GUIFont;
end;

function GetFontSize(): real;
begin
  Result := Fonts[CurrentFont.FontFamily][CurrentFont.FontStyle].Font.Height;
end;

procedure SetFontFamily(FontFamily: integer);
begin
  CurrentFont.FontFamily := FontFamily;
end;

procedure SetFontStyle(FontStyle: integer);
begin
  CurrentFont.FontStyle := FontStyle;
end;

procedure SetFont(Family, Style: integer);
begin
  SetFontFamily(Family);
  SetFontStyle(Style);
end;

procedure SetFont(Font: TFont);
begin
  SetFontFamily(Font.FontFamily);
  SetFontStyle(Font.FontStyle);
end;

procedure SetFontItalic(Enable: boolean);
begin
  if (Enable) then
    Fonts[CurrentFont.FontFamily][CurrentFont.FontStyle].Font.Style := Fonts[CurrentFont.FontFamily][CurrentFont.FontStyle].Font.Style + [Italic]
  else
    Fonts[CurrentFont.FontFamily][CurrentFont.FontStyle].Font.Style := Fonts[CurrentFont.FontFamily][CurrentFont.FontStyle].Font.Style - [Italic]
end;

procedure SetFontReflection(Enable: boolean; Spacing: real);
begin
  if (Enable) then
    Fonts[CurrentFont.FontFamily][CurrentFont.FontStyle].Font.Style := Fonts[CurrentFont.FontFamily][CurrentFont.FontStyle].Font.Style + [Reflect]
  else
    Fonts[CurrentFont.FontFamily][CurrentFont.FontStyle].Font.Style := Fonts[CurrentFont.FontFamily][CurrentFont.FontStyle].Font.Style - [Reflect];
  Fonts[CurrentFont.FontFamily][CurrentFont.FontStyle].Font.ReflectionSpacing := Spacing - Fonts[CurrentFont.FontFamily][CurrentFont.FontStyle].Font.Descender;
end;

procedure SetOutlineColor(R, G, B, A: single);
begin
  if (Fonts[CurrentFont.FontFamily][CurrentFont.FontStyle].Outlined) then
    TFTScalableOutlineFont(Fonts[CurrentFont.FontFamily][CurrentFont.FontStyle].Font).SetOutlineColor(R, G, B, A);
end;

procedure SetFontColor(R, G, B, A: single);
begin
  Fonts[CurrentFont.FontFamily][CurrentFont.FontStyle].Font.SetColor(R, G, B, A);
end;

end.

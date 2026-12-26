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

unit UCanvas;

{*
 * Drawing for the new interface, see docs/DESIGN.md.
 *
 * Between BeginUI and EndUI all coordinates are square units: the screen is
 * always 1080 units high, the width (UIW) follows the shape of the screen.
 * Outside of it the old 800x600 grid is active.
 *}

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UCommon,
  URenderer;

const
  UIH = 1080;
  UIEdge = 96; // free space at the left and right

type
  TWeight = (
    wtLabel, // 600
    wtBold,  // 780
    wtBlack  // 830
  );
  TAlign = (alLeft, alCenter, alRight);

var
  UIW: single = 1920;
  UIPixel: single = 1; // size of a screen pixel

const
  White: TRGB = (R: 1; G: 1; B: 1);
  Black: TRGB = (R: 0; G: 0; B: 0);

var
  UIAlpha: single = 1; // of everything that is drawn, for things that come and go together

procedure BeginUI;
procedure EndUI;

// shapes
function  Shape(X, Y, W, H, Radius: single; const Col: TRGB; Alpha: single = 1): TShape;
procedure Box(X, Y, W, H, Radius: single; const Col: TRGB; Alpha: single = 1);
procedure BoxShadow(X, Y, W, H, Radius, Size, Alpha: single);
procedure FadeBox(Y1, Y2, Alpha1, Alpha2: single); // black over the whole width
procedure Star(X, Y, Size: single; const Col: TRGB; Alpha: single = 1);
procedure Slant(X: single; const Col: TRGB; Alpha: single = 1; Lean: single = 1); // the screen left of a slanted line that crosses the middle at X; Lean 0 = upright, -1 = to the other side
procedure Picture(Texture: TTexture; X, Y, W, H, Radius: single; Alpha: single = 1; Aspect: single = 0); // Aspect = width/height of the picture, cut to fill the box
procedure Portrait(Texture: TTexture; const Name: UTF8String; X, Y, Size: single; const Col: TRGB; Alpha: single = 1); // without a picture the first letter, or both of two
procedure MicIcon(X, Y, Size: single; Mic: integer; Alpha: single = 1);
function  KeyCap(const Key: UTF8String; X, MidY: single; Alpha: single = 1): single; // returns the width
function  KeyCapW(const Key: UTF8String): single;
procedure Stroke(X1, Y1, X2, Y2, R: single; const Col: TRGB; Alpha: single = 1); // round dots, there is no shape for slanted lines

// text; Y is the baseline, TextMid centers the capital letters on MidY
function  TextW(const S: UTF8String; Size: single; Weight: TWeight = wtLabel): single;
procedure TextAt(const S: UTF8String; X, Y, Size: single; Weight: TWeight; const Col: TRGB;
            Alpha: single = 1; Align: TAlign = alLeft; Shadow: single = 0);
procedure TextMid(const S: UTF8String; X, MidY, Size: single; Weight: TWeight; const Col: TRGB;
            Alpha: single = 1; Align: TAlign = alLeft; Shadow: single = 0);
function  FitText(const S: UTF8String; MaxW, Size: single; Weight: TWeight): UTF8String; // cuts with ...

// colors
function  RGB(Hex: cardinal): TRGB;
function  MixRGB(const A, B: TRGB; T: single): TRGB;
function  MixOKLab(const Cols: array of TRGB): TRGB; // even mix of all colors as the eye sees it
function  Luminance(const C: TRGB): single;
function  MixDistance(const A, B: TRGB): single; // 0 = the same color
function  Readable(const C: TRGB): TRGB;  // toward white until it can be read on dark ground
function  InkOn(const C: TRGB): TRGB;     // black or white, whichever is easier to read
function  MicColor(Mic: integer): TRGB;

// movement
function  EaseOut(T: single): single;     // 0..1, limits T
function  Limit01(T: single): single;

implementation

uses
  Classes,
  Math,
  SysUtils,
  UGraphic,
  UText,
  UUnicodeUtils;

const
  // Height of the font in UText for one unit of type size (ascender + descender)
  EM = 1.088;
  CAP_HALF = 0.343; // half of the height of a capital letter

var
  ArchivoFamily: integer = -1;
  InUI: boolean = false;
  OldW, OldH: integer;

procedure BeginUI;
begin
  if InUI then
    Exit;
  InUI := true;
  OldW := RenderW;
  OldH := RenderH;
  UIW := UIH * ScreenW / ScreenH;
  UIPixel := UIH / ScreenH;
  // text clipping and the size of the letter pictures are calculated from these
  RenderW := Round(UIW);
  RenderH := UIH;
  PixelW := RenderW / ScreenW;
  PixelH := RenderH / ScreenH;
  VertexW := ScreenW / RenderW;
  VertexH := ScreenH / RenderH;
  UIW := RenderW;
  Renderer.SetOrthographicProjection(0, RenderW, RenderH, 0, -1, 100);
end;

procedure EndUI;
begin
  if not InUI then
    Exit;
  InUI := false;
  RenderW := OldW;
  RenderH := OldH;
  PixelW := RenderW / ScreenW;
  PixelH := RenderH / ScreenH;
  VertexW := ScreenW / RenderW;
  VertexH := ScreenH / RenderH;
  Renderer.SetOrthographicProjection(0, RenderW, RenderH, 0, -1, 100);
end;

function Shape(X, Y, W, H, Radius: single; const Col: TRGB; Alpha: single): TShape;
begin
  Result := Default(TShape);
  Result.X := X;
  Result.Y := Y;
  Result.W := W;
  Result.H := H;
  Result.Radius := Radius;
  Result.Pixel := UIPixel;
  Result.ColR := Col.R;
  Result.ColG := Col.G;
  Result.ColB := Col.B;
  Result.Alpha := Alpha * UIAlpha;
end;

procedure Box(X, Y, W, H, Radius: single; const Col: TRGB; Alpha: single);
begin
  if Alpha > 0 then
    Renderer.DrawShape(Shape(X, Y, W, H, Radius, Col, Alpha));
end;

procedure BoxShadow(X, Y, W, H, Radius, Size, Alpha: single);
var
  S: TShape;
begin
  S := Shape(X, Y, W, H, Radius, Black, Alpha);
  S.Blur := Size;
  S.Outside := true;
  Renderer.DrawShape(S);
end;

procedure FadeBox(Y1, Y2, Alpha1, Alpha2: single);
var
  S: TShape;
begin
  // whole pixels, otherwise a line shows between two boxes
  Y1 := Round(Y1 / UIPixel) * UIPixel;
  Y2 := Round(Y2 / UIPixel) * UIPixel;
  S := Shape(-10, Y1, UIW + 20, Y2 - Y1, 0, Black, Alpha1);
  S.Fade := true;
  S.AlphaBottom := Alpha2 * UIAlpha;
  Renderer.DrawShape(S);
end;

procedure Star(X, Y, Size: single; const Col: TRGB; Alpha: single);
var
  S: TShape;
begin
  if (Alpha <= 0) or (Size <= 0) then
    Exit;
  S := Shape(X - Size / 2, Y - Size / 2, Size, Size, 0, Col, Alpha);
  S.Kind := skStar;
  Renderer.DrawShape(S);
end;

procedure Slant(X: single; const Col: TRGB; Alpha, Lean: single);
var
  S: TShape;
begin
  S := Shape(-4, -4, UIW + 8, UIH + 8, X - UIW / 2, Col, Alpha);
  S.Kind := skSlant;
  S.Border := Lean;
  Renderer.DrawShape(S);
end;

procedure Picture(Texture: TTexture; X, Y, W, H, Radius: single; Alpha: single; Aspect: single);
var
  S: TShape;
  U1, U2, V1, V2, Part: single;
begin
  if not Assigned(Texture) or (Alpha <= 0) then
    Exit;
  S := Shape(X, Y, W, H, Radius, White, Alpha);
  S.Texture := Texture;
  if Aspect <= 0 then
  begin
    Renderer.DrawShape(S);
    Exit;
  end;
  // keep the middle, cut what is too wide or too high
  U1 := Texture.TexX1;
  U2 := Texture.TexX2;
  V1 := Texture.TexY1;
  V2 := Texture.TexY2;
  Part := Aspect / (W / H);
  if Part > 1 then
  begin
    Texture.TexX1 := U1 + (U2 - U1) * (1 - 1 / Part) / 2;
    Texture.TexX2 := U2 - (U2 - U1) * (1 - 1 / Part) / 2;
  end
  else
  begin
    Texture.TexY1 := V1 + (V2 - V1) * (1 - Part) / 2;
    Texture.TexY2 := V2 - (V2 - V1) * (1 - Part) / 2;
  end;
  Renderer.DrawShape(S);
  Texture.TexX1 := U1;
  Texture.TexX2 := U2;
  Texture.TexY1 := V1;
  Texture.TexY2 := V2;
end;

procedure Portrait(Texture: TTexture; const Name: UTF8String; X, Y, Size: single; const Col: TRGB; Alpha: single);
var
  Letter: UCS4String;
begin
  Box(X, Y, Size, Size, Size * 0.22, Col, Alpha);
  if Assigned(Texture) then
    Picture(Texture, X, Y, Size, Size, Size * 0.22, Alpha)
  else if Name <> '' then
  begin
    Letter := UTF8ToUCS4String(Name); // ends with a zero
    if Length(Letter) = 3 then
    begin
      TextMid(Name, X + Size / 2, Y + Size / 2, Size * 0.44, wtBlack, InkOn(Col), Alpha, alCenter);
      Exit;
    end;
    SetLength(Letter, 2);
    Letter[1] := 0;
    TextMid(UTF8UpperCase(UCS4ToUTF8String(Letter)), X + Size / 2, Y + Size / 2, Size * 0.54, wtBlack, InkOn(Col), Alpha, alCenter);
  end;
end;

procedure MicIcon(X, Y, Size: single; Mic: integer; Alpha: single);
var
  U: single;
  Col: TRGB;
  S: TShape;
begin
  U := Size / 24;
  Col := MicColor(Mic);
  Box(X + 7.2 * U, Y + 1.2 * U, 9.6 * U, 14.6 * U, 4.8 * U, Col, Alpha);
  // holder: the lower half of a ring
  S := Shape(X + 3.7 * U, Y + 3.2 * U, 16.6 * U, 16.6 * U, 8.3 * U, Col, 0);
  S.Border := 2.6 * U;
  S.BorderR := Col.R;
  S.BorderG := Col.G;
  S.BorderB := Col.B;
  S.BorderAlpha := Alpha;
  S.Clip := true;
  S.ClipX1 := X;
  S.ClipX2 := X + Size;
  S.ClipY1 := Y + 11.5 * U;
  S.ClipY2 := Y + Size;
  Renderer.DrawShape(S);
  Box(X + 10.7 * U, Y + 18.5 * U, 2.6 * U, 4.4 * U, 1.3 * U, Col, Alpha);
end;

procedure Stroke(X1, Y1, X2, Y2, R: single; const Col: TRGB; Alpha: single);
var
  I, N: integer;
begin
  N := Ceil(Hypot(X2 - X1, Y2 - Y1) / (R * 0.35));
  for I := 0 to N do
    Box(X1 + (X2 - X1) * I / N - R, Y1 + (Y2 - Y1) * I / N - R, 2 * R, 2 * R, R, Col, Alpha);
end;

function KeyCapW(const Key: UTF8String): single;
begin
  Result := Max(48, TextW(Key, 24, wtBold) + 26);
end;

function KeyCap(const Key: UTF8String; X, MidY: single; Alpha: single): single;
var
  S: TShape;
begin
  Result := KeyCapW(Key);
  // the lower edge is thicker, like the side of a key
  S := Shape(X, MidY - 24, Result, 48, 10, White, 0);
  S.Border := 3;
  S.BorderR := 1;
  S.BorderG := 1;
  S.BorderB := 1;
  S.BorderAlpha := Alpha;
  Renderer.DrawShape(S);
  Box(X + 6, MidY + 17, Result - 12, 4.5, 0, White, Alpha);
  TextMid(Key, X + Result / 2, MidY - 2, 24, wtBold, White, Alpha, alCenter);
end;

procedure UseFont(Weight: TWeight; Size: single);
const
  Styles: array[TWeight] of integer = (ftRegular, ftBold, ftBoldHighRes);
var
  I: integer;
begin
  if ArchivoFamily < 0 then
  begin
    ArchivoFamily := 0;
    for I := 0 to High(FontFamilyNames) do
      if FontFamilyNames[I] = 'Archivo' then
        ArchivoFamily := I;
  end;
  SetFont(ArchivoFamily, Styles[Weight]);
  ResetFont;
  SetFontSize(Size * EM);
end;

function TextW(const S: UTF8String; Size: single; Weight: TWeight): single;
begin
  UseFont(Weight, Size);
  Result := TextWidth(S);
end;

procedure TextAt(const S: UTF8String; X, Y, Size: single; Weight: TWeight; const Col: TRGB;
  Alpha: single; Align: TAlign; Shadow: single);
const
  // a soft shadow from a few copies
  DX: array[0..5] of single = (0, -1.5, 1.5, -2.5, 2.5, 0);
  DY: array[0..5] of single = (4, 1, 1, 3, 3, 1.5);
var
  I: integer;
  Top: single;
begin
  Alpha := Alpha * UIAlpha;
  if (S = '') or (Alpha <= 0) then
    Exit;
  UseFont(Weight, Size);
  case Align of
    alCenter: X := X - TextWidth(S) / 2;
    alRight:  X := X - TextWidth(S);
  end;
  Top := Y - Fonts[CurrentFont.FontFamily][CurrentFont.FontStyle].Font.Ascender;
  if Shadow > 0 then
  begin
    SetFontColor(0, 0, 0, Alpha * Shadow * 0.3);
    for I := 0 to High(DX) do
    begin
      SetFontPos(X + DX[I], Top + DY[I]);
      PrintText(S);
    end;
  end;
  SetFontColor(Col.R, Col.G, Col.B, Alpha);
  SetFontPos(X, Top);
  PrintText(S);
end;

procedure TextMid(const S: UTF8String; X, MidY, Size: single; Weight: TWeight; const Col: TRGB;
  Alpha: single; Align: TAlign; Shadow: single);
begin
  TextAt(S, X, MidY + Size * CAP_HALF, Size, Weight, Col, Alpha, Align, Shadow);
end;

function FitText(const S: UTF8String; MaxW, Size: single; Weight: TWeight): UTF8String;
var
  Chars: UCS4String;
  Len: integer;
begin
  Result := S;
  if TextW(S, Size, Weight) <= MaxW then
    Exit;
  Chars := UTF8ToUCS4String(S);
  Len := Length(Chars) - 1;
  while Len > 1 do
  begin
    Dec(Len);
    SetLength(Chars, Len + 1);
    Chars[Len] := 0;
    Result := TrimRight(UCS4ToUTF8String(Chars)) + '…';
    if TextW(Result, Size, Weight) <= MaxW then
      Exit;
  end;
end;

function RGB(Hex: cardinal): TRGB;
begin
  Result.R := ((Hex shr 16) and 255) / 255;
  Result.G := ((Hex shr 8) and 255) / 255;
  Result.B := (Hex and 255) / 255;
end;

function MixRGB(const A, B: TRGB; T: single): TRGB;
begin
  Result.R := A.R + (B.R - A.R) * T;
  Result.G := A.G + (B.G - A.G) * T;
  Result.B := A.B + (B.B - A.B) * T;
end;

function ToLinear(V: single): single;
begin
  if V <= 0.04045 then
    Result := V / 12.92
  else
    Result := Power((V + 0.055) / 1.055, 2.4);
end;

function FromLinear(V: single): single;
begin
  V := Limit01(V);
  if V <= 0.0031308 then
    Result := V * 12.92
  else
    Result := 1.055 * Power(V, 1 / 2.4) - 0.055;
end;

function MixOKLab(const Cols: array of TRGB): TRGB;
var
  I: integer;
  R, G, B, L, M, S, SumL, SumA, SumB: double;

  function Root(V: double): double;
  begin
    if V <= 0 then
      Result := 0
    else
      Result := Power(V, 1 / 3);
  end;

begin
  Result := White;
  if Length(Cols) = 0 then
    Exit;
  SumL := 0;
  SumA := 0;
  SumB := 0;
  for I := 0 to High(Cols) do
  begin
    R := ToLinear(Cols[I].R);
    G := ToLinear(Cols[I].G);
    B := ToLinear(Cols[I].B);
    L := Root(0.4122214708 * R + 0.5363325363 * G + 0.0514459929 * B);
    M := Root(0.2119034982 * R + 0.6806995451 * G + 0.1073969566 * B);
    S := Root(0.0883024619 * R + 0.2817188376 * G + 0.6299787005 * B);
    SumL := SumL + (0.2104542553 * L + 0.7936177850 * M - 0.0040720468 * S) / Length(Cols);
    SumA := SumA + (1.9779984951 * L - 2.4285922050 * M + 0.4505937099 * S) / Length(Cols);
    SumB := SumB + (0.0259040371 * L + 0.7827717662 * M - 0.8086757660 * S) / Length(Cols);
  end;
  L := SumL + 0.3963377774 * SumA + 0.2158037573 * SumB;
  M := SumL - 0.1055613458 * SumA - 0.0638541728 * SumB;
  S := SumL - 0.0894841775 * SumA - 1.2914855480 * SumB;
  L := L * L * L;
  M := M * M * M;
  S := S * S * S;
  Result.R := FromLinear(4.0767416621 * L - 3.3077115913 * M + 0.2309699292 * S);
  Result.G := FromLinear(-1.2684380046 * L + 2.6097574011 * M - 0.3413193965 * S);
  Result.B := FromLinear(-0.0041960863 * L - 0.7034186147 * M + 1.7076147010 * S);
end;

function MixDistance(const A, B: TRGB): single;
begin
  Result := Sqrt(Sqr(A.R - B.R) + Sqr(A.G - B.G) + Sqr(A.B - B.B));
end;

function Luminance(const C: TRGB): single;
begin
  Result := 0.2126 * ToLinear(C.R) + 0.7152 * ToLinear(C.G) + 0.0722 * ToLinear(C.B);
end;

function Readable(const C: TRGB): TRGB;
var
  I: integer;
begin
  for I := 0 to 20 do
  begin
    Result := MixRGB(C, White, I / 20);
    if Luminance(Result) >= 0.36 then
      Exit;
  end;
end;

function InkOn(const C: TRGB): TRGB;
begin
  // contrast of 4.5:1 with white needs a luminance of at most 0.183
  if Luminance(C) > 0.183 then
    Result := Black
  else
    Result := White;
end;

function MicColor(Mic: integer): TRGB;
const
  Cols: array[0..5] of cardinal = ($6cb6ff, $ffa04d, $8ee6a4, $e7a4ff, $fff08a, $ff9aa8);
begin
  Result := RGB(Cols[Mic mod 6]);
end;

function Limit01(T: single): single;
begin
  Result := Min(1, Max(0, T));
end;

function EaseOut(T: single): single;
begin
  T := 1 - Limit01(T);
  Result := 1 - T * T * T * T;
end;

end.

// Part of an unofficial fork of UltraStar Deluxe, written in December 2026 by
// Claude (Anthropic's AI) under the direction of the fork's owner, see docs/CHANGES.md.
// GPL-2.0-or-later, WITHOUT ANY WARRANTY, see LICENSE.
//
// The steps follow the QR Code generator library of Project Nayuki
// (https://www.nayuki.io/page/qr-code-generator-library, MIT License,
// Copyright (c) Project Nayuki), written anew in Pascal and cut down to
// what the game needs: bytes only, versions 1 to 10.

unit UQRCode;

{*
 * QR codes for the phone: the address of the page, drawn on the TV.
 *}

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

type
  TQRLevel = (qlLow, qlMedium, qlQuartile, qlHigh);

  TQRCode = record
    Size: integer;           // modules per side, 0 = the text was too long
    Version, Mask: integer;
    Dark: array of boolean;  // Size * Size, row by row
    function IsDark(X, Y: integer): boolean;
  end;

const
  QR_MAX_VERSION = 10;

// Version and Mask -1 = the best one
function MakeQR(const Data: RawByteString; Level: TQRLevel = qlMedium; Version: integer = -1; Mask: integer = -1): TQRCode;

implementation

const
  ECC_PER_BLOCK: array[TQRLevel, 1..QR_MAX_VERSION] of integer = (
    (7, 10, 15, 20, 26, 18, 20, 24, 30, 18),
    (10, 16, 26, 18, 24, 16, 18, 22, 22, 26),
    (13, 22, 18, 26, 18, 24, 18, 22, 20, 24),
    (17, 28, 22, 16, 22, 28, 26, 26, 24, 28));
  BLOCKS: array[TQRLevel, 1..QR_MAX_VERSION] of integer = (
    (1, 1, 1, 1, 1, 2, 2, 2, 2, 4),
    (1, 1, 1, 2, 2, 4, 4, 4, 5, 5),
    (1, 1, 2, 2, 4, 4, 6, 6, 8, 8),
    (1, 1, 2, 4, 4, 4, 5, 6, 8, 8));
  FORMAT_BITS: array[TQRLevel] of integer = (1, 0, 3, 2);

type
  TBytes = array of byte;

  TBuilder = record
    Size: integer;
    Dark, Fixed: array of boolean;
    procedure Init(Ver: integer);
    procedure Put(X, Y: integer; On_: boolean);
    procedure Finder(X, Y: integer);
    procedure Alignment(X, Y: integer);
    procedure FormatBits(Level: TQRLevel; M: integer);
    procedure VersionBits(Ver: integer);
    procedure Functions(Ver: integer; Level: TQRLevel);
    procedure Codewords(const Data: TBytes);
    procedure ApplyMask(M: integer);
    function Penalty: integer;
  end;

function TQRCode.IsDark(X, Y: integer): boolean;
begin
  Result := (X >= 0) and (Y >= 0) and (X < Size) and (Y < Size) and Dark[Y * Size + X];
end;

function RawModules(Ver: integer): integer;
var
  Align: integer;
begin
  Result := (16 * Ver + 128) * Ver + 64;
  if Ver >= 2 then
  begin
    Align := Ver div 7 + 2;
    Result := Result - (25 * Align - 10) * Align + 55;
    if Ver >= 7 then
      Result := Result - 36;
  end;
end;

function DataCodewords(Ver: integer; Level: TQRLevel): integer;
begin
  Result := RawModules(Ver) div 8 - ECC_PER_BLOCK[Level, Ver] * BLOCKS[Level, Ver];
end;

// ---------------------------------------------------------------- Reed-Solomon

function Mul(X, Y: integer): integer;
var
  I: integer;
begin
  Result := 0;
  for I := 7 downto 0 do
  begin
    Result := (Result shl 1) xor ((Result shr 7) * $11D);
    Result := Result xor (((Y shr I) and 1) * X);
  end;
  Result := Result and $FF;
end;

function Divisor(Degree: integer): TBytes;
var
  I, J, Root: integer;
begin
  SetLength(Result, Degree);
  for I := 0 to Degree - 1 do
    Result[I] := 0;
  Result[Degree - 1] := 1;
  Root := 1;
  for I := 0 to Degree - 1 do
  begin
    for J := 0 to Degree - 1 do
    begin
      Result[J] := Mul(Result[J], Root);
      if J + 1 < Degree then
        Result[J] := Result[J] xor Result[J + 1];
    end;
    Root := Mul(Root, 2);
  end;
end;

function Remainder(const Data: TBytes; From, Count: integer; const D: TBytes): TBytes;
var
  I, K, Factor: integer;
begin
  SetLength(Result, Length(D));
  for I := 0 to High(Result) do
    Result[I] := 0;
  for K := From to From + Count - 1 do
  begin
    Factor := Data[K] xor Result[0];
    Move(Result[1], Result[0], Length(Result) - 1);
    Result[High(Result)] := 0;
    for I := 0 to High(Result) do
      Result[I] := Result[I] xor Mul(D[I], Factor);
  end;
end;

function Interleave(const Data: TBytes; Ver: integer; Level: TQRLevel): TBytes;
var
  Count, EccLen, Raw, Short, ShortLen, I, J, K, Len, N: integer;
  D, Ecc: TBytes;
  Parts: array of TBytes;
begin
  Count := BLOCKS[Level, Ver];
  EccLen := ECC_PER_BLOCK[Level, Ver];
  Raw := RawModules(Ver) div 8;
  Short := Count - Raw mod Count;
  ShortLen := Raw div Count;
  D := Divisor(EccLen);
  SetLength(Parts, Count);
  K := 0;
  for I := 0 to Count - 1 do
  begin
    Len := ShortLen - EccLen + Ord(I >= Short);
    Ecc := Remainder(Data, K, Len, D);
    SetLength(Parts[I], ShortLen + 1);
    Move(Data[K], Parts[I][0], Len);
    N := Len;
    if I < Short then
    begin
      Parts[I][N] := 0;
      Inc(N);
    end;
    Move(Ecc[0], Parts[I][N], EccLen);
    Inc(K, Len);
  end;
  SetLength(Result, Raw);
  N := 0;
  for I := 0 to ShortLen do
    for J := 0 to Count - 1 do
      if (I <> ShortLen - EccLen) or (J >= Short) then
      begin
        Result[N] := Parts[J][I];
        Inc(N);
      end;
end;

// ---------------------------------------------------------------- drawing

procedure TBuilder.Init(Ver: integer);
var
  I: integer;
begin
  Size := Ver * 4 + 17;
  SetLength(Dark, Size * Size);
  SetLength(Fixed, Size * Size);
  for I := 0 to High(Dark) do
  begin
    Dark[I] := false;
    Fixed[I] := false;
  end;
end;

procedure TBuilder.Put(X, Y: integer; On_: boolean);
begin
  Dark[Y * Size + X] := On_;
  Fixed[Y * Size + X] := true;
end;

procedure TBuilder.Finder(X, Y: integer);
var
  DX, DY, Dist: integer;
begin
  for DY := -4 to 4 do
    for DX := -4 to 4 do
    begin
      Dist := abs(DX);
      if abs(DY) > Dist then
        Dist := abs(DY);
      if (X + DX >= 0) and (X + DX < Size) and (Y + DY >= 0) and (Y + DY < Size) then
        Put(X + DX, Y + DY, (Dist <> 2) and (Dist <> 4));
    end;
end;

procedure TBuilder.Alignment(X, Y: integer);
var
  DX, DY, Dist: integer;
begin
  for DY := -2 to 2 do
    for DX := -2 to 2 do
    begin
      Dist := abs(DX);
      if abs(DY) > Dist then
        Dist := abs(DY);
      Put(X + DX, Y + DY, Dist <> 1);
    end;
end;

procedure TBuilder.FormatBits(Level: TQRLevel; M: integer);
var
  Data, Rem, Bits, I: integer;

  function Bit(N: integer): boolean;
  begin
    Result := ((Bits shr N) and 1) <> 0;
  end;

begin
  Data := FORMAT_BITS[Level] shl 3 or M;
  Rem := Data;
  for I := 0 to 9 do
    Rem := (Rem shl 1) xor ((Rem shr 9) * $537);
  Bits := (Data shl 10 or Rem) xor $5412;
  for I := 0 to 5 do
    Put(8, I, Bit(I));
  Put(8, 7, Bit(6));
  Put(8, 8, Bit(7));
  Put(7, 8, Bit(8));
  for I := 9 to 14 do
    Put(14 - I, 8, Bit(I));
  for I := 0 to 7 do
    Put(Size - 1 - I, 8, Bit(I));
  for I := 8 to 14 do
    Put(8, Size - 15 + I, Bit(I));
  Put(8, Size - 8, true);
end;

procedure TBuilder.VersionBits(Ver: integer);
var
  Rem, Bits, I, A, B: integer;
begin
  if Ver < 7 then
    Exit;
  Rem := Ver;
  for I := 0 to 11 do
    Rem := (Rem shl 1) xor ((Rem shr 11) * $1F25);
  Bits := Ver shl 12 or Rem;
  for I := 0 to 17 do
  begin
    A := Size - 11 + I mod 3;
    B := I div 3;
    Put(A, B, ((Bits shr I) and 1) <> 0);
    Put(B, A, ((Bits shr I) and 1) <> 0);
  end;
end;

procedure TBuilder.Functions(Ver: integer; Level: TQRLevel);
var
  I, J, Count, Step, P: integer;
  Pos: array of integer;
begin
  for I := 0 to Size - 1 do
  begin
    Put(6, I, I mod 2 = 0);
    Put(I, 6, I mod 2 = 0);
  end;
  Finder(3, 3);
  Finder(Size - 4, 3);
  Finder(3, Size - 4);
  if Ver > 1 then
  begin
    Count := Ver div 7 + 2;
    Step := ((Ver * 4 + 4 + (Count * 2 - 2) - 1) div (Count * 2 - 2)) * 2;
    SetLength(Pos, Count);
    Pos[0] := 6;
    P := Size - 7;
    for I := Count - 1 downto 1 do
    begin
      Pos[I] := P;
      Dec(P, Step);
    end;
    for I := 0 to Count - 1 do
      for J := 0 to Count - 1 do
        if not (((I = 0) and (J = 0)) or ((I = 0) and (J = Count - 1)) or ((I = Count - 1) and (J = 0))) then
          Alignment(Pos[I], Pos[J]);
  end;
  FormatBits(Level, 0); // only to mark the place
  VersionBits(Ver);
end;

procedure TBuilder.Codewords(const Data: TBytes);
var
  I, Right, Vert, J, X, Y: integer;
  Up: boolean;
begin
  I := 0;
  Right := Size - 1;
  while Right >= 1 do
  begin
    if Right = 6 then
      Right := 5;
    for Vert := 0 to Size - 1 do
      for J := 0 to 1 do
      begin
        X := Right - J;
        Up := ((Right + 1) and 2) = 0;
        if Up then
          Y := Size - 1 - Vert
        else
          Y := Vert;
        if not Fixed[Y * Size + X] and (I < Length(Data) * 8) then
        begin
          Dark[Y * Size + X] := ((Data[I shr 3] shr (7 - (I and 7))) and 1) <> 0;
          Inc(I);
        end;
      end;
    Dec(Right, 2);
  end;
end;

procedure TBuilder.ApplyMask(M: integer);
var
  X, Y: integer;
  Flip: boolean;
begin
  for Y := 0 to Size - 1 do
    for X := 0 to Size - 1 do
    begin
      case M of
        0: Flip := (X + Y) mod 2 = 0;
        1: Flip := Y mod 2 = 0;
        2: Flip := X mod 3 = 0;
        3: Flip := (X + Y) mod 3 = 0;
        4: Flip := (X div 3 + Y div 2) mod 2 = 0;
        5: Flip := X * Y mod 2 + X * Y mod 3 = 0;
        6: Flip := (X * Y mod 2 + X * Y mod 3) mod 2 = 0;
      else
        Flip := ((X + Y) mod 2 + X * Y mod 3) mod 2 = 0;
      end;
      if Flip and not Fixed[Y * Size + X] then
        Dark[Y * Size + X] := not Dark[Y * Size + X];
    end;
end;

// the rules of the standard, the one that looks like a finder left out: any
// mask can be read, this only avoids the worst ones
function TBuilder.Penalty: integer;
var
  X, Y, Run, Total, K: integer;
  Last, D: boolean;
begin
  Result := 0;
  for Y := 0 to Size - 1 do
  begin
    Run := 0;
    Last := false;
    for X := 0 to Size - 1 do
    begin
      D := Dark[Y * Size + X];
      if (X > 0) and (D = Last) then
        Inc(Run)
      else
      begin
        if Run >= 5 then
          Inc(Result, Run - 2);
        Run := 1;
      end;
      Last := D;
    end;
    if Run >= 5 then
      Inc(Result, Run - 2);
  end;
  for X := 0 to Size - 1 do
  begin
    Run := 0;
    Last := false;
    for Y := 0 to Size - 1 do
    begin
      D := Dark[Y * Size + X];
      if (Y > 0) and (D = Last) then
        Inc(Run)
      else
      begin
        if Run >= 5 then
          Inc(Result, Run - 2);
        Run := 1;
      end;
      Last := D;
    end;
    if Run >= 5 then
      Inc(Result, Run - 2);
  end;
  for Y := 0 to Size - 2 do
    for X := 0 to Size - 2 do
    begin
      D := Dark[Y * Size + X];
      if (Dark[Y * Size + X + 1] = D) and (Dark[(Y + 1) * Size + X] = D) and (Dark[(Y + 1) * Size + X + 1] = D) then
        Inc(Result, 3);
    end;
  Total := 0;
  for X := 0 to High(Dark) do
    Inc(Total, Ord(Dark[X]));
  K := (abs(Total * 20 - Length(Dark) * 10) + Length(Dark) - 1) div Length(Dark) - 1;
  if K > 0 then
    Inc(Result, K * 10);
end;

// ---------------------------------------------------------------- the code

function MakeQR(const Data: RawByteString; Level: TQRLevel; Version, Mask: integer): TQRCode;
var
  Ver, Cap, Bits, I, M, Best, Score: integer;
  Buf: TBytes;
  B: TBuilder;
  Keep: array of boolean;

  procedure Add(Value, Count: integer);
  var
    K: integer;
  begin
    for K := Count - 1 downto 0 do
    begin
      if ((Value shr K) and 1) <> 0 then
        Buf[Bits shr 3] := Buf[Bits shr 3] or (1 shl (7 - (Bits and 7)));
      Inc(Bits);
    end;
  end;

  function Needed(V: integer): integer;
  begin
    Result := 4 + 8 + 8 * Length(Data);
    if V >= 10 then
      Inc(Result, 8);
  end;

begin
  Result.Size := 0;
  Result.Version := 0;
  Result.Mask := 0;
  SetLength(Result.Dark, 0);
  Ver := 0;
  if Version > 0 then
  begin
    if (Version <= QR_MAX_VERSION) and (Needed(Version) <= DataCodewords(Version, Level) * 8) then
      Ver := Version;
  end
  else
    for I := 1 to QR_MAX_VERSION do
      if Needed(I) <= DataCodewords(I, Level) * 8 then
      begin
        Ver := I;
        Break;
      end;
  if Ver = 0 then
    Exit;

  Cap := DataCodewords(Ver, Level);
  SetLength(Buf, Cap);
  for I := 0 to Cap - 1 do
    Buf[I] := 0;
  Bits := 0;
  Add(4, 4);
  if Ver >= 10 then
    Add(Length(Data), 16)
  else
    Add(Length(Data), 8);
  for I := 1 to Length(Data) do
    Add(Ord(Data[I]), 8);
  I := Cap * 8 - Bits;
  if I > 4 then
    I := 4;
  Add(0, I);
  Add(0, (8 - Bits mod 8) mod 8);
  I := 0;
  while Bits < Cap * 8 do
  begin
    if I mod 2 = 0 then
      Add($EC, 8)
    else
      Add($11, 8);
    Inc(I);
  end;

  B.Init(Ver);
  B.Functions(Ver, Level);
  B.Codewords(Interleave(Buf, Ver, Level));
  Best := Mask;
  if (Best < 0) or (Best > 7) then
  begin
    Best := 0;
    Score := MaxInt;
    Keep := Copy(B.Dark);
    for M := 0 to 7 do
    begin
      B.ApplyMask(M);
      B.FormatBits(Level, M);
      I := B.Penalty;
      if I < Score then
      begin
        Score := I;
        Best := M;
      end;
      B.Dark := Copy(Keep);
    end;
  end;
  B.ApplyMask(Best);
  B.FormatBits(Level, Best);
  Result.Size := B.Size;
  Result.Version := Ver;
  Result.Mask := Best;
  Result.Dark := B.Dark;
end;

end.

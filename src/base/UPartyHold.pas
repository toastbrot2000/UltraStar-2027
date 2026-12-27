// Part of an unofficial fork of UltraStar Deluxe, written in December 2026 by
// Claude (Anthropic's AI) under the direction of the fork's owner, see docs/CHANGES.md.
// GPL-2.0-or-later, WITHOUT ANY WARRANTY, see LICENSE.

unit UPartyHold;

{*
 * The party round "Hold the line": a line rises while the part is sung; whoever
 * falls below it is out, the last one in wins.
 *
 * Each singer has a form between 0 and 1 that follows the rating of their lines
 * (0 = awful, 8 = perfect), so one bad line is not the end. The line rises
 * evenly over the first three quarters of the part and then stays; this curve
 * follows ConfiguredHoldThreshold of UltraStar CE (src/base/UPartyConfiguredRules.pas,
 * https://github.com/UltraStar-CE/USCE, GPL-2.0-or-later). The form, its start
 * and the height of the line are our own.
 *}

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

const
  HOLD_TOP = 0.6;     // the highest the line goes: lines rated "good" on average
  HOLD_START = 0.6;   // the form everybody begins with
  HOLD_FOLLOW = 0.25; // how much one line moves the form
  SAME_LINE = 0.3;    // seconds: ratings this close are of one line

type
  THoldLine = record
    Form: array[0..1] of single;
    Out: array[0..1] of boolean;
    OutAt: array[0..1] of real; // the moment of the line that put them out
    procedure Start;
    // the height of the line at a moment of the part, 0..HOLD_TOP
    function LineAt(Now, First, Last: real): single;
    // a line of singer P was rated; true when P falls out with it
    function Rated(P, Rating: integer; Now, First, Last: real): boolean;
    function InCount: integer;
  end;

implementation

uses
  Math;

procedure THoldLine.Start;
begin
  Form[0] := HOLD_START;
  Form[1] := HOLD_START;
  Out[0] := false;
  Out[1] := false;
  OutAt[0] := -1;
  OutAt[1] := -1;
end;

function THoldLine.LineAt(Now, First, Last: real): single;
begin
  Result := 0;
  if Last > First then
    Result := HOLD_TOP * EnsureRange((Now - First) / (0.75 * (Last - First)), 0.0, 1.0);
end;

function THoldLine.Rated(P, Rating: integer; Now, First, Last: real): boolean;
begin
  Result := false;
  if not (P in [0, 1]) or Out[P] then
    Exit;
  Form[P] := Form[P] + (EnsureRange(Rating, 0, 8) / 8 - Form[P]) * HOLD_FOLLOW;
  if Form[P] < LineAt(Now, First, Last) then
  begin
    Out[P] := true;
    OutAt[P] := Now;
    Result := true;
    // both fall with the same line: nobody held it longer, both go on
    if Out[1 - P] and (Abs(OutAt[1 - P] - Now) < SAME_LINE) then
    begin
      Out[0] := false;
      Out[1] := false;
      Result := false;
    end;
  end;
end;

function THoldLine.InCount: integer;
begin
  Result := Ord(not Out[0]) + Ord(not Out[1]);
end;

end.

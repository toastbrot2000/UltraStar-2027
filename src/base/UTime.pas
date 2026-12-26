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
 * $URL: svn://basisbit@svn.code.sf.net/p/ultrastardx/svn/trunk/src/base/UTime.pas $
 * $Id: UTime.pas 3103 2014-11-22 23:21:19Z k-m_schindler $
 *}

unit UTime;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

type
  TTime = class
    public
      constructor Create;
      function GetTime(): real;
  end;

  TRelativeTimerState = (rtsStopped, rtsWait, rtsPaused, rtsRunning);

  TRelativeTimer = class
    private
      AbsoluteTime: int64;      // system-clock reference time for calculation of CurrentTime
      RelativeTime: real;
      State: TRelativeTimerState;
    public
      constructor Create();
      procedure Start(WaitForTrigger: boolean = false);
      procedure Pause();
      procedure Stop();
      function GetTime(): real;
      procedure SetTime(Time: real);
      function GetState(): TRelativeTimerState;
  end;

  TSyncSource = class
    function GetClock(): real; virtual; abstract;
  end;

  {*
   * Follows a sound that clicks once per second. The position of a sound is only
   * known roughly and starts again when the sound repeats, so the time comes from
   * the system clock. It is corrected where a pass ends, never on the way: what
   * moves with it has the same speed from one side to the other.
   *}
  TPulseClock = class
    private
      fOffset: double;     // sound minus clock
      fErrors: array of double;
      fCount: integer;
      fSound: double;      // the last position
      fStart, fBegan: double; // of the sound, of this pass
      fTime, fEdge: double; // where this pass began
      fRunning, fReady: boolean;
      function Middle: double;
    public
      procedure Reset;
      // Clock and Sound in seconds; -0.5..0.5 around the click that is heard Late seconds later
      function Follow(Clock, Sound, Late: double): double;
      property Ready: boolean read fReady; // the sound was heard long enough
  end;

function PreciseTime: double; // seconds, of the system clock

procedure CountSkipTimeSet;
procedure CountSkipTime;

var
  USTime:       TTime;

  TimeNew:     int64;
  TimeOld:     int64;
  TimeSkip:    real;

implementation

uses
  Math,
  sdl2,
  UCommon;
  
const
  cSDLCorrectionRatio = 1000;

(*
BEST Option now ( after discussion with whiteshark ) seems to be to use SDL
timer functions...

SDL_delay
SDL_GetTicks
http://www.gamedev.net/community/forums/topic.asp?topic_id=466145&whichpage=1%EE%8D%B7
*)


procedure CountSkipTimeSet;
begin
  TimeNew := SDL_GetTicks();
end;

procedure CountSkipTime;
begin
  TimeOld  := TimeNew;
  TimeNew  := SDL_GetTicks();
  TimeSkip := (TimeNew-TimeOld) / cSDLCorrectionRatio;
end;

function PreciseTime: double;
begin
  Result := SDL_GetPerformanceCounter / SDL_GetPerformanceFrequency;
end;

{**
 * TPulseClock
 **}

const
  PULSE_SETTLE = 0.6; // s until the first guess is good enough

procedure TPulseClock.Reset;
begin
  fRunning := false;
  fReady := false;
  fCount := 0;
  fEdge := -1e9;
  fSound := -1;
end;

// a single picture that came late does not count
function TPulseClock.Middle: double;
var
  I, K: integer;
  E: double;
begin
  Result := 0;
  if fCount = 0 then
    Exit;
  for I := 1 to fCount - 1 do
  begin
    E := fErrors[I];
    K := I;
    while (K > 0) and (fErrors[K - 1] > E) do
    begin
      fErrors[K] := fErrors[K - 1];
      Dec(K);
    end;
    fErrors[K] := E;
  end;
  Result := fErrors[fCount div 2];
  fCount := 0;
end;

function TPulseClock.Follow(Clock, Sound, Late: double): double;
var
  E, Before: double;
begin
  // it has begun, and it goes on
  if (Sound > 0) and (Sound <> fSound) then
  begin
    if not fRunning then
    begin
      fRunning := true;
      fOffset := Sound - Clock;
      fStart := Clock;
      fTime := Clock + fOffset - Late;
    end;
    // it repeats after whole seconds
    E := Sound - Clock - fOffset;
    E := E - Floor(E + 0.5);
    if fCount < 1000 then
    begin
      if fCount > High(fErrors) then
        SetLength(fErrors, fCount + 250);
      fErrors[fCount] := E;
      Inc(fCount);
    end;
  end;
  fSound := Sound;
  if not fRunning then
    Exit(0);

  if not fReady and (Clock - fStart >= PULSE_SETTLE) then
  begin
    fOffset := fOffset + Middle;
    fReady := true;
    fBegan := Clock;
  end;

  Before := fTime;
  fTime := Clock + fOffset - Late;
  // the other side: half a second before the next click
  if fReady and (Floor(fTime + 0.5) > Floor(Before + 0.5)) and (Clock - fBegan > 0.5) then
  begin
    fEdge := Floor(fTime + 0.5) - 0.5;
    fOffset := fOffset + Middle;
    fTime := Clock + fOffset - Late;
    fBegan := Clock;
  end;
  // the sound was late: waits at the side, never back over the edge
  if fReady and (fTime < fEdge) and (Clock - fBegan < 0.6) then
    Exit(-0.5);
  Result := fTime - Floor(fTime + 0.5);
end;

{**
 * TTime
 **}

constructor TTime.Create;
begin
  inherited;
  CountSkipTimeSet;
end;

function TTime.GetTime: real;
begin
  Result := SDL_GetTicks() / cSDLCorrectionRatio;
end;

{**
 * TRelativeTimer
 **}

(**
 * Creates a new relative timer.
 * A relative timer works like a stop-watch. It can be paused and
 * resumed afterwards, continuing with the counter it had when it was paused.
 *)
constructor TRelativeTimer.Create();
begin
  State := rtsStopped;
  AbsoluteTime := 0;
  RelativeTime := 0;
end;

(**
 * Starts the timer.
 * If WaitForTrigger is false the timer will be started immediately.
 * If WaitForTrigger is true the timer will be started when a trigger event
 * occurs. A trigger event is a call of one of the Get-/SetTime() methods.
 * In addition the timer can be started by calling this method again with
 * WaitForTrigger set to false.
 *)
procedure TRelativeTimer.Start(WaitForTrigger: boolean = false);
begin
  case (State) of
    rtsStopped, rtsPaused: begin
      if (WaitForTrigger) then
      begin
        State := rtsWait;
      end
      else
      begin
        State := rtsRunning;
        AbsoluteTime := SDL_GetTicks();
      end;
    end;

    rtsWait: begin
      if (not WaitForTrigger) then
      begin
        State := rtsRunning;
        AbsoluteTime := SDL_GetTicks();
        RelativeTime := 0;
      end;
    end;
  end;
end;

(**
 * Pauses the timer and leaves the counter untouched.
 *)
procedure TRelativeTimer.Pause();
begin
  if (State = rtsRunning) then
  begin
    // Important: GetTime() must be called in running state
    RelativeTime := GetTime();
    State := rtsPaused;
  end;
end;

(**
 * Stops the timer and sets its counter to 0.
 *)
procedure TRelativeTimer.Stop();
begin
  if (State <> rtsStopped) then
  begin
    State := rtsStopped;
    RelativeTime := 0;
  end;
end;

(**
 * Returns the current counter of the timer.
 * If WaitForTrigger was true in Start() the timer will be started
 * if it was not already running.
 *)
function TRelativeTimer.GetTime(): real;
begin
  case (State) of
    rtsStopped, rtsPaused:
      Result := RelativeTime;
    rtsRunning:
      Result := RelativeTime + (SDL_GetTicks() - AbsoluteTime) / cSDLCorrectionRatio;
    rtsWait: begin
      // start triggered
      State := rtsRunning;
      AbsoluteTime := SDL_GetTicks();
      Result := RelativeTime;
    end;
  end;
end;

(**
 * Sets the counter of the timer.
 * If WaitForTrigger was true in Start() the timer will be started
 * if it was not already running.
 *)
procedure TRelativeTimer.SetTime(Time: real);
begin
  RelativeTime := Time;
  AbsoluteTime := SDL_GetTicks();
  // start triggered
  if (State = rtsWait) then
    State := rtsRunning;
end;

function TRelativeTimer.GetState(): TRelativeTimerState;
begin
  Result := State;
end;

end.

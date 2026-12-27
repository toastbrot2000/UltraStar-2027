// Part of an unofficial fork of UltraStar Deluxe, written in December 2026 by
// Claude (Anthropic's AI) under the direction of the fork's owner, see docs/CHANGES.md.
// GPL-2.0-or-later, WITHOUT ANY WARRANTY, see LICENSE.

program UnitTests;

// Tests without a window, a microphone or songs of the user.
// "make test" or test/run.sh builds and runs them.

{$MODE Delphi}
{$APPTYPE CONSOLE}

uses
  {$IFDEF UNIX}
  cthreads,
  cwstring,
  {$ENDIF}
  consoletestrunner,
  TestPartyRules,
  TestPartyQuiz,
  TestPartyHold,
  TestPartyTitles,
  TestSongs,
  TestData,
  TestQueue,
  TestPhone,
  TestWeb,
  TestUpdate;

var
  App: TTestRunner;
begin
  DefaultFormat := fPlain;
  DefaultRunAllTests := true;
  App := TTestRunner.Create(nil);
  App.Initialize;
  App.Title := 'UltraStar 2027 unit tests';
  App.Run;
  App.Free;
end.

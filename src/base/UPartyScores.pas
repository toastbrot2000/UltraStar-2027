// Part of an unofficial fork of UltraStar Deluxe, written in December 2026 by
// Claude (Anthropic's AI) under the direction of the fork's owner, see docs/CHANGES.md.
// GPL-2.0-or-later, WITHOUT ANY WARRANTY, see LICENSE.

unit UPartyScores;

{*
 * Points of party rounds, kept apart from the high scores.
 *
 * A party sings only part of a song, so its points are never high scores and
 * never count for what somebody usually gets. They are still worth having:
 * how hard a goal is, or how a surprise feels, can only be judged later from
 * real evenings. Nothing here is shown anywhere or leaves the computer.
 *
 * The table is made at the first party round. The score file is copied once
 * before that. Writing never stops a round: a failure is only logged.
 *}

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

type
  // one singer, or one microphone, in one round
  TPartyScore = record
    Party: int64;          // when the party began, as Unix time
    Round, Turn: integer;  // round from 1, turn 1 or 2 with one microphone
    Kind, Twist, Event: UTF8String;
    Artist, Title: UTF8String;
    PartStart, PartEnd: real; // seconds in the song
    ProfileID: integer;    // -1 for a guest without a profile
    Name: UTF8String;      // several with '+' if they shared the microphone
    Mic: integer;          // from 1, 0 if everybody had the same one
    Points: integer;       // what counted, with double points
    Bonus: integer;        // of which double points
    Notes, LineBonus, Golden: integer;
    Turbo: boolean;
    Target: integer;       // 0 = none
    Made: integer;         // -1 = no goal, 0 or 1
    Won: boolean;
    Stars: integer;
    Vocals: real;          // how loud the voice of the record was at the end, 0 to 1;
                           // 'bare' rows from builds before commit 15d9cacb say 0, but the voice
                           // was heard: leave them out (see docs/CHANGES.md)
    Lines: UTF8String;     // rating of every line, 0 (awful) to 8 (perfect), separated by commas
  end;

const
  PARTY_TABLE = 'us_party_scores';

procedure AddPartyScore(const S: TPartyScore);

implementation

uses
  Classes,
  DateUtils,
  SysUtils,
  SQLiteTable3,
  UDataBase,
  ULog;

procedure Prepare(DB: TSQLiteDatabase);
var
  Old, Copy_: TFileStream;
  Name: string;
begin
  if not DB.TableExists(PARTY_TABLE) then
  begin
    // once, before anything new is written to the file
    Name := DataBase.Filename.ToNative;
    if FileExists(Name) and not FileExists(Name + '.before-party-scores') then
    begin
      Old := TFileStream.Create(Name, fmOpenRead or fmShareDenyNone);
      try
        Copy_ := TFileStream.Create(Name + '.before-party-scores', fmCreate);
        try
          Copy_.CopyFrom(Old, 0);
        finally
          Copy_.Free;
        end;
      finally
        Old.Free;
      end;
    end;
    DB.ExecSQL('CREATE TABLE IF NOT EXISTS [' + PARTY_TABLE + '] (' +
      '[Date] INTEGER NOT NULL, [Party] INTEGER NOT NULL, [Round] INTEGER NOT NULL, [Turn] INTEGER NOT NULL, ' +
      '[Kind] TEXT NOT NULL, [Twist] TEXT NOT NULL, [Event] TEXT NOT NULL, ' +
      '[Artist] TEXT NOT NULL, [Title] TEXT NOT NULL, [PartStart] REAL NOT NULL, [PartEnd] REAL NOT NULL, ' +
      '[ProfileID] INTEGER NOT NULL, [Name] TEXT NOT NULL, [Mic] INTEGER NOT NULL, ' +
      '[Points] INTEGER NOT NULL, [Bonus] INTEGER NOT NULL, [Notes] INTEGER NOT NULL, [LineBonus] INTEGER NOT NULL, [Golden] INTEGER NOT NULL, ' +
      '[Turbo] INTEGER NOT NULL, [Target] INTEGER NOT NULL, [Made] INTEGER NOT NULL, [Won] INTEGER NOT NULL, [Stars] INTEGER NOT NULL, ' +
      '[Vocals] REAL NOT NULL, [Lines] TEXT NOT NULL);');
  end;
end;

procedure AddPartyScore(const S: TPartyScore);
begin
  try
    if not Assigned(DataBase) or not Assigned(DataBase.DB) then
      Exit;
    Prepare(DataBase.DB);
    DataBase.DB.ExecSQL('INSERT INTO [' + PARTY_TABLE + '] VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);',
      [DateTimeToUnix(Now), S.Party, S.Round, S.Turn, S.Kind, S.Twist, S.Event, S.Artist, S.Title,
       S.PartStart, S.PartEnd, S.ProfileID, S.Name, S.Mic, S.Points, S.Bonus, S.Notes, S.LineBonus, S.Golden,
       Ord(S.Turbo), S.Target, S.Made, Ord(S.Won), S.Stars, S.Vocals, S.Lines]);
  except
    on E: Exception do
    begin
      Log.LogError('Party points not saved: ' + E.Message, 'AddPartyScore');
    end;
  end;
end;

end.

// Part of an unofficial fork of UltraStar Deluxe, written in December 2026 by
// Claude (Anthropic's AI) under the direction of the fork's owner, see docs/CHANGES.md.
// GPL-2.0-or-later, WITHOUT ANY WARRANTY, see LICENSE.

unit TestUpdate;

{$MODE Delphi}

interface

uses
  fpcunit,
  testregistry;

type
  TUpdateTests = class(TTestCase)
    published
      procedure ComparesVersions;
      procedure ReadsRelease;
      procedure RefusesBadReleases;
  end;

implementation

uses
  SysUtils,
  UUpdate;

const
  HOME = 'https://github.com/someone/game/releases/download/';

function Json(const Tag, Name, Url, Digest: string): string;
begin
  Result := '{"tag_name":"' + Tag + '","assets":[{"name":"source.zip"},{"name":"' + Name +
    '","browser_download_url":"' + Url + '","digest":' + Digest + '}]}';
end;

procedure TUpdateTests.ComparesVersions;
begin
  AssertTrue(NewerVersion('1.10.0', '1.9.9'));
  AssertTrue(NewerVersion('2', '1.9'));
  AssertTrue(NewerVersion('1.0.0.1', '1.0.0'));
  AssertFalse(NewerVersion('1.0', '1.0.0'));
  AssertFalse(NewerVersion('0.9.9', '1.0.0'));
end;

procedure TUpdateTests.ReadsRelease;
var
  R: TRelease;
begin
  AssertTrue(ReadRelease(Json('v1.2.0', 'UltraStar-2027-Setup-1.2.0.exe', HOME + 'v1.2.0/UltraStar-2027-Setup-1.2.0.exe',
    '"sha256:' + StringOfChar('A', 64) + '"'), HOME, R));
  AssertEquals('1.2.0', R.Version);
  AssertEquals(StringOfChar('a', 64), R.Sha256);
end;

procedure TUpdateTests.RefusesBadReleases;
var
  R: TRelease;
  Good: string;
begin
  Good := '"sha256:' + StringOfChar('a', 64) + '"';
  AssertFalse('no checksum', ReadRelease(Json('v1.2', 'Setup.exe', HOME + 'v1.2/Setup.exe', 'null'), HOME, R));
  AssertFalse('other place', ReadRelease(Json('v1.2', 'Setup.exe', 'https://example.com/Setup.exe', Good), HOME, R));
  AssertFalse('no installer', ReadRelease(Json('v1.2', 'game.zip', HOME + 'v1.2/game.zip', Good), HOME, R));
  AssertFalse('strange version', ReadRelease(Json('v1.2-beta', 'Setup.exe', HOME + 'x/Setup.exe', Good), HOME, R));
  AssertFalse('not found', ReadRelease('{"message":"Not Found"}', HOME, R));
  AssertFalse('no json', ReadRelease('<html>', HOME, R));
end;

initialization
  RegisterTest(TUpdateTests);
end.

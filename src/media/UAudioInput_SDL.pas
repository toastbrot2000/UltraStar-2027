// UltraStar Deluxe - Karaoke Game
// SPDX-License-Identifier: GPL-2.0-or-later

unit UAudioInput_SDL;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I ../switches.inc}

uses
  Classes,
  SysUtils,
  UMusic;

implementation

uses
  sdl2,
  ctypes,
  UMediaCore_SDL,
  math,
  UIni,
  ULog,
  URecord;

type
  TAudioInput_SDL = class(TAudioInputBase)
    private
      Initialized: boolean;
      function EnumDevices(): boolean;
    public
      function GetName: string; override;
      function InitializeRecord(ScanMode: TAudioInputScanMode): boolean; override;
      function FinalizeRecord: boolean; override;
  end;

  TSDLInputDevice = class(TAudioInputDevice)
    private
      DevID:   TSDL_AudioDeviceID;
      UseName: boolean;
      Wanted:  boolean; // started and not stopped since
      LastSound, QuietWait, QuietTry: cardinal; // see Tend
      function Present(const AName: UTF8String): boolean;
      function Replacement(out Guess: boolean): UTF8String;
    public
      function Start(): boolean; override;
      function Stop():  boolean; override;
      function Lost: boolean; override;
      function Reopen: boolean; override;
      procedure Tend; override;

  end;

const
  // Capture chunk size if the config has no Latency[] entry. SDL's own default
  // (2048 samples = 46 ms at 44.1 kHz) delays the newest mic data by up to that
  // much; the former BASS backend used 20 ms.
  DEFAULT_CAPTURE_LATENCY_MS = 20;

procedure MicrophoneCallback(inputDevice: TSDLInputDevice; input: pointer; len: cint); cdecl;
var
  I: integer;
begin
  for I := 0 to len - 1 do
    if PByteArray(input)^[I] <> 0 then
    begin
      inputDevice.LastSound := SDL_GetTicks;
      Break;
    end;
  AudioInputProcessor.HandleMicrophoneData(input, len, inputDevice);
end;

function TSDLInputDevice.Start(): boolean;
var
  devName: PChar;
  spec:    TSDL_AudioSpec;
  latency: integer;
begin
  Result := false;
  Wanted := true;

  if DevID <= 0 then
  begin
    FillChar(spec, SizeOf(spec), 0);
    with spec do
    begin
      freq := Round(AudioFormat.SampleRate);
      format := AUDIO_S16SYS;
      channels := AudioFormat.Channels;
      callback := @MicrophoneCallback;
      userdata := pointer(Self);

      latency := Ini.InputDeviceConfig[CfgIndex].Latency;
      if latency <= 0 then // LATENCY_AUTODETECT
        latency := DEFAULT_CAPTURE_LATENCY_MS;
      // power of two closest to the wanted duration (1024 at 44.1/48 kHz for 20 ms)
      samples := 1 shl Round(Max(Log2(freq / 1000 * latency), 0));
    end;

    devName := nil;
    if UseName then
      devName := PChar(Name);

    DevID := SDL_OpenAudioDevice(devName, 1, @spec, @spec, 0);
    if DevID > 0 then
    begin
      Log.LogStatus('InputDevice "' + Name + '" opened: ' +
                    SDLAudioSpecToStr(spec) + ', ' +
                    IntToStr(spec.samples) + ' samples (' +
                    IntToStr(round(spec.samples * 1000 / spec.freq)) +
                    'ms) per callback', 'SDL');
      LastSound := SDL_GetTicks;
      SDL_PauseAudioDevice(DevID, 0);
    end;
    if DevID <= 0 then
      Log.LogError('Could not open input device "' + Name + '": ' + SDL_GetError, 'SDL');
  end;

  Result := (DevID > 0);
end;

function TSDLInputDevice.Stop(): boolean;
begin
  Wanted := false;
  if DevID > 0 then
    SDL_CloseAudioDevice(DevID);
  DevID := 0;
  Result := true;
end;

// SDL keeps a device open after it was unplugged, but stops it
function TSDLInputDevice.Lost: boolean;
begin
  Result := Wanted and ((DevID <= 0) or (SDL_GetAudioDeviceStatus(DevID) = SDL_AUDIO_STOPPED));
end;

function TSDLInputDevice.Present(const AName: UTF8String): boolean;
var
  I: integer;
begin
  Result := false;
  for I := 0 to SDL_GetNumAudioDevices(1) - 1 do
    if UTF8String(SDL_GetAudioDeviceName(I, 1)) = AName then
      Exit(true);
end;

var
  TwinRound: cardinal = 0; // ticks when two alike were given out again, see Replacement

// The device to open instead, when Windows gave this microphone another number.
// One new device of the same kind: that one. Two alike that both came back with
// new numbers: given out in the order of their names, which may swap the
// singers, so Guess says to show it.
function TSDLInputDevice.Replacement(out Guess: boolean): UTF8String;
var
  I, J: integer;
  Candidate: UTF8String;
  Free_, Gone: TStringList;
  Device: TAudioInputDevice;
begin
  Result := '';
  Guess := false;
  Free_ := TStringList.Create;
  Gone := TStringList.Create;
  try
    for I := 0 to SDL_GetNumAudioDevices(1) - 1 do
    begin
      Candidate := UTF8String(SDL_GetAudioDeviceName(I, 1));
      if (Candidate = '') or (MicKind(Candidate) <> MicKind(Name)) then
        Continue;
      Device := nil;
      for J := 0 to High(AudioInputProcessor.DeviceList) do
        if Assigned(AudioInputProcessor.DeviceList[J]) and (AudioInputProcessor.DeviceList[J].Name = Candidate) then
          Device := AudioInputProcessor.DeviceList[J];
      if Device = nil then
        Free_.Add(Candidate);
    end;
    for J := 0 to High(AudioInputProcessor.DeviceList) do
    begin
      Device := AudioInputProcessor.DeviceList[J];
      if Assigned(Device) and Device.WasLost and (MicKind(Device.Name) = MicKind(Name)) and not Present(Device.Name) then
        Gone.Add(Device.Name);
    end;
    Result := PairAlike(Name, Free_, Gone, Guess);
    if Guess then
      TwinRound := SDL_GetTicks
    else if Result <> '' then
      Guess := SDL_GetTicks - TwinRound < 3000; // the second of two alike
  finally
    Free_.Free;
    Gone.Free;
  end;
end;

function TSDLInputDevice.Reopen: boolean;
var
  Other: UTF8String;
  Guess: boolean;
begin
  Result := false;
  Guess := false;
  if UseName and not Present(Name) then
  begin
    Other := Replacement(Guess);
    if Other = '' then
      Exit;
    Log.LogStatus('InputDevice "' + Name + '" is back as "' + Other + '"', 'SDL');
    Name := Other;
  end;
  if DevID > 0 then
    SDL_CloseAudioDevice(DevID);
  DevID := 0;
  Result := Start and not Lost;
  if Result and Guess then
    Guessed := Max(1, SDL_GetTicks);
end;

// On Linux (PipeWire, PulseAudio) SDL can keep a microphone that dropped off
// the bus "playing" with nothing but zeros. After 1.5 s of exact zeros it is
// opened again, quietly and less often each time (a muted microphone looks the
// same). Not on Windows: there SDL stops such a device, and a switched-off
// wireless microphone sends zeros too. Idea from USDX pull request #1475.
procedure TSDLInputDevice.Tend;
{$IFDEF LINUX}
const
  QUIET = 1500;
  MAX_WAIT = 12000;
var
  Now_: cardinal;
begin
  if not Wanted or (DevID <= 0) then
    Exit;
  Now_ := SDL_GetTicks;
  if Now_ - LastSound < QUIET then
  begin
    QuietWait := 0;
    Exit;
  end;
  if (QuietTry <> 0) and (integer(Now_ - QuietTry) < 0) then
    Exit;
  Log.LogStatus('InputDevice "' + Name + '" only sends zeros, opening it again', 'SDL');
  SDL_CloseAudioDevice(DevID);
  DevID := 0;
  Start;
  QuietWait := Min(integer(MAX_WAIT), Max(integer(QUIET), integer(QuietWait) * 2));
  QuietTry := Now_ + QuietWait;
end;
{$ELSE}
begin
end;
{$ENDIF}

function TAudioInput_SDL.GetName: String;
begin
  Result := 'SDL';
  if SDL_WasInit(SDL_INIT_AUDIO) <> 0 then
    Result := Result + ' (' + SDL_GetCurrentAudioDriver + ')';
end;

function TAudioInput_SDL.EnumDevices(): boolean;
var
  i:            integer;
  deviceIndex:  integer;
  maxDevices:   integer;
  name:         PChar;
  device:       TSDLInputDevice;
  spec:         TSDL_AudioSpec;
  dev:          TSDL_AudioDeviceID;
  deviceName:   UTF8String;
  channels:     integer;
  freq:         integer;
begin
  Result := false;

  LogSDLAudioInfo(true);

  maxDevices := SDL_GetNumAudioDevices(1);
  if maxDevices < 1 then
    maxDevices := 1;

  // init array-size to max. input-devices count
  SetLength(AudioInputProcessor.DeviceList, maxDevices);

  deviceIndex := 0;
  for i := 0 to High(AudioInputProcessor.DeviceList) do
  begin
    name := SDL_GetAudioDeviceName(i, 1);
    if (name = nil) and (i > 0) then
      break;

    deviceName := DEFAULT_SOURCE_NAME;
    if (name <> nil) then
      deviceName := name;
    deviceName := UnifyDeviceName(deviceName, i);
    if not ShouldProbeDevice(deviceName) then
      continue;

    // Request the device's native channel count. With 0, SDL picks stereo and
    // the sound server downmixes multi-channel interfaces (one mic per channel)
    // to 2 channels (#594). SDL_AUDIO_CHANNELS still overrides this.
    // Also request the device's native sample rate, so neither SDL nor the OS
    // resamples the mic (on Windows, WASAPI's AUTOCONVERTPCM would otherwise
    // convert e.g. 48 kHz to 44.1 kHz). URecord handles any rate.
    // Needs SDL >= 2.0.16 at build time and runtime; older SDL and backends
    // without format info (ALSA, DirectSound) keep the old behaviour.
    channels := 0;
    freq := 44100;
    if SDLGetAudioDeviceSpec(i, true, spec) then
    begin
      if (GetEnvironmentVariable('SDL_AUDIO_CHANNELS') = '') then
        channels := Min(spec.channels, 8); // SDL2 supports at most 8 channels </3
      if (spec.freq > 0) then
        freq := spec.freq;
    end;

    FillChar(spec, SizeOf(spec), 0);
    spec.freq := freq;
    spec.format := AUDIO_S16SYS;
    spec.channels := channels;
    spec.samples := 0;

    dev := SDL_OpenAudioDevice(name, 1, @spec, @spec, SDL_AUDIO_ALLOW_FREQUENCY_CHANGE or SDL_AUDIO_ALLOW_CHANNELS_CHANGE);
    if dev < 1 then
      continue;

    SDL_CloseAudioDevice(dev);

    device := TSDLInputDevice.Create();
    device.Name := deviceName;
    device.UseName := false;
    if name <> nil then
      device.UseName := true;


    // create audio-format info and resize capture-buffer array
    device.AudioFormat := TAudioFormatInfo.Create(
        spec.channels,
        spec.freq,
        asfS16
    );
    SetLength(device.CaptureChannel, device.AudioFormat.Channels);

    Log.LogStatus('InputDevice "' + device.Name + '"@' +
        IntToStr(device.AudioFormat.Channels) + 'x' +
        FloatToStr(device.AudioFormat.SampleRate) + 'Hz', 'SDL');

    AudioInputProcessor.DeviceList[deviceIndex] := device;
    Inc(deviceIndex);
  end;

  // adjust size to actual input-device count
  SetLength(AudioInputProcessor.DeviceList, deviceIndex);
  Log.LogStatus('#Input-Devices: ' + IntToStr(deviceIndex), 'SDL');
  Result := (deviceIndex > 0) or (ScanMode = aimFast);
end;

function TAudioInput_SDL.InitializeRecord(ScanMode: TAudioInputScanMode): boolean;
begin
  Result := false;

  if SDL_InitSubSystem(SDL_INIT_AUDIO) = -1 then
    Exit;

  Initialized := true;
  PrepareDeviceScan(ScanMode);
  Result := EnumDevices();
end;

function TAudioInput_SDL.FinalizeRecord: boolean;
begin
  CaptureStop;
  if Initialized then
  begin
    SDL_QuitSubSystem(SDL_INIT_AUDIO);
    Initialized := false;
  end;
  Result := inherited FinalizeRecord();
end;

initialization
  MediaManager.add(TAudioInput_SDL.Create);

end.

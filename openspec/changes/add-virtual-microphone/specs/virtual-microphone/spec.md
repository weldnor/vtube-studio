## ADDED Requirements

### Requirement: Virtual microphone output
vtube-output SHALL have a "Virtual microphone" output that receives the sound of "Voice output" from Godot in blocks with timestamps and plays it into a virtual audio device, like the virtual camera output does for frames.

#### Scenario: Output on
- **WHEN** the user turns on "Virtual microphone"
- **THEN** the device plays the sound of "Voice output" until the output is turned off

### Requirement: Linux device through PipeWire
On Linux, vtube-output SHALL create a microphone device named "vtube-studio microphone" through PipeWire, or PulseAudio without PipeWire, without a driver, and MUST remove it when the output stops or the application exits.

#### Scenario: Chrome on Linux
- **WHEN** the output is on and the user opens the microphone list in Zoom in Chrome
- **THEN** "vtube-studio microphone" is in the list
- **AND** it is gone after vtube-studio exits

### Requirement: Windows and macOS through installed cables
On Windows the output SHALL write to VB-CABLE and on macOS to BlackHole 2ch, both installed by the user. The application MUST NOT ship either of them.

#### Scenario: Zoom on Windows
- **WHEN** VB-CABLE is installed and the output is on
- **THEN** Zoom hears the voice from the microphone "CABLE Output"

### Requirement: Missing device
When no virtual audio device can be opened, the output MUST fail with a message for the user that names what to install and links to Installation, and MUST NOT stop the video outputs.

#### Scenario: No BlackHole
- **WHEN** BlackHole is not installed on macOS and the user turns on the output
- **THEN** the output shows an error with the installation link and the virtual camera keeps working

### Requirement: Audio delay
The output SHALL have an "Audio delay" in milliseconds. Its default MUST be the measured video latency minus the audio latency, shown next to the setting.

#### Scenario: Lips in sync
- **WHEN** the video reaches Zoom 120 ms after the camera and the sound 40 ms after the microphone
- **THEN** the default delay is 80 ms

### Requirement: Clock drift
The output MUST keep its buffer near its target over hours by dropping or repeating single frames or resampling slightly, so that the delay does not grow and the sound does not break.

#### Scenario: Two-hour stream
- **WHEN** the output runs for two hours
- **THEN** the measured voice delay changes by less than 20 ms

### Requirement: Privacy of the voice
The microphone sound SHALL leave the application only while the "Virtual microphone" output, "Monitor", "Listen" of a "Sound preview", a "Sound recording" or a video recording with sound is on, each turned on by the user. The docs and the microphone setting MUST say when the sound is sent.

#### Scenario: Output off
- **WHEN** the project has "Voice output" but none of these is on
- **THEN** no sound is sent to any device

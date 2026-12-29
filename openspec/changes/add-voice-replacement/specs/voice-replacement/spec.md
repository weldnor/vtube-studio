## ADDED Requirements

### Requirement: Local voice changer process
A "Voice changer" node SHALL send the dry voice to a local `vtube-voice` process and return the converted voice. The process MUST listen only on `127.0.0.1` and MUST run only while a node needs it. The voice MUST NOT leave the computer.

#### Scenario: No node
- **WHEN** the project has no "Voice changer"
- **THEN** the process does not run and nothing is downloaded

### Requirement: Two models
The node SHALL offer two models: OpenVoice V2, which needs a GPU, and MeanVC2, which works on a processor. "Automatic" SHALL be the default: OpenVoice V2 when the computer runs it fast enough, otherwise MeanVC2. The node MUST show which model works, and MUST say that MeanVC2 makes languages other than English and Chinese less clear.

#### Scenario: Computer with a GPU
- **WHEN** the model is "Automatic" and the GPU converts faster than the user speaks
- **THEN** OpenVoice V2 works

#### Scenario: Computer without a GPU
- **WHEN** the model is "Automatic" and no GPU can run OpenVoice V2
- **THEN** MeanVC2 works on the processor and the node says that Russian will be less clear

#### Scenario: Choice by hand
- **WHEN** the user chooses the other model
- **THEN** the same voice goes on with that model, after its download if it is not there yet

### Requirement: Downloads after consent
The application SHALL download the runtime and only the models that are used itself, only after the user agrees, and MUST show their size before. Every file MUST have a pinned version and a verified checksum.

#### Scenario: First use
- **WHEN** the user adds "Voice changer" for the first time
- **THEN** the application asks to download the model and the runtime and shows their size

#### Scenario: More files for an own voice
- **WHEN** MeanVC2 works and the user adds the first voice from a recording
- **THEN** the application asks to download the speaker encoder and shows its size

#### Scenario: Not downloaded
- **WHEN** the user refuses, or the download fails or is damaged
- **THEN** the voice passes through unchanged and the node says why and offers to try again

### Requirement: Ready voices
The node SHALL offer a list of ready voices, each with a preview. The application MUST offer only voices whose recordings have a license that allows it, MUST name their source, and MUST NOT offer voices of public figures.

#### Scenario: Choosing a voice
- **WHEN** the user chooses a ready voice
- **THEN** the voice is converted to it with either model, without any other file

### Requirement: Voice from a recording
The user SHALL be able to add a voice from an MP3, WAV or OGG file with speech. The recording MUST stay on the computer. The application MUST say that the voice of another person needs their consent.

#### Scenario: Good recording
- **WHEN** the user chooses a file with enough clean speech
- **THEN** the new voice is in the list and works at once

#### Scenario: Bad recording
- **WHEN** the file has too little speech
- **THEN** the application says what is wrong and the previous voice stays

### Requirement: Trying a voice
The user SHALL be able to record a phrase and hear it in the chosen voice while no output is on.

#### Scenario: Before a call
- **WHEN** the user records a phrase with "Try it"
- **THEN** the phrase is played in the new voice and nothing is sent to other applications

### Requirement: Latency shown
The node SHALL show its own latency. When the voice becomes later than the video, the "Audio delay" MUST drop to 0 and the node MUST suggest a delay of the virtual camera instead, with a button that sets it.

#### Scenario: Slow GPU
- **WHEN** the voice takes 250 ms and the video takes 120 ms
- **THEN** the audio delay is 0 and the node suggests a video delay of 130 ms

#### Scenario: Too slow
- **WHEN** neither model converts as fast as the user speaks
- **THEN** the voice passes through unchanged and the node says that the computer is too slow

### Requirement: Video delay
The virtual camera SHALL have a "Video delay" in milliseconds, 0 by default. The application MUST NOT change it by itself.

#### Scenario: Following the advice
- **WHEN** the user sets "Video delay" to 130 ms
- **THEN** every frame reaches the virtual camera 130 ms later, and the preview is not delayed

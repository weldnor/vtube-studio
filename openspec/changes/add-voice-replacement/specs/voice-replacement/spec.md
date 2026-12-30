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

#### Scenario: Another model
- **WHEN** a model that is not downloaded yet is needed, by the choice of the user or by "Automatic"
- **THEN** the application asks again and shows the size of its files, with the speaker encoder for MeanVC2

#### Scenario: Not downloaded
- **WHEN** the user refuses, or the download fails or is damaged
- **THEN** the voice passes through unchanged and the node says why and offers to try again

### Requirement: Voice from a sample
The node SHALL take the new voice from its "sample" input, which a "Sound file" node with an MP3, WAV or OGG file is linked to. The whole file MUST be used, whether it plays or not. The recording MUST NOT leave the computer for the conversion. The node MUST say that the voice of another person needs their consent.

#### Scenario: Good recording
- **WHEN** the user links a "Sound file" with enough clean speech to "sample"
- **THEN** the voice is converted to the voice of the file with either model

#### Scenario: Another file
- **WHEN** the user chooses another file in the linked "Sound file"
- **THEN** the voice changes to the one of the new file

#### Scenario: Bad recording
- **WHEN** the file has less than 5 seconds of speech without the pauses
- **THEN** the voice passes through unchanged and the node says how much speech was found and how much is needed

#### Scenario: Short recording
- **WHEN** the file has from 5 to 10 seconds of speech
- **THEN** the voice is converted and the node advises a longer recording

#### Scenario: Long recording
- **WHEN** the file has more than 30 seconds of speech
- **THEN** the first 30 seconds are used

#### Scenario: No sample
- **WHEN** nothing is linked to "sample"
- **THEN** the voice passes through unchanged, the node says what to link, and the project has no error

### Requirement: Silence while learning
While the model learns the voice of the user, the node SHALL give silence and MUST NOT let the unchanged voice through. The node MUST say that the others hear nothing yet.

#### Scenario: First words in a call
- **WHEN** OpenVoice V2 works and the user says the first words after the start
- **THEN** the virtual microphone is silent until the voice is learnt, and then gives the new voice

### Requirement: Silent pauses and even loudness
The process SHALL bring the voice of the user to an even loudness before the model and SHALL give silence in the pauses of the speech. This MUST NOT add latency.

#### Scenario: Noise of a room
- **WHEN** the user stops speaking in a room with a steady noise
- **THEN** the changed voice is silent until the next word, and the next word is heard from its beginning

### Requirement: Constant sound
A sound port SHALL be a stream unless its node type marks it as a constant. The output of "Sound file" and the input "sample" MUST be constants. A constant MUST be accepted by any sound input, and a stream MUST NOT be accepted by a constant input. A link into a constant input MUST look different from the others.

#### Scenario: Microphone as a sample
- **WHEN** the user drags a link from "Microphone" or from an effect to "sample"
- **THEN** the link is not made and the editor says that a "Sound file" is needed

#### Scenario: File as a stream
- **WHEN** the user links "Sound file" to an effect
- **THEN** it works as before

#### Scenario: Wrong link in a project file
- **WHEN** a project has a link from a stream to "sample"
- **THEN** the project shows an error that names the node and the input

### Requirement: Export with a voice
The export of a project SHALL say which files are samples of a voice before it writes the archive.

#### Scenario: Project with a sample
- **WHEN** the user exports a project where a "Sound file" is linked to "sample"
- **THEN** the dialog names the file and says that whoever gets the project gets the recording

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

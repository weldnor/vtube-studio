## ADDED Requirements

### Requirement: Audio ports
The node graph SHALL have a port type `audio` with its own color. An `audio` output MUST connect only to an `audio` input, and the editor MUST refuse a link between `audio` and `video` or `mask` ports.

#### Scenario: Wrong link
- **WHEN** the user drags a link from the "Microphone" output to a "Blend" input
- **THEN** the link is not created

### Requirement: Microphone and voice output nodes
The graph SHALL have a "Microphone" node that gives the sound of the chosen microphone and a "Voice output" node that sends its input to the virtual microphone. A project MUST have at most one "Voice output".

#### Scenario: Plain voice
- **WHEN** "Microphone" is linked to "Voice output" and the virtual microphone is on
- **THEN** the voice is heard in Zoom without changes

### Requirement: Audio runner on buses
The audio part of the graph SHALL run on Godot audio buses, one bus per chain of effect nodes, and MUST rebuild the buses when the graph changes without stopping the sound for more than 100 ms.

#### Scenario: Effect added on the air
- **WHEN** the user inserts "Reverb" between "Microphone" and "Voice output"
- **THEN** reverb is heard within 100 ms and the sound does not stop for longer

### Requirement: Built-in effect nodes
The graph SHALL have nodes for noise gate, EQ, low-pass and high-pass filters, compressor, limiter, reverb, delay, chorus, distortion and pitch shift. Their number parameters MUST be linkable to channels like the parameters of video nodes.

#### Scenario: Pitch on a smile
- **WHEN** the "Semitones" parameter of "Pitch shift" is linked to the smile channel
- **THEN** the voice gets higher while the user smiles

### Requirement: Mix
A "Mix" node SHALL add several `audio` inputs with a volume for each, so that sounds from events can be mixed into the voice.

#### Scenario: Voice and a sound
- **WHEN** the voice and a sound player are linked to "Mix" and then to "Voice output"
- **THEN** both are heard in Zoom at their volumes

### Requirement: Monitor
The "Voice output" node SHALL have a "Monitor" switch that plays the result to the speakers of the computer. It MUST be off by default and MUST warn that speakers can cause feedback.

#### Scenario: New project
- **WHEN** the user adds "Voice output"
- **THEN** "Monitor" is off and nothing is played to the speakers

### Requirement: Lip-sync keeps working
The channels of the voice (loudness, vowels, talk) SHALL keep coming from the dry microphone sound while the audio graph runs, so that effects do not change how the mouth moves.

#### Scenario: Pitch shift and the mouth
- **WHEN** pitch shift is on and the user speaks
- **THEN** the mouth of the avatar moves as without the effect

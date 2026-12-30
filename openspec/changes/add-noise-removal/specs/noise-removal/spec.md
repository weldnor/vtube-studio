# Spec Delta

## Purpose

Lets the user take sounds other than speech, such as a keyboard, a mouse or knocks, out of their voice on their own computer,
in the pauses and under the words.

## ADDED Requirements

### Requirement: Sounds other than speech are removed
A "Noise removal" node SHALL make sounds other than speech quieter in the sound that comes into it, in the pauses and during speech, and SHALL keep the words.

#### Scenario: Keyboard in a pause
- **WHEN** the user is silent and types on a keyboard next to the microphone
- **THEN** the typing is at least 30 dB quieter after the node

#### Scenario: Knocks under the words
- **WHEN** something knocks on the table while the user speaks
- **THEN** the knocks are quieter after the node and the words are as clear as before it

#### Scenario: Quiet room
- **WHEN** the user speaks in a room without noise
- **THEN** the words are as clear as without the node

### Requirement: Amount
The node SHALL have an "Amount" from 0 to 1, 1 by default. 1 SHALL give only what the model keeps, and 0 SHALL give the sound that came in. A change MUST be heard at once, without a gap.

#### Scenario: Less noise removal
- **WHEN** the user lowers "Amount" during a call
- **THEN** a part of the removed sound is back and the voice goes on without a gap or an echo

#### Scenario: Zero
- **WHEN** "Amount" is 0
- **THEN** the sound of the node is the one that came in, only later

### Requirement: Local processing
The sound MUST be processed on this computer and MUST NOT leave it. The process for it MUST listen only on `127.0.0.1` and MUST run only while somebody needs the node.

#### Scenario: No node
- **WHEN** the project has no "Noise removal", or it is muted
- **THEN** its process does not run and nothing is downloaded

### Requirement: Download after consent
The application SHALL download the model and the runtime only after the user agrees, and MUST show the size before. Files that are here already MUST NOT be downloaded again. Every file MUST have a pinned version and a verified checksum.

#### Scenario: First use
- **WHEN** the user adds "Noise removal" and nothing was downloaded before
- **THEN** the node shows the size of the model with the runtime and offers to download them

#### Scenario: Voice changer is already used
- **WHEN** the runtime was downloaded for "Voice changer"
- **THEN** the node shows and downloads only its own model

#### Scenario: Both nodes at once
- **WHEN** the user agrees to the downloads of "Noise removal" and "Voice changer" at the same time
- **THEN** both nodes get whole files and work

### Requirement: Sound goes on without the model
While the node cannot remove noise, it SHALL let the sound through unchanged and MUST say so and why. This includes the time before the consent, the download, the start, a failure and a computer that is too slow.

#### Scenario: No consent
- **WHEN** the user has not agreed to the download
- **THEN** the voice is heard with its noise, and the node says "The noise is not removed."

#### Scenario: Process stops in a call
- **WHEN** the process ends unexpectedly
- **THEN** the unchanged voice is heard within a second, and the noise is removed again after the process is back

#### Scenario: Slow computer
- **WHEN** the model does not keep up with the sound
- **THEN** the voice goes through unchanged and the node says that the computer is too slow

#### Scenario: Unknown system
- **WHEN** the project is opened on a system where the node is not offered
- **THEN** the project works, the sound goes through unchanged and the node says that it is not available on this system yet

### Requirement: Together with the voice changer
"Noise removal" SHALL work before and after "Voice changer" in one project. What the voice changer gets, also for "Try it", MUST be what comes to it through the graph.

#### Scenario: Before the voice changer
- **WHEN** "Microphone" goes through "Noise removal" into "Voice changer"
- **THEN** the voice changer gets the voice without the noise, also when the user records a phrase with "Try it"

#### Scenario: Noise removal cannot work
- **WHEN** "Noise removal" before a working "Voice changer" lets the sound through unchanged
- **THEN** the voice changer goes on with the sound of the microphone, and nobody hears the real voice

### Requirement: Latency shown
The node SHALL show how much later it makes the sound. The delay of the virtual microphone and the advice about "Video delay" MUST count "Noise removal" and "Voice changer" together when the voice goes through both.

#### Scenario: Noise removal alone
- **WHEN** the voice goes only through "Noise removal" and is still earlier than the picture
- **THEN** the automatic "Audio delay" gets shorter by the latency of the node, and the voice fits the lips as before

#### Scenario: Both nodes
- **WHEN** the voice goes through both nodes and is later than the picture
- **THEN** the advised "Video delay" covers the latency of both

## ADDED Requirements

### Requirement: Optional voice changer process
A "Voice changer" node SHALL send the dry voice to an optional local `vtube-voice` process and return the converted voice. The process MUST listen only on `127.0.0.1` and MUST be installed only when the user adds the node.

#### Scenario: First use
- **WHEN** the user adds "Voice changer" for the first time
- **THEN** the application asks to download `vtube-voice` and its runtime and shows their size

### Requirement: User-chosen models
The voice changer SHALL load only model files the user chooses. The application MUST NOT ship or download voice models, and the docs MUST say that imitating a real person's voice needs their consent.

#### Scenario: No model
- **WHEN** the node has no model file
- **THEN** the voice passes through unchanged and the node says that a model is needed

### Requirement: Latency shown
The node SHALL show its own latency. When the voice becomes later than the video, the "Audio delay" MUST drop to 0 and the node MUST suggest a delay of the virtual camera instead.

#### Scenario: Slow GPU
- **WHEN** the conversion takes 250 ms and the video takes 120 ms
- **THEN** the audio delay is 0 and the node suggests a video delay of 130 ms

//! Voice effects of vtube-studio that Godot does not have. `dsp` knows nothing about Godot.

mod dsp;
mod effects;

use godot::prelude::*;

struct VoiceDsp;

#[gdextension]
unsafe impl ExtensionLibrary for VoiceDsp {}

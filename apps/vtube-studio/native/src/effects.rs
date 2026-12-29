//! The effects as Godot classes. Parameters go to the audio thread through atomics.

use std::ffi::c_void;
use std::slice;
use std::sync::Arc;
use std::sync::atomic::{AtomicU32, Ordering};

use godot::classes::native::AudioFrame;
use godot::classes::{
    AudioEffect, AudioEffectInstance, AudioServer, IAudioEffect, IAudioEffectInstance,
};
use godot::meta::conv::RawPtr;
use godot::prelude::*;

use crate::dsp::{FormantShift, Frame, Robot, fft_size};

// The buffers of Godot are read as slices of `Frame`.
const _: () = assert!(
    size_of::<AudioFrame>() == size_of::<Frame>()
        && align_of::<AudioFrame>() == align_of::<Frame>()
);

/// A number that the main thread writes and the audio thread reads.
struct Param(AtomicU32);

impl Param {
    fn new(value: f32) -> Self {
        Self(AtomicU32::new(value.to_bits()))
    }

    fn get(&self) -> f32 {
        f32::from_bits(self.0.load(Ordering::Relaxed))
    }

    /// Numbers that are not finite are ignored.
    fn set(&self, value: f32, min: f32, max: f32) {
        if value.is_finite() {
            self.0
                .store(value.clamp(min, max).to_bits(), Ordering::Relaxed);
        }
    }
}

/// # Safety
/// The pointers must come from `AudioEffectInstance._process`, whose buffers have `count` frames and
/// do not overlap.
unsafe fn buffers<'a>(
    source: RawPtr<*const c_void>,
    target: RawPtr<*mut AudioFrame>,
    count: i32,
) -> Option<(&'a [Frame], &'a mut [Frame])> {
    let (source, target) = (source.ptr().cast::<Frame>(), target.ptr().cast::<Frame>());
    if count <= 0 || source.is_null() || target.is_null() {
        return None;
    }
    let count = count as usize;
    // SAFETY: the caller promises valid buffers, and the layout is checked above.
    unsafe {
        Some((
            slice::from_raw_parts(source, count),
            slice::from_raw_parts_mut(target, count),
        ))
    }
}

/// Moves the formants, so that the voice sounds like a smaller or a bigger person. The pitch stays.
#[derive(GodotClass)]
#[class(tool, base = AudioEffect)]
struct AudioEffectFormantShift {
    #[var(get = get_semitones, set = set_semitones)]
    #[export(range = (-12.0, 12.0))]
    semitones: PhantomVar<f32>,
    shift: Arc<Param>,
    base: Base<AudioEffect>,
}

#[godot_api]
impl IAudioEffect for AudioEffectFormantShift {
    fn init(base: Base<AudioEffect>) -> Self {
        Self {
            semitones: PhantomVar::default(),
            shift: Arc::new(Param::new(0.0)),
            base,
        }
    }

    fn instantiate(&mut self) -> Option<Gd<AudioEffectInstance>> {
        let shift = self.shift.clone();
        let rate = AudioServer::singleton().get_mix_rate();
        Some(
            Gd::from_init_fn(|base| FormantShiftInstance {
                dsp: FormantShift::new(rate),
                shift,
                _base: base,
            })
            .upcast(),
        )
    }
}

#[godot_api]
impl AudioEffectFormantShift {
    #[func]
    fn get_semitones(&self) -> f32 {
        self.shift.get()
    }

    #[func]
    fn set_semitones(&self, value: f32) {
        self.shift.set(value, -12.0, 12.0);
    }

    /// How much later the voice comes out, in milliseconds.
    #[func]
    fn get_latency_ms(&self) -> f32 {
        let rate = AudioServer::singleton().get_mix_rate();
        fft_size(rate) as f32 / rate * 1000.0
    }
}

#[derive(GodotClass)]
#[class(tool, no_init, base = AudioEffectInstance)]
struct FormantShiftInstance {
    dsp: FormantShift,
    shift: Arc<Param>,
    _base: Base<AudioEffectInstance>,
}

#[godot_api]
impl IAudioEffectInstance for FormantShiftInstance {
    unsafe fn process_rawptr(
        &mut self,
        source: RawPtr<*const c_void>,
        target: RawPtr<*mut AudioFrame>,
        count: i32,
    ) {
        // SAFETY: called by Godot with its buffers.
        if let Some((source, target)) = unsafe { buffers(source, target, count) } {
            self.dsp.process(source, target, self.shift.get());
        }
    }

    /// The end of the voice is still inside when the bus falls silent.
    fn process_silence(&self) -> bool {
        true
    }
}

/// Multiplies the voice by a tone, the classic voice of a robot.
#[derive(GodotClass)]
#[class(tool, base = AudioEffect)]
struct AudioEffectRobot {
    #[var(get = get_frequency, set = set_frequency)]
    #[export(range = (10.0, 1000.0))]
    frequency: PhantomVar<f32>,
    #[var(get = get_mix, set = set_mix)]
    #[export(range = (0.0, 1.0))]
    mix: PhantomVar<f32>,
    params: Arc<[Param; 2]>,
    base: Base<AudioEffect>,
}

#[godot_api]
impl IAudioEffect for AudioEffectRobot {
    fn init(base: Base<AudioEffect>) -> Self {
        Self {
            frequency: PhantomVar::default(),
            mix: PhantomVar::default(),
            params: Arc::new([Param::new(50.0), Param::new(1.0)]),
            base,
        }
    }

    fn instantiate(&mut self) -> Option<Gd<AudioEffectInstance>> {
        let params = self.params.clone();
        let rate = AudioServer::singleton().get_mix_rate();
        Some(
            Gd::from_init_fn(|base| RobotInstance {
                dsp: Robot::new(rate, params[0].get(), params[1].get()),
                params,
                _base: base,
            })
            .upcast(),
        )
    }
}

#[godot_api]
impl AudioEffectRobot {
    #[func]
    fn get_frequency(&self) -> f32 {
        self.params[0].get()
    }

    #[func]
    fn set_frequency(&self, value: f32) {
        self.params[0].set(value, 10.0, 1000.0);
    }

    #[func]
    fn get_mix(&self) -> f32 {
        self.params[1].get()
    }

    #[func]
    fn set_mix(&self, value: f32) {
        self.params[1].set(value, 0.0, 1.0);
    }
}

#[derive(GodotClass)]
#[class(tool, no_init, base = AudioEffectInstance)]
struct RobotInstance {
    dsp: Robot,
    params: Arc<[Param; 2]>,
    _base: Base<AudioEffectInstance>,
}

#[godot_api]
impl IAudioEffectInstance for RobotInstance {
    unsafe fn process_rawptr(
        &mut self,
        source: RawPtr<*const c_void>,
        target: RawPtr<*mut AudioFrame>,
        count: i32,
    ) {
        // SAFETY: called by Godot with its buffers.
        if let Some((source, target)) = unsafe { buffers(source, target, count) } {
            self.dsp
                .process(source, target, self.params[0].get(), self.params[1].get());
        }
    }
}

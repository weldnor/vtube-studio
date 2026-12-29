//! The sound itself. Nothing here allocates or locks after `new`.

use std::f32::consts::{PI, TAU};

/// Left and right, with the layout of `AudioFrame`.
#[repr(C)]
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Frame {
    pub left: f32,
    pub right: f32,
}

impl Frame {
    /// One broken sample would stay in the buffers and spoil everything after it.
    fn clean(self) -> Self {
        let clean = |value: f32| {
            if value.is_finite() {
                value.clamp(-16.0, 16.0)
            } else {
                0.0
            }
        };
        Self {
            left: clean(self.left),
            right: clean(self.right),
        }
    }
}

#[derive(Clone, Copy, Default)]
struct Complex {
    re: f32,
    im: f32,
}

/// Radix-2, in place, without scaling.
struct Fft {
    twiddles: Vec<Complex>,
}

impl Fft {
    fn new(size: usize) -> Self {
        assert!(size.is_power_of_two());
        let twiddles = (0..size / 2)
            .map(|i| {
                let (im, re) = (-TAU * i as f32 / size as f32).sin_cos();
                Complex { re, im }
            })
            .collect();
        Self { twiddles }
    }

    fn forward(&self, data: &mut [Complex]) {
        let size = data.len();
        let shift = usize::BITS - size.trailing_zeros();
        for i in 0..size {
            let j = i.reverse_bits() >> shift;
            if i < j {
                data.swap(i, j);
            }
        }
        let mut half = 1;
        while half < size {
            let stride = size / (2 * half);
            for block in data.chunks_exact_mut(2 * half) {
                let (low, high) = block.split_at_mut(half);
                for (i, (a, b)) in low.iter_mut().zip(high).enumerate() {
                    let w = self.twiddles[i * stride];
                    let re = b.re * w.re - b.im * w.im;
                    let im = b.re * w.im + b.im * w.re;
                    *b = Complex {
                        re: a.re - re,
                        im: a.im - im,
                    };
                    a.re += re;
                    a.im += im;
                }
            }
            half *= 2;
        }
    }

    /// With the scale, so that it undoes `forward`.
    fn inverse(&self, data: &mut [Complex]) {
        self.forward(data);
        data[1..].reverse();
        let scale = 1.0 / data.len() as f32;
        for value in data {
            value.re *= scale;
            value.im *= scale;
        }
    }
}

/// Also the latency of `FormantShift` in frames: about 21 ms at 48 kHz.
pub fn fft_size(rate: f32) -> usize {
    ((rate * 0.02) as usize)
        .clamp(256, 8192)
        .next_power_of_two()
}

const OVERLAP: usize = 4;
/// Quefrencies up to this are the shape of the throat, from twice as much on it is the pitch, here of
/// voices up to 400 Hz.
const ENVELOPE_S: f32 = 0.00125;
/// Of the natural logarithm of the magnitude, 24 dB.
const MAX_GAIN: f32 = 2.763;
/// Quieter parts of a spectrum than this count as this, 80 dB in the logarithm of the power.
const DEPTH: f32 = 18.42;
const MIN_POWER: f32 = 1e-12;

/// Multiplies the spectrum by its own envelope moved along the frequency and divided by the envelope
/// in its place. The harmonics stay where they are, so the pitch does not change.
pub struct FormantShift {
    fft: Fft,
    window: Vec<f32>,
    lifter: usize,
    input: Vec<Frame>,
    output: Vec<Frame>,
    position: usize,
    until_hop: usize,
    spectrum: Vec<Complex>,
    cepstrum: Vec<Complex>,
}

impl FormantShift {
    pub fn new(rate: f32) -> Self {
        let size = fft_size(rate);
        let window = (0..size)
            .map(|i| (0.5 - 0.5 * (TAU * i as f32 / size as f32).cos()).sqrt())
            .collect();
        Self {
            fft: Fft::new(size),
            window,
            lifter: ((rate * ENVELOPE_S) as usize).clamp(4, size / 4),
            input: vec![Frame::default(); size],
            output: vec![Frame::default(); size],
            position: 0,
            until_hop: size / OVERLAP,
            spectrum: vec![Complex::default(); size],
            cepstrum: vec![Complex::default(); size],
        }
    }

    pub fn process(&mut self, source: &[Frame], target: &mut [Frame], semitones: f32) {
        let size = self.input.len();
        for (from, to) in source.iter().zip(target) {
            *to = std::mem::take(&mut self.output[self.position]);
            self.input[self.position] = from.clean();
            self.position = (self.position + 1) % size;
            self.until_hop -= 1;
            if self.until_hop == 0 {
                self.until_hop = size / OVERLAP;
                self.hop(semitones);
            }
        }
    }

    fn hop(&mut self, semitones: f32) {
        let size = self.input.len();
        // `position` is the oldest frame now. Both channels go through one transform: the gain is
        // real and symmetric, so it does not mix them.
        for (i, value) in self.spectrum.iter_mut().enumerate() {
            let frame = self.input[(self.position + i) % size];
            *value = Complex {
                re: frame.left * self.window[i],
                im: frame.right * self.window[i],
            };
        }
        if semitones.abs() > 0.01 {
            self.fft.forward(&mut self.spectrum);
            self.shift_envelope(2.0_f32.powf(semitones / 12.0));
            self.fft.inverse(&mut self.spectrum);
        }
        // The squares of the overlapping windows add up to this.
        let scale = 2.0 / OVERLAP as f32;
        for (i, value) in self.spectrum.iter().enumerate() {
            let place = &mut self.output[(self.position + i) % size];
            place.left += value.re * self.window[i] * scale;
            place.right += value.im * self.window[i] * scale;
        }
    }

    fn shift_envelope(&mut self, ratio: f32) {
        let size = self.spectrum.len();
        let half = size / 2;
        let power = |value: Complex| value.re * value.re + value.im * value.im;
        let mut loudest = MIN_POWER;
        for k in 0..size {
            let both = power(self.spectrum[k]) + power(self.spectrum[(size - k) % size]);
            loudest = loudest.max(both);
            self.cepstrum[k] = Complex { re: both, im: 0.0 };
        }
        let floor = (loudest.ln() - DEPTH).max(MIN_POWER.ln());
        for value in &mut self.cepstrum {
            // Half of the logarithm of the power is the logarithm of the magnitude.
            value.re = 0.5 * value.re.max(MIN_POWER).ln().max(floor);
        }
        // The cepstrum of an even real spectrum is even and real, so `forward` works both ways.
        self.fft.forward(&mut self.cepstrum);
        for (k, value) in self.cepstrum.iter_mut().enumerate() {
            let quefrency = k.min(size - k);
            let fade = (quefrency as f32 / self.lifter as f32 - 1.0).clamp(0.0, 1.0);
            let weight = 0.5 + 0.5 * (PI * fade).cos();
            *value = Complex {
                re: value.re * weight / size as f32,
                im: 0.0,
            };
        }
        self.fft.forward(&mut self.cepstrum);

        let envelope = |k: f32| {
            let k = k.min(half as f32);
            let low = (k as usize).min(half - 1);
            let part = k - low as f32;
            self.cepstrum[low].re * (1.0 - part) + self.cepstrum[low + 1].re * part
        };
        let (mut before, mut after) = (0.0, 0.0);
        for k in 0..=half {
            let gain = (envelope(k as f32 / ratio) - envelope(k as f32))
                .clamp(-MAX_GAIN, MAX_GAIN)
                .exp();
            // The middle and the zero have no pair.
            let pair = (size - k) % size;
            for at in [k, pair].into_iter().take(if pair == k { 1 } else { 2 }) {
                let value = &mut self.spectrum[at];
                before += power(*value);
                value.re *= gain;
                value.im *= gain;
                after += power(*value);
            }
        }
        // The voice stays as loud as it was.
        if after > MIN_POWER {
            let scale = (before / after).sqrt();
            for value in &mut self.spectrum {
                value.re *= scale;
                value.im *= scale;
            }
        }
    }
}

/// How fast parameters follow their new values.
const SMOOTHING_S: f32 = 0.01;

/// Multiplies the voice by a sine.
pub struct Robot {
    rate: f32,
    phase: f32,
    frequency: f32,
    mix: f32,
    follow: f32,
}

impl Robot {
    pub fn new(rate: f32, frequency: f32, mix: f32) -> Self {
        Self {
            rate,
            phase: 0.0,
            frequency,
            mix,
            follow: 1.0 - (-1.0 / (SMOOTHING_S * rate)).exp(),
        }
    }

    pub fn process(&mut self, source: &[Frame], target: &mut [Frame], frequency: f32, mix: f32) {
        for (from, to) in source.iter().zip(target) {
            self.frequency += (frequency - self.frequency) * self.follow;
            self.mix += (mix - self.mix) * self.follow;
            self.phase = (self.phase + self.frequency / self.rate).fract();
            let gain = 1.0 - self.mix + self.mix * (TAU * self.phase).sin();
            let clean = from.clean();
            *to = Frame {
                left: clean.left * gain,
                right: clean.right * gain,
            };
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const RATE: f32 = 48000.0;

    fn both(value: f32) -> Frame {
        Frame {
            left: value,
            right: value,
        }
    }

    /// Pulses of a throat through one resonance.
    fn sing(pitch: f32, formant: f32, seconds: f32) -> Vec<Frame> {
        let radius = (-PI * 120.0 / RATE).exp();
        let (a, b) = (
            2.0 * radius * (TAU * formant / RATE).cos(),
            -radius * radius,
        );
        let (mut phase, mut one, mut two) = (0.0, 0.0, 0.0);
        let mut sound: Vec<f32> = (0..(seconds * RATE) as usize)
            .map(|_| {
                phase += pitch / RATE;
                let pulse = if phase >= 1.0 {
                    phase -= 1.0;
                    1.0
                } else {
                    0.0
                };
                let next = pulse + a * one + b * two;
                two = one;
                one = next;
                next
            })
            .collect();
        let top = sound.iter().fold(0.0_f32, |top, v| top.max(v.abs()));
        sound.iter_mut().for_each(|v| *v *= 0.3 / top);
        sound.into_iter().map(both).collect()
    }

    fn shift(sound: &[Frame], semitones: f32, blocks: &[usize]) -> Vec<Frame> {
        let mut effect = FormantShift::new(RATE);
        let mut result = vec![Frame::default(); sound.len()];
        let (mut at, mut turn) = (0, 0);
        while at < sound.len() {
            let end = (at + blocks[turn % blocks.len()]).min(sound.len());
            effect.process(&sound[at..end], &mut result[at..end], semitones);
            (at, turn) = (end, turn + 1);
        }
        result
    }

    fn pitch(sound: &[Frame]) -> f32 {
        let part = &sound[sound.len() / 2..][..8192];
        let score =
            |lag: usize| -> f32 { (0..4096).map(|i| part[i].left * part[i + lag].left).sum() };
        // Two periods fit as well as one, so the first good peak counts.
        let scores: Vec<f32> = (120..900).map(score).collect();
        let good = 0.8 * scores.iter().copied().fold(0.0, f32::max);
        let first = scores.iter().position(|s| *s > good).unwrap();
        let near = &scores[first..first + 60];
        let peak = (0..60).max_by(|a, b| near[*a].total_cmp(&near[*b]));
        RATE / (120 + first + peak.unwrap()) as f32
    }

    /// The middle of the energy around a formant, in Hz.
    fn centre(sound: &[Frame]) -> f32 {
        let size = 8192;
        let part = &sound[sound.len() / 2..][..size];
        let mut data: Vec<Complex> = part
            .iter()
            .enumerate()
            .map(|(i, frame)| Complex {
                re: frame.left * (0.5 - 0.5 * (TAU * i as f32 / size as f32).cos()),
                im: 0.0,
            })
            .collect();
        Fft::new(size).forward(&mut data);
        let (mut sum, mut weighted) = (0.0, 0.0);
        for (k, value) in data.iter().enumerate().take(size / 2) {
            let power = value.re * value.re + value.im * value.im;
            sum += power;
            weighted += power * k as f32 * RATE / size as f32;
        }
        weighted / sum
    }

    fn loudness(sound: &[Frame]) -> f32 {
        let part = &sound[sound.len() / 2..];
        (part.iter().map(|f| f.left * f.left).sum::<f32>() / part.len() as f32).sqrt()
    }

    #[test]
    fn formants_move_and_the_pitch_stays() {
        for voice in [110.0, 160.0, 220.0, 300.0] {
            let dry = sing(voice, 1200.0, 1.0);
            for semitones in [-7.0, -4.0, 4.0, 7.0] {
                let wet = shift(&dry, semitones, &[512]);
                let (was, is) = (pitch(&dry), pitch(&wet));
                assert!((is / was - 1.0).abs() < 0.01, "pitch {was} -> {is}");
                let moved = 12.0 * (centre(&wet) / centre(&dry)).log2();
                println!("{voice} Hz, {semitones} semitones: the formant moved by {moved:.1}");
                // The energy is only at the harmonics, so its middle is up to half a gap away.
                let target = 1200.0 * 2.0_f32.powf(semitones / 12.0);
                let allowed = 0.5 + 12.0 * (1.0 + voice / 2.0 / target).log2();
                assert!(
                    (moved - semitones).abs() < allowed,
                    "{moved}, not {semitones}"
                );
                let louder = loudness(&wet) / loudness(&dry);
                assert!((0.7..1.4).contains(&louder), "loudness x{louder}");
            }
        }
    }

    #[test]
    fn zero_shift_only_delays() {
        let dry = sing(150.0, 900.0, 0.3);
        let wet = shift(&dry, 0.0, &[512]);
        let latency = fft_size(RATE);
        assert_eq!(latency, 1024);
        for i in 0..dry.len() - latency {
            assert!((wet[i + latency].left - dry[i].left).abs() < 1e-4, "at {i}");
        }
    }

    #[test]
    fn silence_stays_silence() {
        let silence = vec![Frame::default(); 10000];
        assert_eq!(shift(&silence, 5.0, &[512]), silence);
        let mut wet = vec![both(1.0); 10000];
        Robot::new(RATE, 50.0, 1.0).process(&silence, &mut wet, 50.0, 1.0);
        assert!(wet.iter().all(|f| f.left == 0.0 && f.right == 0.0));
    }

    #[test]
    fn blocks_of_any_size_give_the_same_sound() {
        let dry = sing(130.0, 1000.0, 0.4);
        let whole = shift(&dry, 5.0, &[dry.len()]);
        assert_eq!(whole, shift(&dry, 5.0, &[1, 511, 2048, 7, 480]));
    }

    /// A click is a jump that a smooth sound does not have.
    #[test]
    fn no_clicks_when_the_shift_changes() {
        let tone: Vec<Frame> = (0..48000)
            .map(|i| both(0.3 * (TAU * 200.0 * i as f32 / RATE).sin()))
            .collect();
        let jump = |sound: &[Frame]| {
            sound
                .windows(3)
                .map(|w| (w[0].left - 2.0 * w[1].left + w[2].left).abs())
                .fold(0.0_f32, f32::max)
        };
        let mut effect = FormantShift::new(RATE);
        let mut wet = vec![Frame::default(); tone.len()];
        for (i, (from, to)) in tone.chunks(480).zip(wet.chunks_mut(480)).enumerate() {
            effect.process(from, to, [0.0, 6.0, -6.0][i / 10 % 3]);
        }
        let bend = 0.3 * (TAU * 200.0_f32 / RATE).powi(2);
        assert!(
            jump(&wet[2048..]) < 6.0 * bend,
            "{} {bend}",
            jump(&wet[2048..])
        );
    }

    #[test]
    fn channels_do_not_mix() {
        let dry: Vec<Frame> = sing(140.0, 1100.0, 0.5)
            .into_iter()
            .map(|f| Frame {
                left: f.left,
                right: 0.0,
            })
            .collect();
        let wet = shift(&dry, 6.0, &[512]);
        assert!(wet.iter().all(|f| f.right.abs() < 1e-5));
    }

    #[test]
    fn broken_samples_do_not_stay() {
        let mut dry = sing(140.0, 1100.0, 0.5);
        for (i, bad) in [f32::NAN, f32::INFINITY, -f32::INFINITY, f32::MAX]
            .into_iter()
            .enumerate()
        {
            dry[5000 + i * 700] = both(bad);
        }
        for semitones in [-12.0, 0.0, 12.0] {
            let wet = shift(&dry, semitones, &[512]);
            assert!(
                wet.iter()
                    .all(|f| f.left.is_finite() && f.left.abs() < 64.0)
            );
        }
        let mut wet = vec![Frame::default(); dry.len()];
        Robot::new(RATE, 50.0, 1.0).process(&dry, &mut wet, 50.0, 1.0);
        assert!(wet.iter().all(|f| f.left.is_finite()));
    }

    #[test]
    fn robot_moves_a_tone_to_both_sides() {
        let tone: Vec<Frame> = (0..48000)
            .map(|i| both((TAU * 1000.0 * i as f32 / RATE).sin()))
            .collect();
        let level = |sound: &[Frame], hz: f32| {
            let (mut re, mut im) = (0.0, 0.0);
            for (i, frame) in sound.iter().enumerate() {
                let (sin, cos) = (TAU * hz * i as f32 / RATE).sin_cos();
                re += frame.left * cos;
                im += frame.left * sin;
            }
            2.0 * (re * re + im * im).sqrt() / sound.len() as f32
        };
        let mut wet = tone.clone();
        Robot::new(RATE, 100.0, 1.0).process(&tone, &mut wet, 100.0, 1.0);
        assert!(level(&wet, 1000.0) < 0.05);
        assert!((level(&wet, 900.0) - 0.5).abs() < 0.05);
        assert!((level(&wet, 1100.0) - 0.5).abs() < 0.05);
        Robot::new(RATE, 100.0, 0.0).process(&tone, &mut wet, 100.0, 0.0);
        assert_eq!(wet, tone, "nothing changes without the mix");
    }

    #[test]
    fn fast_enough_for_the_audio_thread() {
        let dry = sing(120.0, 1000.0, 2.0);
        let start = std::time::Instant::now();
        shift(&dry, 5.0, &[512]);
        let share = start.elapsed().as_secs_f32() / 2.0;
        println!("formant shift takes {:.2}% of real time", share * 100.0);
        assert!(share < 0.5);
    }
}

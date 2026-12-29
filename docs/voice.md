# Voice

vtube-studio can change your voice and give it to Zoom, OBS and other programs as a **virtual microphone**, next to the virtual camera.
The sound goes through nodes in the "Pipeline" tab, like the picture.

## Quick start

1. Set up the virtual microphone, see [Installation](installation.md#3-set-up-the-virtual-microphone-optional). Linux needs no driver.
2. Add "Microphone" and "Voice output" from the "Sound" group and link them.
3. Put effects between them, for example "Noise gate", "Equalizer" and "Compressor".
4. Turn on "Virtual microphone" in the "Outputs" list.
5. Choose the microphone in Zoom:

| System | Microphone in Zoom |
|---|---|
| Windows | "CABLE Output" |
| macOS | "BlackHole 2ch" |
| Linux | "vtube-studio microphone" |

The real microphone is chosen in the "Microphone" node or in "Settings" → "Microphone on this computer": it is the same choice, saved on this
computer and not in the project. Leave the speakers of Zoom as they are: if they are set to the
same cable, the others hear themselves.

## Nodes

Sound has its own kind of port. It links only to other sound ports, not to pictures or masks. A muted effect lets the sound through unchanged.

| Node | What it does |
|---|---|
| "Microphone" | your voice as it is |
| "Sound file" | plays a WAV, OGG or MP3 file by the button on the node or all the time. Drop a file on the "Pipeline" tab to make this node |
| "Sounds" | the sounds that events and scripts play, and the ["Sound" objects](scenes.md#sounds) of the scenes |
| "Mix" | adds up to four sounds, each with its own volume |
| "Noise gate" | makes the pauses silent. It learns the noise of the room by itself; "Over noise" is how much louder the voice must be |
| "Equalizer" | makes six bands louder or quieter, from 32 Hz to 10 kHz |
| "Low-pass filter" | removes everything above a frequency: a muffled voice |
| "High-pass filter" | removes everything below a frequency: rumble and knocks on the table |
| "Compressor" | makes loud and quiet speech more even |
| "Limiter" | never lets the sound go over the ceiling. Its place is at the end |
| "Reverb" | a room or a hall |
| "Delay" | an echo; "Feedback" repeats it |
| "Chorus" | several voices at once |
| "Distortion" | a radio, a megaphone, an overdriven amplifier |
| "Pitch shift" | a higher or a lower voice, in semitones; 12 is an octave |
| "Formant shift" | a smaller or a bigger head with the same pitch |
| "Robot" | a metallic voice |
| "Voice changer" | speaks with the voice of a recording, see [Another voice](#another-voice) |
| "Sound preview" | shows the sound of this place, and "Listen" plays it to you |
| "Sound recording" | writes the sound of this place to a WAV file |
| "Voice output" | what the virtual microphone gets. A project has one |

A good order for a clean voice is "High-pass filter", "Noise gate", "Equalizer", "Compressor", "Limiter".

"Pitch shift" needs time to work: "Best sound" adds about 43 ms, "Low latency" about 21 ms.

The mouth of a [character](avatars.md#mouth-driven-by-voice) always follows the voice from the microphone, before the effects.

## Set up effects without repeating yourself

1. Put "Sound recording" right after "Microphone", press "Record", say a phrase and stop.
2. Press "Use as a Sound file": a "Sound file" node with your phrase appears. Turn on "Loop" and link it to the effects instead of the microphone.
3. Put "Sound preview" after an effect and press "Listen". Only you hear it, and the outputs do not have to be on.
4. When the voice is right, link the microphone back.

Parameters of sound nodes can follow your face, voice or hands: the button next to a number links it to a channel, for example "Semitones" to a smile.

## Another voice

"Voice changer" says your words with the voice of a recording. A neural model does it on your computer: neither your voice nor the
recording is sent anywhere. **Use the voice of another person only with their consent.**

1. Add "Voice changer" from the "Sound" group. Link "Microphone" to its "audio" and its output to "Voice output". A project has one such node.
2. Drop a recording of the new voice on the "Pipeline" tab and link the "Sound file" node to "sample". The link is dashed: the file
   is used as a whole, so it does not have to play. "sample" takes only a "Sound file", not a microphone or an effect.
3. Press "Download". The node shows the size before, and nothing is downloaded until you press it.
4. Press "Try it", say a phrase and press "Stop and listen". Only you hear it. The virtual microphone and the recording must be off.

### A good sample

- One person who speaks alone, without music, noise and echo, in WAV, OGG or MP3.
- 10–30 seconds of speech. Pauses do not count. Less than 5 seconds is refused, and only the first 30 are used.
- A clean recording matters more than a long one.
- To record a voice in the application, link "Microphone" to "Sound recording", record, and press "Use as a Sound file".

Exporting a project puts the recording into the archive, and the export window says so: whoever gets the project can speak with this voice.

### Models

| | OpenVoice V2 | MeanVC2 |
|---|---|---|
| Needs | a GPU, only Windows | a processor, Windows and Linux (x86_64) |
| Download with the runtime | 92 MB | 487 MB on Windows, 479 MB on Linux |
| Best for | any language | English and Chinese; other languages get less clear |
| Voice is late by | about 0.4 s | 0.4–0.5 s |

"Automatic" measures the computer once: it takes OpenVoice V2 if the GPU is fast enough, and MeanVC2 otherwise. It then asks before
the second download. The model never changes by itself during a call. On macOS the node is not available yet.

Words get less clear with both models. In our test a speech recognizer got about 15% of Russian words wrong with OpenVoice V2 and
32% with MeanVC2, against 6% in the original recordings. Try your voice before a call.

The files are in `%LOCALAPPDATA%\vtube-studio\voice` (Windows) or `~/.local/share/vtube-studio/voice` (Linux); delete the folder to
free the space. The numbers that describe the voices of your samples are there too.

### What the others hear

- **Silence** while the model gets ready, and with OpenVoice V2 until you have said about two seconds of words: it has to learn your voice
  first. The node says "The others hear nothing yet".
- **Your own voice** when the node cannot work: there is no sample, the download is not finished or has failed, or the computer is too
  slow. The node says "The voice is not changed". Look at it before you speak in a call.
- **Your own voice** also when the node is muted.

### The voice is late

The node shows how late the voice is. The lips would be early, so with the virtual camera and the virtual microphone on the node offers
"Set video delay": the picture then waits for the voice, see [Voice and lips](#voice-and-lips).

### Licenses

OpenVoice V2 is under MIT and MeanVC2 under Apache-2.0. The speaker encoder of MeanVC2, WavLM-Large with ECAPA-TDNN of
[Microsoft UniSpeech](https://github.com/microsoft/UniSpeech/tree/main/downstreams/speaker_verification), is under CC BY-SA 3.0.
The application downloads them from their pages and does not contain them.

## Hear yourself

"Monitor" on the "Voice output" node plays the result to the speakers of the computer. It is off by default. **Use headphones:** with speakers the
microphone hears the result again, and it starts to howl.

## Zoom changes the voice

Zoom removes noise and echo, and it can take effects such as reverb for noise. In the desktop application, open "Settings" → "Audio",
choose "Original sound for musicians", and check in the meeting that it is on. Use headphones: with less echo cancellation, the others can
hear themselves through your speakers.

## Voice and lips

The picture takes longer to reach Zoom than the sound, so the lips would be late. "Audio delay" of the virtual microphone holds the voice back.
By default it is the measured delay of the picture minus that of the sound. If the voice is still early, make it bigger; if it is late, smaller.

When the voice is later than the picture, "Audio delay" cannot help. "Video delay" of the virtual camera in the same list holds the picture
back instead. It is 0 until you change it, and the preview is not delayed. The "Voice changer" node offers the right number.

## Privacy

The sound nodes open the microphone only while you have turned on something that needs it:

- **"Virtual microphone"** in the "Outputs" list gives the sound to other programs;
- **"Monitor"** and **"Listen"** play it to your speakers or headphones;
- **"Record"** on a "Sound recording" node and **"Record the sound"** of a video save it to a file on this computer.

- **"Try it"** on a "Voice changer" node records a phrase, plays it to you and deletes it.

With all of these off, the sound is not sent or saved, even if the project has a "Voice output" node. "Start all" turns on the virtual microphone
too if the project has that node. The mouth of a character, events and scripts only measure the voice.

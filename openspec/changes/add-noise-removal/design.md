# Design

## Context

See proposal.md for the motivation. What shapes the approach:

- Godot has no runtime for the model, so the sound has to go to a process and come back, as with "Voice changer".
- `AudioGraphRunner` can do this for one node only: `CHANGER_END`, `_changer_capture`, `_stock`, `_old_frames` and the functions around them
  exist once, and `_read` counts one latency. `VoiceLink` mixes the talk to a process with what only a voice needs.
- `vtube-voice` serves one client with one engine. Its `Store` already does the consent, pinned files and checksums.

Measured on Windows 11, i5-11600, one thread. Eight Russian phrases of FLEURS, sounds of ESC-50 with half of the peak of the voice,
wrong words by Whisper large-v3-turbo after OpenVoice V2:

| Under the speech | Without | "Amount" 0.75 | "Amount" 1 |
|---|---|---|---|
| nothing | 11% | 10% | 11% |
| keyboard | 21% | 21% | 13% |
| mouse | 12% | 11% | 10% |
| dishes (glass, a can) | 31% | 23% | 25% |
| knocks | 26% | 15% | 14% |

- Before "Voice changer" the words are as clear with the model as without it: 6-10% in all cases. A difference of 2-3% means nothing here.
- Alone in a pause, keys, mouse, glass, can and knocks get 46-66 dB quieter, breathing 50 dB and coughing 13 dB.
- As a stream the model is 50 ms late: 40 ms inside and 10 ms for a step. A step for 10 ms of sound takes 2.4 ms, 4 ms at p99.
- The files were converted as a whole and not as a stream, so the words were measured again, see "Measured in task 1.3".
- The one recording of a user (4 s) was unstable after "Voice changer" with and without the model, so it tells nothing. The model does
  not remove the echo of a room: 47% wrong words with a strong echo against 49% without the model (backlog task `s58ac`).

## Goals / Non-Goals

**Goals:**

- The noise is removed for a call without "Voice changer" too.
- The second node with a process does not double the code of the first one.

**Non-Goals:**

- Removing echo, music or voices of other people; coughs are only made quieter.
- Telling speech from other sounds inside of "Voice changer" (`tbmas`). It is looked at again when this node has been used.
- One trip for both nodes, see decision 3.
- Stereo: the voice is mono, and so is what comes out.

## Decisions

### 1. DPDFNet, `dpdfnet2_48khz_hr`, on the processor

It works at the rate of the graph, so nothing is resampled and the voice keeps its high tones. One file of 10.5 MB, Apache-2.0, pinned to
revision `dd6818d00f50c836fed43a6243ebe49116de5964` of `Ceva-IP/DPDFNet`, SHA-256
`7f0575a5cec0ba4ffd8f8bd657e06d007e4ccdd955d76faab922b9d3291dc14b`. The state of the network is an input and an output, its beginning is in the
metadata of the file. We write the 20 ms windows and the overlap ourselves in numpy, about 60 lines.

Rejected:
- GTCRN (0.5 MB, 16 kHz): on the recording of the user words were lost even before "Voice changer";
- `dpdfnet8` (16 kHz): lost words of speech with echo, 54% wrong before "Voice changer" against 8%;
- WPE: removes echo, not knocks;
- Silero VAD: opens and closes the sound, so a knock under a word stays, and as a node it would need a delay of its own to keep
  the beginnings of words;
- the package `dpdfnet` from PyPI: brings librosa and its own downloads without our consent screen;
- the GPU: a step is too small for the trip there, and the renderer needs it.

### 2. A second process from the same package

`vtube-voice` gets `--role voice|noise`. The launcher runs the second one on demand with its own port and request file, as it does the first.
`Server`, `Store`, the runtime and the messages about consent, download and state are shared; the new `NoiseEngine` is only the model. A failure of
one node does not stop the other, and a long step of a voice model does not hold up the 10 ms steps of this one.

Both processes may download the runtime at the same time. Each role has its own names for unfinished files, and a file that has appeared
meanwhile is taken instead of the own one. At worst 25 MB are downloaded twice.

Rejected: both nodes in one process (the server and the engine would need several streams, and Python shares one lock); a new package (the
downloads and the server would be copied or moved to a third one); a lock between the processes (what is left after a crash has to be cleaned).

### 3. A detour for each node in the graph

What `AudioGraphRunner` keeps once for the changer becomes a class `Detour`: the capture, the resampler, the stock of the players, the old frames and
the latency. There is one for `AudioVoice` and one for `AudioDenoise`. The end of a detour is added when some other end hears its node, again and
again until nothing is new, because one detour may hear the other. The links are a graph without cycles, so this ends.

From `VoiceLink` the common part goes to `ProcessLink`: the request file, the start, the retry, the consent, the sound and `waiting`. `VoiceLink`
keeps the sample, the strength and "Try it"; `DenoiseLink` adds the amount. The two differ in one rule: `VoiceLink` is silent while it
gets ready, so that nobody hears the real voice, and `DenoiseLink` lets the sound through in every state except "working".

The sound makes two trips when the nodes follow each other, about 85 ms more than one. That is accepted for now: task 3.4 measures it.

Rejected: a second copy of the changer code (every fix would be made twice); removing the noise inside of the process of the voice changer when
the nodes are neighbours (saves a trip, but the graph would behave differently from what it shows, and a preview between the nodes would need both ways);
a parameter of "Voice changer" (no use without it); a native extension of Godot (a build for each system).

### 4. "Amount" mixes, it does not reload

The result is `came in * (1 - amount) + model * amount`. The sound that came in is held back by the 50 ms of the model first, or the two would sound like in a
pipe. The amount goes on a ramp of 20 ms. 0.75 leaves noise 12 dB quieter at most.

Rejected: a limit in dB like in "Noise gate" (the scale ends at "everything", which has no number); no parameter (nothing to do when the model
takes away too much); the same mix in Godot (both ways would have to arrive at the same moment).

### 5. The latency is a sum along the way

`_read` and the shown number take the detours that the voice output really hears, with those behind them. "Audio delay" and `advised_video_delay` get
a larger number and need no change. The latency of one node is what its own detour holds.

Rejected: a fixed number for each node (the stock of the players changes).

### 6. "Noise gate" next to the node

A gate works only on the way from the microphone, because it follows the dry sound. Behind "Noise removal" it does nothing, as behind "Voice changer"
now. Before it, it is not needed. The docs say so, and the order for a clean voice becomes "Noise removal", "Equalizer", "Compressor", "Limiter".

Rejected: a gate that follows any sound (a change of its own).

## Risks / Trade-offs

- [It takes away parts of a real voice: all numbers are from phrases of others] → **not checked**: the user decided to go on without the
  recordings of task 1.4. "Amount" softens it, and the node can be muted.
- [Half a second together with "Voice changer"] → the number is on the nodes and "Video delay" is advised. The second trip costs
  115-143 ms, so one trip for both is in the backlog (`ybv3q`).
- [Moving the changer to `Detour` and `ProcessLink` breaks it] → group 2 changes no behaviour and is done before the new node, with the present
  tests of the voice changer unchanged.
- [`add-voice-replacement` is not archived, and its files are not committed] → it is committed first; this change starts from it.
- [Singing, laughter and instruments may be removed] → the docs say that the node is for speech.
- [When the node starts or stops working, the voice jumps by its latency] → heard once as a short gap or a repetition; not hidden.

## Migration Plan

Projects without the node do not change. An older version of the application does not know `AudioDenoise` and says so when it opens such a project, as with
every new node. Removing the feature leaves one file in the data folder, which the docs say how to delete.

## Measured in task 1.3

Through the stream of `denoise.py` in blocks of 10 ms, the phrases, sounds and recognizer of "Context". Wrong words:

| Under the speech | Before "Voice changer": without / 0.75 / 1 | After OpenVoice V2: without / 0.75 / 1 |
|---|---|---|
| nothing | 6% / 6% / 6% | 9% / 10% / 14% |
| keyboard | 6% / 6% / 6% | 19% / 21% / 13% |
| mouse | 6% / 6% / 6% | 11% / 11% / 10% |
| dishes | 9% / 9% / 10% | 33% / 26% / 22% |
| knocks | 6% / 6% / 6% | 24% / 17% / 13% |

The 14% of clean speech after OpenVoice V2 was chance: with six beginnings of each phrase, 0-106 ms apart (48 conversions), it is
10.5% without the model and 10.5% with it. Before "Voice changer" it is 6.2% in both cases.

## Measured in section 3

The real application on Windows 11, i5-11600, RTX 5060 Ti, 1280x720 at 30 FPS with the New Year template. A video file stands for the camera,
a WAV file with phrases of FLEURS and sounds of ESC-50 for the microphone, and the outputs run with `--dry-run`, so no driver and no
real microphone is in these numbers.

| | No node | "Noise removal" | OpenVoice V2 | Both |
|---|---|---|---|---|
| FPS | 30.0 | 30.0 | 30.0 | 30.0 |
| The nodes make the sound later by | - | 104-115 ms | 339 ms | 482 ms |
| Process of the noise, part of a core | - | 33% | - | 33% |
| Keyboard in a pause | -49 dB | silence | -44 dB | silence |
| Knocks in a pause | -31 dB | silence | -25 dB, a "voice" | silence |
| Breaking glass in a pause | -27 dB | silence | -20 dB, a "voice" | silence |
| Speech with a keyboard | -27.7 dB | -28.0 dB | -20.5 dB | -19.6 dB |

"Silence" is the end of 16 bits, more than 70 dB quieter than before. Mouse clicks alone went from -43 dB to silence too.

Linux (Ubuntu in WSL 2 on the same computer): a step takes 2.1 ms, 3.1 ms at p99, and the start 0.1 s after a download of 28 MB in 5 s. So the
node is offered there. The application itself was not run on Linux.

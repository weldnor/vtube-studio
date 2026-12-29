# Tasks

## 1. Decisions
- [ ] 1.1 Compare the runtimes on one model: size, latency, FPS of the application with the model running. Check: the numbers and the choice are in design.md.
- [ ] 1.2 Decide about the helper models and the delay of the virtual camera. Check: no open questions are left in design.md.

## 2. Voice changer
- [ ] 2.1 Optional `vtube-voice` package with a local socket, installed on first use. Check: the node works with a user model on a GPU and passes the voice through without one.
- [ ] 2.2 Latency shown and the delay rule. Check: test with a fake 250 ms converter.
- [ ] 2.3 Docs: models, consent, sizes and the delay. Check: review of `docs/voice.md`.

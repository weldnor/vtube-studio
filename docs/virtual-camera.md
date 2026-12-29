# Virtual camera

It is set up once, see [Installation](installation.md#2-set-up-the-virtual-camera). On Linux, `exclusive_caps=1` is needed for Chrome to see the device as a camera.

## Transparent background for OBS

A virtual camera does not carry transparency. To put an avatar over a game without a chroma key, there is the "Browser source" output:
a page on your computer that OBS shows with its transparency. No plugins are needed, it works on Windows, macOS and Linux.

1. On the "Scene" tab, choose the "Transparent" background of the scene and connect "Scene" directly to "Output".
2. Turn on "Browser source" in the "Outputs" list and press "Copy link".
3. In OBS, add a "Browser" source, paste the link into "URL" and set the size of the project, usually 1280 × 720.

- The preview in the application still shows transparent places as black.
- While nobody has the page open, no frames are read for it. When the output is off, the page is empty; the picture comes back by itself when it is turned on.
- The link is permanent: `http://127.0.0.1:7714/`. For another port, use `uv run vtube --browser-port <number>`.
- The page opens only on this computer, but without a password: while the output is on, any program on the computer can read the picture.

## Testing without Zoom

The `apps/camera-test` page shows a mirrored picture of what the camera gives, with the frame size and FPS:

```bash
python -m http.server 8090 --bind 127.0.0.1 --directory apps/camera-test
```

Open <http://localhost:8090>, allow access and choose a camera in the "Camera" list.

# Niko Creator Engine — first-party, offline media creation

## Product decision

Niko Creator replaces Runway and ElevenLabs. The mobile creator does not call either provider, use paid media APIs, or require a provider account. It is a first-party engine owned by the Niko/JARVIS application.

## iPhone implementation

- Swift AVFoundation and AVAssetWriter render a 720p H.264 MP4 locally from a title and script.
- Core Graphics and UIKit draw animated title-card frames.
- iOS AVSpeechSynthesizer provides user-initiated read-aloud using voices already supplied by iOS.
- Output MP4 files are written to the app's Documents directory.
- Flutter communicates with the native engine over a MethodChannel. No video-generation plugin or external media SDK is added.

## Capability boundary

The first native milestone is a real local MP4 renderer, not a photorealistic generative video model. It creates a six-second animated motion-title composition from text. It does not yet synthesize arbitrary scenes, actors, environments, lip-sync or a separate narrated MP4 audio track. Those require a substantially larger on-device model and media pipeline. The interface must describe this accurately.

## Privacy and cost

- No Runway or ElevenLabs credentials.
- No media-provider network calls.
- No automatic microphone capture or automatic speech playback.
- Read-aloud is activated only by the user.
- The renderer works without a network connection.
- Generated media stays in the app's private Documents container until the user exports it.

## iPhone 8 target

- iPhone 8 supports iOS 16; app deployment target remains iOS 12 for broad compatibility.
- Use H.264 720p at 24 fps to limit memory and encode time on older hardware.
- Use native AVFoundation/CoreGraphics APIs, not third-party media packages.
- Build and physical-device verification still require macOS/Xcode and a signed iPhone installation.

## Future self-built engine milestones

1. Scene compositor: multiple timed scenes, transitions, typography, image layers and soundtrack mixing.
2. Local asset library: user-imported photos, illustrations and reusable templates.
3. First-party script/storyboard planner that can operate locally with deterministic templates; optional on-device language model only when the hardware budget permits.
4. Narration export and subtitle generation.
5. On-device generative visual models only after measuring iPhone 8 RAM, storage and inference latency. Full diffusion video generation is not a realistic iPhone 8 workload.

No external generation service is silently substituted when an on-device feature is unavailable.

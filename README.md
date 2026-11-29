# ZV-E10 Monitor for iOS

An experimental full-screen monitor based on [sohtamei/CrCmd.DPCC.ios](https://github.com/sohtamei/CrCmd.DPCC.ios), with the upstream source and license preserved.

- Full-width live preview with phone-following portrait/landscape rotation and an optional landscape-only preference.
- Tap the preview or **Full screen** to open; tap the image to hide controls; use **Close** to return.
- The default fit mode keeps the complete camera frame visible. Use **铺满屏幕** to fill the display by cropping the edges, and **完整画面** to return to fit.
- Closing the monitor restores the previous interface orientation.
- Reuses the existing USB/PTP camera session.
- Live filters (original, warm, clear, fade, process, noir), strength/exposure adjustment, and importing standard 2–64 point 3D `.cube` LUTs.
- Version 1.6 adds a dedicated **富士风格** group with eight sRGB JPEG approximations inspired by Classic Chrome, Classic Neg., Nostalgic Neg., ASTIA, PRO Neg. Std, Velvia, ETERNA, and ACROS.
- Version 1.5 bundles eight 33-point creative LUTs for normal JPEGs, grouped by portrait, landscape, and film/night scenes, plus a generated chibi photographer icon. The existing basic filters and custom `.cube` import remain available.
- Version 1.4 puts live filter thumbnails directly on the monitor. Connect to start live view, tap a look, then shoot; advanced controls stay collapsed.
- The App shutter waits for the selected look to appear, then freezes its recipe and displayed frame for that photo. The review screen compares the lossless capture-preview reference, exported JPEG, and original.
- Automatic add-only Photos saving is on by default (existing explicit preferences are preserved). Failed saves keep local files and can be retried; successful exports are deduplicated across automatic/manual saving.
- Receives the camera's queued full-size JPEG after an app/camera shutter press; uses the same filter graph for preview and full-resolution export.
- Retains exact received original files, preserves JPEG pixel dimensions and camera EXIF (normalizing orientation), and supports reprocessing, Files sharing, and add-only Photos saving.
- GitHub Actions builds an unsigned IPA on source changes to `main`, or on manual request.

The upstream App Store version and modified version 1.1 have connected to an original ZV-E10 and displayed live view on an iPhone 16 Pro. Version 1.1 could remain in portrait when opening full screen. Version 1.2 adds an explicit landscape request and fit/fill controls. Version 1.3 adds the filter and original-JPEG processing pipeline; real-camera photo-transfer and new UI behavior require device validation. RAW development and writing custom-filtered files back to the camera SD card are outside this version.

The receiver requests **PC+Camera**, **PC Save Image Size: Original**, and **RAW+J PC Save Img: JPEG Only** when the camera exposes these controls. If preparation fails, use the camera's still-photo mode, set these options in its PC Remote menu, and tap **重新检查**. An actual received file is checked against its PTP object length and dimensions; no preview screenshot or artificial upscaling is used as a fallback.

GitHub Actions runs native Core Image tests on macOS before the iPhone build, including a 6000×4000 JPEG export, EXIF orientation, source-file preservation, identity/non-identity LUT behavior, truncated PTP data, and invalid inputs. Version 1.4 adds preview/export pixel comparisons for all seven looks with sRGB and Adobe RGB JPEGs, immutable capture recipes/references, and save retry/deduplication checks. These comparisons use the same source image; a real ZV-E10 live-view stream can differ from its full-resolution JPEG and still needs on-device comparison.

[First successful build and IPA artifact](https://github.com/Cullisim/zve10-monitor-ios/actions/runs/45953417885) · [All builds](https://github.com/Cullisim/zve10-monitor-ios/actions)

See [Windows build, signing and device-test instructions](WINDOWS-TESTING.md). The App Store link below installs the original upstream app, without these local modifications.

## Phone rotation and level (1.9)

Full-screen monitoring now defaults to **跟随手机**, supporting portrait and both
landscape orientations; **保持横屏** is available in settings and still follows
left/right landscape flips. Portrait uses a two-row toolbar and a separate
status/shutter row so controls stay usable. The normal page calls this entry
**全屏监看**. Rotation updates the interface and viewport, never the exported JPEG.

A Core Motion device-motion stream supplies phone gravity at 20 Hz while the
monitor is visible and active. Stable gravity directions trigger exact scene
orientation requests after a 280 ms debounce, with diagonal/flat-pose rejection.
The controller observes `effectiveGeometry` and computes level relative to the
actual interface orientation, not a pending request. UIKit device notifications
provide a fallback when motion samples are unavailable. Scene policies are
owned by individual monitor instances and released on dismissal; stale monitors
cannot overwrite the geometry of a newly opened monitor. Updates stop in the
background and on dismissal. Geometry request errors remain visible.

**显示手机水平仪** toggles the phone roll/pitch overlay. It appears beside the
parameter strip in landscape and at the centre in portrait. Within one degree
of horizontal roll it turns green; flat-phone poses are explicitly marked as
indeterminate. This measures the **phone**, not the ZV-E10. It only assists camera
levelling when phone and camera are rigidly mounted and aligned. No remote
camera pitch/roll is inferred from the phone sensor.

Native tests cover portrait/landscape mappings, a 180-degree landscape flip,
debounce, flat/invalid data, pitch, and orientation-relative roll. The cloud
workflow renders level and parameter panels together for visual QA and retains
all previous photo-transfer/filter tests. Real sensor-driven UIKit rotation,
system orientation lock, and sensor access still require iPhone validation.

## Live camera parameter overlay (1.8)

The phone monitor now shows camera-reported shooting mode, aperture, shutter,
ISO, exposure compensation, white balance, and battery when available, plus the
selected App filter and strength. The same panel appears in landscape and the
normal preview. Use **参数** in the full-screen toolbar or **在取景画面显示拍摄参数**
in settings to toggle it; the preference is shared and persisted.

The display reuses the existing serialized property refresh/event path. A single
one-second refresh timer also updates settings when automatic photo reception is
off, and remains paused during camera/file operations. It does not create a new
camera session or write camera settings. Disconnection clears displayed values;
missing or unsupported fields show a dash. Values older than three seconds are
marked as not updated, and file transfer/processing pauses are identified.

Sony packed rational shutter speeds, aperture hundredths, ISO mode bits, signed
thousandth-EV compensation, and 16/32-bit exposure modes are decoded for display.
Auto ISO is shown as AUTO when the camera does not supply a measured sensitivity.
Auto/preset WB never shows a stored manual Kelvin value as if it were the current
white balance. **相机 EV** is distinct from the App filter's exposure adjustment.
The overlay is SwiftUI only; it is not burned into previews or exported JPEGs.

Native tests cover units, sentinels, signed values, missing/stale data and white
balance semantics, alongside the existing photo-transfer/filter regressions.
The cloud workflow also renders the shared panel at portrait and landscape
phone widths for visual inspection. The 1.7 photo reception workflow has been
reported working on the user's ZV-E10; the new parameter readouts still require
on-device comparison against the camera screen.

## Original-photo reception compatibility (1.7)

Preparation now sets **PC+Camera first**, refreshes dependent properties after
writing, and polls actual readback with bounded retries instead of treating the
absence of a `DevicePropChanged` event as failure. The negotiated Sony protocol
version is retained, legacy enabled/GetSet flags are interpreted by version,
and property enumeration accepts both single-list and dual-list responses.
JPEG-only shooting does not require an active RAW+JPEG transfer setting.

Missing or refused parameters produce a property-specific diagnostic, including
reported values and camera response errors. The settings sheet has a selectable,
shareable **原图接收诊断** section. For the original ZV-E10 only, users who have
already set PC+Camera / Original / JPEG in the camera can enable
**按相机现有设置校验试拍**. This permits a trial without claiming that unknown
settings were verified. SD-card retention follows the camera's current settings.

Every ZV-E10 camera capture carries an independent JPEG-size requirement frozen
at capture time. If image-size/aspect properties are known, the exact expected
size is used; otherwise the published ZV-E10 original-JPEG dimensions are used.
A 2M transfer is rejected before filtered export or Photos saving even if its
PTP object metadata agrees with its JPEG dimensions. Received bytes are retained
for inspection. JPEGs imported manually are not subject to the camera size gate.

Protocol behavior was checked against [libgphoto2's Sony handling](https://github.com/gphoto/libgphoto2/blob/31df1c9cb1e3b286c1c4ed2d4c6b765960b93d42/camlibs/ptp2/ptp-pack.c),
[PC transfer values](https://github.com/gphoto/libgphoto2/blob/31df1c9cb1e3b286c1c4ed2d4c6b765960b93d42/camlibs/ptp2/config.c),
and the [official ZV-E10 JPEG size table](https://helpguide.sony.net/ilc/2070/v1/en/contents/TP0001552911.html).
Native mock-transport tests cover destination dependencies, delayed readback with
no events, legacy flags, disabled RAW+JPEG, missing size parameters and rejected
writes. End-to-end image tests reject 1920×1080 while preserving received bytes
and still export a 6000×4000 source. Real ZV-E10 USB behavior needs device testing.

## Fuji-style JPEG approximations (1.6)

Eight additional 33-point LUTs are generated from the **MIT-licensed** independent
colour engine and hand-tuned simulation parameters in
[sadziu/Fuji-Recipe-Converter](https://github.com/sadziu/Fuji-Recipe-Converter),
pinned to `a6691ea0e880ddd5fd19d7ca2d48a502fb0e7e07`. This source is intended for
normal display-referred sRGB / Rec.709 input. Its approximations are not measured
Fujifilm camera profiles. See [reproduction instructions and JPEG adaptations](Tools/README.md).

| App title | Inspiration | Suggested scene |
| --- | --- | --- |
| 经典正片 | Classic Chrome | Muted documentary / street colour |
| 经典负片 | Classic Neg. | Deeper shadows and cooler greens |
| 怀旧负片 | Nostalgic Neg. | Warm highlights and nostalgic portraits |
| 柔和人像 | ASTIA | Gentle contrast and natural-light portraits |
| 标准负片 | PRO Neg. Std | Lower contrast, subdued portrait colour |
| 鲜艳风景 | Velvia | Vivid blue/green landscapes |
| 电影柔调 | ETERNA | Soft highlights, subdued cinema colour |
| 质感黑白 | ACROS | Monochrome tone, without added grain |

Use the ZV-E10's normal/default JPEG style and picture profile off. White balance
is retained from the input; no absolute WB or WB shift is baked into these looks.
The strongest colour/contrast looks are attenuated for already-developed JPEGs.
These adaptations are aesthetic starting points, without ZV-E10/Fujifilm paired
calibration. The same frozen LUT bytes and App strength/exposure settings render
preview and full-resolution export; automatic receive/save remains available.

The bundle now contains **16 LUTs / 23 selectable presets**. Catalog checks enforce
the correct MIT or CC0 source per entry, and exports record the actual source,
license, commit and approximation status. GitHub Actions checks reproducibility,
72 reference colours against Core Image, every preset's preview/export colours
for sRGB and Adobe RGB, frozen capture data, and 6000×4000 JPEG output using the
new portrait look. The exact MIT notice ships inside the App.

## Bundled JPEG looks (1.5)

The eight unmodified LUTs are from [Lightframes](https://www.lightframes.si/free-presets-luts), explicitly released under **CC0-1.0** in the [upstream pack notice](https://github.com/joancomadran/lightframes/blob/7667dfcc1609934e743259f84295b47de99497f1/public/downloads/free-presets-pack/README.txt). Source commit, SHA-256 hashes, and license notices ship in `Resources/PhotoLooks.bundle`. Each file is checked against the catalog before loading; missing/corrupt looks are unavailable and produce an error rather than silently applying another LUT.

| App title | Original LUT | Suggested scene |
| --- | --- | --- |
| 暖肤人像 | Ember Portrait | Warm skin, rich reds |
| 日落暖阳 | Golden Hour Glow | Sunset, backlit portraits |
| 玫瑰胶片 | Rose Fade | Soft pink, faded portraits |
| 海岸清透 | Coastal Mist | Cool blue landscapes |
| 森系柔绿 | Sage Garden | Muted greens, woodland |
| 都市夜景 | Midnight City | Teal shadows, warm city lights |
| 银雨冷调 | Silver Rain | Cool, low-saturation rainy scenes |
| 墨影黑白 | Ink Stone | High-contrast monochrome street scenes |

These are creative **display-referred sRGB** looks selected for the ZV-E10 normal-JPEG workflow, not Sony official LUTs, camera calibration, or S-Log2/S-Log3 input conversions. Start with the camera's normal/default photo style and picture profile off; use a fixed white balance for comparisons. The same captured LUT bytes, intensity, exposure, and sRGB output are used for live preview and export. Differences between the actual camera live-view stream and its JPEG still require device testing.

Native tests cover all 15 presets with both sRGB and Adobe RGB inputs, distinguish the bundled thumbnail transforms, reject resource tampering, preserve the capture LUT bytes, and export a 6000×4000 JPEG with the bundled portrait LUT. The compiled app is also checked for all eight LUT files and license notices. `Design/photographer-icon-source.png` is the generated source; the AppIcon asset is an opaque 1024×1024 PNG.

## Upstream README

# CrCmd.DPCC.ios

A test tool for Sony cameras that lets you control your camera via USB.  
This is a test tool for Sony cameras that allows you to connect a camera to your smartphone via USB and control it.

<img src="doc/IMG_1160s.PNG" height="540">.  
<a href=https://youtube.com/shorts/OTB9BZ0vInU>Link to play the demo video.</a>

## About This Tool

CrCommand (Camera Remote Command) is Sony's PTP protocol for alpha cameras.  
This app can be used as both a development tool and a sample implementation for apps built with CrCommand.

The source code for this app is available on GitHub. Please use it as a reference and try developing your own iOS/android camera app.

## Disclaimer

**Using this app to control a Sony camera may void the manufacturer's warranty.**

This app must not be used for critical applications such as life-support systems or for military purposes.  
These restrictions are based on the terms and conditions of Sony's library license agreement.  
SohtaMei and Sony shall not be liable for any damage, including camera malfunction or failure, caused by the use of this app.

- Sony license agreement: [https://support.d-imaging.sony.co.jp/app/cameraremotecommand/licenseagreement/index.html](https://support.d-imaging.sony.co.jp/app/cameraremotecommand/licenseagreement/index.html)

## System Requirements / Compatibility

- Host device: iPhone, iPad, Mac (Apple silicon / M series)
- This app supports CrCmd PTP-V3.
- Compatible cameras:
  - ILCE-1M2, ILCE-1, ILCE-9M3, ILCE-9M2
  - ILCE-7RM5, ILCE-7RM4A, ILCE-7RM4
  - ILCE-7M5, ILCE-7M4, ILCE-7SM3
  - ILCE-7CM2, ILCE-7CR, ILCE-7C
  - ILCE-6700, ILX-LR1
  - ILME-FX3(A), ILME-FX2, ILME-FX30
  - ZV-E1, ZV-E10M2, ZV-E10, ZV-1M2, ZV-1F, ZV-1(A)
  - DSC-RX1RM3, DSC-RX0M2, DSC-RX100M7(A)
- Not all cameras have been fully tested. Some models or features may not work as expected.
- Camera connections via WLAN or Bluetooth are not supported.

## download

app store [https://apps.apple.com/us/app/crcmd-dpcc/id6761293168](https://apps.apple.com/us/app/crcmd-dpcc/id6761293168)

## Setup

1. On the camera, set `[MENU] - [Setup] - [USB] - [USB Power Supply]` to `OFF`.
2. Set `[MENU] - [Setup] - [USB] - [USB Connection Mode]` to `Sel. When Connect` or `Remote Shooting`.

   <img src="doc/image157.png" height="250">

3. Connect your smartphone to the camera using a USB or Lightning cable.  
   If your smartphone uses a Lightning connector, a **Lightning to USB Camera Adapter** is required.

   <img src="doc/CrCmd.DPCC.jpg" height="200">

4. Select `PC Remote` mode on the camera.

   <img src="doc/image150.png" height="250">

## Privacy Policy

- This app does not collect users' personal information.

## Contact

- X: [https://x.com/sohta02](https://x.com/sohta02)

# ZV-E10 Monitor for iOS

An experimental full-screen monitor based on [sohtamei/CrCmd.DPCC.ios](https://github.com/sohtamei/CrCmd.DPCC.ios), with the upstream source and license preserved.

- Full-width live preview; opening the full-screen monitor explicitly requests landscape orientation.
- Tap the preview or **Full screen** to open; tap the image to hide controls; use **Close** to return.
- The default fit mode keeps the complete camera frame visible. Use **铺满屏幕** to fill the display by cropping the edges, and **完整画面** to return to fit.
- Closing the monitor restores the previous interface orientation.
- Reuses the existing USB/PTP camera session.
- Live filters (original, warm, clear, fade, process, noir), strength/exposure adjustment, and importing standard 2–64 point 3D `.cube` LUTs.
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

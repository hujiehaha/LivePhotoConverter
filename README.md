# LivePhotoConverter

A SwiftUI iOS 26+ app that converts videos to Live Photos.

## Features
- Select video from photo library
- Trim time range (1–3s) with visual timeline and video preview
- Choose cover frame (key photo) position
- 3 quality levels: Low (640p) / Medium (1080p) / High (original passthrough)
- Preserves original metadata (creation date, GPS, EXIF)
- Live Photo preview after conversion
- Chinese and English localization

## How Live Photos Work
A Live Photo is two paired files sharing an **Asset Identifier** (UUID):
1. **Still image** (HEIC) — cover frame with identifier in `MakerApple` dictionary key `17`
2. **Short video** (MOV) — with `com.apple.quicktime.content.identifier` metadata + `still-image-time` timed metadata track

Saved via `PHAssetCreationRequest` with `.photo` + `.pairedVideo` resources.

## Project Structure
```
LivePhotoConverter/
├── LivePhotoConverterApp.swift
├── Models/
│   ├── QualityLevel.swift          # Low/Medium/High with encoding params
│   └── VideoFile.swift             # Transferable for PhotosPicker
├── ViewModels/
│   └── ConversionViewModel.swift   # App state, loading, conversion logic
├── Views/
│   ├── ContentView.swift           # Main UI with all screens
│   ├── VideoTrimmerView.swift      # Draggable range selector with thumbnails
│   ├── VideoPreviewPlayer.swift    # AVPlayerLayer-based video preview
│   └── LivePhotoPreview.swift      # PHLivePhotoView wrapper
├── Services/
│   └── LivePhotoService.swift      # Core: extract frame, export video, save
├── Resources/
│   ├── Assets.xcassets/
│   ├── en.lproj/Localizable.strings
│   └── zh-Hans.lproj/Localizable.strings
└── Info.plist
```

## Build
Requires [XcodeGen](https://github.com/yonaskolb/XcodeGen):
```bash
brew install xcodegen
xcodegen generate
open LivePhotoConverter.xcodeproj
```

## Requirements
- Xcode 16+
- iOS 26.0+
- No third-party dependencies

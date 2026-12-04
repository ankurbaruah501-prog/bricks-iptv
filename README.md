# My App — iOS app

Made with IPA Forge. Your HTML app is in `www/`, wrapped in a native SwiftUI + WKWebView shell.

Bundle ID: com.myname.myapp · Version 1.0 (1) · iOS 15.0+

## Windows (no Mac): build the .ipa with GitHub
1. Create a public GitHub repo and upload everything in this folder, including `.github/workflows/build-ios.yml`.
2. Go to Actions, open the "Build iOS app" run, and download the .ipa under Artifacts when it finishes.
3. Install it with Sideloadly (sideloadly.io) using your Apple ID. On the iPhone, trust it under Settings > General > VPN & Device Management, and turn on Developer Mode (iOS 16+).
   A free Apple ID gives 7 days per install. Re-sign in Sideloadly to refresh.

## Mac
    brew install xcodegen
    xcodegen generate
    open App.xcodeproj
Pick your Team under Signing & Capabilities, then press Run on your iPhone.

## Updating the app
Replace the files in `www/` (keep `index.html` as the start page), then push again. GitHub rebuilds the .ipa.

## What the native shell adds
- JavaScript alert / confirm / prompt as native iOS dialogs
- Downloads (`<a download>`, blob files) open the iOS share sheet (save to Files, send on WhatsApp, and so on)
- Camera, microphone and location permissions (if enabled)
- tel:, mailto:, whatsapp: links open the right app
- localStorage and IndexedDB persist between launches

# BRICKS IPTV — iPhone / iPad app with built-in player

The app shows the BRICKS IPTV screens (`Resources/index.html`) and plays every channel,
movie and episode in its own full-screen player built on VLC (MobileVLCKit). It plays
live MPEG-TS and HLS, MP4, MKV and TS, including AC3 / Dolby audio.

## Build the IPA on GitHub (no Mac needed, free)
1. Create a new repository on github.com (private is fine).
2. Upload every file and folder from this zip, including the hidden `.github` folder.
3. Open the **Actions** tab. "Build BRICKS IPTV for iPhone" runs by itself
   (about 15–25 minutes, the VLC library is large). If it does not start, press **Run workflow**.
4. When it shows a green tick, open the run and download **BRICKS-IPTV-ipa** under Artifacts.
   Unzip it to get `BRICKS-IPTV-unsigned.ipa`.

## Install it on the iPhone
Apple only installs apps that are signed. Pick one:
- **Sideloadly** (Windows or Mac, free): connect the iPhone by cable, drop the IPA in,
  sign in with your Apple ID, press Start. Then on the iPhone: Settings → General →
  VPN & Device Management → trust your Apple ID, and turn on Developer Mode if asked.
  With a free Apple ID the app must be re-signed every 7 days.
- **AltStore** (free): similar, and it can refresh the 7-day signing automatically.
- **Apple Developer account** ($99/year): sign for a full year, or use TestFlight.

## Build on a Mac instead
```
brew install xcodegen
xcodegen generate
pod install
open BricksIPTV.xcworkspace
```
Choose your team under Signing & Capabilities, plug in the iPhone and press Run.

## Update the app screens
Replace `Resources/index.html` with a newer BRICKS-IPTV-Mobile.html (renamed to index.html)
and build again.

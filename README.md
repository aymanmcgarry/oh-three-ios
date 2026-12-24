# Oh Three (retro digital camera)

An iPhone camera that takes photos that look like 2003. SwiftUI, iOS 18 and later, no server, no account, no outside code.

- **Free:** Pocket 03, Party Flash and Flip Phone, for photos and for video with sound, with no limit. 3 free tries (a photo or a video) on each of the other seven cameras.
- **Paid:** the seven other cameras, for photos and video, $14.99 once. No subscription. Video itself is never sold, because Apple doesn't allow charging for what the iPhone already does (guideline 4.10).

## Where things are
| Folder | What it holds |
|---|---|
| `OhThree/Core` | The ten recipes, free tries, date stamp, choices, album. Plain rules, no screens |
| `OhThree/Imaging` | Turns a picture into one from a chosen camera |
| `OhThree/Camera` | Live picture, photos, clips, saving to Photos |
| `OhThree/Store` | Apple purchases (StoreKit 2) |
| `OhThree/Screens` | Everything you see |
| `Tests`, `UITests` | Automatic checks. The second one also takes a screenshot of each stage |

## Building
`brew install xcodegen && xcodegen generate`, then open `OhThree.xcodeproj`. Without a Mac, run the **Check** workflow by hand. It tests on seven pretend devices and saves logs and pictures on the `results-…` branches. Save up changes, because all our apps share five Macs. Never turn on paid minutes.

The simulator has no camera, so it shows the picture named in `DEMO_PHOTO`.

## Before the App Store
- Apple developer account, signing team, and the final bundle ID (`app.ohthree.camera` for now)
- The product: `ohthree.all.once`, one payment
- A contact address in `AppInfo.swift`, and a web page for the privacy text
- Tests on a real iPhone: flash, focus, selfie camera, holding it sideways, sound, speed
- Trademark check on the name

Fonts (Host Grotesk ExtraBold has tighter line spacing than the original): Host Grotesk and VT323, both SIL Open Font License (`docs/licenses`). The 3D cameras and icon were made for this app.

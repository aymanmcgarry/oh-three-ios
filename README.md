# Oh Three (retro digital camera)

An iPhone camera that takes photos that look like 2003. SwiftUI, iOS 18 and later, no server, no account, no outside code.

- **Free:** Pocket 03, Party Flash and Flip Phone, for photos and for video with sound, with no limit. 3 free tries (a photo or a video) on every other camera.
- **Monthly plan, $4.99:** every camera, for photos and video, plus a new camera in a real app update each month. The next five are ready in `Next/`, outside the app. `python3 tools/add_camera.py` puts the next one in. Make more before fewer than two are left. When a plan ends, the free tier comes back and nothing is deleted. Video itself is never sold, because Apple doesn't allow charging for what the iPhone already does (guideline 4.10).

## Where things are
| Folder | What it holds |
|---|---|
| `OhThree/Core` | The camera recipes, free tries, date stamp, choices, album. Plain rules, no screens |
| `OhThree/Imaging` | Turns a picture into one from a chosen camera |
| `OhThree/Camera` | Live picture, photos, clips, saving to Photos |
| `OhThree/Store` | Apple purchases (StoreKit 2) |
| `OhThree/Screens` | Everything you see |
| `Tests`, `UITests` | Automatic checks. The second one also takes a screenshot of each stage |

## Building
`brew install xcodegen && xcodegen generate`, then open `OhThree.xcodeproj`. Without a Mac, run the **Check** workflow by hand. It tests on seven pretend devices and saves logs and pictures on the `results-…` branches. Save up changes, because all our apps share five Macs. Never turn on paid minutes.

The simulator has no camera, so it shows the picture named in `DEMO_PHOTO`. Its video service can stop on a busy Mac; the app ignores that there. On a real iPhone, a camera that stops ends the video, keeps it, and says so (`testCallAndFullPhoneKeepTheVideo`).

## Languages
The words are in `OhThree/Resources/*.xcstrings`: English and ten more. Customers get English plus the ones named in `RELEASED_LANGUAGES` in `project.yml`; a script there leaves the rest out of the released app. First update: Spanish (Mexico), Portuguese (Brazil), Japanese and German. The next: French, Spanish (Spain), Italian, Korean, Chinese (Traditional) and Arabic. A fluent reader has to check the payment words first. `tools/source_check.py` fails when a word on screen is missing in any language.

Arabic reads from right to left. Screens, menus, the row of cameras and the price page mirror. The camera itself, the date stamp and the photos don't. Its typeface is in `Fonts/Arabic`, loaded only when the app runs in Arabic, and left out of the released app until Arabic is released. `UITests/ArabicTests.swift` opens every screen.

## Saved data
`OhThree/Core/SavedData.swift` holds the version number (1 now). When an update keeps something differently, raise it, add a step, and keep `testOpensDataSavedByVersion1` as it is. What happens when something interrupts the app is in `docs/interruptions.md`.

## Before the App Store
- Apple developer account, signing team, and the final bundle ID (`app.ohthree.camera` for now)
- The product: `ohthree.all.monthly`, renews monthly, in a subscription group of its own, with the billing grace period turned on
- Tests on a real iPhone and iPad: flash, tap to focus and brighten (on both cameras, zoomed in too), zoom, selfie camera, holding it sideways, sound, speed
- Trademark check on the name

Fonts (Host Grotesk ExtraBold has tighter line spacing than the original): Host Grotesk, VT323 and, for Arabic, Alexandria (cut down to the letters we use), all SIL Open Font License (`docs/licenses`). The 3D cameras and icon were made for this app.

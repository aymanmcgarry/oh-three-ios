# When something gets in the way

Nothing the person made is lost. The last column names the check.

| What happens | What the app does | Check |
|---|---|---|
| No internet | Everything works except loading the price. A plan stays open until its paid date | `testStoreOutOfReach`. Airplane mode on a real iPhone |
| The App Store answers slowly | Free cameras never wait for it. Paid ones wait 2 seconds at most | Real iPhone, slow connection |
| A phone call during a video | The video ends and is saved | `testCallAndFullPhoneKeepTheVideo`. A real call on a real iPhone |
| A call, or the app closes, between the pose and the one after | The pose is already in the album. It counts as one free try | `testThePoseIsKeptWhenTheOneAfterFails`. A real call on a real iPhone |
| The app goes to the background during a video | The video ends and is saved | `testLeavingWhileFilmingKeepsTheClip` |
| The app or phone stops during a video | The video is in the album at the next opening, less the last few seconds | `testAClipCutOffByACrashIsRescued` |
| The phone fills up during a video | The video ends while there is still room to save it | `testCallAndFullPhoneKeepTheVideo` |
| The phone is full before a photo or video | The app says so, and no free try is used | Real iPhone |
| Camera permission removed later | The app explains how to turn it on, and older photos still work | `testCameraRefused` |
| Photos permission removed later | New pictures stay in the app's album | `testPhotosRefusedStillKeepsThePicture` |
| The plan ends | Every picture stays, and the 3 free cameras work | `testPlanEndingTakesNothingAway` |
| Low Power Mode, or a hot phone | The live picture gets simpler. Photos and videos keep their full size | `testGoesEasyOnATiredPhone`. Speed and heat only show on a real iPhone |
| An update to a new version | Choices, free tries and pictures stay | `testOpensDataSavedByVersion1` |

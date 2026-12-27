#!/usr/bin/env python3
"""Hides faults in the app, to see whether the tests notice. Only ever in a throwaway copy on a test Mac (Check job "breaks").

All of them go into one build. The environment variable BREAK picks the one that is on, so there is no new build for each.
  python3 tools/breaks.py          changes the source
  python3 tools/breaks.py list     prints: name | tests that have to notice it
tools/break_lines.py does the same for the rules, line by line and without a Mac. This is for the screens and for Apple's store.
"""
import pathlib, sys

ROOT = pathlib.Path(__file__).resolve().parent.parent / "OhThree"
HARD, SHOP, MODEL, PICS = "OhThreeUITests/HardTests/", "OhThreeTests/PurchaseTests/", "OhThreeTests/ModelTests/", "OhThreeTests/PictureTests/"
# name, file, what is there, what the fault makes of it, tests. An expression is swapped for another one, a line that starts with "-" is left out.
BREAKS = [
    # Free tries
    ("copy-is-free", "App/AppModel.swift", "useTry(look))\n            Task { await saveToPhotos([copy])", "nil", MODEL + "testThreeCopiesWithAPaidCameraAndThenThePrices"),
    ("copy-is-free-on-screen", "App/AppModel.swift", "useTry(look))\n            Task { await saveToPhotos([copy])", "nil", HARD + "testCopiesOfOldPhotosUseTries"),
    ("clip-is-free", "App/AppModel.swift", "useTry(clipLook)", "nil", HARD + "testVideoOnAPaidCameraUsesOneTry"),
    ("copy-ignores-the-limit", "Screens/OldPhotoScreen.swift", "!model.access(to: look).isAllowed", "false", HARD + "testCopiesOfOldPhotosUseTries"),
    ("prices-keep-the-paid-camera", "Screens/RootView.swift", "model.keepFreeCameras", "{ model.payReason = nil }", "OhThreeUITests/WalkthroughTests/testFromFirstOpenToPaidScreen"),
    # The plan
    ("open-app-misses-the-end", "Store/Purchases.swift", "(isPaid && (paidUntil ?? .distantFuture) <= .now)", "false", SHOP + "testThePressNoticesTheEndOfTheMonth"),
    ("open-app-misses-the-end-press", "Store/Purchases.swift", "(isPaid && (paidUntil ?? .distantFuture) <= .now)", "false", SHOP + "testAMonthThatRunsOutWhileTheAppStaysOpen"),
    ("open-app-misses-the-end-on-screen", "Store/Purchases.swift", "(isPaid && (paidUntil ?? .distantFuture) <= .now)", "false", HARD + "testThePlanRunsOutWhileTheAppStaysOpen"),
    ("unpaid-month-stays-open", "Store/Purchases.swift", "state == .inBillingRetryPeriod", "false", HARD + "testUnpaidMonthClosesTheCameras"),
    ("news-is-not-heard", "Store/Purchases.swift", "-                    await self?.refresh()\n", "", SHOP + "testTheAppHearsOfApprovalsAndRefundsByItself"),
    # Two kinds of news lead to the same look, so the fault takes both.
    ("news-is-not-heard", "Store/Purchases.swift", "-for await _ in Product.SubscriptionInfo.Status.updates { await self?.refresh() }", "", ""),
    ("cancelled-says-renews", "Store/Purchases.swift", "!renewal.willAutoRenew", "false", HARD + "testSettingsNamesTheRightDay"),
    ("wrong-day-in-settings", "Screens/SettingsScreen.swift", "date.formatted(date: .abbreviated, time: .omitted)", "Date.now.formatted(date: .abbreviated, time: .omitted)", HARD + "testSettingsNamesTheRightDay"),
    ("coming-back-does-not-look", "App/AppModel.swift", "-Task { await purchases.refresh() }\n        guard", "", HARD + "testPlanEndingTakesNothingAway"),
    ("late-approval-keeps-selling", "Screens/PayScreen.swift", "-message = nil; withAnimation { isBought = true }", "", HARD + "testApprovedLater"),
    # What is kept
    ("one-after-forgets", "Core/Preferences.swift", '"oneAfter") } }', '"isOneAfter"', MODEL + "testEveryChoiceIsThereAfterAReopening"),
    ("one-after-forgets-on-screen", "Core/Preferences.swift", '"oneAfter") } }', '"isOneAfter"', HARD + "testEveryChoiceSurvivesAReopening"),
    ("sounds-forget-on-screen", "Core/Preferences.swift", '"sounds") } }', '"sound"', HARD + "testEveryChoiceSurvivesAReopening"),
    ("sounds-switch-does-nothing", "Screens/SettingsScreen.swift", "$prefs.sounds", ".constant(true)", HARD + "testEveryChoiceSurvivesAReopening"),
    ("plain-copy-switch-is-another", "Screens/OptionsSheet.swift", "$prefs.keepPlainCopy", "$prefs.sounds", HARD + "testEveryChoiceSurvivesAReopening"),
    ("prices-seen-is-not-noted", "Screens/PayScreen.swift", "-model.prefs.hasSeenPrices = true", "", HARD + "testPricePageComesUpOnce"),
    # Date and count
    ("greenwich", "Core/Preferences.swift", "DateStamp.text(for: .now, year: stampYear)", "DateStamp.text(for: .now, year: stampYear, calendar: { var c = Calendar(identifier: .gregorian); c.timeZone = .gmt; return c }())", MODEL + "testTheStampFollowsTheClockOnTheWall"),
    ("greenwich-on-screen", "Core/Preferences.swift", "DateStamp.text(for: .now, year: stampYear)", "DateStamp.text(for: .now, year: stampYear, calendar: { var c = Calendar(identifier: .gregorian); c.timeZone = .gmt; return c }())", HARD + "testTheDateIsTodayWhereverYouAre"),
    ("photo-without-date", "Imaging/LookRenderer.swift", "-StampArt.draw(stamp, in: size)", "", PICS + "testTheDateIsOnThePictureOnlyWhenWanted"),
    ("copy-with-date", "App/AppModel.swift", "year, stamp: nil", "year, stamp: DateStamp.text(for: .now, year: year)", PICS + "testTheDateIsOnThePictureOnlyWhenWanted"),
    ("wrong-number-of-cameras", "Screens/PayScreen.swift", "CameraLook.all.filter { !$0.isFree }.count", "CameraLook.all.count", HARD + "testEveryButton"),
    # Screens
    ("one-after-button-does-nothing", "Screens/CameraScreen.swift", "-model.prefs.oneAfter.toggle()", "", HARD + "testTheOneAfter"),
    ("result-hides-the-try", "Screens/ResultScreen.swift", "finished.note.map", "Optional<String>.none.map", HARD + "testVideoOnAPaidCameraUsesOneTry"),
]
if sys.argv[1:] == ["list"]:
    print("\n".join(f"{b[0]}|{b[4]}" for b in BREAKS if b[4]))
    raise SystemExit

done = {}
for name, file, old, new, _ in BREAKS:
    path = ROOT / file
    text = path.read_text()
    if (file, old) in done:  # the same fault, looked at by another test
        first = done[file, old]
        path.write_text(text.replace(f'brk("{first}"', f'brk("{first}", "{name}"', 1))
        continue
    done[file, old] = name
    what = old.lstrip("-") if old.startswith("-") else old
    assert text.count(what) == 1, f"{name}: found {text.count(what)} times in {file}"
    if old.startswith("-"):
        # Only the step itself, not what is around it to find the right place.
        step = what.split("\n        guard")[0].rstrip("\n")
        space = step[:len(step) - len(step.lstrip())]
        inside = f'{space}if !brk("{name}") {{ {step.strip()} }}'
        path.write_text(text.replace(what, what.replace(step, inside, 1), 1))
    else:
        part = "useTry(look)" if old.startswith("useTry(look)") else old.split(")")[0] if old.startswith('"') else "nil" if old.endswith("stamp: nil") else old
        fault = new.split("stamp: ")[1] if old.endswith("stamp: nil") else new
        swapped = f'(brk("{name}") ? {fault} : {part})'
        at = what.index(part)
        path.write_text(text.replace(what, what[:at] + swapped + what[at + len(part):], 1))
(ROOT / "App/Break.swift").write_text('''import Foundation

/// Which hidden fault is on. This file only exists on a test Mac.
func brk(_ names: String...) -> Bool { names.contains(ProcessInfo.processInfo.environment["BREAK"] ?? "") }
''')
print(f"{len({b[0] for b in BREAKS})} faults hidden")

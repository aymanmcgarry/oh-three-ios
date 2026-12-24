"""Reads the app's source and fails if something is in there that must not reach customers. Runs anywhere, in a second."""
import pathlib, plistlib, re, sys

root = pathlib.Path(__file__).resolve().parent.parent
wrong = []
ALLOWED_LINKS = {f"https://jobcatcherapp.com/{page}" for page in ("terms", "privacy/oh-three", "support/oh-three")}
SHORTCUTS = ("processInfo.arguments", "processInfo.environment")
# Apple wants a reason in the privacy file for each of these.
REASONS = {"UserDefaults": r"\bUserDefaults\b", "DiskSpace": r"volumeAvailableCapacity|systemFreeSize", "FileTimestamp": r"creationDate|modificationDate|contentModificationDate",
           "SystemBootTime": r"systemUptime|mach_absolute_time", "ActiveKeyboards": r"activeInputModes"}
declared = {t["NSPrivacyAccessedAPIType"].removeprefix("NSPrivacyAccessedAPICategory")
            for t in plistlib.loads((root / "OhThree/Resources/PrivacyInfo.xcprivacy").read_bytes())["NSPrivacyAccessedAPITypes"]}
used = set()

for file in sorted((root / "OhThree").rglob("*.swift")):
    guards = []
    for number, line in enumerate(file.read_text().splitlines(), 1):
        where, bare = f"{file.relative_to(root)}:{number}", line.strip()
        if bare.startswith("#if"): guards.append(bare); continue
        if bare.startswith("#else"): guards[-1] = "#else"; continue
        if bare.startswith("#endif"): guards.pop(); continue
        in_tests_only = any("DEBUG" in g or "simulator" in g for g in guards)
        code = re.sub(r"(^|\s)//.*", "", line)
        if any(s.lower() in code.lower() for s in SHORTCUTS) and not in_tests_only: wrong.append(f"{where} test shortcut in the real app")
        if re.search(r'[$€£]\s?\d+[.,]\d\d', code): wrong.append(f"{where} a price is typed in instead of coming from Apple")
        for link in re.findall(r'https?://[^"\s)]+', code):
            if link not in ALLOWED_LINKS: wrong.append(f"{where} unknown link {link}")
        if re.search(r"URLSession|NWConnection|WKWebView", code): wrong.append(f"{where} talks to the internet, but the app promises not to")
        if re.search(r"\b(TODO|FIXME|lorem|placeholder)\b", line, re.I): wrong.append(f"{where} unfinished: {bare[:60]}")
        if re.search(r'"[^"]*\b(paid once|one payment|lifetime|yearly|a year|free trial)\b[^"]*"', code, re.I): wrong.append(f"{where} describes a plan we don't sell")
        # Text kept in a plain String is invisible to translators unless it goes through String(localized:).
        if re.search(r'(message|problem|restoreAnswer|accessibilityLabel) = "[A-Z]|\.failed\("|return "[A-Z]|(let|var) (title|detail|words): String|_ words: String', code): wrong.append(f"{where} words that can't be translated: {bare[:60]}")
        used |= {name for name, pattern in REASONS.items() if re.search(pattern, code)}

looks = (root / "OhThree/Core/CameraLook.swift").read_text()
for name in re.findall(r"\.init\(id: \.(\w+)", looks):
    if not (root / f"OhThree/Resources/Assets.xcassets/camera-{name}.imageset/camera-{name}.png").exists(): wrong.append(f"camera {name} has no picture")
ahead = [folder.name.split("-")[1] for folder in (root / "Next").glob("[0-9]*-*")]
# The paid screen promises a new one every month, so there must always be some ready.
if len(ahead) < 2: wrong.append(f"only {len(ahead)} new cameras are ready. Make more before anything else")
# An unreleased camera inside the app would be a hidden feature.
for name in ahead:
    if name in looks or (root / f"OhThree/Resources/Assets.xcassets/camera-{name}.imageset").exists(): wrong.append(f"camera {name} is not released yet, but it is inside the app")

if used != declared: wrong.append(f"privacy file says {sorted(declared)}, but the code uses {sorted(used)}")
print("\n".join(wrong) or f"Source is clean. Links: {len(ALLOWED_LINKS)}. Privacy reasons: {', '.join(sorted(used))}. New cameras ready for later updates: {len(ahead)}.")
sys.exit(bool(wrong))

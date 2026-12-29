"""Reads the app's source and fails if something is in there that must not reach customers. Runs anywhere, in a second."""
import json, pathlib, plistlib, re, sys

root = pathlib.Path(__file__).resolve().parent.parent
wrong = []
ALLOWED_LINKS = {f"https://jobcatcherapp.com/{page}" for page in ("terms", "privacy/oh-three", "support/oh-three")} | {"https://apps.apple.com/account/subscriptions"}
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
        # A view helper named like one of SwiftUI's own can call SwiftUI's instead, put the screen inside itself and freeze the app.
        if re.search(r"func (tag|id|help|badge|bold|font|frame|padding|offset|position|overlay|background|mask|hidden|disabled|tint|opacity|shadow|border|navigationTitle|accessibilityLabel)\(_ ", code): wrong.append(f"{where} has the name of one of SwiftUI's own: {bare[:60]}")

# Every word on screen is in the catalog, in every language, with the same blanks to fill in.
LANGUAGES = ("es-MX", "pt-BR", "ja", "de", "fr", "es", "it", "ko", "zh-Hant", "ar")
catalog = {}
for name in ("Localizable", "InfoPlist"):
    catalog |= json.loads((root / f"OhThree/Resources/{name}.xcstrings").read_text())["strings"]
def blanks(text): return sorted(re.sub(r"\d\$", "", b) for b in re.findall(r"%(?:\d\$)?(?:@|lld)", text))
def shape(text): return re.sub(r"%(?:@|lld)", "%", text)
for key, entry in catalog.items():
    source = "" if key.startswith("NS") else key
    for language in LANGUAGES:
        there = entry.get("localizations", {}).get(language, {})
        forms = {name: form["stringUnit"]["value"] for name, form in there.get("variations", {}).get("plural", {}).items()}
        words = forms.get("other") or there.get("stringUnit", {}).get("value", "")
        # Arabic counts in six ways: none, one, two, a few, many, and the rest.
        if forms and (len(forms) != 6 or not all(forms.values())): wrong.append(f"{language} doesn't have all six counting forms: {key[:60]}")
        if not words or blanks(words) != blanks(source): wrong.append(f"{language} is missing or has the wrong blanks: {key[:60]}")
known = {shape(key) for key in catalog}
used_words = set()
LITERAL = re.compile(r'"((?:[^"\\]|\\\((?:[^()]|\((?:[^()]|\([^()]*\))*\))*\)|\\.)*)"')
CALLS = re.compile(r"\b(Text|Label|Button|Toggle|Picker|Link|SheetTitle|OptionRow|OldPhotoButton|String\(localized|tag|small|alert|accessibilityLabel|accessibilityValue)\b|LocalizedStringKey|case \.|^\s+\(\"|: \"")
for file in sorted((root / "OhThree/Screens").glob("*.swift")) + [root / "OhThree/App/AppModel.swift", root / "OhThree/Camera/CameraController.swift", root / "OhThree/Core/Preferences.swift", root / "OhThree/Store/Purchases.swift", root / "OhThree/Camera/LiveView.swift"]:
    for number, line in enumerate(file.read_text().splitlines(), 1):
        code = re.sub(r"(^|\s)//.*", "", line)
        code = re.sub(r'comment: "[^"]*"|accessibilityIdentifier\("[^"]*"\)|Image\("[^"]*"\)|systemName: |symbol: |forKey: "[^"]*"', "", code)
        for text in LITERAL.findall(code):
            plain = re.sub(r"\\\((?:[^()]|\((?:[^()]|\([^()]*\))*\))*\)", "%", text).replace("\\n", "\n")
            if plain in known: used_words.add(plain)
            elif CALLS.search(code) and (" " in plain or plain[:1].isupper()) and not re.search(r"^[-,(]|DEMO|^CI|HostGrotesk|Alexandria|isPresented", plain): wrong.append(f"{file.name}:{number} not in the translations: {plain[:60]}")
for lost in sorted(known - used_words):
    if not lost.startswith("NS"): wrong.append(f"in the translations, but not in the app: {lost[:60]}")

# App Store Connect takes 30 characters for a plan's name and 45 for its description.
for group in json.loads((root / "OhThree.storekit").read_text())["subscriptionGroups"]:
    for plan in group["subscriptions"]:
        locales = {words["locale"] for words in plan["localizations"]}
        if len(locales) != 1 + len(LANGUAGES): wrong.append(f"the plan has words in {len(locales)} languages, the app in {1 + len(LANGUAGES)}")
        for words in plan["localizations"]:
            if len(words["displayName"]) > 30 or len(words["description"]) > 45: wrong.append(f"the plan's words are too long in {words['locale']}")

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
print("\n".join(wrong) or f"Source is clean. Links: {len(ALLOWED_LINKS)}. Privacy reasons: {', '.join(sorted(used))}. New cameras ready for later updates: {len(ahead)}. Words in {1 + len(LANGUAGES)} languages: {len(catalog)}.")
sys.exit(bool(wrong))

#!/usr/bin/env python3
"""Breaks every decision, every button and every setting on the screens, one at a time, and lists the ones no test notices.

Nothing is picked by hand: the places are found in the source. All of them go into one build, and the environment variable BREAK
picks the one that is on. Only ever in a throwaway copy on a test Mac (Check job "screens"). tools/break_lines.py does the same for the rules.
  python3 tools/every_switch.py show          every place, with the test that has to notice it
  python3 tools/every_switch.py apply         puts a switch at each place
  python3 tools/every_switch.py drop <log>    takes out the switches that did not build, and prints how many
  python3 tools/every_switch.py list 1/3      prints: name|test, for tools/check.sh. Here the first of three parts
tools/who_notices.txt says which test looks at what, and which places change nothing a test on a Mac could see, each with its reason.
"""
import json, pathlib, re, sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
APP, STATE = ROOT / "OhThree", ROOT / "every_switch.json"
FILES = ["App/OhThreeApp.swift", "Camera/ClipRecorder.swift"] + sorted(f"Screens/{f.name}" for f in (APP / "Screens").glob("*.swift"))
PATH = r"[A-Za-z_][\w.]*"


def masked(text):
    """The same length, with words in quotes and remarks blanked out. What stands inside \\( ) stays."""
    out, i, n = list(text), 0, len(text)
    def words(i):  # i is behind the opening quote
        while i < n and text[i] != '"':
            if text.startswith("\\(", i):
                depth, i = 1, i + 2
                while depth:
                    if text[i] == '"': i = words(i + 1)
                    else: depth += {"(": 1, ")": -1}.get(text[i], 0); i += 1
                continue
            step = 2 if text[i] == "\\" else 1
            for k in range(i, i + step): out[k] = "_"
            i += step
        return i + 1
    while i < n:
        if text.startswith("//", i):
            end = text.find("\n", i)
            for k in range(i, end): out[k] = " "
            i = end
        elif text[i] == '"': i = words(i + 1)
        else: i += 1
    return "".join(out)


def closing(code, at):
    """The place of the bracket that closes the one at `at`."""
    depth = 0
    for i in range(at, len(code)):
        if code[i] in "([{": depth += 1
        elif code[i] in ")]}":
            depth -= 1
            if not depth: return i
    raise ValueError(code[at:at + 60])


def pieces(code, a, b):
    """Splits at the commas that aren't inside brackets."""
    depth, start = 0, a
    for i in range(a, b):
        if code[i] in "([{": depth += 1
        elif code[i] in ")]}": depth -= 1
        elif code[i] == "," and not depth: yield start, i; start = i + 1
    yield start, b


def trim(code, a, b):
    piece = code[a:b]
    return a + len(piece) - len(piece.lstrip()), b - len(piece) + len(piece.rstrip())


def places(code):
    """(start, end, kind) of everything that can be broken."""
    found = set()
    for m in re.finditer(r"(?<!#)\b(if|guard|while)\b (?!#)", code):
        i, depth = m.end(), 0
        while True:
            if code[i] in "([": depth += 1
            elif code[i] in ")]": depth -= 1
            elif code[i] == "{" and not depth:
                if m[1] == "guard" and not code[:i].rstrip().endswith("else"): i = closing(code, i)
                elif m[1] != "guard" and re.search(r"(\.map|\.contains|\.filter)\s*$", code[:i]): i = closing(code, i)
                else: break
            i += 1
        if m[1] == "guard": i = code.rindex("else", 0, i)
        for a, b in pieces(code, m.end(), i):
            a, b = trim(code, a, b)
            given = re.match(r"(?:let|var) (\w+)(?: = )?", code[a:b])
            if given: found.add((a + given.end(), b, "none") if "=" in given[0] else (b, b, "short"))
            elif code[a:b].startswith("case "): found.add((b, b, "and"))
            elif not code[a:b].startswith("#"): found.add((a, b, "not"))
    # What stands before a question mark.
    for m in re.finditer(r" \? ", code):
        i, depth = m.start(), 0
        while True:
            c = code[i - 1]
            if c in ")]}": depth += 1
            elif c in "([{":
                if not depth: break
                depth -= 1
            elif not depth and (code[i - 2:i] in (", ", ": ", "? ") or code[:i].endswith((" = ", "return ", " in ")) or c == "\n"): break
            i -= 1
        found.add((*trim(code, i, m.start()), "not"))
    for m in re.finditer(r"\.(?:disabled|allowsHitTesting|accessibilityHidden)\(", code):
        a, b = m.end(), closing(code, m.end() - 1)
        if code[a:b] not in ("true", "false"): found.add((a, b, "not"))
    # Steps: on a line of their own, or between brackets and semicolons.
    step = (rf"(?:_ = )?(?:try |await )*(?:{PATH}(?: [+-]?= [^;{{}}\n]+|\.toggle\(\))|(?:model|shop|camera|player|current|proxy|recorder|writer|video|audio|answer|clock)[\w.?]*\([^{{}}\n]*\)"
            r"|(?:dismiss|close|done|saved|deleted|choose|goAhead|save|restore|buy|move|aim|openURL|requestReview|finish)\([^{}\n]*\))")
    for m in re.finditer(rf"(?:(?<=\n)[ \t]*|(?<=\{{ )|(?<=; )|(?<= in ))({step})(?= *(?:\n|;| \}}))", code):
        if not re.match(r"(return|case|let|var|private|self\.\w+ = \w+$|_\w+ =)\b", m[1]) and m[1].count("(") == m[1].count(")"): found.add((m.start(1), m.end(1), "skip"))
    for m in re.finditer(rf"\bcase [^\n:]*(?:\([^\n)]*\))?: ((?:{step}(?:; )?)+)(?= *\n)", code): found.add((m.start(1), m.end(1), "skip"))
    # What a button or a page is told to do, by name.
    for m in re.finditer(rf"\b(?:action|choose|goAhead|close|done|saved|open|set): ({PATH})(?=[,)])", code): found.add((m.start(1), m.end(1), "still"))
    # Switches, lists to pick from, and pages that open.
    for m in re.finditer(r"\b(?:isOn|selection|isPresented|item): (\$[\w.]+)", code): found.add((m.start(1), m.end(1), "stuck"))
    # Which one of a pair, how many, how far. Sizes and margins are looked at in the pictures.
    for m in re.finditer(r"(?<=\[)\d(?=\])|(?<= [<>] )\d[\d.]*|(?<=steps: )\d|(?<=seconds\()\d[\d.]*|(?<=move\()-?\d|(?<=setZoom\()\d", code): found.add((m.start(), m.end(), "number"))
    for m in re.finditer(r"camera\.(?:zoom|brightness) [+-] (\d\.\d)|\) (\* 4)$", code, re.M): found.add((m.start(1), m.end(1), "number") if m[1] else (m.start(2) + 2, m.end(2), "number"))
    # Words chosen by a case.
    for m in re.finditer(r"case [^\n]*?: (?:String\(localized: )?(\"[^\n]*\")\)?(?=\n)", code): found.add((m.start(1), m.end(1), "words"))
    # What the shop, the album and the camera are asked about.
    for m in re.finditer(r"(?:model\.access\(to: |saveCopy\(of: \w+, look: )(\w+)(?=\))", code): found.add((m.start(1), m.end(1), "other"))
    for m in re.finditer(r"items: (items|finished\.items|\[item\]|model\.album\.items)\b", code): found.add((m.start(1), m.end(1), "fewer"))
    for m in re.finditer(r"model\.delete\((items|\[items\[\d\]\])\)", code): found.add((m.start(1), m.end(1), "fewer"))
    return sorted(found)


MARKS = {"not": ('brkNot("{0}", ', ")"), "none": ('brkNone("{0}", ', ")"), "short": (' = brkNone("{0}", {1})', ""), "and": (', !brk("{0}")', ""),
         "skip": ('if !brk("{0}") {{ ', " }}"), "still": ('brkStill("{0}", ', ")"), "stuck": ('brkStuck("{0}", ', ")"), "number": ('(brk("{0}") ? {2} : ', ")"),
         "words": ('brk("{0}") ? "Something else" : ', ""), "other": ('(brk("{0}") ? CameraLook.look(.pocket) : ', ")"), "fewer": ('brkFewer("{0}", ', ")")}


def every():
    out, seen = [], {}
    for file in FILES:
        text = (APP / file).read_text()
        code = masked(text)
        for a, b, kind in places(code):
            what = text[a:b] if a < b else re.split(r"[,{]|\b(?:if|guard|let|var|case)\b", text[:a])[-1]
            base = f"{pathlib.Path(file).stem}/{re.sub(r'[^A-Za-z0-9]+', '-', what)[:46].strip('-')}/{kind}"
            seen[base] = seen.get(base, 0) + 1
            out.append(dict(name=base + (f"/{seen[base]}" if seen[base] > 1 else ""), file=file, a=a, b=b, kind=kind, line=text.count("\n", 0, a) + 1, what=what.strip()))
    return out


def write(todo, texts):
    for file, text in texts.items():
        marks = []
        for t in [t for t in todo if t["file"] == file]:
            number = {"0": "1", "1": "0", "-1": "1"}.get(t["what"]) or (str(float(t["what"]) * 3) if t["kind"] == "number" else "")
            before, after = (m.format(t["name"], t["what"], number) for m in MARKS[t["kind"]])
            marks += [(t["a"], 1, -t["b"], before), (t["b"], 0, -t["a"], after)]
        # From the end to the start. At the same place, what closes goes before what opens, and the wider one is outside.
        for at, _, _, mark in sorted(marks, key=lambda m: (m[0], m[1], m[2]), reverse=True): text = text[:at] + mark + text[at:]
        (APP / file).write_text(text)


HELPERS = """import SwiftUI

/// Which hidden fault is on. This file only exists on a test Mac.
func brk(_ names: String...) -> Bool { names.contains(ProcessInfo.processInfo.environment["BREAK"] ?? "") }
func brkNot(_ name: String, _ value: Bool) -> Bool { brk(name) ? !value : value }
func brkNone<T>(_ name: String, _ value: T?) -> T? { brk(name) ? nil : value }
func brkFewer<T>(_ name: String, _ all: [T]) -> [T] { !brk(name) ? all : all.count > 1 ? Array(all.dropLast()) : [] }
@MainActor func brkStill(_ name: String, _ act: @escaping @MainActor () -> Void) -> @MainActor () -> Void { brk(name) ? {} : act }
@MainActor func brkStill<A>(_ name: String, _ act: @escaping @MainActor (A) -> Void) -> @MainActor (A) -> Void { brk(name) ? { _ in } : act }
@MainActor func brkStuck<T>(_ name: String, _ value: Binding<T>) -> Binding<T> { brk(name) ? Binding(get: { value.wrappedValue }, set: { _ in }) : value }
"""


def noticed_by(todo):
    """name -> the test, or None when there is a reason why no test can."""
    rows = [[p.strip() for p in l.split(" | ", 2)] for l in (ROOT / "tools/who_notices.txt").read_text().splitlines() if " | " in l and not l.startswith("#")]
    used, out = set(), {}
    for t in todo:
        out[t["name"]] = "?"
        for i, (which, test, *_) in enumerate(rows):
            if re.fullmatch(which, t["name"]):
                used.add(i)
                out[t["name"]] = None if test == "nobody" else test
                break
    return out, [rows[i][0] for i in range(len(rows)) if i not in used]


if __name__ == "__main__":
    ask = sys.argv[1] if len(sys.argv) > 1 else "show"
    if ask == "show":
        todo = every()
        who, unused = noticed_by(todo)
        for t in todo: print(f"{t['name']}  ({t['line']}: {t['what'][:90]})  -> {who[t['name']]}")
        print(len(todo), "places,", sum(v is None for v in who.values()), "with a reason,", sum(v == "?" for v in who.values()), "without a test")
        for row in unused: print("no longer in the app:", row)
        raise SystemExit(1 if "?" in who.values() or unused else 0)
    if ask == "apply":
        todo, texts = every(), {f: (APP / f).read_text() for f in FILES}
        STATE.write_text(json.dumps([todo, texts]))
        write(todo, texts)
        (APP / "App/Break.swift").write_text(HELPERS)
        print(len(todo), "switches")
    if ask == "drop":
        todo, texts = json.loads(STATE.read_text())
        bad = {(f, int(n)) for f, n in re.findall(r"/OhThree/((?:Screens|App|Camera)/\w+\.swift):(\d+):\d+: error", pathlib.Path(sys.argv[2]).read_text(errors="replace"))}
        # Some errors stand at the closing bracket. Then it is the last switch before it.
        for file, line in list(bad):
            above = [t["line"] for t in todo if t["file"] == file and line - 8 <= t["line"] <= line]
            if above: bad.add((file, max(above)))
        left = [t for t in todo if (t["file"], t["line"]) not in bad]
        for t in todo:
            if t not in left: print("no switch possible:", t["name"], file=sys.stderr)
        STATE.write_text(json.dumps([left, texts]))
        write(left, texts)
        print(len(todo) - len(left))
    if ask == "list":
        todo = json.loads(STATE.read_text())[0]
        who, _ = noticed_by(todo)
        part, parts = map(int, sys.argv[2].split("/")) if len(sys.argv) > 2 else (1, 1)
        rows = sorted((n for n in who if who[n]), key=lambda n: (who[n], n))
        for name in rows[part - 1::parts]: print(f"{name}|{who[name]}")

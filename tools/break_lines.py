#!/usr/bin/env python3
"""Breaks the app's rules one small change at a time and lists every break that no test notices.

Needs Swift for Linux (the official swift:6.2 image has it) and no Mac:  python3 tools/break_lines.py [part of a file name] [--jobs 4]
Breaks that change nothing a person could notice are listed in tools/looked_at.txt, so the list can really reach zero.
"""
import argparse, os, pathlib, queue, re, shutil, signal, subprocess, threading

ROOT = pathlib.Path(__file__).resolve().parent.parent
LINUX = ROOT / "tools/linux"
FILES = ["Album", "DateStamp", "FreeTries", "Preferences", "SavedData", "AppModel", "Purchases", "CameraController"]
# Where a file lives and which tests look at it. The camera has a place of its own, with another set of stand-ins.
def part(name): return "OhThreeCamera" if name == "CameraController" else "OhThree"
def tests(name): return "CameraTests" if name == "CameraController" else "OhThreeTests"
SWAPS = [("==", "!="), ("!=", "=="), ("&&", "||"), ("||", "&&"), ("<=", ">"), (">=", "<"), ("+=", "-="), ("??", None),
         ("true", "false"), ("false", "true"), (" < ", " >= "), (" > ", " <= "), (" + ", " - "), (" - ", " + "), ("min(", "max("), ("max(", "min("), (" % ", " / "), (" * ", " / "), (" / ", " * "), (".front", ".back"), (".back", ".front")]


def breaks(line):
    """Every small change to one line of Swift."""
    bare = line.strip()
    if not bare or bare.startswith("trace(") or bare.startswith(("//", "import", "#", "@", "case ", "enum ", "struct ", "final class", "}")) and "(" not in bare:
        return
    code = re.sub(r"\s//.*$", "", line)
    for old, new in SWAPS:
        if new is None:
            continue
        for m in re.finditer(re.escape(old), code):
            if old.isalpha() and (code[m.start() - 1:m.start()].isalnum() or code[m.end():m.end() + 1].isalnum()):
                continue
            yield code[:m.start()] + new + code[m.end():]
    for m in re.finditer(r"(?<![\w.\"%'])\d[\d_]*(?:\.\d+)?(?![\w\"])", code):
        number = float(m[0].replace("_", ""))
        yield code[:m.start()] + (str(int(number) + 1) if "." not in m[0] else str(number * 2)) + code[m.end():]
    for m in re.finditer(r"!(?=[a-zA-Z.])", code):
        if code[m.start() - 1:m.start()] in (" ", "("):
            yield code[:m.start()] + code[m.end():]
    for m in re.finditer(r"forKey: \"", code):
        if "set(" in code[:m.start()]:
            yield code[:m.end()] + "x" + code[m.end():]
    m = re.match(r"(\s*)(guard|if) (?!case|let|#)(.*?)( else)? \{", code)
    if m and " let " not in m[3] and "case " not in m[3] and ", " not in m[3]:
        yield code.replace(m[3], f"!({m[3]})", 1)
    m = re.match(r"(\s*)return (.+)$", code)
    if m and m[2] not in ("true", "false"):
        yield f"{m[1]}return nil"
    # Leaves a whole step out.
    if re.match(r"\s*(try |await |_ = )*[\w.?]+(\(.*\)| [+]?= .*)( \})?$", code) and not re.match(r"\s*(let|var|return|self\.\w+ = \w+$)", code):
        yield re.match(r"\s*", code)[0] + "_ = 0"
    m = re.search(r"\{ (?!get|set|if|switch|\$|done|line|\w+ in)([^{}]+) \}\s*$", code)
    if m and "func " not in code and "var " not in code:
        yield code[:m.start(1)] + "_ = 0" + code[m.end(1):]
    m = re.match(r"(\s*defer \{ )(.*)( \})", code)
    if m:
        yield f"{m[1]}_ = 0{m[3]}"


def main():
    ask = argparse.ArgumentParser()
    ask.add_argument("only", nargs="?", default="")
    ask.add_argument("--jobs", type=int, default=4)
    ask.add_argument("--out", default="/tmp/breaks")
    args = ask.parse_args()
    looked_at = ROOT / "tools/looked_at.txt"
    fine = {l.split("  #")[0].strip() for l in looked_at.read_text().splitlines()} if looked_at.exists() else set()
    work, lines = queue.Queue(), {}
    for name in FILES:
        if args.only not in name:
            continue
        lines[name] = (LINUX / f"Sources/{part(name)}/{name}.swift").read_text().split("\n")
        skipping = False
        for i, line in enumerate(lines[name]):
            # What only test Macs see is not part of the app.
            if line.strip().startswith(("#if DEBUG", "#if targetEnvironment")): skipping = True
            if not skipping:
                for new in dict.fromkeys(breaks(line)):
                    if new.strip() != line.strip() and f"{name}: {line.strip()} -> {new.strip()}" not in fine:
                        work.put((name, i, new))
            if line.strip() in ("#endif", "#else"): skipping = False
    total, missed, counts, lock = work.qsize(), [], {"caught": 0, "no build": 0, "missed": 0}, threading.Lock()
    print(f"{total} breaks", flush=True)

    def worker(number):
        place = pathlib.Path(args.out) / str(number)
        shutil.rmtree(place, ignore_errors=True)
        shutil.copytree(LINUX, place / "tools/linux", symlinks=False)
        package, home = place / "tools/linux", place / "home"
        home.mkdir(); (place / "tmp").mkdir()
        env = os.environ | {"HOME": str(home), "TMPDIR": str(place / "tmp"), "CFFIXED_USER_HOME": str(home)}
        while True:
            try: name, i, new = work.get_nowait()
            except queue.Empty: return
            file = package / f"Sources/{part(name)}/{name}.swift"
            file.write_text("\n".join(lines[name][:i] + [new] + lines[name][i + 1:]))
            result = try_it(package, env, tests(name))
            file.write_text("\n".join(lines[name]))
            with lock:
                counts[result] += 1
                if result == "missed":
                    missed.append((name, i, new))
                    print(f"NOT NOTICED {name}.swift:{i + 1}\n  {name}: {lines[name][i].strip()} -> {new.strip()}", flush=True)
                if sum(counts.values()) % 25 == 0: print(f"... {sum(counts.values())} of {total} {counts}", flush=True)

    def try_it(package, env, which):
        built = subprocess.run(["swift", "build", "--build-tests"], cwd=package, env=env, capture_output=True)
        if built.returncode: return "no build"
        run = subprocess.Popen(["swift", "test", "--skip-build", "--filter", which], cwd=package, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, start_new_session=True)
        clock = threading.Timer(150, lambda: os.killpg(run.pid, signal.SIGKILL))
        clock.start()
        failed = False
        for line in run.stdout:
            if ": error:" in line or "atal error" in line:
                failed = True
                break
        # The first failure is enough.
        if failed:
            try: os.killpg(run.pid, signal.SIGKILL)
            except ProcessLookupError: pass
        code = run.wait()
        clock.cancel()
        return "caught" if failed or code else "missed"

    crew = [threading.Thread(target=worker, args=(n,)) for n in range(args.jobs)]
    [t.start() for t in crew]; [t.join() for t in crew]
    print(f"{total} breaks: {counts}")
    raise SystemExit(1 if missed else 0)


main()

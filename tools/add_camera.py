"""Moves the next camera from Next/ into the app, for a monthly update. Usage: add_camera.py [how many, or all]
Nothing in Next/ is part of the app until this runs, so every version holds only what people can already use."""
import pathlib, re, shutil, sys

root = pathlib.Path(__file__).resolve().parent.parent
waiting = sorted((root / "Next").glob("[0-9]*-*"), key=lambda p: int(p.name.split("-")[0]))
wanted = sys.argv[1] if len(sys.argv) > 1 else "1"
for folder in waiting if wanted == "all" else waiting[:int(wanted)]:
    recipe = (folder / "camera.txt").read_text()
    name = re.search(r"id: \.(\w+)", recipe).group(1)
    path = root / "OhThree/Core/CameraLook.swift"
    code = path.read_text()
    code, ids = re.subn(r"(        case handheld[^\n]*)", rf"\1, {name}", code, count=1)
    end = "    ]\n\n    /// The one this version brought."
    assert ids == 1 and code.count(end) == 1, "CameraLook.swift has changed, so update this tool"
    path.write_text(code.replace(end, recipe + end))
    shutil.move(folder / f"camera-{name}.imageset", root / "OhThree/Resources/Assets.xcassets" / f"camera-{name}.imageset")
    shutil.rmtree(folder)
    print("Added", name)

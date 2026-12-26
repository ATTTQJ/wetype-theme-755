"""Check the preview data against a locally supplied 4.0.4(759) IPA.
Does not extract/distribute the IPA, read typed text or run UIKit.
Usage: python scripts/test-preview-resources.py PATH_TO_IPA
"""
from pathlib import Path
from zipfile import ZipFile
import math
import plistlib
import re
import sys


def sections(content):
    result = {}
    current = None
    for line in content.splitlines():
        line = line.strip()
        header = re.fullmatch(r"\[([^]]+)\]\s*(?:;.*)?", line)
        if header:
            current = result.setdefault(header[1], {})
        elif current is not None and "=" in line and not line.startswith(";"):
            key, value = line.split("=", 1)
            current[key.strip()] = value.strip()
    return result


def run(ipa):
    preview = (Path(__file__).resolve().parent.parent / "Sources/WTKeyAppearancePreview.m").read_text("utf-8-sig")
    mode_list = preview.split("static NSBundle *WTPreviewKeyboardBundle", 1)[0]
    modes = dict(re.findall(r'@\[@"(\d+)", @"([a-z0-9_]+)",', mode_list))
    assert len(modes) == 12, modes
    with ZipFile(ipa) as package:
        base = "Payload/wxkb.app/PlugIns/wxkb_plugin.appex/"
        info = plistlib.loads(package.read(base+"Info.plist"))
        assert (info["CFBundleShortVersionString"], info["CFBundleVersion"]) == ("4.0.4", "759")
        cache = {}
        def panel(name):
            if name not in cache:
                data = sections(package.read(base+name+".ini").decode("utf-8-sig"))
                parent = data.get("PANEL", {}).get("INHERIT")
                values = {k: v.copy() for k, v in panel(parent).items()} if parent else {}
                for key, item in data.items():
                    values.setdefault(key, {}).update(item)
                cache[name] = values
            return cache[name]

        panels = {mode: panel(name) for mode, name in modes.items()}
        count = 0
        for model in panels.values():
            w, h = map(float, model["PANEL"]["BASESIZE"].split(","))
            assert w > 80 and h > 60 and .8 < w/h < 5
            visible = []
            for key, entry in model.items():
                if not key.startswith("KEY_") or "RECT" not in entry:
                    continue
                x, y, width, height = map(float, entry["RECT"].split(","))
                assert all(map(math.isfinite, (x, y, width, height)))
                if min(x+width,w)>max(x,0) and min(y+height,h)>max(y,0):
                    visible.append(key)
            assert visible
            count += len(visible)
        assert panels["5"]["KEY_Q"]["RECT"] == "5,5,35,46"
        assert panels["5"]["KEY_Q"]["UPINPUT"] == "1"
        assert panels["4"]["KEY_Q"]["RECT"] == panels["5"]["KEY_Q"]["RECT"]
        assert panels["4"]["KEY_G"]["UPINPUT"] == "(" and panels["5"]["KEY_G"]["UPINPUT"] == "（"
        assert panels["1"]["KEY_2"]["INPUT"] == "ABC"
        assert panels["15"]["KEY_2"]["TITLE"] == "丨"
        assert panels["9"]["KEY_00"]["INPUT"] == "dynamic"

        style = panel("style")
        assert style["STYLE_T26_LETTER"]["UPFONT"] == "9"
        assert style["STYLE_NORMAL"]["BG"] == "#FFFFFF,#BBBBBB66"
        assert style["STYLE_NORMAL"]["TINT"] == "#000000,#FEFEFE"
        assert style["STYLE_DEL"]["IMG"] == "icon_keys_delete"
        assert style["STYLE_DEL"]["HLIMG"] == "icon_keys_deletepress"
        icons = ["icon_keys_delete", "icon_keys_deletepress", "icon_keys_outlinedcapslock",
                 "icon_keys_emoji", "icon_keys_globe", "icon_keys_switch_zh",
                 "icon_keys_switch_zh_dark", "icon_keys_switch_en", "icon_keys_english_dark",
                 "icon_keys_switch_zh_wubi", "icon_keys_switch_zh_wubi_dark"]
        for icon in icons:
            data = package.read(base+icon+"@2x.png")
            assert data[:8] == bytes.fromhex("89504e470d0a1a0a") and b"IHDR" in data[:64], icon
        toolbar = {"logo_white": (68,68), "logo_white_dark": (68,68),
                   "logo_grey": (68,68), "logo_grey_dark": (68,68),
                   "icon_toolbar_logo": (56,48), # ellipsis menu, NOT the P brand
                   "icon_bar_voice_24": (48,48), "icon_keybar_clipboard_24": (48,48)}
        for icon, expected in toolbar.items():
            data = package.read(base+icon+"@2x.png")
            start = data.index(b"IHDR")+4
            dimensions = (int.from_bytes(data[start:start+4],"big"),int.from_bytes(data[start+4:start+8],"big"))
            assert dimensions==expected, (icon,dimensions)
        print(f"OK: {len(modes)} shipped panels, {count} visible reference rectangles, {len(icons)} key glyphs, {len(toolbar)} toolbar assets; no UIKit/device assertion.")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    run(sys.argv[1])

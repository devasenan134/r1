"""Screenshot the phone face in given states, headless.

    uv run --with playwright python scripts/face_shot.py <name> [state ...]

states: awake hunting crouch settled dozing thinking talking listening  (default: all)
Saves .shots/<name>-<state>.png at a landscape-phone size (900x420) and prints any page errors.
"""
import glob
import os
import sys
from pathlib import Path

from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parent.parent
PAGE = (ROOT / "server/static/index.html").as_uri()
OUT = ROOT / ".shots"
ALL = ["awake", "hunting", "crouch", "settled", "dozing", "thinking", "talking", "listening"]


def launch(p):
    try:
        return p.chromium.launch()
    except Exception:  # browser build mismatch: fall back to any cached headless shell
        cached = sorted(glob.glob(os.path.expanduser(
            "~/Library/Caches/ms-playwright/chromium_headless_shell-*/*/chrome-headless-shell")))
        if not cached:
            raise
        return p.chromium.launch(executable_path=cached[-1])


def main():
    name = sys.argv[1] if len(sys.argv) > 1 else "face"
    states = sys.argv[2:] or ALL
    OUT.mkdir(exist_ok=True)
    errors = []
    with sync_playwright() as p:
        browser = launch(p)
        for state in states:
            pg = browser.new_page(viewport={"width": 900, "height": 420})
            pg.on("pageerror", lambda e: errors.append(f"{state}: {e}"))
            pg.add_init_script("localStorage.setItem('brain','http://127.0.0.1:9')")  # skip first-run settings
            pg.goto(PAGE)
            pg.wait_for_timeout(400)
            if state in ("hunting", "crouch"):
                pg.mouse.move(200, 150); pg.mouse.down(); pg.mouse.move(320, 140, steps=10)
                pg.wait_for_timeout(150 if state == "hunting" else 700)
            elif state == "settled":
                pg.evaluate("cat.quiet()"); pg.wait_for_timeout(1000)
            elif state == "dozing":
                pg.evaluate("cat.doze()"); pg.wait_for_timeout(1800)
            elif state in ("thinking", "talking", "listening"):
                pg.evaluate(f"setMood('{state}')"); pg.wait_for_timeout(400)
            path = OUT / f"{name}-{state}.png"
            pg.screenshot(path=str(path))
            print(path.relative_to(ROOT), "state=", pg.evaluate("cat.state"))
            pg.close()
        browser.close()
    print("page errors:", errors or "none")


if __name__ == "__main__":
    main()

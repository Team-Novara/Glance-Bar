"""Check an installed Glance Bar WebKit view on the test-owned X11/D-Bus session."""
import os
import subprocess
import sys
import time
from pathlib import Path

import gi

gi.require_version("Atspi", "2.0")
from gi.repository import Atspi, GLib

TITLE = "Glance validation track"
ARTIST = "MPRIS fixture"
EXE = "/usr/bin/glance-bar"
TRANSPORT = {"play", "pause", "previous", "next"}


def read_view(pid):
    """Restrict the accessibility walk to the installed application's subtree."""
    if os.readlink(f"/proc/{pid}/exe") != EXE:
        raise RuntimeError("The installed product process changed")
    desktop = Atspi.get_desktop(0)
    labels, buttons = set(), set()
    roots = [desktop.get_child_at_index(i) for i in range(desktop.get_child_count())]
    pending = [app for app in roots if app and app.get_process_id() == pid]
    nodes = 0
    while pending:
        item = pending.pop()
        nodes += 1
        if nodes > 600:
            raise RuntimeError("Unexpectedly large product accessibility tree")
        name = (item.get_name() or "").strip()
        if name:
            labels.add(name)
        if item.get_role() in (Atspi.Role.PUSH_BUTTON, Atspi.Role.TOGGLE_BUTTON):
            buttons.add(name.casefold())
        text = item.get_text_iface()
        if text is not None:
            labels.add(Atspi.Text.get_text(text, 0, -1) or "")
        for i in range(item.get_child_count()):
            child = item.get_child_at_index(i)
            if child is not None:
                pending.append(child)
    contents = "\n".join(labels)
    return {
        "nodes": nodes,
        "resident": "CPU" in contents and "Memory" in contents,
        "title": TITLE in contents,
        "artist": ARTIST in contents,
        "controls": sorted(buttons & TRANSPORT),
    }


def wait_for_view(pid, description, predicate, stable_seconds=0):
    deadline = time.monotonic() + 40
    matched_since = None
    last = "waiting for the accessibility tree"
    while time.monotonic() < deadline:
        try:
            last = read_view(pid)
            if predicate(last):
                if matched_since is None:
                    matched_since = time.monotonic()
                if time.monotonic() - matched_since >= stable_seconds:
                    print(description, last, flush=True)
                    return
            else:
                matched_since = None
        except GLib.Error as error:
            matched_since, last = None, str(error)
        time.sleep(0.3)
    raise RuntimeError(f"{description}: timed out; last observation {last}")


def expect_player_title(player):
    deadline = time.monotonic() + 15
    while time.monotonic() < deadline:
        if player.poll() is not None:
            raise RuntimeError("VLC exited before publishing its fixture")
        result = subprocess.run(
            ["playerctl", "--player=vlc", "metadata", "xesam:title"],
            capture_output=True, text=True, timeout=3, check=False,
        )
        if result.returncode == 0 and result.stdout.strip() == TITLE:
            print("VLC published the fixture title on the private MPRIS bus.", flush=True)
            return
        time.sleep(0.2)
    raise RuntimeError("VLC did not publish the known fixture title")


def main():
    pid = int(sys.argv[1])
    Atspi.set_timeout(1500, 3000)
    wait_for_view(pid, "Initial Resident card", lambda view: view["resident"] and not view["title"])
    fixture = Path(os.environ["XDG_RUNTIME_DIR"]) / "packaged-media.flac"
    subprocess.run([
        "ffmpeg", "-nostdin", "-loglevel", "error", "-f", "lavfi", "-i", "anullsrc=r=22050:cl=mono",
        "-t", "60", "-metadata", f"title={TITLE}", "-metadata", f"artist={ARTIST}", str(fixture),
    ], check=True, timeout=15)
    with subprocess.Popen([
        "vlc", "--intf=dummy", "--extraintf=dbus", "--no-one-instance", "--no-video",
        "--aout=dummy", "--loop", str(fixture),
    ], stdin=subprocess.DEVNULL) as player:
        try:
            expect_player_title(player)
            wait_for_view(
                pid, "Read-only Media card",
                lambda view: view["title"] and view["artist"] and not view["resident"] and not view["controls"],
                stable_seconds=1,
            )
        finally:
            player.terminate()
            try:
                player.wait(timeout=4)
            except subprocess.TimeoutExpired:
                player.kill()
    # Resident normally alternates with live media after eight seconds. Observe
    # beyond that interval to distinguish withdrawal from a routine rotation.
    wait_for_view(pid, "Resident after VLC exit", lambda view: view["resident"] and not view["title"], stable_seconds=10)


if __name__ == "__main__":
    main()

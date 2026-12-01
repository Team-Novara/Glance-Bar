"""Diagnostic-only counters from a private session bus. Print no bus addresses, player metadata or arguments."""
import os
import sys
from collections import Counter
from pathlib import Path

from gi.repository import Gio, GLib

pid = int(sys.argv[1])
proc = Path(f"/proc/{pid}")
environment = dict(x.split(b"=", 1) for x in (proc / "environ").read_bytes().split(b"\0") if b"=" in x)
address_equal = environment.get(b"DBUS_SESSION_BUS_ADDRESS") == os.fsencode(os.environ["DBUS_SESSION_BUS_ADDRESS"])
threads = [(p / "comm").read_text().strip() for p in (proc / "task").iterdir() if (p / "comm").exists()]
print("Installed process address matches the fixture session:", address_equal, flush=True)
print("mpris-monitor thread count:", threads.count("mpris-monitor"), flush=True)
print("Monitor thread name present in installed binary:", b"mpris-monitor" in Path("/usr/bin/glance-bar").read_bytes(), flush=True)
bus = Gio.bus_get_sync(Gio.BusType.SESSION)
def call(method, params=None):
    return bus.call_sync("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus",
        method, params, None, Gio.DBusCallFlags.NONE, 1200, None).unpack()[0]
peers = set()
for name in call("ListNames"):
    if name.startswith(":"):
        try:
            if call("GetConnectionUnixProcessID", GLib.Variant("(s)", (name,))) == pid:
                peers.add(name)
        except GLib.Error:
            pass
print("Private-bus peers owned by the installed process:", len(peers), flush=True)
totals, product = Counter(), Counter()
for line in Path(sys.argv[2]).read_text().splitlines():
    fields = line.split("\t")
    if len(fields) >= 8 and fields[0] == "mc":
        method = fields[7]
        totals[method] += 1
        if fields[3] in peers:
            product[method] += 1
print("Private-bus ListNames and MPRIS Properties calls:", dict(totals), flush=True)
print("Calls from installed product peers:", dict(product), flush=True)

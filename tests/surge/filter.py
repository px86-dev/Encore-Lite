"""Synthetic logs only. Run from the checkout root."""
from pathlib import Path
import subprocess
import sys

sys.path.insert(0, str(Path("diagnostics").resolve()))
from surge_ne1 import summarize

ne = "Dec 31 21:11:22 device Surge-iOS-NE(Network)[1234] <Notice>: "
assert not summarize("Surge-iOS[1]: UDP send error errno=65")
assert not summarize("Surge-WE[1]: UDP recvfrom failed EHOSTUNREACH")
assert not summarize(ne + "UDP send ok")
assert not summarize(ne + "TCP recvmsg error errno=61")
assert not summarize(ne + "UDP error " + "a"*8200)
assert summarize(ne + "EncoreSurgeNE1 native=1 build=4066") == "SurgeNE1 native=1 build=4066"
assert summarize(ne + "EncoreSurgeNE1 path=1 wifi=1 cell=0 v4=1 v6=0 dns=1") == "SurgeNE1 path=1 wifi=1 cell=0 v4=1 v6=0 dns=1"
assert summarize(ne + "UDP recvmsg_x failed errno=65") == "UDP/WG op=recvmsg_x reported=errno=65"
assert summarize(ne + "WireGuard socket error NSPOSIXErrorDomain Code=50") == "UDP/WG op=socket reported=errno=50"
assert summarize(ne + "WireGuard handshake timed out") == "UDP/WG op=handshake reported=unspecified"
raw = ne + "UDP sendto failed ENETUNREACH 192.0.2.88:51820 token=fake ssid=fixture.example\n"
assert summarize(raw) == "UDP/WG op=sendto reported=ENETUNREACH"
result = subprocess.run([sys.executable, "-B", "diagnostics/surge_ne1.py"],
                        input=raw*70, capture_output=True, text=True, check=True)
assert result.stdout.splitlines() == [summarize(raw)]*64 and not result.stderr
print("PASS only target process, fixed fields, symbolic/numeric UDP errors, no identifiers, 64-event output limit")

from surge_ne2 import summarize as ne2

assert ne2(raw) == summarize(raw)
assert ne2(ne+"EncoreSurgeNE2 build=4066 mask=15") == "SurgeNE2 enabled=send,sendto,sendmsg,sendmsg_x"
assert ne2(ne+"EncoreSurgeNE2 build=4066 mask=0") == "SurgeNE2 enabled=none"
assert not ne2(ne+"EncoreSurgeNE2 build=4066 mask=16")
status = "EncoreSurgeNE2 src=8 path=2 mode=3 af41=1 result=-1 err=32"
assert not ne2("Surge-WE[3]: "+status)
assert not ne2(ne+status+".1")
assert not ne2(ne+status.replace("path=2", "path=4"))
assert not ne2(ne+status.replace("err=32", "err=9999"))
case = ne + status + " token=fake peer=192.0.2.8:51820\n"
assert ne2(case) == "SurgeNE2 src=sendmsg_x path=bound-cell mode=neutral af41=1 result=-1 err=32"
result = subprocess.run([sys.executable, "-B", "diagnostics/surge_ne2.py"],
                        input=case*70, capture_output=True, text=True, check=True)
assert result.stdout.splitlines() == [ne2(case)]*64 and not result.stderr
print("PASS NE2 startup mask, transport modes, EPIPE code, malformed input and privacy limits")

assert ne2(ne+"EncoreSurgeNE3 build=4066 mask=15") == "SurgeNE3 enabled=send,sendto,sendmsg,sendmsg_x"
assert not ne2(ne+"EncoreSurgeNE3 build=4066 mask=16")
for route, label in ((1, "default-cell"), (2, "bound-cell"), (4, "default-wifi"), (5, "bound-wifi")):
    example = f"EncoreSurgeNE3 src=4 path={route} mode=1 af41=1 result=148 err=0"
    assert ne2(ne+example+" token=fake 192.0.2.8") == (
        f"SurgeNE3 src=sendmsg path={label} mode=plain af41=1 result=148 err=0")
    assert not ne2(ne+example.replace(f"path={route}", "path=6"))
    assert not ne2("Surge-WE[11] "+example)
print("PASS NE3 default and bound Wi-Fi/cellular, metadata only and NE2 compatibility")

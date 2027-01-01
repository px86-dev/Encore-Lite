"""Offline allowlist for a separately authorized Surge NE2 or NE3 log stream."""
import re
import sys
from surge_ne1 import PROCESS, summarize as previous

BUILD = re.compile(r"\bEncoreSurgeNE([23]) build=4066 mask=(1[0-5]|[0-9])(?![\w.])")
STATUS = re.compile(r"\bEncoreSurgeNE([23]) src=([1248]) path=([0-5]) mode=([0-4]) "
                    r"af41=(-1|[01]) result=(-1|1|148) err=(0|[1-9][0-9]{0,2})(?![\w.])")
APIS = {1: "send", 2: "sendto", 4: "sendmsg", 8: "sendmsg_x"}
PATHS = ("unknown", "default-cell", "bound-cell", "other-binding", "default-wifi", "bound-wifi")
MODES = ("original", "plain", "single", "neutral", "unsupported")


def summarize(line):
    if len(line) > 8192:
        return None
    who = PROCESS.search(line, 0, 240)
    if not who:
        return None
    body = line[who.end():]
    build = BUILD.search(body)
    if build:
        enabled = [name for bit, name in APIS.items() if int(build[2]) & bit]
        return f"SurgeNE{build[1]} enabled=" + (",".join(enabled) or "none")
    status = STATUS.search(body)
    if status:
        version, src, route, mode, marked, result, error = map(int, status.groups())
        if version == 2 and route > 3:
            return None
        return (f"SurgeNE{version} src={APIS[src]} path={PATHS[route]} mode={MODES[mode]} "
                f"af41={marked} result={result} err={error}")
    if "EncoreSurgeNE2" not in body and "EncoreSurgeNE3" not in body:
        return previous(line)
    return None


if __name__ == "__main__":
    count = 0
    for line in sys.stdin.buffer:
        item = summarize(line.decode("utf8", "replace"))
        if item:
            print(item, flush=True)
            count += 1
            if count == 64:
                break

"""Privacy filter for an authorized Surge-iOS-NE log stream on the Mac.

Reads standard input only. No device discovery or connection, file writes,
traffic inspection or raw text output. A quiet stream cannot prove UDP works.
"""
import re
import sys

PROCESS = re.compile(r"(?<![\w.-])Surge-iOS-NE(?:\([^)\r\n]{1,128}\))?\[\d+(?::[0-9a-fA-Fx]+)?\]")
PATH = re.compile(r"\bEncoreSurgeNE1 path=([0-3]) wifi=([01]) cell=([01]) v4=([01]) v6=([01]) dns=([01])\b")
UDP = re.compile(r"\b(?:udp|wireguard)\b", re.I)
OP = re.compile(r"\b(send(?:to|msg(?:_x)?)?|recv(?:from|msg(?:_x)?)?|receive|bind|setsockopt|connectx?|socket|handshake)\b", re.I)
FAIL = re.compile(r"\b(?:failed|failure|errors?|timed? out|timeout|errno|NSPOSIXErrorDomain|unreachable)\b", re.I)
CODE = re.compile(r"\b(?:errno|NSPOSIXErrorDomain(?:[ :]+Code)?)\s*[= :]\s*([1-9][0-9]{0,2})(?![0-9.])", re.I)
NAME = re.compile(r"\b(EADDRNOTAVAIL|EADDRINUSE|EAFNOSUPPORT|ENETDOWN|ENETUNREACH|EHOSTUNREACH|EACCES|EPERM|EMSGSIZE|ENOBUFS|ENOPROTOOPT|ECONNREFUSED|ETIMEDOUT|EINVAL|EAGAIN|EWOULDBLOCK)\b")


def summarize(line):
    if len(line) > 8192:
        return None
    match = PROCESS.search(line, 0, 240)
    if not match:
        return None
    message = line[match.end():]
    if "EncoreSurgeNE1 native=1 build=4066" in message:
        return "SurgeNE1 native=1 build=4066"
    if "EncoreSurgeNE1 monitor=unavailable" in message:
        return "SurgeNE1 monitor=unavailable"
    path = PATH.search(message)
    if path:
        return "SurgeNE1 path={} wifi={} cell={} v4={} v6={} dns={}".format(*path.groups())
    if not UDP.search(message):
        return None
    name, code, op = NAME.search(message), CODE.search(message), OP.search(message)
    if not (name or code or FAIL.search(message)):
        return None
    operation = op.group(1).lower() if op else "unspecified"
    error = name.group(1) if name else "errno=" + code.group(1) if code else "unspecified"
    return f"UDP/WG op={operation} reported={error}"


if __name__ == "__main__":
    count = 0
    for line in sys.stdin.buffer:
        item = summarize(line.decode("utf8", "replace"))
        if item:
            print(item, flush=True)
            count += 1
            if count == 64:
                break

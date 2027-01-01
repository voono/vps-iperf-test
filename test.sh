#!/usr/bin/env bash
set -u
export LC_ALL=C

die() { echo "$*" >&2; exit 2; }
ask() { read -r -p "$1" "$2" || die "Input closed."; }

if ! command -v iperf3 >/dev/null; then
    command -v apt-get >/dev/null || die "Install iperf3 with your package manager and retry."
    elevate=()
    if (( EUID != 0 )); then
        command -v sudo >/dev/null || die "Ask an administrator to install iperf3 (sudo unavailable)."
        elevate=(sudo)
    fi
    echo "iperf3 missing. Updating package lists and installing iperf3..."
    "${elevate[@]}" apt-get update || die "Package update failed. Check APT sources and permissions."
    "${elevate[@]}" env DEBIAN_FRONTEND=noninteractive apt-get install -y iperf3 ||
        die "iperf3 installation failed. See APT output above."
    command -v iperf3 >/dev/null || die "iperf3 is still missing from PATH."
fi

for dep in timeout python3; do
    command -v "$dep" >/dev/null || die "Missing $dep. Debian/Ubuntu: sudo apt install coreutils python3"
done
echo "=== VPS LINK CHECK  /  TCP + UDP ==="
ask "Server 1 (listen) or 2 (run tests)? " role
[[ $role == 1 || $role == 2 ]] || die "Choose 1 or 2."
ask "TCP and UDP port [5201]: " port
port=${port:-5201}
[[ $port =~ ^[1-9][0-9]{0,4}$ ]] && ((port >= 1024 && port <= 65535)) || die "Use port 1024-65535."

if [[ $role == 1 ]]; then
    echo "Keep this open while server 2 tests. Restrict TCP and UDP $port to your peer."
    echo "Press Ctrl+C when done. Automatic stop after 10 minutes."
    exec timeout -k 3 600 iperf3 -s -p "$port"
fi

ask "Server 1 address (IP or hostname): " host
[[ $host =~ ^[a-zA-Z0-9:][a-zA-Z0-9:._%-]*$ ]] || die "Enter an address without a scheme or port."
ask "Seconds per test [10]: " duration
duration=${duration:-10}
[[ $duration =~ ^[1-9][0-9]?$ ]] && ((duration <= 60)) || die "Use 1-60 seconds."
ask "UDP target in Mbit/s [10]: " rate
rate=${rate:-10}
[[ $rate =~ ^[1-9][0-9]{0,4}$ ]] && ((rate <= 10000)) || die "Use 1-10000 Mbit/s."

exec python3 - "$host" "$port" "$duration" "$rate" <<'PY'
import json
import math
import os
import subprocess
import sys

host, port, duration, target = sys.argv[1:]
color = sys.stdout.isatty() and "NO_COLOR" not in os.environ
levels = ["PASS", "WARN", "FAIL", "UNKNOWN"]


def paint(text, code):
    return f"\033[1;{code}m{text}\033[0m" if color else text


def number(row, field):
    value = row[field]
    if type(value) not in (int, float) or not math.isfinite(value) or value < 0:
        raise ValueError(field)
    return value


def measure(proto, reverse):
    cmd = ["iperf3", "-J", "-c", host, "-p", port, "-t", duration,
           "--connect-timeout", "5000"]
    if reverse:
        cmd.append("-R")
    if proto == "UDP":
        cmd.extend(["-u", "-b", target + "M", "-l", "1200"])
    try:
        proc = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                              timeout=int(duration) + 15)
    except subprocess.TimeoutExpired:
        return 3, "-", "-", "-", "Timeout. Check listener and firewall."
    try:
        data = json.loads(proc.stdout or b"{}")
        if proc.returncode or data.get("error"):
            msg = data.get("error") or proc.stderr.decode(errors="replace") or "iperf3 failed"
            return 3, "-", "-", "-", "".join(c for c in str(msg) if c.isprintable())[:140]
        end = data["end"]
        if proto == "UDP" and "sum" in end and not all(k in end for k in ("sum_sent", "sum_received")):
            return 3, "-", "-", "-", (
                "No separate UDP totals (legacy format, e.g. 3.9). "
                "Check iperf3 --version on both hosts and use a newer supported release.")
        sent, received = end["sum_sent"], end["sum_received"]
        tx = number(sent, "bits_per_second") / 1e6
        rx = number(received, "bits_per_second") / 1e6
        outgoing = number(sent, "bytes")
        incoming = number(received, "bytes")
        if not tx or not outgoing:
            return 3, "-", "-", "-", "No valid sender measurement."
        if not rx or not incoming:
            return 2, f"{tx:.2f}", f"{rx:.2f}", "0%" if not incoming else "-", "No usable delivery at receiver."
        delivery = incoming / outgoing
        problems = []
        if abs(rx / tx - 1) > .05 or abs(delivery - 1) > .05:
            problems.append("TX/RX mismatch >5%")
        if min(number(row, "seconds") for row in (sent, received)) < .9 * int(duration):
            problems.append("short measurement")
        if proto == "UDP":
            lost = number(received, "lost_packets")
            packets = number(received, "packets")
            jitter = number(received, "jitter_ms")
            if not packets or lost > packets:
                raise ValueError("packet counts")
            detail = f"Loss {lost}/{packets} ({100*lost/packets:.2f}%) | jitter {jitter:.3f} ms"
            if lost or incoming != outgoing:
                problems.append("check UDP delivery")
            if rx < .95 * int(target):
                problems.append("below target")
        else:
            detail = "Retr " + str(sent.get("retransmits", "n/a"))
        return (int(bool(problems)), f"{tx:.2f}", f"{rx:.2f}", f"{delivery:.2%}",
                " | ".join([detail] + problems))
    except (KeyError, ValueError, TypeError, AttributeError, OverflowError):
        return 3, "-", "-", "-", "Incomplete endpoint data. Use recent iperf3 on both hosts."


print(f"\n  TCP uncapped  /  UDP {target} Mbps  /  {duration}s per direction")
rows = []
for proto in ("TCP", "UDP"):
    for reverse, path in enumerate(("2 -> 1", "1 -> 2")):
        print(f"  [{len(rows)+1}/4]  {proto}  {path}", flush=True)
        rows.append((proto, path, *measure(proto, reverse)))

line = "-" * 66
print(paint("\n  DELIVERY REPORT   /   Mbps", 36))
print(line)
print("  TYPE   PATH         SENT     RECEIVED     RX/TX BYTES    RESULT")
print(line)
for proto, path, level, tx, rx, ratio, note in rows:
    badge = paint(levels[level], [32, 33, 31, 33][level])
    print(f"  {proto}    {path}  {tx:>10}   {rx:>10}    {ratio:>10}     {badge}")
    print("         " + note)
print(line)
states = [row[2] for row in rows]
if 2 in states:
    verdict = "FAIL  |  Data failed to arrive on at least one path."
elif 3 in states:
    verdict = "UNKNOWN  |  Could not verify all four paths."
elif 1 in states:
    verdict = "WARN  |  Both directions work, but delivery needs review."
else:
    verdict = "PASS  |  Both protocols delivered in both directions within limits."
print(paint(verdict, [32, 33, 31, 33][levels.index(verdict.split()[0])]))
print("Use RECEIVED for speed. UDP is tested at the selected load.")
print("Stop server 1 with Ctrl+C.")
sys.exit(1 if max(states) >= 2 else 3 if any(states) else 0)
PY

#!/usr/bin/env bash
set -u
export LC_ALL=C

die() { echo "$*" >&2; exit 2; }
ask() { read -r -p "$1" "$2" || die "Input closed."; }

for dep in iperf3 timeout awk; do
    command -v "$dep" >/dev/null || die "Missing $dep. Debian/Ubuntu: sudo apt install iperf3 coreutils mawk"
done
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

failed=0
trap 'exit 130' INT
trap 'exit 143' TERM HUP
measure() {
    local protocol=$1 direction=$2 result status
    shift 2
    printf '\n%s | server %s\n' "$protocol" "$direction"
    result=$(timeout -k 3 "$((duration+15))" iperf3 -c "$host" -p "$port" \
        -t "$duration" -i 0 --connect-timeout 5000 "$@" 2>&1)
    status=$?
    if ((status != 0)); then
        echo "$result"
        case $status in
            124|137) echo "TIMEOUT. No valid measurement." ;;
            *) echo "FAILED (exit $status). Check listener, address and firewall." ;;
        esac
        failed=$((failed+1))
        return
    fi
    echo "$result"
    if ! awk '/receiver[[:space:]]*$/ && $5+0 > 0 {ok=1} END {exit !ok}' <<< "$result"; then
        echo "FAILED. No usable receiver data. Loss cannot be determined."
        failed=$((failed+1))
    fi
}

echo "TCP is uncapped. UDP target: $rate Mbit/s. Read receiver rows for delivered rates."
measure TCP "2 -> 1"
measure TCP "1 -> 2" -R
measure UDP "2 -> 1" -u -b "${rate}M"
measure UDP "1 -> 2" -u -b "${rate}M" -R
echo "$((4-failed))/4 measurements completed. Stop server 1 with Ctrl+C."
((failed == 0))

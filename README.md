# VPS iperf test

Run the same Bash script on two Linux hosts you control. TCP can saturate your link and consume metered traffic. Choose a quiet time.

## On both hosts

On Debian and Ubuntu the script automatically runs `apt-get update` and installs iperf3 only if it is missing. It uses sudo when needed and may ask for your password. Bash, curl, coreutils and Python 3 should already be installed.

Download and run as an ordinary user in a fresh directory.

```bash
curl -fsSL https://raw.githubusercontent.com/voono/vps-iperf-test/main/test.sh -o test.sh && bash test.sh
```

1. **Server 1** — Allow inbound TCP and UDP from server 2 only on the chosen port (default 5201), including at your provider firewall. Choose 1 and leave the terminal open. The listener is unauthenticated and binds to all interfaces.
2. **Server 2** — Choose 2, use the same port and enter server 1’s address. Press Enter for 10 seconds per test and a 10 Mbit/s UDP target. TCP and UDP each run first from 2 to 1, then from 1 to 2 using reverse mode. Both protocols require TCP control connectivity.
3. **Server 1** — Press Ctrl+C after the four tests and remove temporary firewall rules. The listener expires after 10 minutes. The script changes no services or firewall settings.

## UDP compatibility

Check `iperf3 --version` on both hosts. Older clients such as 3.9 can report only one UDP aggregate in JSON, even in reverse mode. The script reports **UNKNOWN** when separate endpoint totals are unavailable, even on a working connection. Use a newer supported release on both hosts (verified with 3.18). Automatic installation does not upgrade existing installations.

## Reading results

Server 2 prints a color report (set NO_COLOR to disable). Read **RECEIVED** for each direction in Mbit/s. SENT and RECEIVED come from the two endpoint summaries in iperf3 JSON, including reverse mode. RX/TX BYTES compares total payloads independently of timing. A small gap can reflect buffering or timing. TCP Retr counts retransmissions when available. UDP loss and jitter come from the receiver.

- **PASS** requires four complete positive measurements, rates and byte totals within 5%, both measurement windows at least 90% of the requested duration, UDP delivery at least 95% of target, matching UDP byte totals and no reported UDP loss.
- **WARN** means delivery was observed but a check missed those thresholds. Retry with a longer duration or lower UDP rate.
- **FAIL** flags a zero receiver measurement despite positive transmission. **UNKNOWN** covers connection errors, timeouts and missing evidence. Neither implies a measured loss percentage. Check both firewalls and use recent iperf3 on both hosts (tested with 3.18).

These checks describe this run only. TCP retransmissions and jitter are informational. UDP uses 1200-byte payloads at the chosen load. Increase the target gradually to estimate the highest rate with acceptable loss. Reverse mode tests data flow on a client-initiated session, not a new inbound connection to server 2.

Server 2 exits 0 for PASS, 3 for WARN, 1 for FAIL or UNKNOWN and 2 for input or dependency errors.

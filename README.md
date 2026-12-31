# VPS iperf test

Run the same Bash script on two Linux hosts you control. TCP can saturate your link and consume metered traffic. Choose a quiet time.

## On both hosts

On Debian or Ubuntu, install any missing dependencies. Decline daemon startup if prompted.

```bash
sudo apt update
sudo apt install bash curl coreutils mawk iperf3
```

Download and run as an ordinary user in a fresh directory.

```bash
curl -fsSL https://raw.githubusercontent.com/voono/vps-iperf-test/main/test.sh -o test.sh && bash test.sh
```

1. **Server 1** — Allow inbound TCP and UDP from server 2 only on the chosen port (default 5201), including at your provider firewall. Choose 1 and leave the terminal open. The listener is unauthenticated and binds to all interfaces.
2. **Server 2** — Choose 2, use the same port and enter server 1’s address. Press Enter for 10 seconds per test and a 10 Mbit/s UDP target. TCP and UDP each run first from 2 to 1, then from 1 to 2 using reverse mode. Both protocols require TCP control connectivity.
3. **Server 1** — Press Ctrl+C after the four tests and remove temporary firewall rules. The listener expires after 10 minutes. The script changes no services or firewall settings.

## Reading results

Use the receiver bitrate for delivered throughput. TCP sender Retr counts retransmissions when available. UDP receiver rows show jitter in milliseconds and lost/total datagrams with a percentage. UDP tests measure delivery at your chosen rate. Increase it gradually if needed.

Connection errors, timeouts and missing receiver data are failed measurements. They cannot establish a loss percentage. Check the port, firewall and listener before retrying. Server 2 exits 0 for four completed measurements (even with packet loss), 1 for incomplete tests or 2 for invalid input or missing tools.

# NodeSentry

Lightweight Linux system diagnostics and health-monitoring CLI built with Bash that explores Linux internals, networking, system monitoring and DevOps automation.

## What it does

- CPU, memory and disk monitoring
- Process and systemd service checks
- Network connectivity, DNS and HTTP diagnostics
- TCP port monitoring
- Text and JSON reports
- Health statuses and exit codes
- Automated tests and ShellCheck integration

## How to use

```bash
# Run diagnostics
./scripts/health-check.sh

# JSON output
./scripts/health-check.sh --json

# Check a process
./scripts/health-check.sh --check-process bash

# Check a service
./scripts/health-check.sh --check-service cron.service

# Check a TCP port
./scripts/health-check.sh --check-port 127.0.0.1 8888
```

## Development

```bash
make test
make lint
make check
```

## Tech Stack

Bash · Linux · Python · systemd · GNU Make · ShellCheck


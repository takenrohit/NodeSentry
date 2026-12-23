#!/bin/bash

OUTPUT_FORMAT="text";

if [ "$#" -gt 1 ]; then
	echo "usage: $0 [--json]" >&2
	exit 2
fi

if [ "$#" -eq 1 ]; then
	if [ "$1" = "--json" ]; then
		OUTPUT_FORMAT="json"
	else
		echo "unknown option: $1" >&2
		echo "usage: $0 [--json]" >&2
		exit 2
	fi
fi

EXIT_CODE=0

check_command(){
	command -v "$1" > /dev/null 2>&1
}

is_number(){
	[[ "$1" =~ ^[0-9]+$ ]]
}

REQUIRED_COMMANDS=("awk" "df" "free" "ps" "uptime" "hostname" "uname" "head" "python3")

for cmd in "${REQUIRED_COMMANDS[@]}"; do
	if ! check_command "$cmd"; then
		echo "ERROR: required command '$cmd' not found"
		EXIT_CODE=1
	fi
done

if [ "$EXIT_CODE" -ne 0 ];then
	echo ""
	echo "ERROR: missing dependencies"
	exit "$EXIT_CODE"
fi

OVERALL_STATUS="HEALTHY"

# system info
HOSTNAME=$(hostname)
KERNEL=$(uname -r)
UPTIME=$(uptime -p)

# memory info
MEM_TOTAL=$(awk '/MemTotal/ {print $2}' /proc/meminfo)
MEM_AVAILABLE=$(awk '/MemAvailable/ {print $2}' /proc/meminfo)
MEM_USED=$((MEM_TOTAL-MEM_AVAILABLE))
MEM_PERCENT=$((MEM_USED*100/MEM_TOTAL))

# disk information
DISK_TOTAL=$(df -h / | awk 'NR==2 {print $2}')
DISK_USED=$(df -h / | awk 'NR==2 {print $3}')
DISK_AVAILABLE=$(df -h / | awk 'NR==2 {print $4}')
DISK_PERCENT=$(df / | awk 'NR==2 {gsub("%","",$5); print $5}')

# collect top memory consuming processes
TOP_PROCESSES=$(ps -eo user,pid,pcpu,pmem,args --sort=-%mem | head -n 6)

#NodeSentry - linux Diagnostics

if [ "$OUTPUT_FORMAT" = "text" ]; then

    echo "================================"
    echo "           NodeSentry           "
    echo "================================"

    echo ""
    echo "[1] SYSTEM INFORMATION"
    echo "hostname: $HOSTNAME"
    echo "kernel: $KERNEL"
    echo "uptime: $UPTIME"

    echo ""
    echo "[2] MEMORY STATUS"
    free -h
    echo "memory usage: ${MEM_PERCENT}%"

    echo ""
    echo "[3] DISK STATUS"
    df -h /
    echo "disk usage: ${DISK_PERCENT}%"

    echo ""
    echo "[4] TOP MEMORY CONSUMING PROCESSES"
    echo "$TOP_PROCESSES"

    echo ""
    echo "OVERALL SYSTEM STATUS: $OVERALL_STATUS"

elif [ "$OUTPUT_FORMAT" = "json" ]; then

    HOSTNAME="$HOSTNAME" \
    KERNEL="$KERNEL" \
    UPTIME="$UPTIME" \
    MEM_TOTAL="$MEM_TOTAL" \
    MEM_AVAILABLE="$MEM_AVAILABLE" \
    MEM_PERCENT="$MEM_PERCENT" \
    DISK_TOTAL="$DISK_TOTAL" \
    DISK_USED="$DISK_USED" \
    DISK_AVAILABLE="$DISK_AVAILABLE" \
    DISK_PERCENT="$DISK_PERCENT" \
    OVERALL_STATUS="$OVERALL_STATUS" \
    TOP_PROCESSES="$TOP_PROCESSES" \
    python3 - <<'PY'
import json
import os

report = {
    "system": {
        "hostname": os.environ["HOSTNAME"],
        "kernel": os.environ["KERNEL"],
        "uptime": os.environ["UPTIME"]
    },
    "memory": {
        "total_kb": int(os.environ["MEM_TOTAL"]),
        "available_kb": int(os.environ["MEM_AVAILABLE"]),
        "used_percent": int(os.environ["MEM_PERCENT"])
    },
    "disk": {
        "total": os.environ["DISK_TOTAL"],
        "used": os.environ["DISK_USED"],
        "available": os.environ["DISK_AVAILABLE"],
        "used_percent": int(os.environ["DISK_PERCENT"])
    },
    "processes": [
		{
			"user": parts[0],
			"pid": int(parts[1]),
			"cpu_percent": float(parts[2]),
			"memory_percent": float(parts[3]),
			"command": " ".join(parts[4:])
		}
		for line in os.environ["TOP_PROCESSES"].splitlines()[1:]
		if(parts := line.split(None, 4)) and len(parts) == 5
	],
    "status": os.environ["OVERALL_STATUS"]
}

print(json.dumps(report, indent=4))
PY

fi

exit "$EXIT_CODE"
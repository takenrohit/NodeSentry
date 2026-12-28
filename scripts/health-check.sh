#!/bin/bash

OUTPUT_FORMAT="text"
PROCESS_TO_CHECK=""

while [ "$#" -gt 0 ]; do
    case "$1" in
        --json)
            OUTPUT_FORMAT="json"
            shift
            ;;
        --check-process)
            if [ "$#" -lt 2 ]; then
                echo "ERROR: --check-process requires a process name" >&2
                exit 2
            fi
            PROCESS_TO_CHECK="$2"
            shift 2
            ;;
        *)
            echo "unknown option: $1" >&2
            echo "usage: $0 [--json] [--check-process PROCESS]" >&2
            exit 2
            ;;
    esac
done


EXIT_CODE=0

check_command(){
	command -v "$1" > /dev/null 2>&1
}

is_number(){
	[[ "$1" =~ ^[0-9]+$ ]]
}

get_cpu_stats(){
    awk '/^cpu / {
        idle = $5 + $6 
        total = 0
        for(i=2;i<=NF;i++) total += $i
        print total,idle
    }' /proc/stat
}

get_cpu_usage(){
    read -r TOTAL1 IDLE1 < <(get_cpu_stats)
    sleep 1
    read -r TOTAL2 IDLE2 < <(get_cpu_stats)

    TOTAL_DIFF=$((TOTAL2-TOTAL1))
    IDLE_DIFF=$((IDLE2-IDLE1))
    BUSY_DIFF=$((TOTAL_DIFF-IDLE_DIFF))
    if [ "$TOTAL_DIFF" -gt 0 ]; then
        CPU_USAGE=$((BUSY_DIFF * 100 / TOTAL_DIFF))
    else
        CPU_USAGE=0
    fi
    echo "$CPU_USAGE"
}

check_process(){
    local PROCESS_NAME="$1"
    if [ -z "$PROCESS_NAME" ]; then
        echo "ERROR: process name required" >&2
        return 2
    fi
    
    if pgrep -x "$PROCESS_NAME" > /dev/null 2>&1; then
        echo "RUNNING"
    else
        echo "NOT RUNNING"
    fi
}

check_connectivity(){
    if ping -c 3 -W 2 1.1.1.1 > /dev/null 2>&1; then
        echo "CONNECTED"
    else
        echo "NOT CONNECTED"
    fi
}

check_dns(){
    local DOMAIN="$1"
    if getent hosts "$DOMAIN" > /dev/null 2>&1; then
        echo "RESOLVED"
    else
        echo "NOT RESOLVED"
    fi
}

REQUIRED_COMMANDS=("awk" "df" "free" "ps" "uptime" "hostname" "uname" "head" "python3" "pgrep" "ping" "getent")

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

PROCESS_STATUS="NOT CHECKED"
PROCESS_HEALTH_STATUS="HEALTHY"

if [ -n "$PROCESS_TO_CHECK" ]; then
    PROCESS_STATUS=$(check_process "$PROCESS_TO_CHECK")

    if [ "$PROCESS_STATUS" = "NOT RUNNING" ]; then
        PROCESS_HEALTH_STATUS="CRITICAL"
        EXIT_CODE=1
    fi
fi

#network diagnostics
DNS_DOMAIN="${DNS_DOMAIN:-example.com}"
CONNECTIVITY_STATUS=$(check_connectivity)
DNS_STATUS=$(check_dns "$DNS_DOMAIN")

NETWORK_HEALTH_STATUS="HEALTHY"

if [ "$CONNECTIVITY_STATUS" = "NOT CONNECTED" ] || [ "$DNS_STATUS" = "NOT RESOLVED" ]; then
    NETWORK_HEALTH_STATUS="WARNING"
    EXIT_CODE=1
fi

OVERALL_STATUS="HEALTHY"

# system info
HOSTNAME=$(hostname)

KERNEL=$(uname -r)
UPTIME=$(uptime -p)

# cpu info
CPU_PERCENT=$(get_cpu_usage)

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

# individual component health statuses
MEMORY_STATUS="HEALTHY"
DISK_STATUS="HEALTHY"
CPU_STATUS="HEALTHY"

if [ "$CPU_PERCENT" -ge 80 ]; then
    CPU_STATUS="WARNING"
fi

if [ "$MEM_PERCENT" -ge 80 ]; then
	MEMORY_STATUS="WARNING"
fi

if [ "$DISK_PERCENT" -ge 95 ]; then
	DISK_STATUS="CRITICAL"
elif [ "$DISK_PERCENT" -ge 85 ]; then
	DISK_STATUS="WARNING"
fi

if [ "$CPU_STATUS" = "CRITICAL" ] || [ "$MEMORY_STATUS" = "CRITICAL" ] || [ "$DISK_STATUS" = "CRITICAL" ] || [ "$PROCESS_HEALTH_STATUS" = "CRITICAL" ]; then
    OVERALL_STATUS="CRITICAL"
elif [ "$CPU_STATUS" = "WARNING" ] || [ "$MEMORY_STATUS" = "WARNING" ] || [ "$DISK_STATUS" = "WARNING" ] || [ "$NETWORK_HEALTH_STATUS" = "WARNING" ]; then
    OVERALL_STATUS="WARNING"
else
    OVERALL_STATUS="HEALTHY"
fi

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
    echo "[2] CPU STATUS"
    echo "CPU usage: ${CPU_PERCENT}%"
    echo "CPU status: $CPU_STATUS"

    echo ""
    echo "[3] MEMORY STATUS"
    free -h
    echo "memory usage: ${MEM_PERCENT}%"
	echo "memory status: $MEMORY_STATUS"

    echo ""
    echo "[4] DISK STATUS"
    df -h /
    echo "disk usage: ${DISK_PERCENT}%"
	echo "disk status: $DISK_STATUS"

    echo ""
    echo "[5] TOP MEMORY CONSUMING PROCESSES"
    echo "$TOP_PROCESSES"

    echo ""
    echo "[6] PROCESS CHECK"

    if [ -n "$PROCESS_TO_CHECK" ]; then
        echo "Process: $PROCESS_TO_CHECK"
        echo "Status: $PROCESS_STATUS"
        echo "Health: $PROCESS_HEALTH_STATUS"
    else
        echo "No specific process check requested."
    fi

    echo ""
    echo "[7] NETWORK DIAGNOSTICS"
    echo "Connectivity: $CONNECTIVITY_STATUS"
    echo "DNS domain: $DNS_DOMAIN"
    echo "DNS status: $DNS_STATUS"
    echo "Network health: $NETWORK_HEALTH_STATUS"

    echo ""
    echo "OVERALL SYSTEM STATUS: $OVERALL_STATUS"

elif [ "$OUTPUT_FORMAT" = "json" ]; then

    HOSTNAME="$HOSTNAME" \
    KERNEL="$KERNEL" \
    UPTIME="$UPTIME" \
    MEM_TOTAL="$MEM_TOTAL" \
    MEM_AVAILABLE="$MEM_AVAILABLE" \
    MEM_PERCENT="$MEM_PERCENT" \
    CPU_PERCENT="$CPU_PERCENT" \
    CPU_STATUS="$CPU_STATUS" \
    DISK_TOTAL="$DISK_TOTAL" \
    DISK_USED="$DISK_USED" \
    DISK_AVAILABLE="$DISK_AVAILABLE" \
    DISK_PERCENT="$DISK_PERCENT" \
    OVERALL_STATUS="$OVERALL_STATUS" \
    TOP_PROCESSES="$TOP_PROCESSES" \
    PROCESS_TO_CHECK="$PROCESS_TO_CHECK" \
    PROCESS_STATUS="$PROCESS_STATUS" \
    PROCESS_HEALTH_STATUS="$PROCESS_HEALTH_STATUS" \
	MEMORY_STATUS="$MEMORY_STATUS" \
    CONNECTIVITY_STATUS="$CONNECTIVITY_STATUS" \
    DNS_DOMAIN="$DNS_DOMAIN" \
    DNS_STATUS="$DNS_STATUS" \
    NETWORK_HEALTH_STATUS="$NETWORK_HEALTH_STATUS" \
	DISK_STATUS="$DISK_STATUS" \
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
        "used_percent": int(os.environ["MEM_PERCENT"]),
		"status": os.environ["MEMORY_STATUS"]
    },
    "cpu": {
        "usage_percent": int(os.environ["CPU_PERCENT"]),
        "status": os.environ["CPU_STATUS"]
    },
    "disk": {
        "total": os.environ["DISK_TOTAL"],
        "used": os.environ["DISK_USED"],
        "available": os.environ["DISK_AVAILABLE"],
        "used_percent": int(os.environ["DISK_PERCENT"]),
		"status": os.environ["DISK_STATUS"]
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
    "process_check": {
        "name": os.environ["PROCESS_TO_CHECK"] or None,
        "status": os.environ["PROCESS_STATUS"],
        "health": os.environ["PROCESS_HEALTH_STATUS"]
    },
    "network": {
        "connectivity": os.environ["CONNECTIVITY_STATUS"],
        "dns": {
            "domain": os.environ["DNS_DOMAIN"],
            "status": os.environ["DNS_STATUS"]
        },
        "health": os.environ["NETWORK_HEALTH_STATUS"]
    },
    "status": os.environ["OVERALL_STATUS"]
}

print(json.dumps(report, indent=4))
PY

fi

exit "$EXIT_CODE"
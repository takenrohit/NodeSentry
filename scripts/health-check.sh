#!/bin/bash

OUTPUT_FORMAT="text"
PROCESS_TO_CHECK=""
PORT_HOST=""
PORT_NUMBER=""
SERVICE_TO_CHECK=""

while [ "$#" -gt 0 ]; do
    case "$1" in
        --json)
            OUTPUT_FORMAT="json"
            shift
            ;;

        --check-process)
            if [ "$#" -lt 2 ] || [ -z "$2" ] || [[ "$2" == --* ]]; then
                echo "ERROR: --check-process requires a valid process name" >&2
                echo "usage: $0 [--json] [--check-process PROCESS]" >&2
                exit 2
            fi
            PROCESS_TO_CHECK="$2"
            shift 2
            ;;

        --check-service)
            if [ "$#" -lt 2 ] || [ -z "$2" ] || [[ "$2" == --* ]]; then
                echo "ERROR: --check-service requires a service name" >&2
                echo "usage: $0 [--json] [--check-process PROCESS] [--check-port HOST PORT] [--check-service SERVICE]" >&2
                exit 2
            fi
            SERVICE_TO_CHECK="$2"
            shift 2
            ;;

        --check-port)
            if [ "$#" -lt 3 ] || [ -z "$2" ] || [ -z "$3" ] || [[ "$2" == --* || "$3" == --* ]]; then
                echo "ERROR: --check-port requires a host and port" >&2
                echo "usage: $0 [--json] [--check-process PROCESS] [--check-port HOST PORT]" >&2
                exit 2
            fi

            if ! [[ "$3" =~ ^[0-9]+$ ]] || (( 10#$3 < 1 || 10#$3 > 65535 )); then
                echo "ERROR: invalid TCP port (valid range: 1-65535)" >&2
                exit 2
            fi

            PORT_HOST="$2"
            PORT_NUMBER="$3"
            shift 3
            ;;

        *)
            echo "unknown option: $1" >&2
            echo "usage: $0 [--json] [--check-process PROCESS] [--check-port HOST PORT] [--check-service SERVICE]" >&2
            exit 2
            ;;
    esac
done


EXIT_CODE=0

#load diagnostics functions
SCRIPT_DIR="$(cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib/diagnostics.sh"

REQUIRED_COMMANDS=("awk" "df" "free" "ps" "uptime" "hostname" "uname" "head" "python3" "pgrep" "ping" "getent" "curl" "nc")

if [ -n "$SERVICE_TO_CHECK" ] && ! check_command systemctl; then
    echo "ERROR: systemctl is required for service monitoring" >&2
    exit 1
fi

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

# process diagnostics
PROCESS_STATUS="NOT CHECKED"
PROCESS_HEALTH_STATUS="HEALTHY"

if [ -n "$PROCESS_TO_CHECK" ]; then
    PROCESS_STATUS=$(check_process "$PROCESS_TO_CHECK")

    if [ "$PROCESS_STATUS" = "NOT RUNNING" ]; then
        PROCESS_HEALTH_STATUS="CRITICAL"
        EXIT_CODE=1
    fi
fi

# service diagnostics
SERVICE_STATUS="NOT CHECKED"
SERVICE_HEALTH_STATUS="HEALTHY"

if [ -n "$SERVICE_TO_CHECK" ]; then
    SERVICE_STATUS=$(check_service "$SERVICE_TO_CHECK")

    case "$SERVICE_STATUS" in
        ACTIVE)
            SERVICE_HEALTH_STATUS="HEALTHY"
            ;;
        INACTIVE|UNKNOWN)
            SERVICE_HEALTH_STATUS="WARNING"
            EXIT_CODE=1
            ;;
        FAILED|"NOT FOUND")
            SERVICE_HEALTH_STATUS="CRITICAL"
            EXIT_CODE=1
            ;;
    esac
fi

# network diagnostics
DNS_DOMAIN="${DNS_DOMAIN:-example.com}"
HTTP_URL="${HTTP_URL:-https://www.example.com}"
CONNECTIVITY_STATUS=$(check_connectivity)
DNS_STATUS=$(check_dns "$DNS_DOMAIN")
HTTP_STATUS=$(check_http "$HTTP_URL")

NETWORK_HEALTH_STATUS="HEALTHY"
if [ "$CONNECTIVITY_STATUS" = "NOT CONNECTED" ] || [ "$DNS_STATUS" = "NOT RESOLVED" ] || [ "$HTTP_STATUS" = "UNAVAILABLE" ]; then
    NETWORK_HEALTH_STATUS="WARNING"
    EXIT_CODE=1
fi

# TCP port diagnostics
PORT_STATUS="NOT CHECKED"
PORT_HEALTH_STATUS="HEALTHY"
if [ -n "$PORT_HOST" ]; then
    PORT_STATUS=$(check_port "$PORT_HOST" "$PORT_NUMBER")

    if [ "$PORT_STATUS" != "OPEN" ]; then
        PORT_HEALTH_STATUS="WARNING"
        EXIT_CODE=1
    fi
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

if [ "$CPU_STATUS" = "CRITICAL" ] || [ "$MEMORY_STATUS" = "CRITICAL" ] || [ "$DISK_STATUS" = "CRITICAL" ] || [ "$PROCESS_HEALTH_STATUS" = "CRITICAL" ] || [ "$SERVICE_HEALTH_STATUS" = "CRITICAL" ] ; then
    OVERALL_STATUS="CRITICAL"
elif [ "$CPU_STATUS" = "WARNING" ] || [ "$MEMORY_STATUS" = "WARNING" ] || [ "$DISK_STATUS" = "WARNING" ] || [ "$NETWORK_HEALTH_STATUS" = "WARNING" ] || [ "$PORT_HEALTH_STATUS" = "WARNING" ] || [ "$SERVICE_HEALTH_STATUS" = "WARNING" ] ; then
    OVERALL_STATUS="WARNING"
else
    OVERALL_STATUS="HEALTHY"
fi

# collect top memory consuming processes
TOP_PROCESSES=$(ps -eo user,pid,pcpu,pmem,args --sort=-%mem | head -n 6)

# NodeSentry - linux Diagnostics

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
    echo "HTTP URL: $HTTP_URL"
    echo "HTTP status: $HTTP_STATUS"
    echo "Network health: $NETWORK_HEALTH_STATUS"

    echo ""
    echo "[8] TCP PORT CHECK"

    if [ -n "$PORT_HOST" ]; then
        echo "Host: $PORT_HOST"
        echo "Port: $PORT_NUMBER"
        echo "Port status: $PORT_STATUS"
        echo "Port health: $PORT_HEALTH_STATUS"
    else
        echo "No specific port check requested."
    fi

    echo ""
    echo "[9] SERVICE CHECK"

    if [ -n "$SERVICE_TO_CHECK" ]; then
        echo "Service: $SERVICE_TO_CHECK"
        echo "Status: $SERVICE_STATUS"
        echo "Health: $SERVICE_HEALTH_STATUS"
    else
        echo "No specific service check requested."
    fi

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
    PORT_HOST="$PORT_HOST" \
    PORT_NUMBER="$PORT_NUMBER" \
    PORT_STATUS="$PORT_STATUS" \
    PORT_HEALTH_STATUS="$PORT_HEALTH_STATUS" \
	MEMORY_STATUS="$MEMORY_STATUS" \
    CONNECTIVITY_STATUS="$CONNECTIVITY_STATUS" \
    DNS_DOMAIN="$DNS_DOMAIN" \
    DNS_STATUS="$DNS_STATUS" \
    HTTP_URL="$HTTP_URL" \
    HTTP_STATUS="$HTTP_STATUS" \
    NETWORK_HEALTH_STATUS="$NETWORK_HEALTH_STATUS" \
	DISK_STATUS="$DISK_STATUS" \
    SERVICE_TO_CHECK="$SERVICE_TO_CHECK" \
    SERVICE_STATUS="$SERVICE_STATUS" \
    SERVICE_HEALTH_STATUS="$SERVICE_HEALTH_STATUS" \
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
    "port_check": {
        "host": os.environ["PORT_HOST"] or None,
        "port": int(os.environ["PORT_NUMBER"]) if os.environ["PORT_NUMBER"] else None,
        "status": os.environ["PORT_STATUS"],
        "health": os.environ["PORT_HEALTH_STATUS"]
    },
    "service_check": {
        "name": os.environ["SERVICE_TO_CHECK"] or None,
        "status": os.environ["SERVICE_STATUS"],
        "health": os.environ["SERVICE_HEALTH_STATUS"]
    },
    "network": {
        "connectivity": os.environ["CONNECTIVITY_STATUS"],
        "dns": {
            "domain": os.environ["DNS_DOMAIN"],
            "status": os.environ["DNS_STATUS"]
        },
        "health": os.environ["NETWORK_HEALTH_STATUS"],
        "http": {
            "url": os.environ["HTTP_URL"],
            "status": os.environ["HTTP_STATUS"]
        },
    },
    "status": os.environ["OVERALL_STATUS"]
}

print(json.dumps(report, indent=4))
PY

fi

exit "$EXIT_CODE"
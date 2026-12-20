#!/bin/bash

EXIT_CODE=0

check_command(){
	command -v "$1" > /dev/null 2>&1
}

is_number(){
	[[ "$1" =~ ^[0-9]+$ ]]
}

REQUIRED_COMMANDS=("awk" "df" "free" "ps" "uptime" "hostname" "uname" "head")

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
#NodeSentry - linux Diagnostics

echo "================================"
echo "           NodeSentry           "
echo "================================"

echo ""
echo "[1] SYSTEM INFORMATION"
echo "hostname: $(hostname)"
echo "kernel: $(uname -r)"
echo "uptime: $(uptime -p)"

echo ""
echo "[2] MEMORY STATUS"
free -h

echo ""
echo "[MEMORY HEALTH]"

MEM_TOTAL=$(awk '/MemTotal/ {print $2}' /proc/meminfo)
MEM_AVAILABLE=$(awk '/MemAvailable/ {print $2}' /proc/meminfo)

if ! is_number "$MEM_TOTAL" || [ "$MEM_TOTAL" -eq 0 ] || ! is_number "$MEM_AVAILABLE"; then
	echo "ERROR: invalid memory information"
	exit 1
fi

if [ "$MEM_AVAILABLE" -gt "$MEM_TOTAL" ]; then
        echo "ERROR: inconsistent memory information"
        exit 1
fi



MEM_USED=$((MEM_TOTAL-MEM_AVAILABLE))

MEM_PERCENT=$((MEM_USED*100/MEM_TOTAL))

echo "memory usage: ${MEM_PERCENT}%"

if [ "$MEM_PERCENT" -ge 80 ]; then
    echo "WARNING: high memory usage!"
    if [ "$OVERALL_STATUS" != "CRITICAL" ]; then
	OVERALL_STATUS="WARNING"
    fi
else
    echo "HEALTHY: memory usage is normal."
fi

echo ""
echo "[3] DISK STATUS"
df -h /

echo ""
echo "[DISK HEALTH]"

DISK_PERCENT=$(df / | awk 'NR==2 {gsub("%","",$5); print $5}')

if ! is_number "$DISK_PERCENT"; then
	echo "ERROR: Unable to read valid disk usage."
    	exit 1
fi

if [ "$DISK_PERCENT" -gt 100 ]; then
    	echo "ERROR: Invalid disk usage percentage."
	exit 1
fi

echo "disk usage: ${DISK_PERCENT}%"
if [ "$DISK_PERCENT" -ge 95 ]; then
    	echo "CRITICAL: Disk space almost exhausted!"
    	OVERALL_STATUS="CRITICAL"
elif [ "$DISK_PERCENT" -ge 85 ]; then
    	echo "WARNING: Disk usage is high!"
    	if [ "OVERALL_STATUS" != "CRITICAL" ]; then
		OVERALL_STATUS="WARNING"
    	fi
else
    	echo "HEALTHY: Disk usage is normal."
fi

echo ""
echo "[4] TOP MEMORY CONSUMING PROCESSES"
ps aux --sort=-%mem | head -n 6

echo ""

echo "================================"
echo "      OVERALL SYSTEM STATUS     "
echo "================================"


echo "status: $OVERALL_STATUS"


echo "================================"
echo "      Diagnostics Complete      "
echo "================================"
exit "$EXIT_CODE"

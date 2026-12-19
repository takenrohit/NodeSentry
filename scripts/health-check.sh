#!/bin/bash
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

MEM_USED=$((MEM_TOTAL-MEM_AVAILABLE))

MEM_PERCENT=$((MEM_USED*100/MEM_TOTAL))

echo "memory usage: ${MEM_PERCENT}%"

if [ "$MEM_PERCENT" -ge 80 ]; then
    echo "WARNING: high memory usage!"
else
    echo "HEALTHY: memory usage is normal."
fi

echo ""
echo "[3] DISK STATUS"
df -h /

echo ""
echo "[DISK HEALTH]"

DISK_PERCENT=$(df / | awk 'NR==2 {gsub("%","",$5); print $5}')

echo "disk usage: ${DISK_PERCENT}%"
if [ "$DISK_PERCENT" -ge 95 ]; then
    echo "CRITICAL: Disk space almost exhausted!"
elif [ "$DISK_PERCENT" -ge 85 ]; then
    echo "WARNING: Disk usage is high!"
else
    echo "HEALTHY: Disk usage is normal."
fi

echo ""
echo "[4] TOP MEMORY CONSUMING PROCESSES"
ps aux --sort=-%mem | head -n 6

echo ""
echo "================================"
echo "      Diagnostics Complete      "
echo "================================"

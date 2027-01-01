# shellcheck shell=bash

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

check_service(){
    local SERVICE_NAME="$1"

    if [ -z "$SERVICE_NAME" ]; then
        echo "INVALID"
        return 2
    fi

    local LOAD_STATE
    local ACTIVE_STATE
    LOAD_STATE=$(systemctl show "$SERVICE_NAME" -p LoadState --value 2>/dev/null)
    ACTIVE_STATE=$(systemctl show "$SERVICE_NAME" -p ActiveState --value 2>/dev/null)

    if [ "$LOAD_STATE" != "loaded" ]; then
        echo "NOT FOUND"
    elif [ "$ACTIVE_STATE" = "active" ]; then
        echo "ACTIVE"
    elif [ "$ACTIVE_STATE" = "inactive" ]; then
        echo "INACTIVE"
    elif [ "$ACTIVE_STATE" = "failed" ]; then
        echo "FAILED"
    else
        echo "UNKNOWN"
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

check_http(){
    local URL="$1"

    if curl -fsSL --connect-timeout 3 --max-time 5 "$URL" -o /dev/null 2>/dev/null; then
        echo "AVAILABLE"
    else
        echo "UNAVAILABLE"
    fi
}

check_port(){
    local HOST="$1"
    local PORT="$2"

    if [ -z "$HOST" ] || ! is_number "$PORT" || (( 10#$PORT < 1 || 10#$PORT > 65535)); then
        echo "INVALID"
        return 2
    fi 

    if nc -z -w 3 "$HOST" "$PORT" > /dev/null 2>&1; then
        echo "OPEN"
    else
        echo "NOT OPEN"
    fi
}
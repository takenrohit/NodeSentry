#!/bin/bash

PASS=0
FAIL=0

# locate and load the diagnostic functions
TEST_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
source "$TEST_DIR/../scripts/lib/diagnostics.sh"


# temporary directory for mocked commands
MOCK_BIN="$(mktemp -d)"
trap 'rm -rf "$MOCK_BIN"' EXIT

# mock getent command
cat > "$MOCK_BIN/getent" <<'MOCK'
#!/bin/bash

if [[ "$1" == "hosts" && "$2" == "valid.test" ]]; then
    echo "192.0.2.10 valid.test"
    exit 0
fi

exit 2
MOCK

chmod +x "$MOCK_BIN/getent"
export PATH="$MOCK_BIN:$PATH"

# mock curl command
cat > "$MOCK_BIN/curl" <<'MOCK'
#!/bin/bash

for arg in "$@"; do
    case "$arg" in
        https://available.test)
            exit 0
            ;;
        http://unavailable.test)
            exit 7
            ;;
    esac
done

exit 7
MOCK

chmod +x "$MOCK_BIN/curl"

# mock ping command
cat > "$MOCK_BIN/ping" <<MOCK
#!/bin/bash

if [ -f "$MOCK_BIN/ping-success" ]; then
    exit 0
else
    exit 1
fi
MOCK

chmod +x "$MOCK_BIN/ping"

# Mock nc command
cat > "$MOCK_BIN/nc" <<'MOCK'
#!/bin/bash

case "$5" in
    8888|8443)
        exit 0
        ;;
    *)
        exit 1
        ;;
esac
MOCK

chmod +x "$MOCK_BIN/nc"

# Mock systemctl command
cat > "$MOCK_BIN/systemctl" <<'MOCK'
#!/bin/bash

SERVICE="$2"
PROPERTY="$4"

case "$SERVICE" in
    cron.service)
        LOAD_STATE="loaded"
        ACTIVE_STATE="active"
        ;;
    nodesentry-inactive.service)
        LOAD_STATE="loaded"
        ACTIVE_STATE="inactive"
        ;;
    nodesentry-failed.service)
        LOAD_STATE="loaded"
        ACTIVE_STATE="failed"
        ;;
    nodesentry-missing.service)
        LOAD_STATE="not-found"
        ACTIVE_STATE="inactive"
        ;;
    *)
        exit 1
        ;;
esac

case "$PROPERTY" in
    LoadState)
        echo "$LOAD_STATE"
        ;;
    ActiveState)
        echo "$ACTIVE_STATE"
        ;;
    *)
        exit 1
        ;;
esac
MOCK

chmod +x "$MOCK_BIN/systemctl"

# Simulate an environment without systemctl
mkdir -p "$MOCK_BIN/no-systemctl"
ln -s "$(command -v dirname)" "$MOCK_BIN/no-systemctl/dirname"


#TEST HELPER: expects function to succeed
assert_success(){
	local description="$1"
	shift
	if "$@"; then
		echo "PASS: $description"
		PASS=$((PASS + 1))
	else
		echo "FAIL: $description"
		FAIL=$((FAIL + 1))
	fi
}

#TEST HELPER: expects function to fail
assert_failure(){
	local description="$1"
	shift
	if "$@"; then
		echo "FAIL: $description"
		FAIL=$((FAIL + 1))
	else
		echo "PASS: $description"
		PASS=$((PASS + 1))
	fi
}

assert_output(){
	local description="$1"
	local expected="$2"
	shift 2
	local actual
	actual="$("$@")"
	if [ "$actual" == "$expected" ]; then
		echo "PASS: $description"
		PASS=$((PASS + 1))
	else
		echo "FAIL: $description (expected: $expected, got: $actual)"
		FAIL=$((FAIL + 1))
	fi
}

assert_exitcode(){
	local description="$1"
	local expected="$2"
	shift 2
	"$@" > /dev/null 2>&1
	local actual=$?
	if [ "$actual" -eq "$expected" ]; then
		echo "PASS: $description"
		PASS=$((PASS + 1))
	else
		echo "FAIL: $description (expected exit code: $expected, got: $actual)"
		FAIL=$((FAIL + 1))
	fi
}

assert_exit_code() {
    local description="$1"
    local expected="$2"
    shift 2

    "$@" > /dev/null 2>&1
    local actual=$?

    if [ "$actual" -eq "$expected" ]; then
        echo "PASS: $description"
        PASS=$((PASS + 1))
    else
        echo "FAIL: $description (expected: $expected, got: $actual)"
        FAIL=$((FAIL + 1))
    fi
}

assert_valid_json() {
    local description="$1"
    shift
    local output
    if output=$("$@" 2>/dev/null) && printf '%s\n' "$output" | python3 -c 'import json, sys; json.load(sys.stdin)' 2>/dev/null; then
    	echo "PASS: $description"
        PASS=$((PASS + 1))
    else
        echo "FAIL: $description"
        FAIL=$((FAIL + 1))
    fi
}

assert_json_value() {
    local description="$1"
    local expected="$2"
    local json_path="$3"
    shift 3

    local output actual

    output=$("$@" 2>/dev/null) || true

    actual=$(printf '%s\n' "$output" | python3 -c '
import json, sys

data = json.load(sys.stdin)
value = data

for key in sys.argv[1].split("."):
    value = value[key]

print(value)
' "$json_path" 2>/dev/null)

    if [ "$actual" = "$expected" ]; then
        echo "PASS: $description"
        PASS=$((PASS + 1))
    else
        echo "FAIL: $description (expected: $expected, got: $actual)"
        FAIL=$((FAIL + 1))
    fi
}

echo "===== NodeSentry Function Tests ====="

assert_success "accept integer" is_number "123"
assert_success "accept zero" is_number "0"
assert_failure "reject letters" is_number "abc"
assert_failure "reject empty input" is_number ""
assert_failure "reject decimal" is_number "12.5"
assert_failure "reject negative number" is_number "-10"

echo ""
echo "===== Process Monitoring Tests ====="
assert_output "detect running process" "RUNNING" check_process bash
assert_output "detect missing process" "NOT RUNNING" check_process nodesentryx

echo ""
echo "===== DNS tests ====="
assert_output "resolve valid domain" "RESOLVED" check_dns valid.test
assert_output "reject invalid domain" "NOT RESOLVED" check_dns invalid.test

echo ""
echo "===== HTTP Tests ====="
assert_output "detect available HTTP endpoint" "AVAILABLE" check_http https://available.test
assert_output "detect unavailable HTTP endpoint" "UNAVAILABLE" check_http http://unavailable.test

echo ""
echo "===== Connectivity Tests ====="
touch "$MOCK_BIN/ping-success"
assert_output "detect successful connectivity" "CONNECTED" check_connectivity
rm "$MOCK_BIN/ping-success"
assert_output "detect failed connectivity" "NOT CONNECTED" check_connectivity

echo ""
echo "===== CLI Integration Tests ====="

touch "$MOCK_BIN/ping-success"

run_healthy_report() {
	DNS_DOMAIN="valid.test" \
    HTTP_URL="https://available.test" \
    "$TEST_DIR/../scripts/health-check.sh" "$@"
}
run_open_port_report() {
    DNS_DOMAIN="valid.test" \
    HTTP_URL="https://available.test" \
    "$TEST_DIR/../scripts/health-check.sh" --check-port 127.0.0.1 8888 "$@"
}

run_unavailable_port_report() {
    DNS_DOMAIN="valid.test" \
    HTTP_URL="https://available.test" \
    "$TEST_DIR/../scripts/health-check.sh" --check-port 127.0.0.1 1 "$@"
}

run_active_service_report() {
    DNS_DOMAIN="valid.test" \
    HTTP_URL="https://available.test" \
    "$TEST_DIR/../scripts/health-check.sh" --check-service cron.service "$@"
}

run_inactive_service_report() {
    DNS_DOMAIN="valid.test" \
    HTTP_URL="https://available.test" \
    "$TEST_DIR/../scripts/health-check.sh" --check-service nodesentry-inactive.service "$@"
}

run_failed_service_report() {
    DNS_DOMAIN="valid.test" \
    HTTP_URL="https://available.test" \
    "$TEST_DIR/../scripts/health-check.sh" --check-service nodesentry-failed.service "$@"
}

run_missing_service_report() {
    DNS_DOMAIN="valid.test" \
    HTTP_URL="https://available.test" \
    "$TEST_DIR/../scripts/health-check.sh" --check-service nodesentry-missing.service "$@"
}

run_missing_systemctl_report() {
    PATH="$MOCK_BIN/no-systemctl" \
    "$TEST_DIR/../scripts/health-check.sh" --check-service cron.service
}

assert_exit_code "healthy diagnostics exit with 0" 0 run_healthy_report
assert_valid_json "generate valid JSON report" run_healthy_report --json
assert_exit_code "running process exits with 0" 0 run_healthy_report --check-process bash
assert_exit_code "missing process exits with 1" 1 run_healthy_report --check-process nodesentryx
assert_exit_code "missing process argument exits with 2" 2 run_healthy_report --check-process
assert_exit_code "unknown argument exits with 2" 2 run_healthy_report --unknown

run_dns_failure_report() {
    DNS_DOMAIN="invalid.test" \
    HTTP_URL="https://available.test" \
    "$TEST_DIR/../scripts/health-check.sh" "$@"
}

run_http_failure_report() {
    DNS_DOMAIN="valid.test" \
    HTTP_URL="http://unavailable.test" \
    "$TEST_DIR/../scripts/health-check.sh" "$@"
}

run_critical_with_network_warning_report() {
    DNS_DOMAIN="invalid.test" \
    HTTP_URL="https://available.test" \
    "$TEST_DIR/../scripts/health-check.sh" "$@"
}


echo ""
echo "===== JSON and Health Aggregation Tests ====="

# Healthy report
assert_json_value "overall status is healthy" "HEALTHY" "status" run_healthy_report --json
assert_json_value "DNS status is resolved" "RESOLVED" "network.dns.status" run_healthy_report --json
assert_json_value "HTTP status is available" "AVAILABLE" "network.http.status" run_healthy_report --json

# DNS failure
assert_exit_code "DNS failure exits with 1" 1 run_dns_failure_report
assert_json_value "DNS failure produces warning" "WARNING" "network.health" run_dns_failure_report --json
assert_json_value "DNS failure affects overall status" "WARNING" "status" run_dns_failure_report --json

# HTTP failure
assert_exit_code "HTTP failure exits with 1" 1 run_http_failure_report
assert_json_value "HTTP failure produces warning" "WARNING" "network.health" run_http_failure_report --json
assert_json_value "HTTP failure affects overall status" "WARNING" "status" run_http_failure_report --json

echo ""
echo "===== Health Priority Tests ====="

assert_exit_code "combined failures exit with 1" 1 \
	run_critical_with_network_warning_report --check-process nodesentryx
assert_json_value "network remains WARNING" "WARNING" \
    "network.health" run_critical_with_network_warning_report --json --check-process nodesentryx
assert_json_value "process health is CRITICAL" "CRITICAL" \
    "process_check.health" run_critical_with_network_warning_report --json --check-process nodesentryx
assert_json_value "CRITICAL overrides WARNING" "CRITICAL" \
    "status" run_critical_with_network_warning_report --json --check-process nodesentryx

echo ""
echo "===== CLI Argument Validation Tests ====="

assert_exit_code "reject missing process name" 2 \
    run_healthy_report --check-process
assert_exit_code "reject empty process name" 2 \
    run_healthy_report --check-process ""
assert_exit_code "reject option as process name" 2 \
    run_healthy_report --check-process --json

echo ""
echo "===== TCP Port Tests ====="

assert_output "detect open port" "OPEN" check_port 127.0.0.1 8888
assert_output "detect unavailable port" "NOT OPEN" check_port 127.0.0.1 1
assert_output "detect invalid port" "INVALID" check_port 127.0.0.1 70000

echo ""
echo "===== TCP Port Integration Tests ====="

assert_exit_code "open port exits with 0" 0 run_open_port_report
assert_exit_code "unavailable port exits with 1" 1 run_unavailable_port_report
assert_json_value "open port appears in JSON" "OPEN" \
    "port_check.status" run_open_port_report --json
assert_json_value "open port is healthy" "HEALTHY" \
    "port_check.health" run_open_port_report --json
assert_json_value "unavailable port is detected" "NOT OPEN" \
    "port_check.status" run_unavailable_port_report --json
assert_json_value "unavailable port produces warning" "WARNING" \
    "port_check.health" run_unavailable_port_report --json
assert_json_value "port failure affects overall health" "WARNING" \
    "status" run_unavailable_port_report --json
assert_exit_code "reject out-of-range port" 2 \
    run_healthy_report --check-port 127.0.0.1 70000
    
echo ""
echo "===== Service Monitoring Tests ====="

assert_output "detect active service" "ACTIVE" check_service cron.service
assert_output "detect inactive service" "INACTIVE" check_service nodesentry-inactive.service
assert_output "detect failed service" "FAILED" check_service nodesentry-failed.service
assert_output "detect missing service" "NOT FOUND" check_service nodesentry-missing.service

echo ""
echo "===== Service Integration Tests ====="

# Active service
assert_exit_code "active service exits with 0" 0 run_active_service_report
assert_json_value "active service detected" "ACTIVE" \
    "service_check.status" run_active_service_report --json
assert_json_value "active service is healthy" "HEALTHY" \
    "service_check.health" run_active_service_report --json
assert_json_value "active service keeps overall health" "HEALTHY" \
    "status" run_active_service_report --json

# Inactive service
assert_exit_code "inactive service exits with 1" 1 run_inactive_service_report
assert_json_value "inactive service detected" "INACTIVE" \
    "service_check.status" run_inactive_service_report --json
assert_json_value "inactive service produces warning" "WARNING" \
    "service_check.health" run_inactive_service_report --json
assert_json_value "inactive service affects overall health" "WARNING" \
    "status" run_inactive_service_report --json

# Failed service
assert_exit_code "failed service exits with 1" 1 run_failed_service_report
assert_json_value "failed service detected" "FAILED" \
    "service_check.status" run_failed_service_report --json
assert_json_value "failed service is critical" "CRITICAL" \
    "service_check.health" run_failed_service_report --json
assert_json_value "failed service affects overall health" "CRITICAL" \
    "status" run_failed_service_report --json

# Missing service
assert_exit_code "missing service exits with 1" 1 run_missing_service_report
assert_json_value "missing service detected" "NOT FOUND" \
    "service_check.status" run_missing_service_report --json
assert_json_value "missing service is critical" "CRITICAL" \
    "service_check.health" run_missing_service_report --json
assert_json_value "missing service affects overall health" "CRITICAL" \
    "status" run_missing_service_report --json

echo ""
echo "===== Optional Dependency Tests ====="

assert_exit_code "service monitoring requires systemctl" 1 \
    run_missing_systemctl_report
	
echo ""
echo "===== Test Summary ====="
echo "Passed: $PASS"
echo "Failed: $FAIL"

[ "$FAIL" -eq 0 ]


#!/bin/bash

PASS=0
FAIL=0

is_number() {
	[[ "$1" =~ ^[0-9]+$ ]]
}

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

echo "===== NodeSentry Function Tests ====="

assert_success "accept integer" is_number "123"
assert_success "accept zero" is_number "0"
assert_failure "reject letters" is_number "abc"
assert_failure "reject empty input" is_number ""
assert_failure "reject decimal" is_number "12.5"
assert_failure "reject negative number" is_number "-10"

echo ""
echo "===== Test Summary ====="
echo "Passed: $PASS"
echo "Failed: $FAIL"

[ "$FAIL" -eq 0 ]
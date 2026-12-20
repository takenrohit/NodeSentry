#!/bin/bash

is_number() {
	[[ "$1" =~ ^[0-9]+$ ]]
}

echo "Testing is_number()"

is_number "123"
echo "Test 1 (valid number): $?"

is_number "abc"
echo "Test 2 (letters): $?"

is_number ""
echo "Test 3 (empty input): $?"

is_number "12.5"
echo "Test 4 (decimal): $?"

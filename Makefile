.PHONY: test suntax-check check

test:
	bash tests/test-functions.sh

syntax-check:
	bash -n scripts/health-check.sh
	bash -n scripts/lib/diagnostics.sh
	bash -n tests/test-functions.sh
	
lint:
	shellcheck -x -P SCRIPTDIR scripts/health-check.sh scripts/lib/diagnostics.sh tests/test-functions.sh

check: syntax-check test lint

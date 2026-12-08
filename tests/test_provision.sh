#!/usr/bin/env bash
set -Eeuo pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd -- "$SCRIPT_DIR/.." && pwd)"
TEMP_DIR="$(mktemp -d)"

on_error() {
  local status=$?
  printf 'FAIL: test command failed at line %s (exit %s): %s\n' "$1" "$status" "$2" >&2
  exit 1
}

cleanup() {
  rm -rf -- "$TEMP_DIR"
}

trap 'on_error "$LINENO" "$BASH_COMMAND"' ERR
trap cleanup EXIT

LOG_FORMAT="text"
LOG_FILE=""
VERBOSE=0
DRY_RUN=0
CURRENT_STEP="test"
CHANGED_ITEMS=()
SKIPPED_ITEMS=()
TEMP_FILES=()

# shellcheck source=lib/logging.sh
source "$PROJECT_DIR/lib/logging.sh"
# shellcheck source=lib/utils.sh
source "$PROJECT_DIR/lib/utils.sh"

assert_equal() {
  local expected="$1"
  local actual="$2"
  local message="$3"
  if [[ "$expected" != "$actual" ]]; then
    printf 'FAIL: %s (expected %q, got %q)\n' "$message" "$expected" "$actual" >&2
    exit 1
  fi
}

assert_contains() {
  local value="$1"
  local expected_part="$2"
  local message="$3"
  if [[ "$value" != *"$expected_part"* ]]; then
    printf 'FAIL: %s (missing %q)\n' "$message" "$expected_part" >&2
    exit 1
  fi
}

invalid_env_output=""
invalid_env_status=0
if invalid_env_output="$(bash "$PROJECT_DIR/provision.sh" --env production 2>&1)"; then
  invalid_env_status=0
else
  invalid_env_status=$?
fi
assert_equal "2" "$invalid_env_status" "invalid --env returns exit code 2"
assert_contains "$invalid_env_output" "Invalid --env value" "invalid --env has a clear message"

missing_config_output=""
missing_config_status=0
if missing_config_output="$(bash "$PROJECT_DIR/provision.sh" --env dev --config "$TEMP_DIR/missing.env" 2>&1)"; then
  missing_config_status=0
else
  missing_config_status=$?
fi
assert_equal "2" "$missing_config_status" "missing config returns exit code 2"
assert_contains "$missing_config_output" "Configuration file does not exist" "missing config has a clear message"

test_file="$TEMP_DIR/app.env"
test_content=$'APP_ENV=dev\nAPP_PORT=3000\n'
test_owner="$(id -un)"
test_group="$(id -gn)"
write_if_changed "$test_file" "$test_content" "$test_owner" "$test_group" 0600
first_hash="$(sha256sum -- "$test_file" | awk '{ print $1 }')"
first_changed_count="${#CHANGED_ITEMS[@]}"
write_if_changed "$test_file" "$test_content" "$test_owner" "$test_group" 0600
second_hash="$(sha256sum -- "$test_file" | awk '{ print $1 }')"
second_changed_count="${#CHANGED_ITEMS[@]}"
assert_equal "$first_hash" "$second_hash" "second identical write keeps the file content unchanged"
assert_equal "$first_changed_count" "$second_changed_count" "second identical write makes no changes"
assert_equal "1" "${#SKIPPED_ITEMS[@]}" "second identical write is recorded as skipped"

printf 'PASS: provision argument validation and idempotent config writing.\n'

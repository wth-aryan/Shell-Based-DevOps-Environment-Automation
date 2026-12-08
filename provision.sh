#!/usr/bin/env bash
set -Eeuo pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$SCRIPT_DIR"
LOG_FORMAT="text"
LOG_FILE=""
VERBOSE=0
DRY_RUN=0
CURRENT_STEP="preflight"
TEMP_FILES=()
CHANGED_ITEMS=()
SKIPPED_ITEMS=()
SUMMARY_ENABLED=0
declare -A CONFIG=()

on_error() {
  local status=$?
  local line="$1"
  local command="$2"
  log_error "step=${CURRENT_STEP} failed at line ${line}; command: ${command}; exit code: ${status}. Suggested action: inspect the error, correct the cause, and rerun."
  exit 1
}

cleanup() {
  local temp_file
  local item

  if [[ "$SUMMARY_ENABLED" == "1" ]]; then
    CURRENT_STEP="summary"
    if ((${#CHANGED_ITEMS[@]} > 0)); then
      log_info "State summary: changed (${#CHANGED_ITEMS[@]} item(s))."
      for item in "${CHANGED_ITEMS[@]}"; do
        log_info "changed: $item"
      done
    else
      log_info "State summary: changed: none"
    fi
    if ((${#SKIPPED_ITEMS[@]} > 0)); then
      log_info "State summary: skipped (${#SKIPPED_ITEMS[@]} item(s))."
      for item in "${SKIPPED_ITEMS[@]}"; do
        log_info "skipped: $item"
      done
    else
      log_info "State summary: skipped: none"
    fi
  fi
  for temp_file in "${TEMP_FILES[@]}"; do
    if [[ -f "$temp_file" ]]; then
      rm -f -- "$temp_file"
    fi
  done
}

trap 'on_error "$LINENO" "$BASH_COMMAND"' ERR
trap cleanup EXIT

# shellcheck source=lib/logging.sh
source "$SCRIPT_DIR/lib/logging.sh"
# shellcheck source=lib/validate.sh
source "$SCRIPT_DIR/lib/validate.sh"
# shellcheck source=lib/utils.sh
source "$SCRIPT_DIR/lib/utils.sh"

usage() {
  cat <<'USAGE'
Usage:
  ./provision.sh --env dev|staging [--dry-run] [--verbose] [--config path] [--log-format text|json]
  ./provision.sh --help

Options:
  --env ENV             Required environment: dev or staging
  --dry-run             Report planned changes without modifying the machine
  --verbose             Include debug log messages
  --config PATH         Use a custom environment configuration file
  --log-format FORMAT   Log as text (default) or JSON lines
  --help                Show this help
USAGE
}

fail_input() {
  log_error "$1"
  exit 2
}

ENVIRONMENT=""
CONFIG_PATH=""
while (($# > 0)); do
  case "$1" in
    --help)
      usage
      exit 0
      ;;
    --env)
      (($# >= 2)) || fail_input "Missing value for --env."
      ENVIRONMENT="$2"
      shift 2
      ;;
    --dry-run)
      DRY_RUN=1
      shift
      ;;
    --verbose)
      VERBOSE=1
      shift
      ;;
    --config)
      (($# >= 2)) || fail_input "Missing value for --config."
      CONFIG_PATH="$2"
      shift 2
      ;;
    --log-format)
      (($# >= 2)) || fail_input "Missing value for --log-format."
      LOG_FORMAT="$2"
      shift 2
      ;;
    *)
      fail_input "Unknown argument: $1"
      ;;
  esac
done

if [[ "$LOG_FORMAT" != "text" && "$LOG_FORMAT" != "json" ]]; then
  fail_input "Invalid log format '$LOG_FORMAT'; expected text or json."
fi
if [[ "$ENVIRONMENT" != "dev" && "$ENVIRONMENT" != "staging" ]]; then
  fail_input "Invalid --env value; expected exactly dev or staging."
fi
if [[ -z "$CONFIG_PATH" ]]; then
  CONFIG_PATH="$PROJECT_DIR/config/${ENVIRONMENT}.env"
fi

if [[ ! -f "$CONFIG_PATH" ]]; then
  fail_input "Configuration file does not exist: $CONFIG_PATH"
fi
if [[ ! -r "$CONFIG_PATH" ]]; then
  fail_input "Configuration file is not readable: $CONFIG_PATH"
fi

initialize_logging
load_config "$CONFIG_PATH" "$ENVIRONMENT"
SUMMARY_ENABLED=1

CURRENT_STEP="preflight"
if ! preflight_check; then
  exit 3
fi

log_info "Starting provisioning for environment '$ENVIRONMENT'."
for step_file in "$SCRIPT_DIR"/steps/*.sh; do
  # shellcheck source=steps/10-system-packages.sh
  source "$step_file"
done
log_info "Provisioning completed successfully."

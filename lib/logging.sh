#!/usr/bin/env bash
set -Eeuo pipefail
IFS=$'\n\t'

LOG_FORMAT="${LOG_FORMAT:-text}"
LOG_FILE="${LOG_FILE:-}"
VERBOSE="${VERBOSE:-0}"
CURRENT_STEP="${CURRENT_STEP:-startup}"

json_escape() {
  local value="$1"
  value="${value//\\/\\\\}"
  value="${value//\"/\\\"}"
  value="${value//$'\n'/\\n}"
  value="${value//$'\r'/\\r}"
  value="${value//$'\t'/\\t}"
  printf '%s' "$value"
}

_log() {
  local level="$1"
  local message="$2"
  local timestamp
  local record

  timestamp="$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
  if [[ "$LOG_FORMAT" == "json" ]]; then
    record="{\"timestamp\":\"$(json_escape "$timestamp")\",\"level\":\"$(json_escape "$level")\",\"step\":\"$(json_escape "$CURRENT_STEP")\",\"message\":\"$(json_escape "$message")\"}"
  else
    record="${timestamp} [${level}] [step=${CURRENT_STEP}] ${message}"
  fi

  if [[ "$level" == "WARN" || "$level" == "ERROR" ]]; then
    printf '%s\n' "$record" >&2
  else
    printf '%s\n' "$record"
  fi
  if [[ -n "$LOG_FILE" ]]; then
    printf '%s\n' "$record" >> "$LOG_FILE"
  fi
}

log_info() {
  _log "INFO" "$1"
}

log_warn() {
  _log "WARN" "$1"
}

log_error() {
  _log "ERROR" "$1"
}

log_debug() {
  if [[ "$VERBOSE" == "1" ]]; then
    _log "DEBUG" "$1"
  fi
}

initialize_logging() {
  local timestamp
  local log_directory="/var/log/env-provision"

  if [[ "${DRY_RUN:-0}" == "1" ]]; then
    LOG_FILE=""
    return
  fi

  timestamp="$(date -u '+%Y%m%dT%H%M%SZ')"
  if [[ -d "$log_directory" && -w "$log_directory" ]] || mkdir -p -- "$log_directory" 2>/dev/null; then
    LOG_FILE="${log_directory}/provision-${timestamp}.log"
  else
    log_directory="${PWD}/logs"
    if ! mkdir -p -- "$log_directory"; then
      printf 'Unable to create /var/log/env-provision or local logs directory.\n' >&2
      exit 1
    fi
    LOG_FILE="${log_directory}/provision-${timestamp}.log"
    log_warn "Cannot write to /var/log/env-provision; logging to $LOG_FILE."
  fi
}

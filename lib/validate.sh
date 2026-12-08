#!/usr/bin/env bash
set -Eeuo pipefail
IFS=$'\n\t'

load_config() {
  local config_path="$1"
  local expected_environment="$2"
  local line
  local key
  local value
  local line_number=0
  local -A required_keys=(
    [APP_ENV]=1
    [APP_NAME]=1
    [APP_DIR]=1
    [DEPLOY_USER]=1
    [APP_PORT]=1
  )

  while IFS= read -r line || [[ -n "$line" ]]; do
    line_number=$((line_number + 1))
    line="${line%$'\r'}"
    [[ "$line" =~ ^[[:space:]]*$ ]] && continue
    [[ "$line" =~ ^[[:space:]]*# ]] && continue
    if [[ ! "$line" =~ ^([A-Z_]+)=([A-Za-z0-9_./-]+)$ ]]; then
      fail_input "Invalid configuration syntax at $config_path:$line_number; use KEY=value with safe characters only."
    fi
    key="${BASH_REMATCH[1]}"
    value="${BASH_REMATCH[2]}"
    if [[ -z "${required_keys[$key]+present}" ]]; then
      fail_input "Unsupported configuration key '$key' at $config_path:$line_number."
    fi
    if [[ -n "${CONFIG[$key]+present}" ]]; then
      fail_input "Duplicate configuration key '$key' at $config_path:$line_number."
    fi
    CONFIG["$key"]="$value"
  done < "$config_path"

  for key in "${!required_keys[@]}"; do
    if [[ -z "${CONFIG[$key]+present}" ]]; then
      fail_input "Missing required configuration key '$key' in $config_path."
    fi
  done

  if [[ "${CONFIG[APP_ENV]}" != "$expected_environment" ]]; then
    fail_input "Configuration APP_ENV must match --env ($expected_environment)."
  fi
  if [[ ! "${CONFIG[APP_NAME]}" =~ ^[a-z][a-z0-9-]{1,30}$ ]]; then
    fail_input "APP_NAME must be a lowercase slug of 2-31 characters."
  fi
  if [[ "${CONFIG[APP_DIR]}" != "/opt/${CONFIG[APP_NAME]}" ]]; then
    fail_input "APP_DIR must be exactly /opt/APP_NAME."
  fi
  if [[ ! "${CONFIG[DEPLOY_USER]}" =~ ^[a-z_][a-z0-9_-]{0,30}$ || "${CONFIG[DEPLOY_USER]}" == "root" ]]; then
    fail_input "DEPLOY_USER must be a valid lowercase Linux account name."
  fi
  if [[ ! "${CONFIG[APP_PORT]}" =~ ^[0-9]{1,5}$ ]] || ((10#${CONFIG[APP_PORT]} < 1 || 10#${CONFIG[APP_PORT]} > 65535)); then
    fail_input "APP_PORT must be an integer from 1 through 65535."
  fi
}

preflight_check() {
  local -a failures=()
  local available_kb=""
  local -a os_lines=()

  if ((EUID != 0)); then
    failures+=("Must run as root; invoke with sudo or as root.")
  fi

  if [[ ! -r /etc/os-release ]]; then
    failures+=("Cannot read /etc/os-release; this script requires Ubuntu 22.04 or 24.04.")
  else
    mapfile -t os_lines < /etc/os-release
    if ! printf '%s\n' "${os_lines[@]}" | grep -qx 'ID=ubuntu' ||
      ! printf '%s\n' "${os_lines[@]}" | grep -Eq '^VERSION_ID="?((22|24)\.04)"?$'; then
      failures+=("Unsupported operating system; supported releases are Ubuntu 22.04 and 24.04.")
    fi
  fi

  if ! timeout 5 bash -c 'exec 3<>/dev/tcp/archive.ubuntu.com/80' 2>/dev/null; then
    failures+=("Internet check failed: cannot connect to archive.ubuntu.com on TCP port 80.")
  fi

  if available_kb="$(df -Pk / 2>/dev/null | awk 'NR == 2 { print $4 }')" &&
    [[ "$available_kb" =~ ^[0-9]+$ ]]; then
    if ((available_kb < 5242880)); then
      failures+=("At least 5 GB of free disk space is required; found $((available_kb / 1024)) MB.")
    fi
  else
    failures+=("Unable to determine free disk space for /.")
  fi

  if ((${#failures[@]} > 0)); then
    log_error "Pre-flight checks failed:"
    printf ' - %s\n' "${failures[@]}" >&2
    return 1
  fi

  log_info "Pre-flight checks passed."
}

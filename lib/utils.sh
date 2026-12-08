#!/usr/bin/env bash
set -Eeuo pipefail
IFS=$'\n\t'

STEP_CHANGED_COUNT=0

begin_step() {
  # shellcheck disable=SC2034 # Updates the logger's shared step context.
  CURRENT_STEP="$1"
  STEP_CHANGED_COUNT="${#CHANGED_ITEMS[@]}"
  log_info "Checking system state."
}

end_step() {
  if ((${#CHANGED_ITEMS[@]} == STEP_CHANGED_COUNT)); then
    log_info "already configured, skipping"
  fi
}

record_changed() {
  CHANGED_ITEMS+=("$1")
}

record_skipped() {
  SKIPPED_ITEMS+=("$1")
  log_debug "$1 already configured."
}

ensure_packages() {
  local package
  local -a missing=()

  for package in "$@"; do
    if dpkg-query -W -f='${Status}\n' "$package" 2>/dev/null | grep -qx 'install ok installed'; then
      record_skipped "package:$package"
    else
      missing+=("$package")
    fi
  done

  if ((${#missing[@]} == 0)); then
    return
  fi

  for package in "${missing[@]}"; do
    if [[ "$DRY_RUN" == "1" ]]; then
      log_info "DRY-RUN: would install package '$package'."
    fi
    record_changed "package:$package"
  done

  if [[ "$DRY_RUN" == "1" ]]; then
    return
  fi

  log_info "Updating apt package indexes for missing packages."
  apt-get update
  DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends "${missing[@]}"
}

ensure_group() {
  local group="$1"
  if getent group "$group" >/dev/null; then
    record_skipped "group:$group"
  elif [[ "$DRY_RUN" == "1" ]]; then
    log_info "DRY-RUN: would create group '$group'."
    record_changed "group:$group"
  else
    groupadd --system "$group"
    record_changed "group:$group"
  fi
}

ensure_user() {
  local username="$1"
  if id "$username" >/dev/null 2>&1; then
    record_skipped "user:$username"
  elif [[ "$DRY_RUN" == "1" ]]; then
    log_info "DRY-RUN: would create deploy user '$username'."
    record_changed "user:$username"
  else
    useradd --create-home --user-group --shell /bin/bash "$username"
    record_changed "user:$username"
  fi
}

ensure_user_in_group() {
  local username="$1"
  local group="$2"
  if id -nG "$username" | tr ' ' '\n' | grep -qxF "$group"; then
    record_skipped "membership:$username:$group"
  elif [[ "$DRY_RUN" == "1" ]]; then
    log_info "DRY-RUN: would add '$username' to group '$group'."
    record_changed "membership:$username:$group"
  else
    usermod -aG "$group" "$username"
    record_changed "membership:$username:$group"
  fi
}

ensure_dir() {
  local directory="$1"
  local owner="$2"
  local group="$3"
  local mode="$4"
  local current_owner=""
  local current_group=""
  local current_mode=""
  local expected_mode="${mode#0}"
  local needs_change=0

  if [[ -d "$directory" ]]; then
    current_owner="$(stat -c '%U' -- "$directory")"
    current_group="$(stat -c '%G' -- "$directory")"
    current_mode="$(stat -c '%a' -- "$directory")"
    if [[ "$current_owner" == "$owner" && "$current_group" == "$group" && "$current_mode" == "$expected_mode" ]]; then
      record_skipped "directory:$directory"
      return
    fi
    needs_change=1
  else
    needs_change=1
  fi

  if [[ "$DRY_RUN" == "1" ]]; then
    log_info "DRY-RUN: would ensure directory '$directory' with owner $owner:$group and mode $mode."
  elif [[ -d "$directory" ]]; then
    chown "$owner:$group" -- "$directory"
    chmod "$mode" -- "$directory"
  else
    install -d -o "$owner" -g "$group" -m "$mode" -- "$directory"
  fi

  if ((needs_change == 1)); then
    record_changed "directory:$directory"
  fi
}

ensure_service_enabled() {
  local service="$1"
  if [[ "$DRY_RUN" == "1" ]]; then
    if systemctl is-enabled --quiet "$service" && systemctl is-active --quiet "$service"; then
      record_skipped "service:$service"
    else
      log_info "DRY-RUN: would enable and start service '$service'."
      record_changed "service:$service"
    fi
  elif systemctl is-enabled --quiet "$service" && systemctl is-active --quiet "$service"; then
    record_skipped "service:$service"
  else
    systemctl enable --now "$service"
    record_changed "service:$service"
  fi
}

write_if_changed() {
  local target="$1"
  local content="$2"
  local owner="$3"
  local group="$4"
  local mode="$5"
  local parent
  local existing_hash=""
  local desired_hash=""
  local expected_mode="${mode#0}"
  local temp_file

  parent="$(dirname -- "$target")"
  if [[ -f "$target" ]]; then
    existing_hash="$(sha256sum -- "$target" | awk '{ print $1 }')"
    desired_hash="$(printf '%s' "$content" | sha256sum | awk '{ print $1 }')"
    if [[ "$existing_hash" == "$desired_hash" ]] &&
      [[ "$(stat -c '%U:%G:%a' -- "$target")" == "$owner:$group:$expected_mode" ]]; then
      record_skipped "file:$target"
      return
    fi
  fi

  if [[ "$DRY_RUN" == "1" ]]; then
    log_info "DRY-RUN: would write configuration file '$target'."
    record_changed "file:$target"
    return
  fi

  temp_file="$(mktemp "${parent}/.provision.XXXXXXXX")"
  TEMP_FILES+=("$temp_file")
  printf '%s' "$content" > "$temp_file"
  chown "$owner:$group" -- "$temp_file"
  chmod "$mode" -- "$temp_file"
  mv -f -- "$temp_file" "$target"
  record_changed "file:$target"
}

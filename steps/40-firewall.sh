#!/usr/bin/env bash
set -Eeuo pipefail
IFS=$'\n\t'

begin_step "40-firewall"
ensure_packages ufw

if [[ "$DRY_RUN" == "1" ]] && ! command -v ufw >/dev/null 2>&1; then
  log_info "DRY-RUN: would allow SSH on TCP port 22 through UFW."
  record_changed "firewall:22/tcp"
  if [[ "$ENVIRONMENT" == "staging" ]]; then
    log_info "DRY-RUN: would allow TCP ports 80 and 443 through UFW."
    record_changed "firewall:web-ports"
  fi
  log_info "DRY-RUN: would enable UFW after ensuring access rules."
  record_changed "firewall:enabled"
else
  if ufw status | grep -Eq '^(OpenSSH|22/tcp)[[:space:]]+ALLOW'; then
    record_skipped "firewall:22/tcp"
  elif [[ "$DRY_RUN" == "1" ]]; then
    log_info "DRY-RUN: would allow SSH on TCP port 22 through UFW."
    record_changed "firewall:22/tcp"
  else
    ufw allow 22/tcp
    record_changed "firewall:22/tcp"
  fi

  if [[ "$ENVIRONMENT" == "staging" ]]; then
    for port in 80 443; do
      if ufw status | grep -Eq "^${port}/tcp[[:space:]]+ALLOW"; then
        record_skipped "firewall:${port}/tcp"
      elif [[ "$DRY_RUN" == "1" ]]; then
        log_info "DRY-RUN: would allow TCP port $port through UFW."
        record_changed "firewall:${port}/tcp"
      else
        ufw allow "${port}/tcp"
        record_changed "firewall:${port}/tcp"
      fi
    done
  fi

  if ufw status | grep -q '^Status: active'; then
    record_skipped "firewall:enabled"
  elif [[ "$DRY_RUN" == "1" ]]; then
    log_info "DRY-RUN: would enable UFW."
    record_changed "firewall:enabled"
  else
    ufw --force enable
    record_changed "firewall:enabled"
  fi
fi
end_step

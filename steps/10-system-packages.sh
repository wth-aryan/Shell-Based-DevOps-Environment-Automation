#!/usr/bin/env bash
set -Eeuo pipefail
IFS=$'\n\t'

begin_step "10-system-packages"
ensure_packages git curl jq build-essential htop unzip
end_step

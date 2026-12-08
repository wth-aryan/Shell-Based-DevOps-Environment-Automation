#!/usr/bin/env bash
set -Eeuo pipefail
IFS=$'\n\t'

begin_step "30-docker"
ensure_packages docker.io
ensure_group docker
ensure_user_in_group "${CONFIG[DEPLOY_USER]}" docker
ensure_service_enabled docker
end_step

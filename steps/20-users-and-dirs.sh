#!/usr/bin/env bash
set -Eeuo pipefail
IFS=$'\n\t'

begin_step "20-users-and-dirs"
ensure_user "${CONFIG[DEPLOY_USER]}"
ensure_group "${CONFIG[DEPLOY_USER]}"
ensure_dir "${CONFIG[APP_DIR]}" root "${CONFIG[DEPLOY_USER]}" 0750
ensure_dir "${CONFIG[APP_DIR]}/logs" "${CONFIG[DEPLOY_USER]}" "${CONFIG[DEPLOY_USER]}" 0750
end_step

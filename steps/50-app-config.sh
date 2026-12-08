#!/usr/bin/env bash
set -Eeuo pipefail
IFS=$'\n\t'

begin_step "50-app-config"
app_config_content="APP_ENV=${CONFIG[APP_ENV]}
APP_NAME=${CONFIG[APP_NAME]}
APP_DIR=${CONFIG[APP_DIR]}
APP_PORT=${CONFIG[APP_PORT]}
"
write_if_changed "${CONFIG[APP_DIR]}/app.env" "$app_config_content" root "${CONFIG[DEPLOY_USER]}" 0640
end_step

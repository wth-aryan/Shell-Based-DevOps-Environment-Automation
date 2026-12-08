# shell-devops-env-automation

A small Bash provisioner for Ubuntu 22.04 and 24.04. It installs common developer tools and Docker, creates a deploy account and application directories, configures UFW, and writes environment-specific application settings.

## Architecture

`provision.sh` validates arguments and configuration, runs aggregate pre-flight checks, and executes the numbered scripts in `steps/` in order. Shared logging, validation, and idempotency helpers live in `lib/`. The `config/` files are data, not shell scripts: the loader accepts only the five documented keys and safe values, and never evaluates configuration content.

- `10-system-packages.sh`: git, curl, jq, build-essential, htop, and unzip
- `20-users-and-dirs.sh`: deploy user and `/opt/<app>` directories
- `30-docker.sh`: Ubuntu's `docker.io` package, Docker service, and Docker group membership
- `40-firewall.sh`: allow OpenSSH; staging additionally allows TCP 80 and 443
- `50-app-config.sh`: creates `/opt/<app>/app.env`

The script requires root privileges, Ubuntu 22.04 or 24.04, a reachable Ubuntu package host, and at least 5 GB free on `/`. It stops on the first step failure. UFW rules are additive; existing rules are not removed. Docker group membership takes effect for new login sessions.

## Usage

```bash
sudo ./provision.sh --env dev
sudo ./provision.sh --env staging --verbose
sudo ./provision.sh --env dev --dry-run
sudo ./provision.sh --env staging --config ./config/staging.env --log-format json
./provision.sh --help
```

Each configuration requires `APP_ENV`, `APP_NAME`, `APP_DIR`, `DEPLOY_USER`, and `APP_PORT`. Values are restricted to safe characters; `APP_DIR` must be `/opt/<APP_NAME>`. The environment must match `--env`.

Text logs are timestamped UTC and written to stdout (warnings/errors to stderr), as well as `/var/log/env-provision/provision-<timestamp>.log`. If `/var/log/env-provision` cannot be used, the log is written under `./logs`. JSON mode emits one JSON object per line. Debug messages require `--verbose`.

Exit codes:

- `0`: success
- `1`: provisioning step failure; includes the step, failing command, exit code, and a suggested action
- `2`: invalid arguments or configuration
- `3`: one or more pre-flight checks failed

At exit, a state summary lists changed and skipped items. Dry-run reads the current state and reports planned changes; it does not create a log file or modify the machine.

## Idempotency

Each operation inspects installed package status, user/group membership, directory ownership/mode, service status, firewall rules, and file content before changing anything. Generated configuration uses SHA-256 comparison and an atomic replacement only when content or permissions differ. A repeat run with the same environment and config therefore has no desired-state changes and logs `already configured, skipping` for each step. The focused tests verify that writing the same configuration twice leaves its checksum unchanged and records the second write as skipped.

## Tests and lint

```bash
bash tests/test_provision.sh
shellcheck --external-sources provision.sh lib/*.sh steps/*.sh tests/*.sh
```

The test script checks invalid environment input, missing configuration, and idempotent configuration output. It does not run system-changing steps. Full provisioning should be tested on a disposable Ubuntu VM or a systemd-enabled container.

## Disposable Ubuntu validation

On a fresh Ubuntu 22.04/24.04 VM, copy this project to the machine, then run:

```bash
cd shell-devops-env-automation
chmod +x provision.sh tests/test_provision.sh
sudo apt-get update
sudo apt-get install -y shellcheck
bash tests/test_provision.sh
shellcheck --external-sources provision.sh lib/*.sh steps/*.sh tests/*.sh
sudo ./provision.sh --env dev --dry-run --verbose
sudo ./provision.sh --env dev
sudo ./provision.sh --env dev
```

On the second real run, inspect the output for `already configured, skipping` and a state summary with no changed items. Prove a clean input failure with:

```bash
set +e
sudo ./provision.sh --env production
status=$?
set -e
printf 'exit code: %s\n' "$status"
```

The command reports `Invalid --env value` and exits with code `2`. A missing config also exits with code `2`:

```bash
set +e
sudo ./provision.sh --env dev --config /tmp/no-such-env-file
status=$?
set -e
printf 'exit code: %s\n' "$status"
```

### Docker-based validation

A plain `docker run -it ubuntu:24.04` container does not run systemd, so it cannot validate the Docker service or UFW enablement. For an isolated, systemd-enabled test, start a disposable privileged container:

```bash
docker run --privileged --cgroupns=host -d --name shell-devops-env-test ubuntu:24.04 /sbin/init
docker cp shell-devops-env-automation shell-devops-env-test:/opt/
docker exec -it shell-devops-env-test bash -lc 'apt-get update && apt-get install -y shellcheck && cd /opt/shell-devops-env-automation && chmod +x provision.sh tests/test_provision.sh && bash tests/test_provision.sh && shellcheck --external-sources provision.sh lib/*.sh steps/*.sh tests/*.sh'
docker exec -it shell-devops-env-test bash -lc 'cd /opt/shell-devops-env-automation && ./provision.sh --env dev --dry-run --verbose'
docker exec -it shell-devops-env-test bash -lc 'cd /opt/shell-devops-env-automation && ./provision.sh --env dev'
docker exec -it shell-devops-env-test bash -lc 'cd /opt/shell-devops-env-automation && ./provision.sh --env dev'
docker exec -it shell-devops-env-test bash -lc 'cd /opt/shell-devops-env-automation && ./provision.sh --env production; printf "exit code: %s\n" "$?"'
docker rm -f shell-devops-env-test
```

For a real machine, prefer a disposable VM: enabling a firewall and installing/enabling Docker are host-level changes.

Sample text log:

```text
2025-09-01T10:15:30Z [INFO] [step=preflight] Pre-flight checks passed.
2025-09-01T10:15:30Z [INFO] [step=10-system-packages] Checking system state.
2025-09-01T10:15:30Z [INFO] [step=10-system-packages] already configured, skipping
```

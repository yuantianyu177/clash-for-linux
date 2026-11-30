#!/usr/bin/env bash
set -euo pipefail

repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=../core/common.sh
source "$repo_dir/scripts/core/common.sh"
# shellcheck source=../core/settings.sh
source "$repo_dir/scripts/core/settings.sh"

test_dir="$(mktemp -d)"
trap 'rm -rf "$test_dir"' EXIT
export PATH=/usr/bin:/bin
project="$test_dir/project"
test_home="$test_dir/home"
user_config="$test_dir/user config"
site_config="$test_dir/site"
user_home_dir() { printf '%s\n' "$test_home"; }
init_project_context "$project"
detect_install_scope user
mkdir -p "$PROJECT_DIR/scripts" "$RUNTIME_DIR" "$site_config/clash-for-linux"
cp -R "$repo_dir/scripts/core" "$repo_dir/scripts/init" "$PROJECT_DIR/scripts/"
printf 'CLASH_DNS_PORT=1153\n' > "$site_config/clash-for-linux/config.conf"
cat > "$PROJECT_DIR/.env" <<'EOF'
MIXED_PORT=17890
EXTERNAL_CONTROLLER=127.0.0.1:19090
CLASH_CONTROLLER_SECRET=private-value

status_is_running() { test -e "$FIXTURE_DIRECTORY/running"; }
resolve_runtime_kernel() { :; }
generate_config() {
  printf 'validate:%s:%s\n' "$MIXED_PORT" "$CLASH_DNS_PORT" >> "$FIXTURE_DIRECTORY/events"
  [ ! -e "$FIXTURE_DIRECTORY/bad-candidate" ] || return 1
  printf 'mixed-port: %s\n' "$MIXED_PORT" > "$2"
}
service_restart() {
  printf 'restart\n' >> "$FIXTURE_DIRECTORY/events"
  [ ! -e "$FIXTURE_DIRECTORY/bad-start" ]
}
service_start() {
  printf 'start\n' >> "$FIXTURE_DIRECTORY/events"
  touch "$FIXTURE_DIRECTORY/running"
}
service_stop() {
  printf 'stop\n' >> "$FIXTURE_DIRECTORY/events"
  rm -f "$FIXTURE_DIRECTORY/running"
}
wait_runtime_controller_ready() { :; }
system_proxy_enable() { :; }
system_proxy_disable() { :; }
EOF

XDG_CONFIG_HOME="$user_config" XDG_CONFIG_DIRS="$site_config" load_project_settings user create
config_file="$user_config/clash-for-linux/config.conf"
grep -Fxq 'MIXED_PORT=17890' "$config_file"
grep -Fxq 'EXTERNAL_CONTROLLER=127.0.0.1:19090' "$config_file"
! grep -Fq 'private-value' "$config_file"
[ "$CLASH_DNS_PORT" = 1153 ]
install_clashctl_entry

clash="$(clash_entry_target)"
cli=(env -i "HOME=$test_home" "XDG_CONFIG_HOME=$user_config" "XDG_CONFIG_DIRS=$site_config"
  PATH=/usr/bin:/bin "FIXTURE_DIRECTORY=$test_dir" "$clash")
[ "$("${cli[@]}" config path)" = "$config_file" ]
[ "$(XDG_CONFIG_HOME=relative project_settings_file)" = "$test_home/.config/clash-for-linux/config.conf" ]

printf 'mixed-port: 17890\n' > "$RUNTIME_DIR/config.yaml"
write_runtime_value RUNTIME_CONFIG_KERNEL mihomo
touch "$test_dir/running"
printf '\nMIXED_PORT=17891\n' >> "$config_file"
"${cli[@]}" restart >/dev/null
printf 'validate:17891:1153\nrestart\n' | cmp - "$test_dir/events"
grep -Fxq 'mixed-port: 17891' "$RUNTIME_DIR/config.yaml"

: > "$test_dir/events"
cp "$config_file" "$test_dir/valid.conf"
printf '\nMIXED_PORT=invalid\n' >> "$config_file"
if "${cli[@]}" restart >"$test_dir/output" 2>&1; then
  echo 'not ok - invalid settings should prevent a restart' >&2
  exit 1
fi
grep -Fq 'MIXED_PORT 不合法' "$test_dir/output"
[ ! -s "$test_dir/events" ]
[ -e "$test_dir/running" ]

cp "$test_dir/valid.conf" "$config_file"
printf '\nMIXED_PORT=17892\n' >> "$config_file"
touch "$test_dir/bad-candidate"
if "${cli[@]}" restart >"$test_dir/output" 2>&1; then
  echo 'not ok - rejected runtime config should prevent restart' >&2
  exit 1
fi
printf 'validate:17892:1153\n' | cmp - "$test_dir/events"
grep -Fxq 'mixed-port: 17891' "$RUNTIME_DIR/config.yaml"
rm -f "$test_dir/bad-candidate"

: > "$test_dir/events"
touch "$test_dir/bad-start"
if "${cli[@]}" restart >"$test_dir/output" 2>&1; then
  echo 'not ok - failed startup should report a failed restart' >&2
  exit 1
fi
grep -Fq '已恢复上一份运行配置' "$test_dir/output"
printf 'validate:17892:1153\nrestart\nstop\nstart\n' | cmp - "$test_dir/events"
grep -Fxq 'mixed-port: 17891' "$RUNTIME_DIR/config.yaml"
grep -Fxq 'mixed-port: 17891' "$RUNTIME_DIR/config.last.yaml"
rm -f "$test_dir/bad-start"

"${cli[@]}" off >/dev/null
: > "$test_dir/events"
"${cli[@]}" on >/dev/null
printf 'validate:17892:1153\nstart\n' | cmp - "$test_dir/events"
grep -Fxq 'mixed-port: 17892' "$RUNTIME_DIR/config.yaml"

echo 'ok - XDG configuration, validated restart, rollback, and off/on apply saved settings'

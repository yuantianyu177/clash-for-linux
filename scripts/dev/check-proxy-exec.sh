#!/usr/bin/env bash
set -euo pipefail

repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=../core/common.sh
source "$repo_dir/scripts/core/common.sh"

export PATH=/usr/bin:/bin
test_dir="$(mktemp -d)"
worker_pid=""
cleanup() {
  if [ -n "$worker_pid" ]; then
    kill "$worker_pid" 2>/dev/null || true
    wait "$worker_pid" 2>/dev/null || true
  fi
  rm -rf "$test_dir"
}
trap cleanup EXIT
init_project_context "$test_dir/project"
command_install_dir() { printf '%s\n' "$test_dir/bin"; }
clash_library_dir() { printf '%s\n' "$test_dir/lib"; }
detect_install_scope user
mkdir -p "$PROJECT_DIR/scripts" "$BIN_DIR"
cp -R "$repo_dir/scripts/core" "$repo_dir/scripts/init" "$PROJECT_DIR/scripts/"
write_runtime_value RUNTIME_BACKEND script
install_clashctl_entry

clash="$test_dir/bin/clash"
"$clash" exec --help | grep -F 'clash exec' >/dev/null

if output="$("$clash" exec true 2>&1)" || [[ "$output" != *'clash on'* ]]; then
  printf 'not ok - stopped proxy should tell the user to run clash on\n%s\n' "$output" >&2
  exit 1
fi

sleep 30 &
worker_pid=$!
printf '%s\n' "$worker_pid" > "$RUNTIME_DIR/mihomo.pid"
printf '%s\n' 'mixed-port: 17891' 'external-controller: 127.0.0.1:19090' > "$RUNTIME_DIR/config.yaml"
cat > "$PROJECT_DIR/.env" <<'EOF'
CLASH_CONTROLLER_SECRET=fixture-secret
service_restart() {
  printf '%s\n' 'authentication:' '  - fixture:p@ss:word' >> "$(runtime_config_file)"
}
EOF
cat > "$BIN_DIR/yq" <<'EOF'
#!/usr/bin/env bash
if [ "$2" = "-r" ]; then shift; fi
case "$2" in
  *authentication*) sed -n 's/^  - //p' "$3"; exit 0 ;;
  *skip-auth-prefixes*) echo 0; exit 0 ;;
  *mixed-port*) key=mixed-port ;;
  *external-controller*) key=external-controller ;;
  *secret*) key=secret ;;
  *) exit 1 ;;
esac
awk -v key="$key:" '$1 == key { print $2 }' "$3"
EOF
chmod +x "$BIN_DIR/yq"
cat > "$test_dir/bin/curl" <<'EOF'
#!/usr/bin/env bash
[ "${!#}" = 'http://127.0.0.1:19090/version' ]
EOF
chmod +x "$test_dir/bin/curl"
export SYSTEM_PROXY_ENV_FILE="$test_dir/system-environment"
printf '%s\n' '# >>> clash-for-linux system proxy >>>' 'http_proxy=http://127.0.0.1:17891' \
  '# <<< clash-for-linux system proxy <<<' > "$SYSTEM_PROXY_ENV_FILE"
output="$(PATH="$test_dir/bin:$PATH" CLASH_PROXY_HOST=127.0.0.1 "$clash" on)"
[[ "$output" == *'正在重启内核以启用代理端口认证'* && "$output" == *'clash exec'* ]]
[ ! -s "$SYSTEM_PROXY_ENV_FILE" ]
shell_proxy_persist_enabled
"$clash" proxy credentials | grep -F '密码：p@ss:word' >/dev/null

export http_proxy=http://original.invalid
output="$(env -u CLASH_CONTROLLER_SECRET CLASH_PROXY_HOST=::1 NO_PROXY_DEFAULT=localhost "$clash" exec -- bash -ec '
  [ "$http_proxy" = "$https_proxy" ]
  [ "$http_proxy" = "$HTTP_PROXY" ]
  [ "$http_proxy" = "$HTTPS_PROXY" ]
  [ "$all_proxy" = "$ALL_PROXY" ]
  [ "$no_proxy" = "$NO_PROXY" ]
  [ -z "${CLASH_CONTROLLER_SECRET+x}" ]
  printf "%s\n" "$http_proxy" "$all_proxy" "$no_proxy" "$1"
' bash 'argument with spaces')"
expected="$(printf '%s\n' 'http://fixture:p%40ss%3Aword@[::1]:17891' \
  'socks5://fixture:p%40ss%3Aword@[::1]:17891' localhost 'argument with spaces')"
if [ "$output" != "$expected" ] || [ "$http_proxy" != http://original.invalid ]; then
  printf 'not ok - proxy settings and arguments should only affect the child command\n%s\n' "$output" >&2
  exit 1
fi

rc=0
"$clash" exec bash -c 'exit 17' || rc=$?
[ "$rc" -eq 17 ]

cat > "$test_dir/fixture-shell" <<'EOF'
#!/usr/bin/env bash
printf '%s %s\n' "$1" "$http_proxy"
EOF
chmod +x "$test_dir/fixture-shell"
output="$(SHELL="$test_dir/fixture-shell" CLASH_PROXY_HOST=127.0.0.1 "$clash" exec)"
[ "$output" = '-i http://fixture:p%40ss%3Aword@127.0.0.1:17891' ]

printf 'mixed-port: 65536\n' > "$RUNTIME_DIR/config.yaml"
if output="$("$clash" exec true 2>&1)" || [[ "$output" != *'clash doctor'* ]]; then
  printf 'not ok - an invalid mixed port should block command execution\n%s\n' "$output" >&2
  exit 1
fi

"$clash" off >/dev/null
[ ! -s "$SYSTEM_PROXY_ENV_FILE" ]
[ ! -e "$RUNTIME_DIR/mihomo.pid" ]
if shell_proxy_persist_enabled; then
  echo 'not ok - clash off should turn off proxy restoration for new terminals' >&2
  exit 1
fi
wait "$worker_pid" 2>/dev/null || true
worker_pid=""

echo 'ok - installed clash on, exec, and off work without shell integration'

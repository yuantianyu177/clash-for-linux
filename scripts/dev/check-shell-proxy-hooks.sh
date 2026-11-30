#!/usr/bin/env bash
set -euo pipefail

repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=../core/common.sh
source "$repo_dir/scripts/core/common.sh"

test_dir="$(mktemp -d)"
trap 'rm -rf "$test_dir"' EXIT
test_home="$test_dir/test home"
test_zdotdir="$test_home/zsh config"
user_home_dir() { printf '%s\n' "$test_home"; }
export PATH=/usr/bin:/bin
init_project_context "$test_dir/project"
detect_install_scope user
mkdir -p "$PROJECT_DIR/scripts" "$BIN_DIR" "$test_zdotdir"
cp -R "$repo_dir/scripts/core" "$repo_dir/scripts/init" "$PROJECT_DIR/scripts/"
printf '%s\n' 'mixed-port: 17891' 'authentication:' '  - fixture:test-password' > "$RUNTIME_DIR/config.yaml"
cat > "$BIN_DIR/yq" <<'EOF'
#!/usr/bin/env bash
if [ "$2" = "-r" ]; then shift; fi
case "$2" in
  *authentication*) sed -n 's/^  - //p' "$3" ;;
  *mixed-port*) awk '$1 == "mixed-port:" { print $2 }' "$3" ;;
  *) exit 1 ;;
esac
EOF
chmod +x "$BIN_DIR/yq"
printf '%s\n' 'export BASH_FIXTURE=loaded' > "$test_home/bash-settings"
ln -s bash-settings "$test_home/.bashrc"
printf '%s\n' '. "$HOME/.bashrc"' > "$test_home/.profile"
printf '%s\n' 'export ZSH_FIXTURE=loaded' > "$test_zdotdir/.zshrc"
cp "$test_home/bash-settings" "$test_dir/bash-before"
cp "$test_home/.profile" "$test_dir/profile-before"
cp "$test_zdotdir/.zshrc" "$test_dir/zsh-before"

install_clashctl_entry
install_shell_alias_entry
clash="$(clash_entry_target)"
launcher="$(clashctl_bin_entry_target)"
shell_env=(env -i "HOME=$test_home" "ZDOTDIR=$test_zdotdir" "PATH=$(command_install_dir):/usr/bin:/bin"
  "SYSTEM_PROXY_ENV_FILE=$test_dir/system-environment")
"${shell_env[@]}" "$clash" shell enable >/dev/null
"${shell_env[@]}" "$clash" shell enable >/dev/null

for startup_file in "$test_home/.bashrc" "$test_home/.profile" "$test_zdotdir/.zshrc"; do
  [ "$(grep -Fxc '# >>> clash-for-linux shell proxy >>>' "$startup_file")" -eq 1 ]
done
[ -L "$test_home/.bashrc" ]

mv "$launcher" "$test_dir/real-launcher"
{
  printf '%s\n' '#!/usr/bin/env bash' 'if [ "${1:-}:${2:-}" = proxy:env ]; then'
  printf '  exec %q "$@"\n' "$test_dir/real-launcher"
  printf '%s\n' 'fi' 'exit 0'
} > "$launcher"
chmod +x "$launcher"
expected_proxy='http://fixture:test-password@127.0.0.1:17891'

output="$("${shell_env[@]}" bash --noprofile --rcfile "$test_home/.bashrc" -ic '
  clash on >/dev/null
  printf "%s %s\n" "$BASH_FIXTURE" "$http_proxy"
' 2>"$test_dir/bash-log")"
[ "$output" = "loaded $expected_proxy" ]

output="$("${shell_env[@]}" bash --noprofile --rcfile "$test_home/.profile" -ic '
  printf "%s %s\n" "$BASH_FIXTURE" "$http_proxy"
' 2>"$test_dir/bash-log")"
[ "$output" = "loaded $expected_proxy" ]

if command -v zsh >/dev/null; then
  output="$("${shell_env[@]}" zsh -dic 'printf "%s %s\n" "$ZSH_FIXTURE" "$http_proxy"')"
  [ "$output" = "loaded $expected_proxy" ]
fi

"${shell_env[@]}" bash --noprofile --norc -c 'test -z "${http_proxy:-}"'
"${shell_env[@]}" bash --noprofile --rcfile "$test_home/.bashrc" -ic '
  clash off >/dev/null
  test -z "${http_proxy:-}"
' 2>"$test_dir/bash-log"
"${shell_env[@]}" "CLASH_FOR_LINUX_SHELL_PROXY_PROJECT=$PROJECT_DIR" \
  "http_proxy=$expected_proxy" \
  bash --noprofile --rcfile "$test_home/.bashrc" -ic 'test -z "${http_proxy:-}"' 2>"$test_dir/bash-log"

mv "$test_dir/real-launcher" "$launcher"
"${shell_env[@]}" "$clash" shell disable >/dev/null
cmp "$test_home/.bashrc" "$test_dir/bash-before"
cmp "$test_home/.profile" "$test_dir/profile-before"
cmp "$test_zdotdir/.zshrc" "$test_dir/zsh-before"
[ -L "$test_home/.bashrc" ]

echo 'ok - automatic Bash and Zsh proxy setup, startup restoration, shutdown, and cleanup'

#!/usr/bin/env bash
set -euo pipefail

archive="${1:?release archive required}"
arch="${2:?architecture required}"
case "$arch" in
  amd64) machine='Advanced Micro Devices X86-64' ;;
  arm64) machine='AArch64' ;;
  armv7) machine='ARM' ;;
  *) exit 2 ;;
esac

test_dir="$(mktemp -d)"
trap 'rm -rf "$test_dir"' EXIT

package_dir="$test_dir/clash-for-linux"
test_home="$test_dir/home"
mkdir -p "$test_home" "$test_dir/no-network"
printf '%s\n' '# existing Bash configuration' > "$test_dir/expected-bashrc"
cp "$test_dir/expected-bashrc" "$test_home/.bashrc"
touch "$test_dir/environment"
cat > "$test_dir/no-network/curl" <<'EOF'
#!/usr/bin/env bash
touch "$NETWORK_ATTEMPT_FILE"
exit 1
EOF
chmod +x "$test_dir/no-network/curl"

tar -xzf "$archive" -C "$test_dir"
[ -s "$package_dir/RELEASE" ]
[ ! -e "$package_dir/.env" ]
[ ! -e "$package_dir/.git" ]
[ ! -e "$package_dir/runtime" ]

env -i HOME="$test_home" PATH="$test_dir/no-network:/usr/bin:/bin" \
  LC_ALL=C CLASH_TEST_UNAME_M="$arch" NETWORK_ATTEMPT_FILE="$test_dir/network-attempt" \
  SYSTEM_PROXY_ENV_FILE="$test_dir/environment" \
  bash --noprofile --norc -euo pipefail -c '
    cd "$1"
    bash install.sh user --offline </dev/null
    export PATH="$HOME/.local/bin:$PATH"
    clash --help > "$1/cli-help"
    grep -Fq "clash <command>" "$1/cli-help"
    clash exec --help | grep -F "clash exec" >/dev/null
    clash restart --help | grep -F "clash restart" >/dev/null
    [ -r "$(clash config path)" ]
    [ -r "$(clashctl shell-init)" ]
    [ -f runtime/dashboard/index.html ]

    for binary in runtime/bin/mihomo runtime/bin/yq runtime/subconverter/subconverter; do
      [ -x "$binary" ]
      actual_machine="$(readelf -h "$binary" | sed -n "s/^[[:space:]]*Machine:[[:space:]]*//p")"
      [ "$actual_machine" = "$2" ] || {
        printf "Unexpected architecture for %s: %s\n" "$binary" "$actual_machine" >&2
        exit 1
      }
    done

    case "$CLASH_TEST_UNAME_M:$(uname -m)" in
      amd64:x86_64|arm64:aarch64|armv7:armv7l)
        runtime/bin/yq --version
        runtime/bin/mihomo -v
        ;;
    esac

    if clash update > "$1/update-result" 2>&1; then
      echo "Release installations should use the archive upgrade instructions" >&2
      exit 1
    fi
    grep -Fq "GitHub Releases" "$1/update-result"
    bash uninstall.sh --keep-runtime
    [ ! -e "$HOME/.local/bin/clash" ]
    [ -d runtime ]
  ' bash "$package_dir" "$machine"

cmp "$test_dir/expected-bashrc" "$test_home/.bashrc"
[ ! -e "$test_home/.zshrc" ]
[ ! -e "$test_home/.profile" ]
[ ! -e "$test_dir/network-attempt" ]

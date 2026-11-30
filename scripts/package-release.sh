#!/usr/bin/env bash
set -euo pipefail

usage() {
  printf '%s\n' \
    '用法：bash scripts/package-release.sh <amd64|arm64|armv7> [输出目录]' \
    '打包当前 Git 提交，默认输出到 dist/。' >&2
}

if [ "${1:-}" = "--help" ] || [ "${1:-}" = "-h" ]; then
  usage
  exit 0
fi
if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then
  usage
  exit 2
fi

arch="$1"
case "$arch" in
  amd64|arm64|armv7) ;;
  *) usage; exit 2 ;;
esac

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
commit="$(git -C "$PROJECT_DIR" rev-parse HEAD)"
version="$(git -C "$PROJECT_DIR" describe --tags --exact-match --match 'v[0-9]*' "$commit" 2>/dev/null || printf '%s' "$commit")"
output_dir="${2:-$PWD/dist}"
mkdir -p "$output_dir"
output_dir="$(cd "$output_dir" && pwd)"
stage_dir="$(mktemp -d "$output_dir/.clash-release.XXXXXX")"
trap 'rm -rf "$stage_dir"' EXIT

package_dir="$stage_dir/clash-for-linux"
asset_name="clash-for-linux-$arch.tar.gz"

# Use the committed tree and select only the files needed by the installer.
# The repository can contain a tracked .env and local config and runtime data.
git -C "$PROJECT_DIR" archive --prefix=clash-for-linux/ "$commit" \
  LICENSE README.md install.sh uninstall.sh \
  config/template.yaml config/profiles.yaml config/mixin.yaml \
  resources/shell.png resources/ui.png resources/bin/README.md \
  resources/dashboard/dist.zip resources/dashboard/README.md resources/dashboard/zashboard-issue-290.patch \
  scripts/core scripts/init scripts/prefetch-assets.sh \
  | tar -xf - -C "$stage_dir"

printf '%s\n' "$version" > "$package_dir/RELEASE"
CLASH_ASSET_SOURCE_COMMIT="$commit" \
  bash "$package_dir/scripts/prefetch-assets.sh" --arch "$arch" --kernel mihomo \
    --output "$stage_dir/assets.tar.gz"
tar -xzf "$stage_dir/assets.tar.gz" -C "$package_dir"
(cd "$package_dir/resources" && sha256sum -c SHA256SUMS)

# shellcheck source=scripts/core/common.sh
source "$package_dir/scripts/core/common.sh"
init_project_context "$package_dir"
unset CLASH_BUNDLED_ASSET_DIR

license_dir="$package_dir/licenses"
mkdir -p "$license_dir"
printf '# Third-party licenses and source code\n\n' > "$license_dir/README.md"

record_license() {
  local name="$1" repo="$2" ref="$3"

  curl --fail --silent --show-error --location --retry 2 --max-time 60 \
    "https://raw.githubusercontent.com/$repo/$ref/LICENSE" -o "$license_dir/$name.txt"
  printf -- '- [%s](https://github.com/%s/tree/%s) ([license](%s.txt))\n' \
    "$name" "$repo" "$ref" "$name" >> "$license_dir/README.md"
}

record_license mihomo MetaCubeX/mihomo "$(read_bundled_asset_manifest_value MIHOMO_VERSION)"
record_license yq mikefarah/yq "$(read_bundled_asset_manifest_value YQ_VERSION)"
record_license subconverter asdlokj1qpi233/subconverter \
  "$(read_bundled_asset_manifest_value SUBCONVERTER_VERSION)"
record_license meta-rules-dat MetaCubeX/meta-rules-dat master

tar --owner=0 --group=0 --numeric-owner -czf "$stage_dir/$asset_name" -C "$stage_dir" clash-for-linux
mv -f "$stage_dir/$asset_name" "$output_dir/$asset_name"
printf '%s\n' "$output_dir/$asset_name"

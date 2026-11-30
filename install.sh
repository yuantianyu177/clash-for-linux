#!/usr/bin/env bash
set -euo pipefail
sed -i 's/\r$//' "$0" 2>/dev/null || true

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

source "$PROJECT_DIR/scripts/core/common.sh"
source "$PROJECT_DIR/scripts/core/runtime.sh"
source "$PROJECT_DIR/scripts/core/config.sh"
source "$PROJECT_DIR/scripts/core/settings.sh"
source "$PROJECT_DIR/scripts/init/systemd.sh"
source "$PROJECT_DIR/scripts/init/systemd-user.sh"
source "$PROJECT_DIR/scripts/init/script.sh"

init_project_context "$PROJECT_DIR"
parse_install_options "$@"

if [ "$INSTALL_SHOW_HELP" = "true" ]; then
  print_install_usage
  exit 0
fi

guard_unsafe_sudo_auto_install "$INSTALL_REQUESTED_SCOPE"
migrate_env_legacy_compat_fields "$PROJECT_DIR/.env"
load_project_settings "$INSTALL_REQUESTED_SCOPE" create
if [ "$INSTALL_OFFLINE_REQUESTED" = "true" ]; then
  export CLASH_OFFLINE="true"
fi
ensure_project_not_wsl_windows_mount
if [ "$INSTALL_SHELL_PROXY_REQUESTED" = "true" ] && [ -n "${SUDO_USER:-}" ]; then
  die_state "请以希望启用自动代理的用户身份配置 Shell" \
            "先完成系统安装，然后以普通用户执行 clash shell enable"
fi

ensure_openwrt_install_supported
ensure_required_commands

init_layout
ensure_dashboard_deploy_prerequisites
preflight_offline_assets

resolve_geo_assets

resolve_runtime_kernel
resolve_yq
resolve_subconverter

mark_install_environment || true
mark_install_plan || true
mark_install_port_plan || true

install_clashctl_entry
install_shell_alias_entry
install_runtime_entry
install_local_dashboard_assets
ensure_controller_secret >/dev/null
ensure_default_proxy_credentials >/dev/null || die "无法生成默认代理端口凭据"
if [ ! -f "$(shell_proxy_persist_state_file)" ]; then
  set_shell_proxy_persist_enabled "false"
fi

ensure_subscription_bootstrap_for_install "default"
prompt_subscription_if_needed

if [ -n "$(subscription_url 2>/dev/null || true)" ]; then
  if generate_config; then
    if [ -n "${INSTALL_PENDING_SUBSCRIPTION_URL:-}" ]; then
      write_env_value "CLASH_SUBSCRIPTION_URL" "$INSTALL_PENDING_SUBSCRIPTION_URL"
    fi
    echo "✨ 订阅已生效"
    post_install_verify
  else
    write_runtime_value "INSTALL_VERIFY_CONFIG_READY" "false"
    write_runtime_value "INSTALL_VERIFY_RUNTIME_READY" "false"
    write_runtime_value "INSTALL_VERIFY_CONTROLLER_READY" "false"

    echo
    echo "❗ 安装未完成：订阅编译失败"
    if [ -n "$(read_build_value "BUILD_LAST_ERROR_SUMMARY" 2>/dev/null || true)" ]; then
      echo "❌ 原因：$(read_build_value "BUILD_LAST_ERROR_SUMMARY" 2>/dev/null || true)"
    fi
    if [ -f "$RUNTIME_DIR/tmp/subscription-invalid-preview.txt" ]; then
      echo "🧾 调试预览：$RUNTIME_DIR/tmp/subscription-invalid-preview.txt"
    fi
    echo "👉 下一步：clash doctor"
    echo
    exit 1
  fi
fi

if [ "$INSTALL_SHELL_PROXY_REQUESTED" = "true" ]; then
  configure_shell_proxy_hooks enable
fi

print_install_summary

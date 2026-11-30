#!/usr/bin/env bash

project_setting_keys() {
  printf '%s\n' KERNEL_TYPE MIXED_PORT EXTERNAL_CONTROLLER CLASH_DNS_PORT \
    CLASH_ALLOW_LAN CLASH_IPV6 CLASH_GH_PROXY_ENABLED CLASH_PREDOWNLOAD_GEO CLASH_SHELL_AUTO_RESTORE_PROXY
}

system_settings_files() {
  local directory
  local -a directories
  IFS=: read -r -a directories <<< "${XDG_CONFIG_DIRS:-/etc/xdg}"
  for directory in "${directories[@]}"; do
    case "$directory" in
      /*) printf '%s/clash-for-linux/config.conf\n' "${directory%/}" ;;
    esac
  done
}

project_settings_file() {
  local directory
  if [ "$INSTALL_SCOPE" = "system" ]; then
    directory="$(system_settings_files | sed -n '1p')"
    printf '%s\n' "${directory:-/etc/xdg/clash-for-linux/config.conf}"
  else
    case "${XDG_CONFIG_HOME:-}" in
      /*) directory="${XDG_CONFIG_HOME%/}" ;;
      *) directory="$(user_home_dir)/.config" ;;
    esac
    printf '%s/clash-for-linux/config.conf\n' "$directory"
  fi
}

valid_project_setting() {
  local key="$1" value="$2"
  case "$key" in
    KERNEL_TYPE) [[ "$value" == mihomo || "$value" == clash ]] ;;
    MIXED_PORT|CLASH_DNS_PORT) runtime_port_value_is_valid "$value" ;;
    EXTERNAL_CONTROLLER)
      [[ "$value" =~ ^([a-zA-Z0-9._-]+|\[[a-fA-F0-9:.%a-zA-Z_-]+\]):[0-9]+$ ]] \
        && runtime_port_value_is_valid "${value##*:}"
      ;;
    CLASH_IPV6) [[ "$value" =~ ^(auto|true|false|1|0|yes|no|on|off)$ ]] ;;
    CLASH_ALLOW_LAN|CLASH_GH_PROXY_ENABLED|CLASH_PREDOWNLOAD_GEO|CLASH_SHELL_AUTO_RESTORE_PROXY)
      [[ "$value" =~ ^(true|false|1|0|yes|no|on|off)$ ]]
      ;;
    *) return 1 ;;
  esac
}

read_project_settings_file() {
  local file="$1" line line_number=0 key value

  [ -r "$file" ] || return 0
  while IFS= read -r line || [ -n "$line" ]; do
    line_number=$((line_number + 1))
    line="${line%$'\r'}"
    [[ "$line" =~ ^[[:space:]]*(#.*)?$ ]] && continue
    if [[ "$line" =~ ^[[:space:]]*([A-Z][A-Z_0-9]*)[[:space:]]*=[[:space:]]*([^[:space:]#]+)[[:space:]]*(#.*)?$ ]]; then
      key="${BASH_REMATCH[1]}"
      value="${BASH_REMATCH[2]}"
      case "$value" in
        \"*\") value="${value:1:${#value}-2}" ;;
        \'*\') value="${value:1:${#value}-2}" ;;
      esac
      valid_project_setting "$key" "$value" \
        || die_state "$file:$line_number 配置项 $key 不合法" "修改配置文件后重新执行命令"
      printf -v "$key" '%s' "$value"
      export "$key"
      PROJECT_SETTINGS_KEYS+=" $key "
    else
      die_state "$file:$line_number 应使用 KEY=value 格式" "修改配置文件后重新执行命令"
    fi
  done < "$file"
}

create_project_settings_file() {
  local file="$1" directory temporary_file key value mask=077
  [ ! -e "$file" ] || return 0
  [ "$INSTALL_SCOPE" != "system" ] || mask=022
  directory="$(dirname "$file")"
  [ -d "$directory" ] || (umask "$mask"; mkdir -p "$directory") || return 1
  temporary_file="$(mktemp "$file.XXXXXX")" || return 1
  {
    cat <<'EOF'
# Clash for Linux 配置。取消选项前的注释并修改值，然后执行 clash restart。
# 内核类型
# KERNEL_TYPE=mihomo
# HTTP / SOCKS 混合端口
# MIXED_PORT=7890
# 面板监听地址。需要远程管理时再改成 0.0.0.0:9090
# EXTERNAL_CONTROLLER=127.0.0.1:9090
# DNS 监听端口
# CLASH_DNS_PORT=1053
# 局域网访问与 IPv6
# CLASH_ALLOW_LAN=false
# CLASH_IPV6=auto
# 下载镜像、安装时预下载 GEO 数据、新终端自动恢复代理
# CLASH_GH_PROXY_ENABLED=true
# CLASH_PREDOWNLOAD_GEO=true
# CLASH_SHELL_AUTO_RESTORE_PROXY=true

EOF
    while IFS= read -r key; do
      value="$(read_env_value "$key" 2>/dev/null || true)"
      if [ "$key" = "KERNEL_TYPE" ] && [ -z "$value" ]; then
        value="$(read_env_value KERNEL_NAME 2>/dev/null || true)"
      fi
      if valid_project_setting "$key" "$value"; then
        printf '%s=%s\n' "$key" "$value"
      elif [ ! -s "$(runtime_config_file)" ] && [ ! -f "$(runtime_meta_file)" ] \
        && [ -z "${!key:-}" ]; then
        case "$key" in
          EXTERNAL_CONTROLLER) printf '%s\n' 'EXTERNAL_CONTROLLER=127.0.0.1:9090' ;;
          CLASH_ALLOW_LAN) printf '%s\n' 'CLASH_ALLOW_LAN=false' ;;
        esac
      fi
    done < <(project_setting_keys)
  } > "$temporary_file" || { rm -f "$temporary_file"; return 1; }
  if [ "$INSTALL_SCOPE" = "system" ] && ! chmod 644 "$temporary_file"; then
    rm -f "$temporary_file"
    return 1
  fi
  ln "$temporary_file" "$file" 2>/dev/null || [ -f "$file" ] || { rm -f "$temporary_file"; return 1; }
  rm -f "$temporary_file"
}

load_project_settings() {
  local scope="$1" mode="${2:-load}" key index
  local -a system_files
  local -A overrides=()

  while IFS= read -r key; do
    if [ -n "${!key:-}" ]; then
      overrides["$key"]="${!key}"
    fi
  done < <(project_setting_keys)
  load_env_if_exists
  detect_install_scope "$scope"
  PROJECT_SETTINGS_FILE="$(project_settings_file)"
  PROJECT_SETTINGS_ACTIVE="false"
  PROJECT_SETTINGS_KEYS=""
  [ "$mode" != "ignore" ] || return 0

  mapfile -t system_files < <(system_settings_files)
  if [ "${#system_files[@]}" -eq 0 ]; then
    system_files=(/etc/xdg/clash-for-linux/config.conf)
  fi
  for ((index=${#system_files[@]}-1; index>=0; index--)); do
    if [ -r "${system_files[index]}" ]; then
      read_project_settings_file "${system_files[index]}"
      PROJECT_SETTINGS_ACTIVE="true"
    fi
  done
  if [ "$mode" = "create" ]; then
    create_project_settings_file "$PROJECT_SETTINGS_FILE" || die "无法创建配置文件：$PROJECT_SETTINGS_FILE"
  fi
  if [ -r "$PROJECT_SETTINGS_FILE" ]; then
    read_project_settings_file "$PROJECT_SETTINGS_FILE"
    PROJECT_SETTINGS_ACTIVE="true"
  fi
  for key in "${!overrides[@]}"; do
    printf -v "$key" '%s' "${overrides[$key]}"
    export "$key"
    PROJECT_SETTINGS_KEYS+=" $key "
  done
}

write_project_setting() {
  local key="$1" value="$2" file="${PROJECT_SETTINGS_FILE:-}"
  local contents mode=600

  [ -n "$file" ] || return 1
  valid_project_setting "$key" "$value" || die "配置项 $key 不合法"
  create_project_settings_file "$file" || return 1
  [ "$INSTALL_SCOPE" != "system" ] || mode=644
  contents="$(awk -v key="$key" '
    $0 !~ "^[[:space:]]*" key "[[:space:]]*=" { print }
  ' "$file")" || return 1
  {
    [ -z "$contents" ] || printf '%s\n' "$contents"
    printf '%s=%s\n' "$key" "$value"
  } | write_installed_file "$file" "$mode" || return 1
  printf -v "$key" '%s' "$value"
  export "$key"
  PROJECT_SETTINGS_ACTIVE="true"
  PROJECT_SETTINGS_KEYS+=" $key "
}

project_setting_is_configured() {
  [[ "${PROJECT_SETTINGS_KEYS:-}" == *" $1 "* ]]
}

runtime_settings_values() {
  local key
  printf '%s\n' "KERNEL_TYPE=$(runtime_kernel_type)" "MIXED_PORT=${MIXED_PORT:-}" \
    "EXTERNAL_CONTROLLER=${EXTERNAL_CONTROLLER:-}" "CLASH_DNS_PORT=${CLASH_DNS_PORT:-}" \
    "CLASH_ALLOW_LAN=${CLASH_ALLOW_LAN:-}" "CLASH_IPV6=$(config_ipv6_mode)" \
    "CLASH_SHELL_AUTO_RESTORE_PROXY=${CLASH_SHELL_AUTO_RESTORE_PROXY:-true}"
  for key in MIXED_PORT EXTERNAL_CONTROLLER CLASH_DNS_PORT CLASH_ALLOW_LAN CLASH_IPV6; do
    if project_setting_is_configured "$key"; then
      printf 'CONFIGURED_%s=true\n' "$key"
    fi
  done
}

runtime_settings_changed() {
  [ "${PROJECT_SETTINGS_ACTIVE:-false}" = "true" ] || return 1
  [ "$(runtime_settings_values)" != "$(cat "$RUNTIME_DIR/config.settings" 2>/dev/null || true)" ]
}

record_runtime_settings() {
  runtime_settings_values | write_installed_file "$RUNTIME_DIR/config.settings" 600
}

# Clash for Linux

在 Linux 上安装和管理 Clash / Mihomo，支持多订阅、终端代理和 Web 控制台。

## 安装

### 从 GitHub Releases 安装

按 `uname -m` 的输出选择安装包。[最新发布](https://github.com/yuantianyu177/clash-for-linux/releases/latest)

| 架构 | `uname -m` | 安装包 |
| --- | --- | --- |
| 64 位 x86（x64，Intel 和 AMD） | `x86_64` | `clash-for-linux-amd64.tar.gz` |
| 64 位 ARM | `aarch64` | `clash-for-linux-arm64.tar.gz` |
| 32 位 ARMv7 | `armv7l` | `clash-for-linux-armv7.tar.gz` |

32 位 x86（如 `i386`、`i686`）暂未支持。

以下以 `amd64` 为例。把安装包解压到长期保留的目录。

```bash
release=https://github.com/yuantianyu177/clash-for-linux/releases/latest/download
asset=clash-for-linux-amd64.tar.gz

curl -fLO "$release/$asset" &&
curl -fLO "$release/SHA256SUMS" &&
sha256sum --ignore-missing -c SHA256SUMS &&
mkdir -p "$HOME/opt" &&
tar -xzf "$asset" -C "$HOME/opt" &&
cd "$HOME/opt/clash-for-linux" &&
bash install.sh user --offline
```

安装包已包含 Mihomo、yq、subconverter、GEO 数据和面板。`--offline` 禁止安装时联网，远程订阅可在安装后添加。系统级安装使用 `sudo bash install.sh system --offline`。

### 从源码安装

```bash
git clone --depth 1 --branch main https://github.com/yuantianyu177/clash-for-linux.git &&
cd clash-for-linux &&
bash install.sh user
```

WSL 请安装到 Linux 文件系统。OpenWrt 脚本模式支持 `x86_64` 和 `aarch64`，使用 root 安装。

普通用户安装到 `~/.local`，系统级默认安装到 `/usr/local`，OpenWrt 系统级使用 `/usr`。命令、内部脚本和 Shell 集成分别位于前缀下的 `bin/`、`lib/` 和 `share/`。默认安装无需修改 Shell 启动文件。若 `~/.local/bin` 尚未加入 `PATH`，可用 `~/.local/bin/clash`。

## 快速开始

```bash
clash add "https://example.com/subscription" home
clash on
clash status
clash exec curl https://example.com
```

也可用 `clash add "file:///绝对路径/config.yaml" home` 导入本地配置。

若希望当前和后续终端自动使用代理，以自己的用户身份运行一次 `clash shell enable`，再打开新的 Bash 或 Zsh 终端并执行 `clash on`。集成仅对启用它的用户生效。`clash off` 停止代理并清除当前终端的代理变量，其他已打开的终端可重新打开以同步状态。`clash shell disable` 移除集成。

HTTP 和 SOCKS 共用的代理端口默认启用认证。用 `clash proxy credentials` 查看客户端所需的用户名和密码。Web 控制台的密钥由 `clash secret` 管理。

| 命令 | 用途 |
| --- | --- |
| `clash on` / `clash off` / `clash restart` | 启动、停止、重启代理 |
| `clash exec [命令]` | 通过代理执行命令或打开代理 Shell |
| `clash ls` / `clash use` / `clash sub update` | 列出、切换、更新订阅 |
| `clash select` / `clash mode` / `clash test` | 选择节点、切换路由模式、测试连通性 |
| `clash ui` / `clash doctor` / `clash logs` | 查看面板、诊断、查看日志 |
| `clash --help` | 查看其他命令 |

## 配置

用 `clash config path` 查看配置路径。普通用户默认使用 `~/.config/clash-for-linux/config.conf`，系统级默认使用 `/etc/xdg/clash-for-linux/config.conf`。可通过 `XDG_CONFIG_HOME` 或 `XDG_CONFIG_DIRS` 指定相应目录。

安装时生成带注释的配置文件，可用文本编辑器修改内核、代理端口、面板地址、局域网访问、IPv6 和下载镜像等设置。保存后执行 `clash restart`。代理已停止时，执行 `clash on` 即可应用设置。

```ini
KERNEL_TYPE=mihomo
MIXED_PORT=7890
EXTERNAL_CONTROLLER=127.0.0.1:9090
CLASH_ALLOW_LAN=false
```

订阅 YAML 的自定义补丁可用 `clash mixin edit` 编辑。在支持 systemd 的环境中，可用 `clash boot runtime on` 启用内核自启。

## 更新与卸载

- 更新发布包时，先运行 `clash off`，将新版解压到新目录。迁移旧目录的 `.env`、自定义 `config/`、`runtime/subscriptions.yaml`、`runtime/subscriptions/` 和 `runtime/mixin.yaml` 中已有的文件，再按原安装范围运行 `install.sh`。已有远程订阅时省略 `--offline`。
- 源码安装可运行 `clash update` 更新项目。仅更新内核可运行 `clash upgrade`。
- 在安装目录运行 `bash uninstall.sh` 卸载，系统级安装使用 `sudo`。默认清理运行数据，需保留时加 `--keep-runtime`。

## 发布

GitHub Actions 在 PR 和 `main` 分支推送时运行检查。推送 `vX.Y.Z` 标签会构建、验证并发布三种架构的安装包和 `SHA256SUMS`。

## 致谢

项目源自 [wnlen/clash-for-linux](https://github.com/wnlen/clash-for-linux)，参考了 [nelvko/clash-for-linux-install](https://github.com/nelvko/clash-for-linux-install) 的命令行交互和目录组织方式。感谢 [Clash](https://clash.wiki/)、[Mihomo](https://github.com/MetaCubeX/mihomo)、[subconverter](https://github.com/asdlokj1qpi233/subconverter) 和 [zashboard](https://github.com/Zephyruso/zashboard)。

## 特别声明

1. 编写本项目主要目的为学习和研究 `Shell` 编程，不得将本项目中任何内容用于违反国家/地区/组织等的法律法规或相关规定的其他用途。
2. 本项目保留随时对免责声明进行补充或更改的权利，直接或间接使用本项目内容的个人或组织，视为接受本项目的特别声明。

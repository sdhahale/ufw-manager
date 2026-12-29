# UFW 防火墙中文管理脚本（移植自 MHSanaei/3x-ui）

将 [MHSanaei/3x-ui](https://github.com/MHSanaei/3x-ui) 中 `x-ui.sh` 的 UFW 防火墙管理模块单独移植出来并全面汉化，保留原版简洁顺手的批量端口操作体验，支持一键安装后直接输入 `ufw`（或 `ufw-menu`）回车进行管理。

## 一键安装命令

> **注意**：以下方式任选其一即可，**切勿**将 `bash <(...)` 与 `| bash` 嵌套混用（例如 `bash <(curl ... | sudo bash)` 会导致输出被二次执行而报错）。安装阶段不擅自启用防火墙，不影响当前 SSH 连接。

### 1. 已是 `root` 用户（推荐，无需系统安装 `sudo`）

**使用 `curl`（直连 GitHub）：**
```bash
curl -fsSL https://raw.githubusercontent.com/sdhahale/ufw-manager/main/install-ufw-menu.sh | bash
```

**使用 `curl`（网络受限 / 代理加速）：**
```bash
curl -fsSL https://v6.gh-proxy.org/https://raw.githubusercontent.com/sdhahale/ufw-manager/main/install-ufw-menu.sh | bash
```

**使用 `wget`：**
```bash
wget -qO- https://raw.githubusercontent.com/sdhahale/ufw-manager/main/install-ufw-menu.sh | bash
```

### 2. 非 `root` 普通用户（使用 `sudo`）

```bash
curl -fsSL https://raw.githubusercontent.com/sdhahale/ufw-manager/main/install-ufw-menu.sh | sudo bash
```

*(网络受限时同样将 URL 替换为 `https://v6.gh-proxy.org/https://raw.githubusercontent.com/sdhahale/ufw-manager/main/install-ufw-menu.sh`。)*

## 使用方式

安装完成后，直接输入 `ufw`（或备用命令 `ufw-menu`）回车即可进入中文菜单：
```bash
ufw
```
> 若当前终端存在命令缓存未立即生效，执行一次 `hash -r` 后再输入 `ufw`（或直接输入 `ufw-menu`）即可。

**完全兼容原生命令**：只要带参数运行（如 `ufw status`、`ufw allow 443/tcp`），脚本会自动原样透传给系统原生 `ufw`，不破坏任何既有脚本或习惯。

## 菜单功能一览

```text
  1. 安装并初始化防火墙
  2. 端口规则列表 [带编号]
  3. 开放端口 (支持批量 80,443 或范围 400-500)
  4. 删除端口规则 (按编号 / 按端口)
  5. 启用防火墙 (自动保护当前 SSH 端口)
  6. 禁用防火墙
  7. 防火墙详细状态
  8. 卸载本菜单脚本 (还原原生 ufw)
  0. 退出
```

## 相比原版 3x-ui 的移植优化
1. **独立通用 & 自定义 SSH 防失联**：移除原版硬编码的 3x-ui 专属端口（`2053`/`2096`），改为自动识别当前真实 SSH 端口（综合 `$SSH_CONNECTION`、`sshd` 监听端口、`sshd_config` 与 `systemd ssh.socket`）并在初始化/启用前自动放行，删除 SSH 规则时触发强警告拦截。
2. **修复按编号批量删除的序号漂移 Bug**：输入 `1,2,3` 批量删规则时，自动去重并按从大到小倒序删除，避免删除前一条后导致后续编号顺移而误删。
3. **更稳健的交互与环境兼容**：
   - 输入格式错误时提示并返回菜单（不再直接 `exit 1` 闪退），并将菜单递归改为循环。
   - 自动补全 `/usr/sbin` 等标准 `PATH`，修复 Debian/Ubuntu 使用 `su` 切换 root 时 `dpkg`/`ufw` 找不到命令的问题。
   - 容错处理第三方失效软件源导致的 `apt-get update` 报错；固定 `LC_ALL=C` 调用原生 `ufw`，避免中文系统 locale 导致状态误判。
   - 检测误用 `sh`/`dash` 运行并给出清晰提示；提供 `ufw-menu` 备用入口避免 `PATH` 优先级遮蔽。
4. **多发行版支持**：兼容 `apt`（Debian/Ubuntu）、`dnf`/`yum`（CentOS/Rocky/AlmaLinux/Fedora）、`pacman`（Arch）、`zypper`（openSUSE）与 `apk`（Alpine）。

## 致谢与开源协议
- 上游项目：[MHSanaei/3x-ui](https://github.com/MHSanaei/3x-ui)
- 本项目遵循与上游一致的 **GNU General Public License v3.0 (GPL-3.0)** 协议，详见 [LICENSE](LICENSE)。

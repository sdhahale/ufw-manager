# UFW 防火墙中文管理脚本（移植自 MHSanaei/3x-ui）

将 [MHSanaei/3x-ui](https://github.com/MHSanaei/3x-ui) 中 `x-ui.sh` 的 UFW 防火墙管理模块单独移植出来并全面汉化，保留原版简洁顺手的批量端口操作体验，支持一键安装后直接输入 `ufw` 回车进行管理。

## 一键安装命令

在任意 Linux 主机上使用 root 权限运行（二选一）：

**使用 `curl`（推荐）：**
```bash
curl -fsSL https://raw.githubusercontent.com/sdhahale/ufw-manager/main/install-ufw-menu.sh | sudo bash
```

**使用 `curl`（推荐）网络受限：**
```bash
curl -fsSL https://v6.gh-proxy.org/https://raw.githubusercontent.com/sdhahale/ufw-manager/main/install-ufw-menu.sh | sudo bash
```

**使用 `wget`：**
```bash
wget -qO- https://raw.githubusercontent.com/sdhahale/ufw-manager/main/install-ufw-menu.sh | sudo bash
```

*(如果已是 `root` 用户，可直接去掉命令中的 `sudo`。安装阶段不擅自启用防火墙，不影响当前连接。)*

## 使用方式

安装完成后，直接输入 `ufw` 回车即可进入中文菜单：
```bash
ufw
```
> 若当前终端存在命令缓存未立即生效，执行一次 `hash -r` 后再输入 `ufw` 即可。

**完全兼容原生命令**：只要带参数运行（如 `ufw status`、`ufw allow 443/tcp`），脚本会自动原样透传给系统原生 `/usr/sbin/ufw`，不破坏任何既有脚本或习惯。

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
1. **独立通用 & 自定义 SSH 防失联**：移除原版硬编码的 3x-ui 专属端口（`2053`/`2096`），改为自动识别当前真实 SSH 端口（综合 `$SSH_CONNECTION`、`sshd` 监听端口与 `sshd_config`）并在初始化/启用前自动放行，删除 SSH 规则时触发强警告拦截。
2. **修复按编号批量删除的序号漂移 Bug**：输入 `1,2,3` 批量删规则时，自动去重并按从大到小倒序删除，避免删除前一条后导致后续编号顺移而误删。
3. **更稳健的交互体验**：输入格式错误时提示并返回菜单（不再直接 `exit 1` 闪退），并将菜单递归改为循环。
4. **多发行版支持**：同时兼容 `apt`（Debian/Ubuntu）与 `dnf`/`yum`（CentOS/Rocky/AlmaLinux）。

## 致谢与开源协议
- 上游项目：[MHSanaei/3x-ui](https://github.com/MHSanaei/3x-ui)
- 本项目遵循与上游一致的 **GNU General Public License v3.0 (GPL-3.0)** 协议，详见 [LICENSE](LICENSE)。

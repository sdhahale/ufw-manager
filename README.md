# UFW 极简中文交互管理脚本（ufw-manager）

专为记不住 UFW 防火墙命令设计的极简一键安装与中文交互管理工具。

## 特性
- **智能包装 `ufw` 命令**：安装后直接输入 `ufw` 回车即可打开中文管理菜单；带参数（如 `ufw status`、`ufw allow 443/tcp`）则原样透传给系统原生 `ufw`，完全兼容原有习惯与脚本。
- **完整防失联保护**：
  - 自动识别当前 SSH 端口（综合当前会话 `$SSH_CONNECTION`、`sshd` 监听端口及 `sshd_config`）；
  - 开启防火墙前自动强制放行 SSH 端口；
  - 支持一键扫描当前正在监听的业务端口并按编号放行；
  - 拒绝端口或按编号删除规则时，若命中当前 SSH 端口将触发强警告拦截。
- **安全安装，随时还原**：安装阶段不擅自启用防火墙；菜单内支持一键卸载包装脚本，无损还原系统原生 `ufw`。
- **多系统兼容**：支持 Debian / Ubuntu（`apt`）及 CentOS / Rocky / AlmaLinux（`dnf`/`yum`），未安装 `ufw` 时自动安装。

## 一键安装命令

在任意 Linux 服务器上使用 root 权限执行（二选一）：

**使用 curl（推荐）：**
```bash
curl -fsSL https://raw.githubusercontent.com/sdhahale/ufw-manager/main/install-ufw-menu.sh | sudo bash
```

**使用 wget：**
```bash
wget -qO- https://raw.githubusercontent.com/sdhahale/ufw-manager/main/install-ufw-menu.sh | sudo bash
```

*(如果已是 `root` 用户，也可以去掉命令中的 `sudo`。)*

## 使用方式

安装完成后，直接输入以下命令并回车即可打开中文菜单：
```bash
ufw
```
> 若当前终端未立即生效，执行一次 `hash -r` 后再输入 `ufw` 即可。

## 菜单功能一览
1. 查看当前状态与带编号规则
2. 开启防火墙（自动放行 SSH 防失联 + 可选扫描放行监听端口）
3. 关闭 / 重载防火墙
4. 放行端口（支持单端口 / 端口段 / TCP / UDP）
5. 拒绝端口（支持单端口 / 端口段 / TCP / UDP，拒绝 SSH 端口强拦截）
6. 按编号删除规则（删除 SSH 规则时强警告拦截）
7. 一键扫描并放行当前监听的端口
8. 重置防火墙（二次确认）
9. 卸载本菜单脚本（仅移除 `/usr/local/bin/ufw`，还原原生 `ufw`）

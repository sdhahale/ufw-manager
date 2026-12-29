#!/usr/bin/env bash
# ==============================================================================
# UFW 中文交互防火墙管理脚本 - 一键安装程序
#
# 上游出处：基于 MHSanaei/3x-ui (https://github.com/MHSanaei/3x-ui)
#           x-ui.sh 中的 UFW 防火墙管理模块独立移植并全面汉化
# 开源协议：GNU General Public License v3.0 (GPL-3.0)
#
# 功能说明：
#   1. 自动检测并安装系统原生 ufw（兼容 Debian/Ubuntu/CentOS/Rocky/AlmaLinux/Fedora/Arch/openSUSE/Alpine）
#   2. 部署智能包装命令 /usr/local/bin/ufw 及备用命令 /usr/local/bin/ufw-menu：
#      - 直接输入 `ufw` 回车（或 `ufw-menu`）-> 启动 3x-ui 风格中文防火墙管理菜单
#      - 带参数输入（如 `ufw status`）-> 原样透传给系统原生 ufw
#   3. 移植与兼容性改进：
#      - 移除 3x-ui 专属端口(2053/2096)，增加自定义 SSH 端口（含 systemd ssh.socket）自动识别与防失联放行
#      - 修复原版按编号批量删除时的序号漂移误删 Bug（改为去重倒序删除）
#      - 修复输入非法格式时直接退出脚本的问题，改为提示后返回菜单
#      - 兼容 Debian `su` 缺少 /usr/sbin PATH、第三方坏源 apt update 报错、中文 locale 误判等常见问题
# ==============================================================================

# 防止用户误用 sh / dash（如 `curl ... | sh`）运行导致晦涩的语法报错
if [ -z "${BASH_VERSION:-}" ]; then
    if [ -r "$0" ] && grep -q "UFW_MENU_WRAPPER_SDHAHALE" "$0" 2>/dev/null && command -v bash >/dev/null 2>&1; then
        exec bash "$0" "$@"
    fi
    echo "[错误] 请使用 bash 运行本安装脚本，不要使用 sh / dash。" >&2
    echo "正确用法示例：" >&2
    echo "  curl -fsSL https://raw.githubusercontent.com/sdhahale/ufw-manager/main/install-ufw-menu.sh | bash" >&2
    exit 1
fi

set -euo pipefail

# 补全标准系统 PATH（修复 Debian/Ubuntu 使用 `su` 切换 root 后缺少 /usr/sbin 导致 dpkg/ufw 报错的问题）
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:${PATH:-}"

red='\033[0;31m'
green='\033[0;32m'
yellow='\033[0;33m'
cyan='\033[0;36m'
plain='\033[0m'

WRAPPER_PATH="/usr/local/bin/ufw"
MENU_LINK_PATH="/usr/local/bin/ufw-menu"
WRAPPER_MARKER="UFW_MENU_WRAPPER_SDHAHALE"
REAL_UFW_BIN=""

LOGI() { echo -e "${green}[信息]${plain} $*"; }
LOGW() { echo -e "${yellow}[警告]${plain} $*"; }
LOGE() { echo -e "${red}[错误]${plain} $*" >&2; }

check_root() {
    if [[ "${EUID:-$(id -u)}" -ne 0 ]]; then
        LOGE "请使用 root 权限运行本安装脚本。"
        LOGE "root 用户请直接执行：curl -fsSL <脚本URL> | bash"
        LOGE "普通用户请使用 sudo：curl -fsSL <脚本URL> | sudo bash"
        exit 1
    fi
}

is_wrapper_file() {
    local target="$1"
    [[ -f "$target" ]] && grep -q "$WRAPPER_MARKER" "$target" 2>/dev/null
}

find_real_ufw() {
    local candidate
    for candidate in /usr/sbin/ufw /sbin/ufw /usr/bin/ufw /bin/ufw; do
        if [[ -x "$candidate" && "$candidate" != "$WRAPPER_PATH" && "$candidate" != "$MENU_LINK_PATH" ]]; then
            if ! is_wrapper_file "$candidate"; then
                REAL_UFW_BIN="$candidate"
                return 0
            fi
        fi
    done

    # 兜底通过 PATH 查找非包装器的真实 ufw
    while IFS= read -r candidate; do
        [[ -z "$candidate" ]] && continue
        if [[ -x "$candidate" && "$candidate" != "$WRAPPER_PATH" && "$candidate" != "$MENU_LINK_PATH" ]]; then
            if ! is_wrapper_file "$candidate"; then
                REAL_UFW_BIN="$candidate"
                return 0
            fi
        fi
    done < <(type -ap ufw 2>/dev/null || true)

    return 1
}

install_ufw_pkg() {
    if find_real_ufw; then
        LOGI "检测到系统已安装原生 ufw：${REAL_UFW_BIN}"
        return 0
    fi

    LOGI "未检测到系统 ufw，正在自动安装..."
    if command -v apt-get >/dev/null 2>&1; then
        export DEBIAN_FRONTEND=noninteractive
        if ! apt-get update -y; then
            LOGW "apt-get update 部分软件源更新失败（可能是第三方源异常），将继续尝试安装 ufw..."
        fi
        apt-get install -y --no-install-recommends ufw || apt-get install -y ufw
    elif command -v dnf >/dev/null 2>&1; then
        if ! dnf install -y ufw; then
            LOGW "默认源未找到 ufw，尝试安装 epel-release 后重试..."
            dnf install -y epel-release || true
            dnf makecache -y || true
            dnf install -y ufw
        fi
    elif command -v yum >/dev/null 2>&1; then
        if ! yum install -y ufw; then
            LOGW "默认源未找到 ufw，尝试安装 epel-release 后重试..."
            yum install -y epel-release || true
            yum makecache fast -y || yum makecache -y || true
            yum install -y ufw
        fi
    elif command -v pacman >/dev/null 2>&1; then
        pacman -Sy --noconfirm ufw
    elif command -v zypper >/dev/null 2>&1; then
        zypper --non-interactive refresh || true
        zypper --non-interactive install ufw
    elif command -v apk >/dev/null 2>&1; then
        apk update || true
        apk add --no-cache ufw bash
    else
        LOGE "未识别的包管理器（支持 apt / dnf / yum / pacman / zypper / apk），请先手动安装 ufw 后重试。"
        exit 1
    fi

    if ! find_real_ufw; then
        LOGE "ufw 安装失败，未在系统路径中找到原生 ufw 可执行文件。"
        exit 1
    fi
    LOGI "原生 ufw 安装完成：${REAL_UFW_BIN}"
}

check_firewalld_conflict() {
    if command -v systemctl >/dev/null 2>&1 && systemctl is-active --quiet firewalld 2>/dev/null; then
        LOGW "检测到系统正在运行 firewalld。启用 UFW 前建议先停用 firewalld 以免规则冲突："
        LOGW "  systemctl disable --now firewalld"
    fi
}

deploy_wrapper() {
    mkdir -p "$(dirname "$WRAPPER_PATH")"

    cat <<'WRAPPER_EOF' > "$WRAPPER_PATH"
#!/usr/bin/env bash
# ==============================================================================
# UFW 中文防火墙管理菜单（移植并汉化自 MHSanaei/3x-ui）
# 开源协议：GNU General Public License v3.0 (GPL-3.0)
# 标识：UFW_MENU_WRAPPER_SDHAHALE
#
# - 无参数输入 `ufw` 回车（或 `ufw-menu`）：进入中文防火墙管理菜单
# - 带参数输入 `ufw ...` ：原样透传给系统原生 ufw
# ==============================================================================

set -u

export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:${PATH:-}"

WRAPPER_SELF="/usr/local/bin/ufw"
MENU_LINK="/usr/local/bin/ufw-menu"
WRAPPER_MARKER="UFW_MENU_WRAPPER_SDHAHALE"

is_wrapper_file() {
    local target="$1"
    [[ -f "$target" ]] && grep -q "$WRAPPER_MARKER" "$target" 2>/dev/null
}

find_real_ufw() {
    local candidate
    for candidate in /usr/sbin/ufw /sbin/ufw /usr/bin/ufw /bin/ufw; do
        if [[ -x "$candidate" && "$candidate" != "$WRAPPER_SELF" && "$candidate" != "$MENU_LINK" ]]; then
            if ! is_wrapper_file "$candidate"; then
                echo "$candidate"
                return 0
            fi
        fi
    done

    while IFS= read -r candidate; do
        [[ -z "$candidate" ]] && continue
        if [[ -x "$candidate" && "$candidate" != "$WRAPPER_SELF" && "$candidate" != "$MENU_LINK" ]]; then
            if ! is_wrapper_file "$candidate"; then
                echo "$candidate"
                return 0
            fi
        fi
    done < <(type -ap ufw 2>/dev/null || true)

    return 1
}

REAL_UFW="$(find_real_ufw || true)"
if [[ -z "$REAL_UFW" ]]; then
    echo "错误：未找到系统原生 ufw（/usr/sbin/ufw 或 /usr/bin/ufw），请先安装 ufw。" >&2
    exit 1
fi

# 带任意参数或非交互终端，原样透传给原生 ufw
if [[ $# -gt 0 || ! -t 0 ]]; then
    exec "$REAL_UFW" "$@"
fi

# 交互菜单需要 root 权限
if [[ "${EUID:-$(id -u)}" -ne 0 ]]; then
    if command -v sudo >/dev/null 2>&1; then
        exec sudo "$WRAPPER_SELF"
    else
        echo "错误：管理防火墙需要 root 权限，请使用 root 用户运行。" >&2
        exit 1
    fi
fi

red='\033[0;31m'
green='\033[0;32m'
cyan='\033[0;36m'
yellow='\033[0;33m'
plain='\033[0m'

# 将系统原生 ufw 的常见英文输出统一汉化为简体中文
translate_ufw_output() {
    sed -E \
        -e 's/^Status: active/状态：运行中 (已启用)/g' \
        -e 's/^Status: inactive/状态：未启用 (已关闭)/g' \
        -e 's/^Logging: on \(([^)]+)\)/日志：开启 (\1)/g' \
        -e 's/^Logging: off/日志：关闭/g' \
        -e 's/^Default: /默认策略：/g' \
        -e 's/deny \(incoming\)/拒绝 (入站)/g' \
        -e 's/allow \(incoming\)/允许 (入站)/g' \
        -e 's/reject \(incoming\)/驳回 (入站)/g' \
        -e 's/allow \(outgoing\)/允许 (出站)/g' \
        -e 's/deny \(outgoing\)/拒绝 (出站)/g' \
        -e 's/reject \(outgoing\)/驳回 (出站)/g' \
        -e 's/disabled \(routed\)/禁用 (路由)/g' \
        -e 's/allow \(routed\)/允许 (路由)/g' \
        -e 's/deny \(routed\)/拒绝 (路由)/g' \
        -e 's/^New profiles: skip/新配置文件：跳过/g' \
        -e 's/^New profiles: /新配置文件：/g' \
        -e 's/^([[:space:]]*)To([[:space:]]+)Action([[:space:]]+)From/\1目标端口\2动作\3来源/g' \
        -e 's/ALLOW IN/允许入站/g' \
        -e 's/ALLOW OUT/允许出站/g' \
        -e 's/ALLOW FWD/允许转发/g' \
        -e 's/DENY IN/拒绝入站/g' \
        -e 's/DENY OUT/拒绝出站/g' \
        -e 's/DENY FWD/拒绝转发/g' \
        -e 's/REJECT IN/驳回入站/g' \
        -e 's/REJECT OUT/驳回出站/g' \
        -e 's/LIMIT IN/限速入站/g' \
        -e 's/LIMIT OUT/限速出站/g' \
        -e 's/([[:space:]])ALLOW([[:space:]]|$)/\1允许\2/g' \
        -e 's/([[:space:]])DENY([[:space:]]|$)/\1拒绝\2/g' \
        -e 's/([[:space:]])REJECT([[:space:]]|$)/\1驳回\2/g' \
        -e 's/([[:space:]])LIMIT([[:space:]]|$)/\1限速\2/g' \
        -e 's/Anywhere \(v6\)/任何位置 (IPv6)/g' \
        -e 's/Anywhere/任何位置/g' \
        -e 's/\(v6\)/(IPv6)/g' \
        -e 's/^Rules updated \(v6\)/规则已更新 (IPv6)/g' \
        -e 's/^Rules updated/规则已更新/g' \
        -e 's/^Rule updated \(v6\)/规则已更新 (IPv6)/g' \
        -e 's/^Rule updated/规则已更新/g' \
        -e 's/^Rule added \(v6\)/规则已添加 (IPv6)/g' \
        -e 's/^Rule added/规则已添加/g' \
        -e 's/^Skipping adding existing rule \(v6\)/规则已存在，已跳过 (IPv6)/g' \
        -e 's/^Skipping adding existing rule/规则已存在，已跳过/g' \
        -e 's/^Rule deleted \(v6\)/规则已删除 (IPv6)/g' \
        -e 's/^Rule deleted/规则已删除/g' \
        -e 's/^Could not delete non-existent rule \(v6\)/无法删除不存在的规则 (IPv6)/g' \
        -e 's/^Could not delete non-existent rule/无法删除不存在的规则/g' \
        -e 's/^Firewall is active and enabled on system startup/防火墙已启用，并已设置为开机自启/g' \
        -e 's/^Firewall stopped and disabled on system startup/防火墙已禁用，并已取消开机自启/g' \
        -e 's/^Firewall reloaded/防火墙规则已重载/g' \
        -e 's/^Firewall not enabled \(skipping reload\)/防火墙未启用（已跳过重载）/g' \
        -e 's/^WARN:/警告：/g' \
        -e 's/^ERROR:/错误：/g'
}

# 固定 LC_ALL=C，避免系统为中文 locale 时原生 ufw 输出差异导致状态判断或翻译失效
run_ufw_raw() {
    LC_ALL=C "$REAL_UFW" "$@"
}

run_ufw_cn() {
    local output rc=0
    output="$(run_ufw_raw "$@" 2>&1)" || rc=$?
    if [[ -n "$output" ]]; then
        echo "$output" | translate_ufw_output
    fi
    return "$rc"
}

# 综合识别当前 SSH 端口（防止自定义 SSH 端口启用防火墙后失联）
detect_ssh_ports() {
    local ports=""

    if [[ -n "${SSH_CONNECTION:-}" ]]; then
        local conn_port
        conn_port="$(echo "$SSH_CONNECTION" | awk '{print $4}')"
        if [[ "$conn_port" =~ ^[0-9]+$ ]]; then
            ports+="${conn_port}"$'\n'
        fi
    fi

    if command -v ss >/dev/null 2>&1; then
        local ss_ports
        ss_ports="$(ss -tlnp 2>/dev/null | awk '/"sshd"/{print $4}' | sed -E 's/.*:([0-9]+)$/\1/' | grep -E '^[0-9]+$' || true)"
        [[ -n "$ss_ports" ]] && ports+="${ss_ports}"$'\n'
    elif command -v netstat >/dev/null 2>&1; then
        local ns_ports
        ns_ports="$(netstat -tlnp 2>/dev/null | awk '/sshd/{print $4}' | sed -E 's/.*:([0-9]+)$/\1/' | grep -E '^[0-9]+$' || true)"
        [[ -n "$ns_ports" ]] && ports+="${ns_ports}"$'\n'
    fi

    local cfg_ports
    cfg_ports="$(grep -hEi '^[[:space:]]*Port[[:space:]]+[0-9]+' /etc/ssh/sshd_config /etc/ssh/sshd_config.d/*.conf 2>/dev/null | awk '{print $2}' | grep -E '^[0-9]+$' || true)"
    [[ -n "$cfg_ports" ]] && ports+="${cfg_ports}"$'\n'

    # 兼容 Ubuntu 22.04+ / Debian 12+ 使用 systemd ssh.socket 自定义监听端口
    local socket_ports
    socket_ports="$(grep -hEi '^[[:space:]]*ListenStream[[:space:]]*=' /etc/systemd/system/ssh.socket.d/*.conf /lib/systemd/system/ssh.socket /usr/lib/systemd/system/ssh.socket 2>/dev/null | sed -E 's/.*[:=][[:space:]]*([0-9]+)[[:space:]]*$/\1/' | grep -E '^[0-9]+$' || true)"
    [[ -n "$socket_ports" ]] && ports+="${socket_ports}"$'\n'

    ports="$(echo "$ports" | grep -E '^[0-9]+$' | sort -nu || true)"
    if [[ -z "$ports" ]]; then
        echo "22"
    else
        echo "$ports"
    fi
}

ensure_ssh_ports_allowed() {
    local ssh_port
    while IFS= read -r ssh_port; do
        [[ -z "$ssh_port" ]] && continue
        run_ufw_raw allow "${ssh_port}/tcp" >/dev/null 2>&1 || true
        echo -e "${green}已放行 SSH 端口：${ssh_port}/tcp${plain}"
    done < <(detect_ssh_ports)
}

# 校验单个端口或端口范围（1-65535，强制十进制防止前导零八进制报错）
validate_port_item() {
    local item="$1"
    if [[ "$item" =~ ^[0-9]+$ ]]; then
        (( 10#$item >= 1 && 10#$item <= 65535 )) && return 0
        return 1
    elif [[ "$item" =~ ^([0-9]+)-([0-9]+)$ ]]; then
        local s="${BASH_REMATCH[1]}"
        local e="${BASH_REMATCH[2]}"
        (( 10#$s >= 1 && 10#$s <= 65535 && 10#$e >= 1 && 10#$e <= 65535 && 10#$s < 10#$e )) && return 0
        return 1
    fi
    return 1
}

# 1. 安装并初始化防火墙（移植自 3x-ui install_firewall，移除 3x-ui 专属端口并增加自定义 SSH 保护）
install_firewall() {
    if ! find_real_ufw >/dev/null 2>&1; then
        echo -e "${yellow}未检测到 ufw 防火墙，正在安装...${plain}"
        if command -v apt-get >/dev/null 2>&1; then
            export DEBIAN_FRONTEND=noninteractive
            apt-get update -y || true
            apt-get install -y --no-install-recommends ufw || apt-get install -y ufw
        elif command -v dnf >/dev/null 2>&1; then
            if ! dnf install -y ufw; then
                dnf install -y epel-release || true
                dnf makecache -y || true
                dnf install -y ufw
            fi
        elif command -v yum >/dev/null 2>&1; then
            if ! yum install -y ufw; then
                yum install -y epel-release || true
                yum makecache fast -y || yum makecache -y || true
                yum install -y ufw
            fi
        elif command -v pacman >/dev/null 2>&1; then
            pacman -Sy --noconfirm ufw
        elif command -v zypper >/dev/null 2>&1; then
            zypper --non-interactive refresh || true
            zypper --non-interactive install ufw
        elif command -v apk >/dev/null 2>&1; then
            apk update || true
            apk add --no-cache ufw
        else
            echo -e "${red}不支持当前系统的包管理器，请手动安装 ufw。${plain}"
            return 1
        fi
        REAL_UFW="$(find_real_ufw || true)"
    else
        echo -e "${green}ufw 防火墙已安装。${plain}"
    fi

    if run_ufw_raw status | grep -q "Status: active"; then
        echo -e "${green}防火墙已处于启用状态。${plain}"
    else
        echo -e "${yellow}正在初始化并启用防火墙...${plain}"
        # 放行基础必要端口（自动兼容自定义 SSH 端口，防止失联）
        run_ufw_raw allow ssh >/dev/null 2>&1 || true
        ensure_ssh_ports_allowed
        run_ufw_cn allow http
        run_ufw_cn allow https

        # 启用防火墙
        run_ufw_cn --force enable
    fi
}

# 3. 开放端口（移植自 3x-ui open_ports，支持逗号分隔与连字符范围）
open_ports() {
    local ports
    read -rp "请输入要开放的端口（例如 80,443,2053 或范围 400-500，直接回车取消）: " ports
    ports="${ports// /}"
    [[ -z "$ports" ]] && return 0

    if ! [[ "$ports" =~ ^([0-9]+|[0-9]+-[0-9]+)(,([0-9]+|[0-9]+-[0-9]+))*$ ]]; then
        echo -e "${red}错误：输入格式无效，请输入逗号分隔的端口或端口范围（例如 80,443,2053 或 400-500）。${plain}" >&2
        return 1
    fi

    local -a PORT_LIST=()
    IFS=',' read -ra PORT_LIST <<< "$ports"

    local port start_port end_port
    for port in "${PORT_LIST[@]}"; do
        if ! validate_port_item "$port"; then
            echo -e "${red}错误：端口或范围无效：${port}（有效范围 1-65535，且起始端口须小于结束端口）。${plain}" >&2
            return 1
        fi
    done

    for port in "${PORT_LIST[@]}"; do
        if [[ "$port" == *-* ]]; then
            start_port="${port%-*}"
            end_port="${port#*-}"
            run_ufw_cn allow "${start_port}:${end_port}/tcp"
            run_ufw_cn allow "${start_port}:${end_port}/udp"
        else
            run_ufw_cn allow "$port"
        fi
    done

    echo -e "${green}已开放以下端口：${plain}"
    local status_out
    status_out="$(run_ufw_raw status 2>/dev/null || true)"
    for port in "${PORT_LIST[@]}"; do
        if [[ "$port" == *-* ]]; then
            start_port="${port%-*}"
            end_port="${port#*-}"
            echo "$status_out" | grep -q "${start_port}:${end_port}" && echo "  - ${start_port}-${end_port} (TCP/UDP)"
        else
            echo "$status_out" | grep -qE "(^|[[:space:]])${port}(/| |$)" && echo "  - ${port}"
        fi
    done
}

# 4. 删除端口规则（移植自 3x-ui delete_ports，修复按编号批量删除时的序号漂移 Bug）
delete_ports() {
    echo -e "${cyan}当前 UFW 规则列表：${plain}"
    local numbered_out
    numbered_out="$(run_ufw_raw status numbered 2>/dev/null || true)"
    echo "$numbered_out" | translate_ufw_output
    echo ""

    echo "请选择删除方式："
    echo "1) 按规则编号删除"
    echo "2) 按端口号删除"
    local del_choice
    read -rp "请输入选项（1 或 2，直接回车取消）: " del_choice
    [[ -z "$del_choice" ]] && return 0

    if [[ "$del_choice" == "1" ]]; then
        local rule_numbers
        read -rp "请输入要删除的规则编号（多个用逗号分隔，例如 1,2,3）: " rule_numbers
        rule_numbers="${rule_numbers// /}"
        [[ -z "$rule_numbers" ]] && return 0

        if ! [[ "$rule_numbers" =~ ^([0-9]+)(,[0-9]+)*$ ]]; then
            echo -e "${red}错误：输入格式无效，请输入逗号分隔的规则编号（例如 1,2,3）。${plain}" >&2
            return 1
        fi

        # 去重并从大到小倒序排列，避免删除靠前编号后导致后续编号漂移误删
        local -a SORTED_NUMBERS=()
        local _num
        while IFS= read -r _num; do
            [[ -n "$_num" ]] && SORTED_NUMBERS+=("$_num")
        done < <(echo "$rule_numbers" | tr ',' '\n' | sort -nr -u)

        local rule_number target_line ssh_p is_ssh_rule force_yes
        for rule_number in "${SORTED_NUMBERS[@]}"; do
            [[ -z "$rule_number" ]] && continue
            target_line="$(echo "$numbered_out" | grep -E "^\[[[:space:]]*${rule_number}\]" || true)"
            if [[ -z "$target_line" ]]; then
                echo -e "${yellow}跳过：未找到编号 [${rule_number}] 的规则。${plain}"
                continue
            fi

            # 检查是否命中当前 SSH 端口，命中则强警告二次确认
            is_ssh_rule=0
            while IFS= read -r ssh_p; do
                [[ -z "$ssh_p" ]] && continue
                if echo "$target_line" | grep -qE "(^|[^0-9])${ssh_p}(/tcp|[^0-9]|$)"; then
                    is_ssh_rule=1
                    break
                fi
            done < <(detect_ssh_ports)

            if (( is_ssh_rule == 1 )); then
                echo -e "${red}[防失联警告] 规则 [${rule_number}] 涉及当前 SSH 端口：${target_line}${plain}"
                read -rp "确认删除该 SSH 规则吗？请输入大写的 YES 确认（其他任意键跳过）: " force_yes
                if [[ "$force_yes" != "YES" ]]; then
                    echo -e "${yellow}已跳过规则 [${rule_number}]。${plain}"
                    continue
                fi
            fi

            if run_ufw_cn --force delete "$rule_number"; then
                echo -e "${green}已删除规则编号 ${rule_number}。${plain}"
            else
                echo -e "${red}删除规则编号 ${rule_number} 失败。${plain}"
            fi
        done

        echo -e "${green}所选规则处理完毕。${plain}"

    elif [[ "$del_choice" == "2" ]]; then
        local ports
        read -rp "请输入要删除放行的端口（例如 80,443,2053 或范围 400-500）: " ports
        ports="${ports// /}"
        [[ -z "$ports" ]] && return 0

        if ! [[ "$ports" =~ ^([0-9]+|[0-9]+-[0-9]+)(,([0-9]+|[0-9]+-[0-9]+))*$ ]]; then
            echo -e "${red}错误：输入格式无效，请输入逗号分隔的端口或端口范围（例如 80,443,2053 或 400-500）。${plain}" >&2
            return 1
        fi

        local -a PORT_LIST=()
        IFS=',' read -ra PORT_LIST <<< "$ports"

        local port start_port end_port
        for port in "${PORT_LIST[@]}"; do
            if ! validate_port_item "$port"; then
                echo -e "${red}错误：端口或范围无效：${port}。${plain}" >&2
                return 1
            fi
        done

        for port in "${PORT_LIST[@]}"; do
            if [[ "$port" == *-* ]]; then
                start_port="${port%-*}"
                end_port="${port#*-}"
                run_ufw_raw --force delete allow "${start_port}:${end_port}/tcp" >/dev/null 2>&1 || true
                run_ufw_raw --force delete allow "${start_port}:${end_port}/udp" >/dev/null 2>&1 || true
            else
                run_ufw_raw --force delete allow "$port" >/dev/null 2>&1 || true
                run_ufw_raw --force delete allow "${port}/tcp" >/dev/null 2>&1 || true
                run_ufw_raw --force delete allow "${port}/udp" >/dev/null 2>&1 || true
            fi
        done

        echo -e "${green}已尝试删除以下端口规则：${plain}"
        local status_out
        status_out="$(run_ufw_raw status 2>/dev/null || true)"
        for port in "${PORT_LIST[@]}"; do
            if [[ "$port" == *-* ]]; then
                start_port="${port%-*}"
                end_port="${port#*-}"
                echo "$status_out" | grep -q "${start_port}:${end_port}" || echo "  - ${start_port}-${end_port}"
            else
                echo "$status_out" | grep -qE "(^|[[:space:]])${port}(/| |$)" || echo "  - ${port}"
            fi
        done
    else
        echo -e "${red}错误：无效选项，请输入 1 或 2。${plain}" >&2
        return 1
    fi
}

# 5. 启用防火墙（自动确保当前 SSH 端口已放行，中文确认防失联）
enable_firewall() {
    ensure_ssh_ports_allowed
    local confirm
    read -rp "此操作可能会影响现有 SSH 连接（已自动放行当前 SSH 端口），是否确认启用防火墙？[y/N]: " confirm
    if [[ "$confirm" =~ ^[Yy]$ ]]; then
        run_ufw_cn --force enable
    else
        echo -e "${yellow}已取消启用防火墙。${plain}"
    fi
}

# 6. 禁用防火墙
disable_firewall() {
    run_ufw_cn disable
}

# 8. 卸载本菜单脚本（还原原生 ufw）
uninstall_menu() {
    echo -e "${yellow}此操作仅删除包装脚本 ${WRAPPER_SELF} 及软链 ${MENU_LINK}，还原系统原生 ${REAL_UFW} 命令。${plain}"
    echo "不会卸载系统自带的 ufw，也不会改动现有防火墙规则。"
    local confirm
    read -rp "确认卸载中文菜单脚本吗？[y/N]: " confirm
    if [[ "$confirm" =~ ^[Yy]$ ]]; then
        rm -f "$WRAPPER_SELF" "$MENU_LINK"
        echo -e "${green}卸载完成！系统原生 ufw 已还原。${plain}"
        echo -e "提示：当前终端可执行 ${cyan}hash -r${plain} 刷新命令缓存。"
        exit 0
    else
        echo "已取消。"
    fi
}

# 主菜单（移植自 3x-ui firewall_menu，改为循环避免递归）
firewall_menu() {
    while true; do
        echo ""
        echo -e "${cyan}========== UFW 防火墙管理菜单 (3x-ui 中文移植版) ==========${plain}"
        echo -e "${green}\t1.${plain} ${green}安装${plain}并初始化防火墙"
        echo -e "${green}\t2.${plain} 端口规则列表 [带编号]"
        echo -e "${green}\t3.${plain} ${green}开放${plain}端口 (支持批量 80,443 或范围 400-500)"
        echo -e "${green}\t4.${plain} ${red}删除${plain}端口规则 (按编号 / 按端口)"
        echo -e "${green}\t5.${plain} ${green}启用${plain}防火墙 (自动保护当前 SSH 端口)"
        echo -e "${green}\t6.${plain} ${red}禁用${plain}防火墙"
        echo -e "${green}\t7.${plain} 防火墙详细状态"
        echo -e "${green}\t8.${plain} ${yellow}卸载${plain}本菜单脚本 (还原原生 ufw)"
        echo -e "${green}\t0.${plain} 退出"
        echo -e "${cyan}===========================================================${plain}"
        local choice
        read -rp "请选择操作 [0-8]: " choice
        case "$choice" in
            0)
                exit 0
                ;;
            1)
                install_firewall
                ;;
            2)
                run_ufw_cn status numbered
                ;;
            3)
                open_ports
                ;;
            4)
                delete_ports
                ;;
            5)
                enable_firewall
                ;;
            6)
                disable_firewall
                ;;
            7)
                run_ufw_cn status verbose
                ;;
            8)
                uninstall_menu
                ;;
            *)
                echo -e "${red}无效选项，请输入 0-8 之间的数字。${plain}\n"
                ;;
        esac
    done
}

firewall_menu
WRAPPER_EOF

    chmod 755 "$WRAPPER_PATH"
    ln -sf "$WRAPPER_PATH" "$MENU_LINK_PATH"
    LOGI "智能包装脚本已部署到：${WRAPPER_PATH}（备用命令：${MENU_LINK_PATH}）"
}

check_path_priority() {
    local resolved
    hash -r 2>/dev/null || true
    resolved="$(command -v ufw 2>/dev/null || true)"
    if [[ "$resolved" != "$WRAPPER_PATH" ]]; then
        LOGW "当前 PATH 中 ufw 指向 ${resolved:-未知}，而非 ${WRAPPER_PATH}。"
        LOGW "请确认 /usr/local/bin 在 PATH 中位于 /usr/sbin 之前，或直接执行 ${cyan}ufw-menu${plain} 进入菜单。"
    fi
}

main() {
    echo -e "${cyan}===========================================================${plain}"
    echo -e "     UFW 防火墙中文管理脚本 (移植自 MHSanaei/3x-ui)"
    echo -e "${cyan}===========================================================${plain}"
    check_root
    install_ufw_pkg
    deploy_wrapper
    check_path_priority
    check_firewalld_conflict
    echo ""
    echo -e "${green}安装完成！${plain}（安装阶段未擅自启用防火墙，不影响当前 SSH 连接）"
    echo -e "现在直接输入 ${green}ufw${plain}（或 ${green}ufw-menu${plain}）回车即可进入中文防火墙管理菜单。"
    echo -e "若当前终端未立即生效，请先执行一次 ${cyan}hash -r${plain} 后再输入 ${green}ufw${plain}。"
    echo -e "带参数命令（如 ${cyan}ufw status${plain}）仍原样透传给系统原生 ufw。"
}

main "$@"

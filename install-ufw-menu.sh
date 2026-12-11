#!/usr/bin/env bash
# ==============================================================================
# UFW 中文交互防火墙管理脚本 - 一键安装程序
#
# 上游出处：基于 MHSanaei/3x-ui (https://github.com/MHSanaei/3x-ui)
#           x-ui.sh 中的 UFW 防火墙管理模块独立移植并全面汉化
# 开源协议：GNU General Public License v3.0 (GPL-3.0)
#
# 功能说明：
#   1. 自动检测并安装系统原生 ufw（兼容 Debian/Ubuntu 及 CentOS/Rocky/AlmaLinux）
#   2. 部署智能包装命令 /usr/local/bin/ufw：
#      - 直接输入 `ufw` 回车 -> 启动 3x-ui 风格中文防火墙管理菜单
#      - 带参数输入（如 `ufw status`）-> 原样透传给系统原生 ufw
#   3. 移植改进：
#      - 移除 3x-ui 专属端口(2053/2096)，增加自定义 SSH 端口自动识别与防失联放行
#      - 修复原版按编号批量删除时的序号漂移误删 Bug（改为去重倒序删除）
#      - 修复输入非法格式时直接退出脚本的问题，改为提示后返回菜单
# ==============================================================================

set -euo pipefail

red='\033[0;31m'
green='\033[0;32m'
yellow='\033[0;33m'
blue='\033[0;34m'
plain='\033[0m'

WRAPPER_PATH="/usr/local/bin/ufw"
REAL_UFW_BIN=""

LOGI() { echo -e "${green}[信息]${plain} $*"; }
LOGW() { echo -e "${yellow}[警告]${plain} $*"; }
LOGE() { echo -e "${red}[错误]${plain} $*" >&2; }

check_root() {
    if [[ "${EUID:-$(id -u)}" -ne 0 ]]; then
        LOGE "请使用 root 权限运行本安装脚本（例如使用 sudo bash 运行）"
        exit 1
    fi
}

find_real_ufw() {
    local candidate
    for candidate in /usr/sbin/ufw /sbin/ufw /usr/bin/ufw; do
        if [[ -x "$candidate" && "$candidate" != "$WRAPPER_PATH" ]]; then
            REAL_UFW_BIN="$candidate"
            return 0
        fi
    done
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
        apt-get update -y
        apt-get install -y ufw
    elif command -v dnf >/dev/null 2>&1; then
        dnf install -y epel-release >/dev/null 2>&1 || true
        dnf install -y ufw
    elif command -v yum >/dev/null 2>&1; then
        yum install -y epel-release >/dev/null 2>&1 || true
        yum install -y ufw
    else
        LOGE "未识别的包管理器（仅支持 apt / dnf / yum），请先手动安装 ufw 后重试。"
        exit 1
    fi

    if ! find_real_ufw; then
        LOGE "ufw 安装失败，未在 /usr/sbin/ufw 或 /sbin/ufw 找到可执行文件。"
        exit 1
    fi
    LOGI "原生 ufw 安装完成：${REAL_UFW_BIN}"
}

deploy_wrapper() {
    mkdir -p "$(dirname "$WRAPPER_PATH")"

    cat <<'WRAPPER_EOF' > "$WRAPPER_PATH"
#!/usr/bin/env bash
# ==============================================================================
# UFW 中文防火墙管理菜单（移植并汉化自 MHSanaei/3x-ui）
# 开源协议：GNU General Public License v3.0 (GPL-3.0)
#
# - 无参数输入 `ufw` 回车：进入中文防火墙管理菜单
# - 带参数输入 `ufw ...` ：原样透传给系统原生 ufw
# ==============================================================================

set -u

WRAPPER_SELF="/usr/local/bin/ufw"

find_real_ufw() {
    local candidate
    for candidate in /usr/sbin/ufw /sbin/ufw /usr/bin/ufw; do
        if [[ -x "$candidate" && "$candidate" != "$WRAPPER_SELF" ]]; then
            echo "$candidate"
            return 0
        fi
    done
    return 1
}

REAL_UFW="$(find_real_ufw || true)"
if [[ -z "$REAL_UFW" ]]; then
    echo "错误：未找到系统原生 ufw（/usr/sbin/ufw 或 /sbin/ufw），请先安装 ufw。" >&2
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
blue='\033[0;34m'
yellow='\033[0;33m'
plain='\033[0m'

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
        "$REAL_UFW" allow "${ssh_port}/tcp" >/dev/null 2>&1 || true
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
            apt-get update -y
            apt-get install -y ufw
        elif command -v dnf >/dev/null 2>&1; then
            dnf install -y epel-release >/dev/null 2>&1 || true
            dnf install -y ufw
        elif command -v yum >/dev/null 2>&1; then
            yum install -y epel-release >/dev/null 2>&1 || true
            yum install -y ufw
        else
            echo -e "${red}不支持当前系统的包管理器，请手动安装 ufw。${plain}"
            return 1
        fi
        REAL_UFW="$(find_real_ufw || true)"
    else
        echo -e "${green}ufw 防火墙已安装。${plain}"
    fi

    if "$REAL_UFW" status | grep -q "Status: active"; then
        echo -e "${green}防火墙已处于启用状态。${plain}"
    else
        echo -e "${yellow}正在初始化并启用防火墙...${plain}"
        # 放行基础必要端口（自动兼容自定义 SSH 端口，防止失联）
        "$REAL_UFW" allow ssh >/dev/null 2>&1 || true
        ensure_ssh_ports_allowed
        "$REAL_UFW" allow http
        "$REAL_UFW" allow https

        # 启用防火墙
        "$REAL_UFW" --force enable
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
            "$REAL_UFW" allow "${start_port}:${end_port}/tcp"
            "$REAL_UFW" allow "${start_port}:${end_port}/udp"
        else
            "$REAL_UFW" allow "$port"
        fi
    done

    echo -e "${green}已开放以下端口：${plain}"
    local status_out
    status_out="$("$REAL_UFW" status 2>/dev/null || true)"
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
    echo -e "${blue}当前 UFW 规则列表：${plain}"
    local numbered_out
    numbered_out="$("$REAL_UFW" status numbered 2>/dev/null || true)"
    echo "$numbered_out"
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
        mapfile -t SORTED_NUMBERS < <(echo "$rule_numbers" | tr ',' '\n' | sort -nr -u)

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

            if "$REAL_UFW" --force delete "$rule_number"; then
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
                "$REAL_UFW" --force delete allow "${start_port}:${end_port}/tcp" >/dev/null 2>&1 || true
                "$REAL_UFW" --force delete allow "${start_port}:${end_port}/udp" >/dev/null 2>&1 || true
            else
                "$REAL_UFW" --force delete allow "$port" >/dev/null 2>&1 || true
                "$REAL_UFW" --force delete allow "${port}/tcp" >/dev/null 2>&1 || true
                "$REAL_UFW" --force delete allow "${port}/udp" >/dev/null 2>&1 || true
            fi
        done

        echo -e "${green}已尝试删除以下端口规则：${plain}"
        local status_out
        status_out="$("$REAL_UFW" status 2>/dev/null || true)"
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

# 5. 启用防火墙（自动确保当前 SSH 端口已放行防失联）
enable_firewall() {
    ensure_ssh_ports_allowed
    "$REAL_UFW" enable
}

# 8. 卸载本菜单脚本（还原原生 ufw）
uninstall_menu() {
    echo -e "${yellow}此操作仅删除包装脚本 ${WRAPPER_SELF}，还原系统原生 ${REAL_UFW} 命令。${plain}"
    echo "不会卸载系统自带的 ufw，也不会改动现有防火墙规则。"
    local confirm
    read -rp "确认卸载中文菜单脚本吗？[y/N]: " confirm
    if [[ "$confirm" =~ ^[Yy]$ ]]; then
        rm -f "$WRAPPER_SELF"
        echo -e "${green}卸载完成！系统原生 ufw 已还原。${plain}"
        echo -e "提示：当前终端可执行 ${blue}hash -r${plain} 刷新命令缓存。"
        exit 0
    else
        echo "已取消。"
    fi
}

# 主菜单（移植自 3x-ui firewall_menu，改为循环避免递归）
firewall_menu() {
    while true; do
        echo ""
        echo -e "${blue}========== UFW 防火墙管理菜单 (3x-ui 中文移植版) ==========${plain}"
        echo -e "${green}\t1.${plain} ${green}安装${plain}并初始化防火墙"
        echo -e "${green}\t2.${plain} 端口规则列表 [带编号]"
        echo -e "${green}\t3.${plain} ${green}开放${plain}端口 (支持批量 80,443 或范围 400-500)"
        echo -e "${green}\t4.${plain} ${red}删除${plain}端口规则 (按编号 / 按端口)"
        echo -e "${green}\t5.${plain} ${green}启用${plain}防火墙 (自动保护当前 SSH 端口)"
        echo -e "${green}\t6.${plain} ${red}禁用${plain}防火墙"
        echo -e "${green}\t7.${plain} 防火墙详细状态"
        echo -e "${green}\t8.${plain} ${yellow}卸载${plain}本菜单脚本 (还原原生 ufw)"
        echo -e "${green}\t0.${plain} 退出"
        echo -e "${blue}===========================================================${plain}"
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
                "$REAL_UFW" status numbered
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
                "$REAL_UFW" disable
                ;;
            7)
                "$REAL_UFW" status verbose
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
    LOGI "智能包装脚本已部署到：${WRAPPER_PATH}"
}

check_path_priority() {
    local resolved
    hash -r 2>/dev/null || true
    resolved="$(command -v ufw 2>/dev/null || true)"
    if [[ "$resolved" != "$WRAPPER_PATH" ]]; then
        LOGW "当前 PATH 中 ufw 指向 ${resolved:-未知}，而非 ${WRAPPER_PATH}。"
        LOGW "请确认 /usr/local/bin 在 PATH 中位于 /usr/sbin 之前，或直接执行 ${WRAPPER_PATH}。"
    fi
}

main() {
    echo -e "${blue}===========================================================${plain}"
    echo -e "     UFW 防火墙中文管理脚本 (移植自 MHSanaei/3x-ui)"
    echo -e "${blue}===========================================================${plain}"
    check_root
    install_ufw_pkg
    deploy_wrapper
    check_path_priority
    echo ""
    echo -e "${green}安装完成！${plain}（安装阶段未擅自启用防火墙，不影响当前 SSH 连接）"
    echo -e "现在直接输入 ${green}ufw${plain} 回车即可进入中文防火墙管理菜单。"
    echo -e "若当前终端未立即生效，请先执行一次 ${blue}hash -r${plain} 后再输入 ${green}ufw${plain}。"
    echo -e "带参数命令（如 ${blue}ufw status${plain}）仍原样透传给系统原生 ufw。"
}

main "$@"

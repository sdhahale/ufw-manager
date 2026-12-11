#!/usr/bin/env bash
# ==============================================================================
# UFW 极简中文交互管理脚本一键安装器
# 功能：
#   1. 自动检测并安装系统原生 ufw（兼容 Debian/Ubuntu 及 RHEL 系）
#   2. 部署智能包装命令 /usr/local/bin/ufw：
#      - 直接输入 `ufw` 回车 -> 启动中文交互式管理菜单
#      - 带参数输入（如 `ufw status`）-> 原样透传给系统原生 ufw
#   3. 内置完整防失联保护（自动识别 SSH 端口、强制放行、删除强警告拦截、监听端口扫描）
#   4. 安装阶段不擅自启用防火墙，随时可在菜单中一键卸载还原原生 ufw
# ==============================================================================

set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

WRAPPER_PATH="/usr/local/bin/ufw"
REAL_UFW_BIN=""

info()  { echo -e "${CYAN}[信息]${NC} $*"; }
ok()    { echo -e "${GREEN}[成功]${NC} $*"; }
warn()  { echo -e "${YELLOW}[警告]${NC} $*"; }
error() { echo -e "${RED}[错误]${NC} $*" >&2; }

check_root() {
    if [[ "${EUID:-$(id -u)}" -ne 0 ]]; then
        error "请使用 root 权限运行本安装脚本（例如使用 sudo bash 运行）"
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

install_ufw_if_missing() {
    if find_real_ufw; then
        ok "检测到系统已安装原生 ufw：${REAL_UFW_BIN}"
        return 0
    fi

    info "未检测到系统 ufw，正在自动安装..."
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
        error "未识别的包管理器（仅支持 apt / dnf / yum），请先手动安装 ufw 后重试。"
        exit 1
    fi

    if ! find_real_ufw; then
        error "ufw 安装似乎未完成，未在 /usr/sbin/ufw 或 /sbin/ufw 找到可执行文件。"
        exit 1
    fi
    ok "原生 ufw 安装完成：${REAL_UFW_BIN}"
}

deploy_wrapper() {
    mkdir -p "$(dirname "$WRAPPER_PATH")"

    cat <<'WRAPPER_EOF' > "$WRAPPER_PATH"
#!/usr/bin/env bash
# ==============================================================================
# UFW 智能包装与中文交互管理菜单
# - 无参数运行 `ufw`：进入中文交互管理界面
# - 带参数运行 `ufw ...`：原样透传给系统原生 ufw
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

# 只要带有任意参数，或非交互式标准输入，直接原样透传给原生 ufw
if [[ $# -gt 0 || ! -t 0 ]]; then
    exec "$REAL_UFW" "$@"
fi

# 以下为交互式中文管理菜单，需要 root 权限
if [[ "${EUID:-$(id -u)}" -ne 0 ]]; then
    if command -v sudo >/dev/null 2>&1; then
        exec sudo "$WRAPPER_SELF"
    else
        echo "错误：管理防火墙需要 root 权限，请使用 root 用户运行。" >&2
        exit 1
    fi
fi

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

pause() {
    echo ""
    read -r -p "按回车键继续..." _
}

# 综合识别当前 SSH 端口（去重输出，每行一个端口号）
detect_ssh_ports() {
    local ports=""

    # 1. 从当前 SSH 会话环境变量获取（最准确，代表当前正在连接的端口）
    if [[ -n "${SSH_CONNECTION:-}" ]]; then
        local conn_port
        conn_port="$(echo "$SSH_CONNECTION" | awk '{print $4}')"
        if [[ "$conn_port" =~ ^[0-9]+$ ]]; then
            ports+="${conn_port}"$'\n'
        fi
    fi

    # 2. 从实时监听进程获取 sshd 端口
    if command -v ss >/dev/null 2>&1; then
        local ss_ports
        ss_ports="$(ss -tlnp 2>/dev/null | awk '/"sshd"/{print $4}' | sed -E 's/.*:([0-9]+)$/\1/' | grep -E '^[0-9]+$' || true)"
        [[ -n "$ss_ports" ]] && ports+="${ss_ports}"$'\n'
    elif command -v netstat >/dev/null 2>&1; then
        local ns_ports
        ns_ports="$(netstat -tlnp 2>/dev/null | awk '/sshd/{print $4}' | sed -E 's/.*:([0-9]+)$/\1/' | grep -E '^[0-9]+$' || true)"
        [[ -n "$ns_ports" ]] && ports+="${ns_ports}"$'\n'
    fi

    # 3. 从 sshd_config 及 sshd_config.d 解析 Port 配置
    local cfg_ports
    cfg_ports="$(grep -hEi '^[[:space:]]*Port[[:space:]]+[0-9]+' /etc/ssh/sshd_config /etc/ssh/sshd_config.d/*.conf 2>/dev/null | awk '{print $2}' | grep -E '^[0-9]+$' || true)"
    [[ -n "$cfg_ports" ]] && ports+="${cfg_ports}"$'\n'

    # 兜底：若以上均未检测到，默认 22
    ports="$(echo "$ports" | grep -E '^[0-9]+$' | sort -nu || true)"
    if [[ -z "$ports" ]]; then
        echo "22"
    else
        echo "$ports"
    fi
}

get_ufw_status_label() {
    local status_line
    status_line="$("$REAL_UFW" status 2>/dev/null | head -n 1 || true)"
    if echo "$status_line" | grep -qi "inactive"; then
        echo -e "${YELLOW}未启用 (inactive)${NC}"
    elif echo "$status_line" | grep -qi "active"; then
        echo -e "${GREEN}运行中 (active)${NC}"
    else
        echo -e "${RED}未知 / 异常${NC}"
    fi
}

get_rule_count() {
    "$REAL_UFW" status numbered 2>/dev/null | grep -cE '^\[[[:space:]]*[0-9]+\]' || true
}

# 校验端口（单端口 1-65535 或端口段 start:end，强制十进制避免前导零八进制报错）
validate_port_spec() {
    local spec="$1"
    if [[ "$spec" =~ ^[0-9]+$ ]]; then
        (( 10#$spec >= 1 && 10#$spec <= 65535 )) && return 0
        return 1
    elif [[ "$spec" =~ ^([0-9]+):([0-9]+)$ ]]; then
        local p1="${BASH_REMATCH[1]}"
        local p2="${BASH_REMATCH[2]}"
        (( 10#$p1 >= 1 && 10#$p1 <= 65535 && 10#$p2 >= 1 && 10#$p2 <= 65535 && 10#$p1 < 10#$p2 )) && return 0
        return 1
    fi
    return 1
}

# 判断某端口或端口段是否覆盖了指定目标端口
port_spec_covers() {
    local spec="$1"
    local target="$2"
    if [[ "$spec" =~ ^[0-9]+$ ]]; then
        (( 10#$spec == 10#$target )) && return 0
        return 1
    elif [[ "$spec" =~ ^([0-9]+):([0-9]+)$ ]]; then
        local p1="${BASH_REMATCH[1]}"
        local p2="${BASH_REMATCH[2]}"
        (( 10#$target >= 10#$p1 && 10#$target <= 10#$p2 )) && return 0
        return 1
    fi
    return 1
}

# 强制放行所有检测到的 SSH 端口
ensure_ssh_allowed() {
    local p
    echo -e "${CYAN}[防失联保护]${NC} 正在放行当前识别到的 SSH 端口..."
    while IFS= read -r p; do
        [[ -z "$p" ]] && continue
        "$REAL_UFW" allow "${p}/tcp" comment "SSH-Auto-Protect" >/dev/null 2>&1 || "$REAL_UFW" allow "${p}/tcp" >/dev/null 2>&1
        echo -e "  ${GREEN}✓${NC} 已放行 SSH 端口：${BOLD}${p}/tcp${NC}"
    done < <(detect_ssh_ports)
}

# 扫描并选择性放行当前监听端口
scan_and_allow_listening_ports() {
    echo -e "${CYAN}=== 扫描当前正在监听的端口 ===${NC}"
    local raw_lines=""
    if command -v ss >/dev/null 2>&1; then
        raw_lines="$(ss -tulnp 2>/dev/null | tail -n +2 | awk '
            {
                proto = tolower($1)
                if (proto ~ /^tcp/) proto = "tcp"
                else if (proto ~ /^udp/) proto = "udp"
                else next

                addr = $5
                # 排除仅本机回环监听的端口
                if (addr ~ /^127\./ || addr ~ /^\[::1\]/ || addr ~ /^::1:/) next

                n = split(addr, parts, ":")
                port = parts[n]
                if (port !~ /^[0-9]+$/) next

                proc = "-"
                for (i = 6; i <= NF; i++) {
                    if ($i ~ /users:\(\(/) {
                        proc = $i
                        gsub(/.*users:\(\("/, "", proc)
                        gsub(/".*/, "", proc)
                        break
                    }
                }
                print port "/" proto "\t" proc
            }
        ' | sort -t'/' -k1,1n -k2,2 -u || true)"
    elif command -v netstat >/dev/null 2>&1; then
        raw_lines="$(netstat -tulnp 2>/dev/null | awk '
            NR > 2 {
                proto = tolower($1)
                if (proto ~ /^tcp/) proto = "tcp"
                else if (proto ~ /^udp/) proto = "udp"
                else next

                addr = $4
                if (addr ~ /^127\./ || addr ~ /^::1:/) next

                n = split(addr, parts, ":")
                port = parts[n]
                if (port !~ /^[0-9]+$/) next

                proc = ($7 != "" ? $7 : "-")
                print port "/" proto "\t" proc
            }
        ' | sort -t'/' -k1,1n -k2,2 -u || true)"
    else
        echo -e "${YELLOW}未找到 ss 或 netstat 命令，无法自动扫描监听端口。${NC}"
        return 1
    fi

    if [[ -z "$raw_lines" ]]; then
        echo -e "${YELLOW}未扫描到对外监听的 TCP/UDP 端口。${NC}"
        return 0
    fi

    local -a items=()
    local -a procs=()
    local idx=0
    while IFS=$'\t' read -r port_proto proc_name; do
        [[ -z "$port_proto" ]] && continue
        idx=$((idx + 1))
        items+=("$port_proto")
        procs+=("${proc_name:--}")
        printf "  ${CYAN}[%2d]${NC} %-12s (进程: %s)\n" "$idx" "$port_proto" "${proc_name:--}"
    done <<< "$raw_lines"

    echo ""
    echo "请输入要放行的编号（多个用空格分隔，输入 a 全部放行，直接回车取消）："
    read -r -p "> " selection
    [[ -z "$selection" ]] && return 0

    if [[ "$selection" == "a" || "$selection" == "A" ]]; then
        local item
        for item in "${items[@]}"; do
            "$REAL_UFW" allow "$item" >/dev/null 2>&1 && echo -e "  ${GREEN}✓${NC} 已放行 ${item}"
        done
    else
        local num
        for num in $selection; do
            if [[ "$num" =~ ^[0-9]+$ ]] && (( 10#$num >= 1 && 10#$num <= idx )); then
                local target="${items[$((10#$num - 1))]}"
                "$REAL_UFW" allow "$target" >/dev/null 2>&1 && echo -e "  ${GREEN}✓${NC} 已放行 ${target}"
            else
                echo -e "  ${YELLOW}!${NC} 忽略无效编号：${num}"
            fi
        done
    fi
}

action_status() {
    clear
    echo -e "${CYAN}=== UFW 当前状态与规则列表 ===${NC}"
    echo ""
    "$REAL_UFW" status verbose
    echo ""
    echo -e "${CYAN}--- 带编号规则（删除时使用此编号） ---${NC}"
    "$REAL_UFW" status numbered
    pause
}

action_enable() {
    clear
    echo -e "${CYAN}=== 开启 UFW 防火墙（防失联保护） ===${NC}"
    echo ""
    echo -e "即将把默认策略设为：${BOLD}拒绝所有入站 (deny incoming) / 允许所有出站 (allow outgoing)${NC}"
    echo ""

    ensure_ssh_allowed
    echo ""

    read -r -p "是否顺带扫描当前监听的业务端口并选择放行？[Y/n]: " scan_ans
    if [[ -z "$scan_ans" || "$scan_ans" =~ ^[Yy]$ ]]; then
        echo ""
        scan_and_allow_listening_ports
        echo ""
    fi

    echo -e "${CYAN}[执行]${NC} 正在设置默认策略并启用 UFW..."
    "$REAL_UFW" default deny incoming >/dev/null
    "$REAL_UFW" default allow outgoing >/dev/null
    if "$REAL_UFW" --force enable; then
        echo -e "${GREEN}UFW 防火墙已成功启用！${NC}"
    else
        echo -e "${RED}UFW 启用失败，请检查内核 iptables/nftables 支持（如在 LXC 容器中需宿主机开启权限）。${NC}"
    fi
    pause
}

action_disable_or_reload() {
    clear
    echo -e "${CYAN}=== 关闭 / 重载防火墙 ===${NC}"
    echo ""
    echo "  1. 重载防火墙规则 (ufw reload)"
    echo "  2. 关闭防火墙 (ufw disable)"
    echo "  0. 返回主菜单"
    echo ""
    read -r -p "请选择 [0-2]: " sub
    case "$sub" in
        1)
            "$REAL_UFW" reload
            echo -e "${GREEN}规则已重载。${NC}"
            pause
            ;;
        2)
            read -r -p "确认关闭 UFW 防火墙吗？[y/N]: " confirm
            if [[ "$confirm" =~ ^[Yy]$ ]]; then
                "$REAL_UFW" disable
                echo -e "${YELLOW}UFW 防火墙已关闭。${NC}"
            else
                echo "已取消。"
            fi
            pause
            ;;
        *) return 0 ;;
    esac
}

action_port_rule() {
    local mode="$1" # allow 或 deny
    local mode_cn="放行"
    [[ "$mode" == "deny" ]] && mode_cn="拒绝"

    clear
    echo -e "${CYAN}=== ${mode_cn}端口 ===${NC}"
    echo ""
    echo "支持格式：单端口（如 443）或端口段（如 8000:8010）"
    read -r -p "请输入端口或端口段（直接回车返回）: " port_spec
    [[ -z "$port_spec" ]] && return 0

    if ! validate_port_spec "$port_spec"; then
        echo -e "${RED}端口格式无效！请输入 1-65535 的数字或 起始端口:结束端口（如 8000:8010）。${NC}"
        pause
        return 0
    fi

    # 如果尝试拒绝当前 SSH 端口（含端口段覆盖），强警告拦截
    if [[ "$mode" == "deny" ]]; then
        local ssh_p
        while IFS= read -r ssh_p; do
            [[ -z "$ssh_p" ]] && continue
            if port_spec_covers "$port_spec" "$ssh_p"; then
                echo -e "${RED}${BOLD}[高危拦截] ${port_spec} 包含当前 SSH 端口 (${ssh_p})，拒绝它会导致你立即失联！${NC}"
                read -r -p "如确定要继续，请手动输入大写的 YES：" force_yes
                if [[ "$force_yes" != "YES" ]]; then
                    echo "已取消操作。"
                    pause
                    return 0
                fi
            fi
        done < <(detect_ssh_ports)
    fi

    echo ""
    echo "请选择协议类型："
    echo "  1. TCP + UDP（端口段需分别添加，默认推荐）"
    echo "  2. 仅 TCP"
    echo "  3. 仅 UDP"
    read -r -p "请选择 [1-3，默认 1]: " proto_choice
    proto_choice="${proto_choice:-1}"

    case "$proto_choice" in
        1)
            if [[ "$port_spec" == *:* ]]; then
                "$REAL_UFW" "$mode" "${port_spec}/tcp"
                "$REAL_UFW" "$mode" "${port_spec}/udp"
            else
                "$REAL_UFW" "$mode" "$port_spec"
            fi
            ;;
        2)
            "$REAL_UFW" "$mode" "${port_spec}/tcp"
            ;;
        3)
            "$REAL_UFW" "$mode" "${port_spec}/udp"
            ;;
        *)
            echo -e "${YELLOW}无效选择，已取消。${NC}"
            pause
            return 0
            ;;
    esac

    echo -e "${GREEN}已完成${mode_cn}端口：${port_spec}${NC}"
    pause
}

action_delete_rule() {
    clear
    echo -e "${CYAN}=== 按编号删除规则 ===${NC}"
    echo ""
    local numbered_out
    numbered_out="$("$REAL_UFW" status numbered 2>/dev/null || true)"
    echo "$numbered_out"
    echo ""

    if ! echo "$numbered_out" | grep -qE '^\[[[:space:]]*[0-9]+\]'; then
        echo -e "${YELLOW}当前没有任何规则可删除。${NC}"
        pause
        return 0
    fi

    read -r -p "请输入要删除的规则编号（直接回车返回）: " rule_num
    [[ -z "$rule_num" ]] && return 0

    if [[ ! "$rule_num" =~ ^[0-9]+$ ]]; then
        echo -e "${RED}编号必须为正整数。${NC}"
        pause
        return 0
    fi

    local target_line
    target_line="$(echo "$numbered_out" | grep -E "^\[[[:space:]]*${rule_num}\]" || true)"
    if [[ -z "$target_line" ]]; then
        echo -e "${RED}未找到编号为 [${rule_num}] 的规则。${NC}"
        pause
        return 0
    fi

    echo -e "待删除规则：${YELLOW}${target_line}${NC}"

    # 检查是否命中当前 SSH 端口，若命中则强警告拦截
    local is_ssh_rule=0
    local ssh_p
    while IFS= read -r ssh_p; do
        [[ -z "$ssh_p" ]] && continue
        if echo "$target_line" | grep -qE "(^|[^0-9])${ssh_p}(/tcp|[^0-9]|$)"; then
            is_ssh_rule=1
            break
        fi
    done < <(detect_ssh_ports)

    if (( is_ssh_rule == 1 )); then
        echo ""
        echo -e "${RED}${BOLD}============================================================${NC}"
        echo -e "${RED}${BOLD}[防失联强警告] 该规则涉及当前 SSH 端口！删除后可能立即失联！${NC}"
        echo -e "${RED}${BOLD}============================================================${NC}"
        read -r -p "如确认要删除此 SSH 规则，请手动输入大写的 YES（其他任意键取消）：" force_yes
        if [[ "$force_yes" != "YES" ]]; then
            echo -e "${GREEN}已拦截取消，SSH 规则未删除。${NC}"
            pause
            return 0
        fi
    else
        read -r -p "确认删除编号 [${rule_num}] 的规则吗？[y/N]: " confirm
        if [[ ! "$confirm" =~ ^[Yy]$ ]]; then
            echo "已取消。"
            pause
            return 0
        fi
    fi

    "$REAL_UFW" --force delete "$rule_num"
    echo -e "${GREEN}规则 [${rule_num}] 已删除。${NC}"
    pause
}

action_scan_ports() {
    clear
    scan_and_allow_listening_ports
    pause
}

action_reset() {
    clear
    echo -e "${RED}${BOLD}=== 重置防火墙 ===${NC}"
    echo ""
    echo -e "${YELLOW}此操作将清空所有 UFW 规则并关闭防火墙。${NC}"
    read -r -p "确认要重置吗？请输入大写的 RESET 确认（其他任意键取消）：" confirm
    if [[ "$confirm" == "RESET" ]]; then
        "$REAL_UFW" --force reset
        echo -e "${GREEN}UFW 防火墙已重置并关闭。${NC}"
    else
        echo "已取消重置。"
    fi
    pause
}

action_uninstall() {
    clear
    echo -e "${YELLOW}=== 卸载中文交互菜单脚本 ===${NC}"
    echo ""
    echo "此操作仅删除包装脚本 ${WRAPPER_SELF}，还原系统原生 ${REAL_UFW} 命令。"
    echo "不会卸载系统自带的 ufw，也不会改动现有的防火墙规则。"
    echo ""
    read -r -p "确认卸载菜单脚本吗？[y/N]: " confirm
    if [[ "$confirm" =~ ^[Yy]$ ]]; then
        rm -f "$WRAPPER_SELF"
        echo -e "${GREEN}卸载完成！系统原生 ufw 已还原。${NC}"
        echo -e "提示：当前终端可执行 ${CYAN}hash -r${NC} 刷新命令路径缓存。"
        exit 0
    else
        echo "已取消。"
        pause
    fi
}

show_menu() {
    local ssh_ports_inline
    ssh_ports_inline="$(detect_ssh_ports | tr '\n' ',' | sed 's/,$//')"
    local status_label
    status_label="$(get_ufw_status_label)"
    local rule_count
    rule_count="$(get_rule_count)"

    clear
    echo -e "${CYAN}==================================================${NC}"
    echo -e "${BOLD}           UFW 防火墙极简中文管理面板${NC}"
    echo -e "${CYAN}==================================================${NC}"
    echo -e "  当前状态：${status_label}"
    echo -e "  SSH 端口：${GREEN}${ssh_ports_inline}${NC} (防失联自动保护)"
    echo -e "  现有规则：${BOLD}${rule_count}${NC} 条"
    echo -e "${CYAN}--------------------------------------------------${NC}"
    echo -e "  ${GREEN}1.${NC} 查看当前状态与带编号规则"
    echo -e "  ${GREEN}2.${NC} 开启防火墙 ${YELLOW}(自动放行 SSH 防失联)${NC}"
    echo -e "  ${GREEN}3.${NC} 关闭 / 重载防火墙"
    echo -e "  ${GREEN}4.${NC} 放行端口 (单端口 / 端口段)"
    echo -e "  ${GREEN}5.${NC} 拒绝端口 (单端口 / 端口段)"
    echo -e "  ${GREEN}6.${NC} 按编号删除规则 ${YELLOW}(删 SSH 时强警告)${NC}"
    echo -e "  ${GREEN}7.${NC} 一键扫描并放行当前监听的端口"
    echo -e "  ${GREEN}8.${NC} 重置防火墙 (清空所有规则)"
    echo -e "  ${GREEN}9.${NC} 卸载本菜单脚本 (还原原生 ufw)"
    echo -e "  ${GREEN}0.${NC} 退出"
    echo -e "${CYAN}==================================================${NC}"
    echo -e "  提示：带参数输入（如 ${CYAN}ufw status${NC}）仍原样调用原生 ufw"
    echo ""
}

main_loop() {
    while true; do
        show_menu
        read -r -p "请输入选项 [0-9]: " choice
        case "$choice" in
            1) action_status ;;
            2) action_enable ;;
            3) action_disable_or_reload ;;
            4) action_port_rule "allow" ;;
            5) action_port_rule "deny" ;;
            6) action_delete_rule ;;
            7) action_scan_ports ;;
            8) action_reset ;;
            9) action_uninstall ;;
            0) echo "已退出。"; exit 0 ;;
            *) echo -e "${YELLOW}无效选项，请输入 0-9。${NC}"; sleep 1 ;;
        esac
    done
}

main_loop
WRAPPER_EOF

    chmod 755 "$WRAPPER_PATH"
    ok "智能包装脚本已部署到：${WRAPPER_PATH}"
}

check_path_priority() {
    local resolved
    hash -r 2>/dev/null || true
    resolved="$(command -v ufw 2>/dev/null || true)"
    if [[ "$resolved" != "$WRAPPER_PATH" ]]; then
        warn "当前 PATH 中 ufw 指向 ${resolved:-未知}，而非 ${WRAPPER_PATH}。"
        warn "请确认 /usr/local/bin 在 PATH 中位于 /usr/sbin 之前，或直接运行 ${WRAPPER_PATH}。"
    fi
}

main() {
    echo -e "${CYAN}==================================================${NC}"
    echo -e "${BOLD}       UFW 中文交互管理脚本 - 一键安装程序${NC}"
    echo -e "${CYAN}==================================================${NC}"
    check_root
    install_ufw_if_missing
    deploy_wrapper
    check_path_priority
    echo ""
    echo -e "${GREEN}${BOLD}安装完成！${NC}（安装阶段未擅自启用防火墙，不影响当前连接）"
    echo -e "现在直接输入 ${CYAN}${BOLD}ufw${NC} 回车即可进入中文管理菜单。"
    echo -e "如果当前终端未立即生效，请先执行一次 ${CYAN}hash -r${NC} 后再输入 ${CYAN}ufw${NC}。"
    echo -e "带参数命令（如 ${CYAN}ufw status${NC}）仍完全兼容系统原生 ufw。"
}

main "$@"

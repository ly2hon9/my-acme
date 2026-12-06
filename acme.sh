#!/usr/bin/env bash
# ==============================================================================
# My-ACME: 透明无加密版一键 Let's Encrypt ECC 证书管理脚本
# 默认保存至 /root/ly2hon9/{cert.crt,private.key}，集成：
#   1. DNS API 无端口自动续期（不占用 80/443/任何节点端口）
#   2. 修复版官方 acme.sh crontab（无多余 root 字段、无 -f 强制死循环）
#   3. 自动识别并绑定节点服务 --reloadcmd（如 s-ui / xray / sing-box / nginx）
#   4. 80 端口被占时的替代方案（Pre/Post Hook 临时停启、Webroot、反代本地端口）
# ==============================================================================

export LANG=en_US.UTF-8

ACME_HOME="/root/.acme.sh"
ACME_BIN="${ACME_HOME}/acme.sh"
CERT_DIR="/root/ly2hon9"
CERT_FILE="${CERT_DIR}/cert.crt"
KEY_FILE="${CERT_DIR}/private.key"

RED='\033[31m\033[01m'
GREEN='\033[32m\033[01m'
YELLOW='\033[33m\033[01m'
BLUE='\033[36m\033[01m'
PLAIN='\033[0m'

c_red()    { echo -e "${RED}$1${PLAIN}"; }
c_green()  { echo -e "${GREEN}$1${PLAIN}"; }
c_yellow() { echo -e "${YELLOW}$1${PLAIN}"; }
c_blue()   { echo -e "${BLUE}$1${PLAIN}"; }
ask()      { read -r -p "$(echo -e "${YELLOW}$1${PLAIN}")" "$2"; }

if [[ ${EUID} -ne 0 ]]; then
    c_red "请以 root 权限运行本脚本！"
    exit 1
fi

# ------------------------------------------------------------------------------
# 基础依赖与 cron 检查
# ------------------------------------------------------------------------------
install_deps() {
    local need_pkgs=()
    command -v curl >/dev/null 2>&1 || need_pkgs+=("curl")
    command -v socat >/dev/null 2>&1 || need_pkgs+=("socat")
    command -v crontab >/dev/null 2>&1 || {
        if command -v apt-get >/dev/null 2>&1; then
            need_pkgs+=("cron")
        elif command -v yum >/dev/null 2>&1 || command -v dnf >/dev/null 2>&1; then
            need_pkgs+=("cronie")
        fi
    }

    if [[ ${#need_pkgs[@]} -gt 0 ]]; then
        c_yellow "正在安装必要依赖: ${need_pkgs[*]} ..."
        if command -v apt-get >/dev/null 2>&1; then
            apt-get update -y && apt-get install -y "${need_pkgs[@]}"
        elif command -v dnf >/dev/null 2>&1; then
            dnf install -y "${need_pkgs[@]}"
        elif command -v yum >/dev/null 2>&1; then
            yum install -y "${need_pkgs[@]}"
        elif command -v apk >/dev/null 2>&1; then
            apk add --no-cache curl socat dcron bash openssl
        else
            c_red "未识别的包管理器，请手动安装 curl、socat、cron。"
            return 1
        fi
    fi

    # 确保 cron 服务已启动并开机自启
    if command -v systemctl >/dev/null 2>&1; then
        for svc in cron crond; do
            if systemctl list-unit-files 2>/dev/null | grep -q "^${svc}\.service"; then
                systemctl enable --now "${svc}" >/dev/null 2>&1 || true
            fi
        done
    fi
}

ensure_acme() {
    install_deps || return 1
    if [[ ! -x "${ACME_BIN}" ]]; then
        local email=""
        ask "首次安装 acme.sh，请输入邮箱（用于 Let's Encrypt 通知，直接回车随机生成）: " email
        if [[ -z "${email}" ]]; then
            email="admin$(date +%s)@example.com"
        fi
        c_yellow "正在安装官方 acme.sh ..."
        curl -fsSL https://get.acme.sh | sh -s email="${email}" || {
            c_red "acme.sh 安装失败，请检查网络。"
            return 1
        }
    fi
    "${ACME_BIN}" --set-default-ca --server letsencrypt >/dev/null 2>&1 || true
    mkdir -p "${CERT_DIR}"
}

# ------------------------------------------------------------------------------
# 优化项 1：修复并安装标准 crontab 自动续期任务
# ------------------------------------------------------------------------------
fix_cronjob() {
    if [[ ! -x "${ACME_BIN}" ]]; then
        c_red "尚未安装 acme.sh。"
        return 1
    fi
    c_yellow "正在清理旧版异常 acme.sh 定时任务（如带有多余 root 或 -f 的记录）..."
    local old_cron
    old_cron=$(crontab -l 2>/dev/null || true)
    if [[ -n "${old_cron}" ]]; then
        echo "${old_cron}" | grep -v 'acme\.sh' | crontab -
    fi
    "${ACME_BIN}" --install-cronjob
    c_green "当前 crontab 定时任务："
    crontab -l 2>/dev/null | grep 'acme\.sh' || c_red "未检测到 cron 任务，请检查 cron 服务。"
}

# ------------------------------------------------------------------------------
# 优化项 2：自动探测使用 /root/ly2hon9 证书或常见节点的服务，生成建议的 reloadcmd
# ------------------------------------------------------------------------------
detect_reload_cmd() {
    local candidates=()
    if command -v systemctl >/dev/null 2>&1; then
        if grep -rql "${CERT_DIR}" /usr/local/s-ui 2>/dev/null; then
            systemctl is-active --quiet s-ui 2>/dev/null && candidates+=("systemctl restart s-ui")
        fi
        if grep -rql "${CERT_DIR}" /etc/x-ui 2>/dev/null; then
            systemctl is-active --quiet x-ui 2>/dev/null && candidates+=("systemctl restart x-ui")
        fi
        if grep -rql "${CERT_DIR}" /etc/xray /usr/local/etc/xray /root/agsbx 2>/dev/null; then
            systemctl is-active --quiet xr 2>/dev/null && candidates+=("systemctl restart xr")
            systemctl is-active --quiet xray 2>/dev/null && candidates+=("systemctl restart xray")
        fi
        if grep -rql "${CERT_DIR}" /etc/sing-box /usr/local/etc/sing-box 2>/dev/null; then
            systemctl is-active --quiet sing-box 2>/dev/null && candidates+=("systemctl restart sing-box")
        fi
        if grep -rql "${CERT_DIR}" /etc/nginx 2>/dev/null; then
            systemctl is-active --quiet nginx 2>/dev/null && candidates+=("systemctl reload nginx")
        fi
        if grep -rql "${CERT_DIR}" /etc/caddy 2>/dev/null; then
            systemctl is-active --quiet caddy 2>/dev/null && candidates+=("systemctl reload caddy")
        fi
    fi

    if [[ ${#candidates[@]} -gt 0 ]]; then
        # 合并多个检测到的命令
        local joined=""
        local item
        for item in "${candidates[@]}"; do
            if [[ -z "${joined}" ]]; then
                joined="${item}"
            else
                joined="${joined} && ${item}"
            fi
        done
        echo "${joined}"
    fi
}

prompt_reload_cmd() {
    local detected
    detected=$(detect_reload_cmd)
    echo ""
    c_blue "--- 配置证书续期后自动生效命令 (--reloadcmd) ---"
    if [[ -n "${detected}" ]]; then
        c_green "自动检测到引用了 ${CERT_DIR} 的服务，推荐命令："
        c_white_echo="  ${detected}"
        echo -e "${GREEN}${c_white_echo}${PLAIN}"
        local choice
        ask "直接使用推荐命令？[Y/n，或输入 n 后自定义]: " choice
        if [[ -z "${choice}" || "${choice}" =~ ^[Yy]$ ]]; then
            REPLY_RELOAD_CMD="${detected}"
            return 0
        fi
    else
        c_yellow "未自动匹配到具体服务配置，常见命令参考："
        echo "  - s-ui 面板/节点:   systemctl restart s-ui"
        echo "  - x-ui / 3x-ui:     systemctl restart x-ui"
        echo "  - sing-box:         systemctl restart sing-box"
        echo "  - xray (xr):        systemctl restart xray   (或 systemctl restart xr)"
        echo "  - nginx:            systemctl reload nginx"
    fi
    ask "请输入续期后要执行的重载命令（直接回车跳过不设置）: " REPLY_RELOAD_CMD
}

install_cert_to_dir() {
    local domain="$1"
    local reload_cmd="$2"
    mkdir -p "${CERT_DIR}"

    if [[ -n "${reload_cmd}" ]]; then
        "${ACME_BIN}" --install-cert -d "${domain}" --ecc \
            --key-file "${KEY_FILE}" \
            --fullchain-file "${CERT_FILE}" \
            --reloadcmd "${reload_cmd}"
    else
        "${ACME_BIN}" --install-cert -d "${domain}" --ecc \
            --key-file "${KEY_FILE}" \
            --fullchain-file "${CERT_FILE}"
    fi

    if [[ $? -eq 0 ]]; then
        c_green "证书已安装到："
        echo "  公钥: ${CERT_FILE}"
        echo "  私钥: ${KEY_FILE}"
        [[ -n "${reload_cmd}" ]] && c_green "已绑定自动重载命令: ${reload_cmd}"
        fix_cronjob
    else
        c_red "证书安装失败，请检查上方日志。"
        return 1
    fi
}

# ------------------------------------------------------------------------------
# 菜单 1：DNS API 模式（无端口要求，推荐）
# ------------------------------------------------------------------------------
apply_dns_api() {
    ensure_acme || return 1
    echo ""
    c_blue "=== DNS API 模式申请 ECC 证书（不占用 80/443 等任何端口）==="
    echo "说明：支持单域名（如 a.example.com）与泛域名（如 *.example.com）"
    local domain=""
    ask "请输入域名: " domain
    [[ -z "${domain}" ]] && { c_red "域名不能为空"; return 1; }

    local domain_args=(-d "${domain}")
    if [[ "${domain}" == \*.* ]]; then
        local root_domain="${domain#\*.}"
        local add_root=""
        ask "是否同时把主域名 ${root_domain} 也加入同一张证书？[y/N]: " add_root
        if [[ "${add_root}" =~ ^[Yy]$ ]]; then
            domain_args+=(-d "${root_domain}")
        fi
    fi

    echo ""
    echo "选择 DNS 服务商："
    echo "  1. Cloudflare（推荐，支持 Token 或 Global API Key）"
    echo "  2. 阿里云 DNS (dns_ali)"
    echo "  3. 腾讯云 / DNSPod (dns_dp)"
    echo "  4. 其他 acme.sh 支持的 dns_* 插件"
    local dns_choice=""
    ask "请选择 [1-4，默认 1]: " dns_choice
    dns_choice="${dns_choice:-1}"

    local dns_plugin=""
    case "${dns_choice}" in
        1)
            dns_plugin="dns_cf"
            echo "Cloudflare 认证方式："
            echo "  1. API Token（推荐，权限最小化：Zone.DNS Edit）"
            echo "  2. Global API Key + 账号邮箱"
            local cf_mode=""
            ask "请选择 [1-2，默认 1]: " cf_mode
            cf_mode="${cf_mode:-1}"
            if [[ "${cf_mode}" == "1" ]]; then
                local cf_token="" cf_account=""
                ask "请输入 CF_Token: " cf_token
                ask "请输入 CF_Account_ID（可留空，如填写更稳定）: " cf_account
                export CF_Token="${cf_token}"
                [[ -n "${cf_account}" ]] && export CF_Account_ID="${cf_account}"
            else
                local cf_key="" cf_email=""
                ask "请输入 Cloudflare Global API Key: " cf_key
                ask "请输入 Cloudflare 注册邮箱: " cf_email
                export CF_Key="${cf_key}"
                export CF_Email="${cf_email}"
            fi
            ;;
        2)
            dns_plugin="dns_ali"
            local ali_key="" ali_secret=""
            ask "请输入 Ali_Key: " ali_key
            ask "请输入 Ali_Secret: " ali_secret
            export Ali_Key="${ali_key}"
            export Ali_Secret="${ali_secret}"
            ;;
        3)
            dns_plugin="dns_dp"
            local dp_id="" dp_key=""
            ask "请输入 DP_Id: " dp_id
            ask "请输入 DP_Key: " dp_key
            export DP_Id="${dp_id}"
            export DP_Key="${dp_key}"
            ;;
        4)
            ask "请输入 acme.sh 插件名（如 dns_namesilo）: " dns_plugin
            c_yellow "请确保已提前在当前环境变量或 ${ACME_HOME}/account.conf 配置好对应 API 变量。"
            ;;
        *)
            c_red "无效选择"
            return 1
            ;;
    esac

    c_yellow "开始通过 ${dns_plugin} 申请 ECC 证书..."
    "${ACME_BIN}" --issue --dns "${dns_plugin}" "${domain_args[@]}" --keylength ec-256 || {
        c_red "申请失败，请检查域名解析、API 密钥或网络连接。"
        return 1
    }

    REPLY_RELOAD_CMD=""
    prompt_reload_cmd
    install_cert_to_dir "${domain}" "${REPLY_RELOAD_CMD}"
}

# ------------------------------------------------------------------------------
# 菜单 2：HTTP 验证模式（含 80 端口被占时的替代方案）
# ------------------------------------------------------------------------------
apply_http_mode() {
    ensure_acme || return 1
    echo ""
    c_blue "=== HTTP 验证模式申请单域名 ECC 证书 ==="
    c_yellow "提示：Let's Encrypt 规定 HTTP-01 公网入口必须是 80 端口，不支持泛域名。"

    # 预先检测 80 端口占用情况
    if ss -tulnp 2>/dev/null | grep -qE ':80\b'; then
        c_yellow "检测到本机 80 端口当前已被以下进程占用："
        ss -tulnp 2>/dev/null | grep -E ':80\b'
    else
        c_green "当前本机 80 端口空闲。"
    fi

    local domain=""
    ask "请输入单域名（例如 node.example.com）: " domain
    [[ -z "${domain}" ]] && { c_red "域名不能为空"; return 1; }

    echo ""
    echo "选择验证方式："
    echo "  1. 标准 80 端口 Standalone 模式（80 端口必须空闲）"
    echo "  2. Pre/Post Hook 临时停启占用 80 的服务（适合 80 被节点或 Web 占用）"
    echo "  3. Webroot 网站根目录模式（适合已有 Nginx/Caddy 在 80 运行）"
    echo "  4. 本地任意端口模式 --httpport（适合公网 80 已反代/转发到本机自定义端口）"
    local http_choice=""
    ask "请选择 [1-4]: " http_choice

    local issue_ok=1
    case "${http_choice}" in
        1)
            "${ACME_BIN}" --issue -d "${domain}" --standalone --keylength ec-256
            issue_ok=$?
            ;;
        2)
            local pre_cmd="" post_cmd=""
            ask "申请/续期前暂停服务的命令（如 systemctl stop xray）: " pre_cmd
            ask "申请/续期后恢复服务的命令（如 systemctl start xray）: " post_cmd
            "${ACME_BIN}" --issue -d "${domain}" --standalone --keylength ec-256 \
                --pre-hook "${pre_cmd}" --post-hook "${post_cmd}"
            issue_ok=$?
            ;;
        3)
            local webroot=""
            ask "请输入网站根目录绝对路径（如 /var/www/html）: " webroot
            "${ACME_BIN}" --issue -d "${domain}" --webroot "${webroot}" --keylength ec-256
            issue_ok=$?
            ;;
        4)
            local lport=""
            ask "请输入本机临时监听端口（如 8888，需确保公网 80 已反代/转发到该端口）: " lport
            "${ACME_BIN}" --issue -d "${domain}" --standalone --httpport "${lport}" --keylength ec-256
            issue_ok=$?
            ;;
        *)
            c_red "无效选择"
            return 1
            ;;
    esac

    if [[ ${issue_ok} -ne 0 ]]; then
        c_red "证书申请失败。如果节点占用了 80 端口，强烈建议改用菜单 1 的 DNS API 模式。"
        return 1
    fi

    REPLY_RELOAD_CMD=""
    prompt_reload_cmd
    install_cert_to_dir "${domain}" "${REPLY_RELOAD_CMD}"
}

# ------------------------------------------------------------------------------
# 菜单 3：为已有证书绑定或更新 --reloadcmd
# ------------------------------------------------------------------------------
update_reload_cmd() {
    if [[ ! -x "${ACME_BIN}" ]]; then
        c_red "尚未安装 acme.sh。"
        return 1
    fi
    echo ""
    c_blue "=== 当前已有证书列表 ==="
    "${ACME_BIN}" --list
    echo ""
    local domain=""
    ask "请输入要配置自动重载命令的主域名（复制上方 Main_Domain，如 *.ly2hon9.eu.org）: " domain
    [[ -z "${domain}" ]] && return 1

    REPLY_RELOAD_CMD=""
    prompt_reload_cmd
    install_cert_to_dir "${domain}" "${REPLY_RELOAD_CMD}"
}

# ------------------------------------------------------------------------------
# 菜单 5 / 6 / 7
# ------------------------------------------------------------------------------
list_certs() {
    if [[ ! -x "${ACME_BIN}" ]]; then
        c_red "尚未安装 acme.sh。"
        return 1
    fi
    "${ACME_BIN}" --list
    echo ""
    c_blue "当前 crontab 自动续期任务："
    crontab -l 2>/dev/null | grep 'acme\.sh' || c_yellow "未发现 acme.sh 定时任务（建议执行菜单 4 修复）"
}

manual_renew() {
    if [[ ! -x "${ACME_BIN}" ]]; then
        c_red "尚未安装 acme.sh。"
        return 1
    fi
    "${ACME_BIN}" --list
    local domain="" force_flag=""
    ask "请输入要手动续期的主域名（留空则检查所有到期证书）: " domain
    if [[ -n "${domain}" ]]; then
        local is_force=""
        ask "是否强制立即重签 (--force)？[y/N]: " is_force
        [[ "${is_force}" =~ ^[Yy]$ ]] && force_flag="--force"
        "${ACME_BIN}" --renew -d "${domain}" --ecc ${force_flag}
    else
        "${ACME_BIN}" --cron --home "${ACME_HOME}"
    fi
}

uninstall_acme() {
    local confirm=""
    ask "确定要删除 ${CERT_DIR} 中的证书并卸载 acme.sh 吗？[y/N]: " confirm
    [[ ! "${confirm}" =~ ^[Yy]$ ]] && return 0
    if [[ -x "${ACME_BIN}" ]]; then
        "${ACME_BIN}" --uninstall >/dev/null 2>&1 || true
    fi
    local old_cron
    old_cron=$(crontab -l 2>/dev/null || true)
    if [[ -n "${old_cron}" ]]; then
        echo "${old_cron}" | grep -v 'acme\.sh' | crontab -
    fi
    rm -rf "${ACME_HOME}" "${CERT_DIR}"
    c_green "已清理证书及 acme.sh。"
}

# ------------------------------------------------------------------------------
# 主界面
# ------------------------------------------------------------------------------
show_menu() {
    clear
    c_green "============================================================"
    c_green "  My-ACME 证书管理脚本（透明优化版 / 证书目录 /root/ly2hon9）"
    c_green "============================================================"
    echo -e "证书保存路径: ${YELLOW}${CERT_FILE}${PLAIN} / ${YELLOW}${KEY_FILE}${PLAIN}"
    if [[ -x "${ACME_BIN}" ]]; then
        echo -e "\n当前已申请的证书："
        "${ACME_BIN}" --list | awk 'NR>1 && $1!="" {printf "  - %s (下次自动续期: %s)\n", $1, $NF}'
    fi
    echo "------------------------------------------------------------"
    echo "  1. 申请 Let's Encrypt ECC 证书 - DNS API 模式（无端口依赖，支持泛域名）"
    echo "  2. 申请 Let's Encrypt ECC 证书 - HTTP 模式（支持 Hook/Webroot/本地端口）"
    echo "  3. 为已有证书设置/修改自动重载命令 (--reloadcmd)"
    echo "  4. 一键修复/校验 crontab 自动续期定时任务"
    echo "  5. 查询证书详情、续期时间点与定时任务"
    echo "  6. 手动执行证书续期检查"
    echo "  7. 删除证书并卸载 acme.sh"
    echo "  0. 退出"
    echo "------------------------------------------------------------"
    local num=""
    ask "请输入数字 [0-7]: " num
    case "${num}" in
        1) apply_dns_api ;;
        2) apply_http_mode ;;
        3) update_reload_cmd ;;
        4) fix_cronjob ;;
        5) list_certs ;;
        6) manual_renew ;;
        7) uninstall_acme ;;
        0) exit 0 ;;
        *) c_red "输入错误，请输入 0-7" ;;
    esac
}

show_menu

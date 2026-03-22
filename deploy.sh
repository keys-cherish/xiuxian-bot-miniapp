#!/usr/bin/env bash
# ═══════════════════════════════════════════════════
#  修仙之路 MiniApp · 服务器部署脚本
#
#  用法：
#    sudo bash deploy.sh               # 前端 + 网关 + 首次 Nginx
#    sudo bash deploy.sh update-web    # 仅更新前端
#    sudo bash deploy.sh update-gw     # 仅更新网关
#
#  可选环境变量：
#    WEB_DIR=/var/www/xiuxian-web
#    WEB_MIRROR_DIR=/root/xiuxian_bot/web
#    GW_BIN=/usr/local/bin/xiuxian-gateway
#    GW_ENV_FILE=/etc/default/xiuxian-gateway
#    DOMAIN=game.example.com
#    LISTEN_ADDR=:8080
#    REDIS_ADDR=127.0.0.1:6379
#    REDIS_PWD=
#    REDIS_DB=0
#    BACKEND_URL=http://127.0.0.1:11450
#    INTERNAL_TOKEN=xxxx
# ═══════════════════════════════════════════════════
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
DIST_DIR="${SCRIPT_DIR}/dist"
ACTION="${1:-all}"

WEB_DIR="${WEB_DIR:-/var/www/xiuxian-web}"
GW_BIN="${GW_BIN:-/usr/local/bin/xiuxian-gateway}"
GW_SERVICE_NAME="${GW_SERVICE_NAME:-xiuxian-gateway}"
GW_ENV_FILE="${GW_ENV_FILE:-/etc/default/xiuxian-gateway}"
NGINX_SITE="${NGINX_SITE:-/etc/nginx/sites-available/xiuxian}"
NGINX_ENABLED="${NGINX_ENABLED:-/etc/nginx/sites-enabled/xiuxian}"

if [ -z "${WEB_MIRROR_DIR:-}" ] && [ -d "/root/xiuxian_bot/web" ]; then
    WEB_MIRROR_DIR="/root/xiuxian_bot/web"
fi

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'
ok()   { echo -e "  ${GREEN}✓${NC} $1"; }
warn() { echo -e "  ${YELLOW}!${NC} $1"; }
fail() { echo -e "  ${RED}✗${NC} $1"; exit 1; }

require_root() {
    if [ "${EUID}" -ne 0 ]; then
        fail "请使用 root 执行：sudo bash deploy.sh"
    fi
}

require_artifact() {
    local artifact="$1"
    local hint="$2"
    if [ ! -f "${artifact}" ]; then
        fail "缺少 ${artifact}。${hint}"
    fi
}

resolve_upstream() {
    local listen_addr="$1"
    if [ -n "${NGINX_API_UPSTREAM:-}" ]; then
        printf '%s' "${NGINX_API_UPSTREAM}"
        return
    fi

    if [[ "${listen_addr}" =~ ^:([0-9]+)$ ]]; then
        printf 'http://127.0.0.1:%s' "${BASH_REMATCH[1]}"
        return
    fi
    if [[ "${listen_addr}" =~ ^127\.0\.0\.1:[0-9]+$ ]]; then
        printf 'http://%s' "${listen_addr}"
        return
    fi
    if [[ "${listen_addr}" =~ ^0\.0\.0\.0:([0-9]+)$ ]]; then
        printf 'http://127.0.0.1:%s' "${BASH_REMATCH[1]}"
        return
    fi
    printf 'http://127.0.0.1:8080'
}

write_gateway_env() {
    local override_listen="${LISTEN_ADDR-__UNSET__}"
    local override_redis_addr="${REDIS_ADDR-__UNSET__}"
    local override_redis_pwd="${REDIS_PWD-__UNSET__}"
    local override_redis_db="${REDIS_DB-__UNSET__}"
    local override_backend="${BACKEND_URL-__UNSET__}"
    local override_token="${INTERNAL_TOKEN-__UNSET__}"

    if [ -f "${GW_ENV_FILE}" ]; then
        # shellcheck disable=SC1090
        source "${GW_ENV_FILE}"
    fi

    local final_listen="${LISTEN_ADDR:-:8080}"
    local final_redis_addr="${REDIS_ADDR:-127.0.0.1:6379}"
    local final_redis_pwd="${REDIS_PWD:-}"
    local final_redis_db="${REDIS_DB:-0}"
    local final_backend="${BACKEND_URL:-http://127.0.0.1:11450}"
    local final_token="${INTERNAL_TOKEN:-}"

    if [ "${override_listen}" != "__UNSET__" ]; then final_listen="${override_listen}"; fi
    if [ "${override_redis_addr}" != "__UNSET__" ]; then final_redis_addr="${override_redis_addr}"; fi
    if [ "${override_redis_pwd}" != "__UNSET__" ]; then final_redis_pwd="${override_redis_pwd}"; fi
    if [ "${override_redis_db}" != "__UNSET__" ]; then final_redis_db="${override_redis_db}"; fi
    if [ "${override_backend}" != "__UNSET__" ]; then final_backend="${override_backend}"; fi
    if [ "${override_token}" != "__UNSET__" ]; then final_token="${override_token}"; fi

    mkdir -p "$(dirname "${GW_ENV_FILE}")"
    cat > "${GW_ENV_FILE}" <<EOF
LISTEN_ADDR=${final_listen}
REDIS_ADDR=${final_redis_addr}
REDIS_PWD=${final_redis_pwd}
REDIS_DB=${final_redis_db}
BACKEND_URL=${final_backend}
INTERNAL_TOKEN=${final_token}
EOF
    chmod 640 "${GW_ENV_FILE}"

    GW_EFFECTIVE_LISTEN="${final_listen}"
    GW_EFFECTIVE_BACKEND="${final_backend}"
    GW_EFFECTIVE_TOKEN="${final_token}"
}

write_gateway_service() {
    local unit_file="/etc/systemd/system/${GW_SERVICE_NAME}.service"
    cat > "${unit_file}" <<UNIT
[Unit]
Description=XiuXian Gateway (Go + Redis)
After=network.target redis-server.service
Wants=redis-server.service

[Service]
Type=simple
EnvironmentFile=-${GW_ENV_FILE}
ExecStart=${GW_BIN} \\
    -listen=\${LISTEN_ADDR:-:8080} \\
    -redis=\${REDIS_ADDR:-127.0.0.1:6379} \\
    -redis-pwd=\${REDIS_PWD:-} \\
    -redis-db=\${REDIS_DB:-0} \\
    -backend=\${BACKEND_URL:-http://127.0.0.1:11450} \\
    -token=\${INTERNAL_TOKEN:-}
Restart=always
RestartSec=3
LimitNOFILE=65535

[Install]
WantedBy=multi-user.target
UNIT
}

deploy_web() {
    echo "[前端] 部署到 ${WEB_DIR}"
    mkdir -p "${WEB_DIR}"
    rsync -a --delete \
        --exclude='xiuxian-gateway' \
        --exclude='xiuxian-gateway.exe' \
        "${DIST_DIR}/" "${WEB_DIR}/"
    ok "前端已部署到 ${WEB_DIR}"

    if [ -n "${WEB_MIRROR_DIR:-}" ] && [ "${WEB_MIRROR_DIR}" != "${WEB_DIR}" ]; then
        mkdir -p "${WEB_MIRROR_DIR}"
        rsync -a --delete "${WEB_DIR}/" "${WEB_MIRROR_DIR}/"
        ok "前端镜像已同步到 ${WEB_MIRROR_DIR}"
    fi
}

deploy_gateway() {
    echo "[网关] 部署到 ${GW_BIN}"
    cp "${DIST_DIR}/xiuxian-gateway" "${GW_BIN}"
    chmod +x "${GW_BIN}"
    ok "网关二进制已更新"

    write_gateway_env
    write_gateway_service
    systemctl daemon-reload
    systemctl enable "${GW_SERVICE_NAME}" >/dev/null 2>&1 || true
    systemctl restart "${GW_SERVICE_NAME}"
    ok "网关服务已重启 (${GW_SERVICE_NAME})"

    if [ -z "${GW_EFFECTIVE_TOKEN}" ]; then
        warn "INTERNAL_TOKEN 为空，后端若校验内部令牌会返回“服务器错误”"
    else
        ok "INTERNAL_TOKEN 已配置"
    fi
}

setup_nginx() {
    local domain="${DOMAIN:-}"
    if [ -f "${NGINX_SITE}" ]; then
        warn "Nginx 配置已存在：${NGINX_SITE}，跳过创建"
        return
    fi

    if [ -z "${domain}" ] && [ -t 0 ]; then
        echo "[Nginx] 请输入域名（如 game.example.com）："
        read -r domain
    fi

    if [ -z "${domain}" ]; then
        warn "未提供 DOMAIN，跳过 Nginx 配置（可后续手动配置）"
        return
    fi

    local upstream
    upstream="$(resolve_upstream "${GW_EFFECTIVE_LISTEN:-:8080}")"

    cat > "${NGINX_SITE}" <<CONF
server {
    listen 80;
    server_name ${domain};

    gzip on;
    gzip_vary on;
    gzip_min_length 256;
    gzip_types text/plain text/css application/javascript application/json image/svg+xml;

    root ${WEB_DIR};
    index index.html;

    location /assets/ {
        expires 365d;
        add_header Cache-Control "public, immutable";
    }

    location / {
        try_files \$uri \$uri/ /index.html;
    }

    location /api/ {
        proxy_pass ${upstream};
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_buffering off;
        proxy_read_timeout 30s;
    }
}
CONF

    ln -sf "${NGINX_SITE}" "${NGINX_ENABLED}"
    nginx -t
    systemctl reload nginx
    ok "Nginx 已配置: ${domain} -> ${WEB_DIR}"
}

require_root

case "${ACTION}" in
    all|update-web|update-gw) ;;
    *) fail "用法: bash deploy.sh [all|update-web|update-gw]" ;;
esac

case "${ACTION}" in
    all)
        require_artifact "${DIST_DIR}/index.html" "请先执行 bash build.sh"
        require_artifact "${DIST_DIR}/xiuxian-gateway" "请先执行 bash build.sh"
        ;;
    update-web)
        require_artifact "${DIST_DIR}/index.html" "请先执行 bash build.sh（或仅构建前端）"
        ;;
    update-gw)
        require_artifact "${DIST_DIR}/xiuxian-gateway" "请先执行 bash build.sh（或仅构建网关）"
        ;;
esac

echo ""
echo "══════════════════════════════════════"
echo "  修仙之路 MiniApp · 部署"
echo "══════════════════════════════════════"
echo ""

case "${ACTION}" in
    all)
        deploy_web
        deploy_gateway
        setup_nginx
        ;;
    update-web)
        deploy_web
        ok "前端更新完成（无需重启网关）"
        ;;
    update-gw)
        deploy_gateway
        ok "网关更新完成（已自动重启）"
        ;;
esac

echo ""
echo "══════════════════════════════════════"
echo "  部署完成"
echo "══════════════════════════════════════"
echo "  前端目录: ${WEB_DIR}"
[ -n "${WEB_MIRROR_DIR:-}" ] && echo "  镜像目录: ${WEB_MIRROR_DIR}"
echo "  网关二进制: ${GW_BIN}"
echo "  网关环境: ${GW_ENV_FILE}"
echo "  网关后端: ${GW_EFFECTIVE_BACKEND:-http://127.0.0.1:11450}"
echo ""
echo "  验证命令："
echo "    curl http://127.0.0.1:8080/api/health"
echo "    journalctl -u ${GW_SERVICE_NAME} -f"
echo ""

# 修仙之路 MiniApp + Go Gateway

这是独立的 MiniApp 前端与 Go 网关项目，可与机器人主仓库分离部署。

## 1. 目录结构

```text
.
├── setup.sh               # 一键安装依赖 + 构建 + 部署
├── build.sh               # 构建前端和网关
├── deploy.sh              # 部署 dist 到服务器并配置 systemd/nginx
├── gateway/               # Go 网关源码
├── src/                   # Vue MiniApp 源码
└── dist/                  # 构建产物（构建后生成）
```

## 2. 一键部署（服务器）

```bash
# 1) 克隆独立仓库
git clone git@github.com:keys-cherish/xiuxian-bot-miniapp.git
cd xiuxian-bot-miniapp

# 2) 首次部署（默认会安装 Node/pnpm/Go/Redis/Nginx）
#    Go 默认目标版本：1.25.6（可通过 PREFERRED_GO_VERSION 覆盖）
sudo INTERNAL_TOKEN='与你后端一致的token' \
     BACKEND_URL='http://127.0.0.1:11450' \
     DOMAIN='your.domain.com' \
     bash setup.sh
```

日常更新：

```bash
git pull
sudo bash setup.sh update-web   # 只更新前端
sudo bash setup.sh update-gw    # 只更新网关
sudo bash setup.sh              # 全量更新
```

## 3. 关键配置项

`setup.sh`/`deploy.sh` 支持通过环境变量覆盖：

| 变量 | 默认值 | 说明 |
|---|---|---|
| `PREFERRED_GO_VERSION` | `1.25.6` | 最低优先安装的 Go 版本 |
| `BUILD_TARGET` | `linux` | 传给 `build.sh` 的目标平台 |
| `SKIP_BUILD` | `0` | 设为 `1` 时跳过构建，直接部署已有 `dist/` |
| `WEB_DIR` | `/var/www/xiuxian-web` | Nginx 静态目录 |
| `WEB_MIRROR_DIR` | 空 | 可选，部署后额外同步一份前端文件（例如机器人本地 `web/`） |
| `GW_BIN` | `/usr/local/bin/xiuxian-gateway` | 网关二进制路径 |
| `GW_ENV_FILE` | `/etc/default/xiuxian-gateway` | 网关运行时环境文件 |
| `LISTEN_ADDR` | `:8080` | 网关监听地址 |
| `REDIS_ADDR` | `127.0.0.1:6379` | Redis 地址 |
| `REDIS_PWD` | 空 | Redis 密码 |
| `REDIS_DB` | `0` | Redis DB |
| `BACKEND_URL` | `http://127.0.0.1:11450` | Python 后端地址 |
| `INTERNAL_TOKEN` | 空 | 透传到后端的 `X-Internal-Token` |
| `DOMAIN` | 空 | 首次创建 Nginx 配置时使用 |

部署完成后，网关配置会写入：

```bash
/etc/default/xiuxian-gateway
```

可直接改这个文件，再重启：

```bash
sudo systemctl restart xiuxian-gateway
```

## 4. 与机器人后端对齐（必须）

后端会校验 `X-Internal-Token`（若后端配置了 token）。

所以必须保证两边一致：

1. 机器人/后端：`INTERNAL_TOKEN`（或 `XXBOT_INTERNAL_API_TOKEN`）
2. 网关：`/etc/default/xiuxian-gateway` 的 `INTERNAL_TOKEN`

不一致时，MiniApp 常见报错：`❌ 服务器错误，请稍后重试`。

## 5. TG MiniApp 配置教程

详细步骤见：[TG_MINIAPP_SETUP.md](./docs/TG_MINIAPP_SETUP.md)

最小可用要求：

1. `miniapp.url`（或 `XXBOT_MINIAPP_URL`）指向 HTTPS 域名
2. 用户必须从 Telegram `web_app` 按钮进入（不是浏览器直接打开）
3. 网关 `INTERNAL_TOKEN` 与后端一致

## 6. 排障速查

### 6.1 MiniApp 打开 404

```bash
# 看 Nginx root 是否指向 WEB_DIR
sudo nginx -T | rg -n "server_name|root|location /api|proxy_pass"

# 看静态文件是否已部署
sudo ls -lah /var/www/xiuxian-web
```

### 6.2 点击“进入修仙世界”没进入小程序

- 先确认按钮是 `web_app` 按钮（私聊场景最稳定）
- 确认机器人配置了 `miniapp.url` 并已重启
- 确认 URL 是 `https://`，且 Telegram 可直接访问

### 6.3 点击狩猎提示“参数丢失”或“缺少身份”

- 常见原因：不是从 Telegram MiniApp 打开，导致拿不到 Telegram 用户上下文
- 或者玩家未完成 `user_id` 映射（`/api/user/lookup` / `/api/register`）

### 6.4 提示“服务器错误，请稍后重试”

优先检查 token：

```bash
# 网关日志
journalctl -u xiuxian-gateway -n 200 --no-pager

# 后端日志（按你的部署路径调整）
# 例如：tail -n 200 /root/xiuxian_bot/logs/core_errors.log
```

## 7. 常用命令

```bash
# 构建
bash build.sh

# 部署
sudo bash deploy.sh

# 仅更新前端
sudo bash deploy.sh update-web

# 仅更新网关
sudo bash deploy.sh update-gw

# 查看网关日志
journalctl -u xiuxian-gateway -f
```

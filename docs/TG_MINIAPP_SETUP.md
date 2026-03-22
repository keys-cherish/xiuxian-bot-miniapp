# TG MiniApp 配置手册（详细版）

本文用于把「修仙之路 MiniApp」正确接入 Telegram。

## 1. 目标架构

```text
Telegram 用户
  -> 点击 web_app 按钮（进入修仙世界）
  -> https://你的域名/   (Nginx 静态前端)
  -> /api/*              (Nginx 转发到 Go 网关)
  -> Go 网关             (附带 X-Internal-Token / 缓存)
  -> Python 后端         (127.0.0.1:11450)
```

## 2. 必备前提

1. 你有一个 Telegram 机器人 token
2. 你有一个可公网访问且启用 HTTPS 的域名
3. MiniApp 已部署成功（`sudo bash setup.sh`）
4. 网关 `INTERNAL_TOKEN` 与后端 token 一致

## 3. 机器人侧配置

### 3.1 配置 MiniApp URL

机器人主仓库读取 `miniapp.url`（`config.json`）或环境变量 `XXBOT_MINIAPP_URL`。

示例（`config.json`）：

```json
{
  "miniapp": {
    "url": "https://your.domain.com"
  }
}
```

然后重启机器人进程。

### 3.2 为什么必须是 `https://`

Telegram MiniApp 入口必须是 HTTPS，可直接访问且证书有效。

## 4. Telegram 客户端入口设置

项目内 Telegram 适配器会在启动时调用 `set_chat_menu_button(MenuButtonWebApp)`。

你只要保证：

1. 机器人成功启动
2. `miniapp.url` 有值
3. 你在 Telegram 私聊窗口点击菜单按钮或“进入修仙世界”按钮

即可自动进入 MiniApp。

## 5. 常见问题与定位

### 5.1 点击后是普通网页，不是 MiniApp

原因通常是通过外部浏览器直接访问 URL，而不是 Telegram `web_app` 入口。

处理：

1. 仅从机器人消息中的 `🏯 进入修仙世界` 按钮进入
2. 在 Telegram 私聊中测试（群内按钮可能受客户端/权限限制）

### 5.2 进入后只显示状态，或者按钮动作报“参数丢失”

这是用户身份上下文没建立好（`X-Actor-User-Id` 缺失或用户映射失败）。

排查：

```bash
# 网关是否正常
curl -sS http://127.0.0.1:8080/api/health

# 网关日志
journalctl -u xiuxian-gateway -n 200 --no-pager

# 后端错误日志（按你的路径）
tail -n 200 /root/xiuxian_bot/logs/core_errors.log
```

确认点：

1. 用户必须通过 Telegram MiniApp 打开
2. `/api/user/lookup` 或 `/api/register` 能成功返回 `user_id`

### 5.3 出现 `❌ 服务器错误，请稍后重试`

高概率是内部 token 不一致。

```bash
# 网关 token
sudo grep '^INTERNAL_TOKEN=' /etc/default/xiuxian-gateway

# 重启网关
sudo systemctl restart xiuxian-gateway

# 看网关日志
journalctl -u xiuxian-gateway -n 100 --no-pager
```

并确保后端设置的 `INTERNAL_TOKEN`（或 `XXBOT_INTERNAL_API_TOKEN`）相同。

### 5.4 MiniApp 404

```bash
# Nginx 配置是否指向正确静态目录
sudo nginx -T | rg -n "server_name|root|location /api|proxy_pass"

# 前端文件是否存在
sudo ls -lah /var/www/xiuxian-web
```

## 6. 推荐发布流程

```bash
# MiniApp 仓库
cd xiuxian-bot-miniapp
git pull
sudo bash setup.sh

# 机器人仓库
cd /root/xiuxian_bot
git pull
# 确认 miniapp.url / INTERNAL_TOKEN
# 重启机器人服务
```

## 7. 最小核对清单

1. `https://你的域名` 可访问
2. `curl http://127.0.0.1:8080/api/health` 返回成功
3. `INTERNAL_TOKEN` 前后端一致
4. 机器人 `miniapp.url` 指向线上域名
5. 从 Telegram `web_app` 按钮进入，而不是浏览器地址栏

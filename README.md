# My-ACME 自定义一键证书脚本

这套脚本完全明文、无混淆加密，证书默认保存至 `/root/ly2hon9/cert.crt` 与 `/root/ly2hon9/private.key`，适用于以 root 权限运行的 Ubuntu、Debian、CentOS 与 Alpine VPS，并集成了以下优化：

1. **无端口依赖续期优先**：DNS API 模式（支持 Cloudflare API Token / Global Key、阿里云、DNSPod）全程不占用 80、443 或任何节点端口。
2. **修复版 `crontab` 定时任务**：自动清理旧版脚本残留的错误写法（如多出 `root` 列、带 `-f` 强制参数），改用官方 `acme.sh --install-cronjob`，并确保 `cron`/`crond` 服务处于运行状态。
3. **自动探测 `--reloadcmd`**：自动扫描 `s-ui`、`x-ui`、`xray`/`xr`、`sing-box`、`nginx`、`caddy` 中引用了 `/root/ly2hon9` 的运行服务，续期成功后自动重启/重载，防止证书更新后节点仍在使用旧证书。
4. **80 端口占用兼容方案**：如果单域名必须走 HTTP 模式，支持自动检测 80 占用、Pre/Post Hook 临时停启服务、Webroot 与 `--httpport` 本地反代端口。

---

## 一键运行命令

在任意 VPS 的 root 终端下执行：

```bash
bash <(curl -L -s https://raw.githubusercontent.com/ly2hon9/my-acme/main/acme.sh)
```

或使用 GitHub Raw 链接：

```bash
bash <(curl -L -s https://github.com/ly2hon9/my-acme/raw/refs/heads/main/acme.sh)
```

---

## 证书默认输出路径

* **公钥证书（Fullchain）**：`/root/ly2hon9/cert.crt`
* **私钥文件（Private Key）**：`/root/ly2hon9/private.key`

---

## 脚本菜单功能

1. **申请 Let's Encrypt ECC 证书 - DNS API 模式**：支持单域名与泛域名（`*.domain`），无需开放或释放 80/443 端口，无条件自动续期。
2. **申请 Let's Encrypt ECC 证书 - HTTP 模式**：支持标准 80 端口、Pre/Post Hook 临时停启、Webroot 及 `--httpport` 本地端口。
3. **设置/修改 `--reloadcmd`**：为已有证书绑定续期后自动重启/重载节点的命令。
4. **一键修复/校验 `crontab`**：清理异常定时任务并重新注册官方 `acme.sh --cron` 定时任务。
5. **查询证书与定时任务**：查看已签发域名、下次自动续期时间点与 `crontab` 状态。
6. **手动执行续期检查**：按需触发检查或强制重签。
7. **删除证书并卸载 `acme.sh`**：清理 `/root/.acme.sh` 与 `/root/ly2hon9`。

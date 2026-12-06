# My-ACME 自定义一键证书脚本

这套脚本完全明文、无混淆加密，证书默认保存至 `/root/ly2hon9/cert.crt` 与 `/root/ly2hon9/private.key`，并集成了本次排查出的全部优化：

1. **无端口依赖续期优先**：DNS API 模式（支持 Cloudflare API Token / Global Key、阿里云、DNSPod）全程不占用 80、443 或任何节点端口。
2. **修复版 `crontab` 定时任务**：自动清理旧版脚本残留的错误写法（如多出 `root` 列、带 `-f` 强制参数），改用官方 `acme.sh --install-cronjob`，并确保 `cron`/`crond` 服务处于运行状态。
3. **自动探测 `--reloadcmd`**：自动扫描 `s-ui`、`x-ui`、`xray`/`xr`、`sing-box`、`nginx`、`caddy` 中引用了 `/root/ly2hon9` 的运行服务，续期成功后自动重启/重载，防止证书更新后节点仍在使用旧证书。
4. **80 端口占用兼容方案**：如果单域名必须走 HTTP 模式，支持自动检测 80 占用、Pre/Post Hook 临时停启服务、Webroot 与 `--httpport` 本地反代端口。

---

## 如何生成你自己的在线一键命令

你有三种最简单的托管方式（任选其一，**务必注意保持文件为 LF 换行格式**）：

### 方式一：GitHub 公开仓库（最常用）
1. 在 GitHub 新建一个公开仓库（例如 `acme-script`）。
2. 把本目录下的 `acme.sh` 上传到仓库根目录的 `main` 分支。
3. 点击文件右上角的 **`Raw`** 按钮，拿到真实直链（格式类似 `https://raw.githubusercontent.com/<你的用户名>/acme-script/main/acme.sh`）。
4. 以后在任意 VPS 上只需运行你自己的命令：
   ```bash
   bash <(curl -L -s https://raw.githubusercontent.com/<你的用户名>/acme-script/main/acme.sh)
   ```

### 方式二：GitLab 公开仓库（和原脚本同平台）
1. 在 GitLab 新建一个公开项目（例如 `acme-script`），上传 `acme.sh` 到 `main` 分支。
2. 你自己的直链就是：
   ```bash
   bash <(curl -L -s https://gitlab.com/<你的用户名>/acme-script/raw/main/acme.sh)
   ```

### 方式三：GitHub Gist（最省事，不用建仓库）
1. 打开 https://gist.github.com/ ，创建一个 **Public**（或 Secret）Gist，文件名填 `acme.sh`，粘贴 `acme.sh` 全部内容保存。
2. 点击 **`Raw`** 按钮复制 URL，然后在 VPS 上执行：
   ```bash
   bash <(curl -L -s <你的Gist-Raw地址>)
   ```
   *(注：Gist 的 Raw URL 带提交哈希；如果希望以后修改后链接自动指向最新版，把 URL 末尾 `/raw/<长哈希>/acme.sh` 里的长哈希去掉，保留 `/raw/acme.sh` 即可。)*

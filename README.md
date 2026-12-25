# Cxze Quantumult X 自用配置仓库

专为 **Quantumult X（v1.5.2+ / v1.5.5 原生 `jsonjq`）** 打造的**全自托管、模块化、深度省电**配置体系。
手机端**只需拉取本仓库唯一链接**，上游高 Star 仓库的规则与脚本源码由 **GitHub Actions 每日凌晨自动同步、去重并预编译为 Quantumult X 原生格式**。

---

## 一、 一键导入直链

在 Quantumult X「右下角设置 -> 配置文件 -> 下载」填入以下链接：

```text
https://raw.githubusercontent.com/cxze299/Cxze-QuanX/main/Cxze.conf
```

### 导入后 2 步完成启用
1. **填入机场订阅**：打开 `[server_remote]`，将示例链接替换为你的机场订阅地址，并把 `enabled=false` 改为 `enabled=true`。
2. **开启 MitM 证书**：进入 Quantumult X「MitM -> 生成证书」，在 iOS 系统「设置 -> 通用 -> VPN与设备管理 / 关于本机 -> 证书信任设置」中完成安装并信任。
   - *(本机如有私有 `Cxze.local.conf`，已在 `.gitignore` 中严格忽略，不会上传至公开仓库)*

---

## 二、 核心特性与省电优化

1. **100% 自有仓库托管 + 每日自动同步上游**：
   - 所有分流规则（`rules/*.list`）、模块化重写（`rewrites/*.snippet`）、JS 脚本（`scripts/`）与策略组图标（`icons/`）全部托管于本仓库，杜绝上游删库/归档/改路径导致的规则失效。
   - `.github/workflows/sync-upstream.yml` 每天北京时间 **04:25** 自动运行 `tools/sync-upstream.ps1`，从上游同步并自动提交更新（也支持在 GitHub Actions 页面手动一键触发）。
2. **全原生分流规则，0 解析器脚本开销**：
   - 所有上游规则（含 `ACL4SSR/ProxyGFWlist`、`fmz200/AI`、`AWAvenue`、`blackmatrix7`）在入库时已预编译为纯正 QX 原生语法并剔除个人白名单，无需 `opt-parser`。
3. **38 个按 App 独立拆分的重写模块（动态启停 MitM）**：
   - 每个 App 的重写与精简 `hostname` 独立封装在 `rewrites/*.snippet` 中。在圈 X 界面关闭任意不常用的模块时，其对应的 MitM 域名也会同步停止 TLS 解密。
4. **移动网络与 iOS 50MB 内存深度优化**：
   - **高耗电 CDN 剔除**：不解密 `*.googlevideo.com`、淘宝 `gw.alicdn.com`/`heic.alicdn.com`、美团 `img.meituan.net` 等大流量音视频/图片 CDN。
   - **C 原生 `jsonjq` 管道合并**：高德地图 51 条重写合并为 23 条原生 `jsonjq-response-body`，百度网盘/滴滴/拼多多/微博/Reddit/Pinterest 全部走零 JS 原生引擎。
   - **基带休眠**：`alive-checking=false`（息屏不唤醒测速）、`check-interval=3600`、`server_check_timeout=3000`、`available` 惰性故障转移、内核级丢弃 `QUIC / STUN / B站 P2P 端口`。

---

## 三、 仓库结构

- `Cxze.conf`：主配置文件（已按实机 221 个已安装应用精准裁剪与定制）
- `rules/`：预编译原生分流规则集（含 IP/ASN `no-resolve` 防 DNS 泄漏），覆盖 `Direct_Apps`（群晖/Kimi/SteamCN/国内影音/网银）、`HK`（港银/八达通/Club Sim）、`Finance`（PayPal/Wise/MetaMask Web3）、`Social`（X/IG/Threads/FB/WhatsApp/ProtonMail/Zoom）、`Telegram`、`Google`、`Spotify`、`Steam`、`Microsoft`、`AppStore`、`DevTools`（GitHub/Adobe/Obsidian/Termius/Brave/Bible/影视刮削）以及 `Lan`, `AdBlock`, `YouTube`, `AI`, `TikTok`, `Apple`, `WeChat`, `China`, `ProxyGFW` 等
- `rewrites/`：按 App 拆分的独立 `.snippet` 重写模块（含 `overseas_opt.snippet` 海外网站/应用 0-RTT 外链直跳与 C 原生 `jsonjq` 净化、`porn_ads.snippet` 全站成人网站去广告与防弹窗净化，未安装应用的重写默认关闭以省电省内存）
- `scripts/`：自托管的全部上游 JS 脚本与静态 Mock JSON
- `icons/`：27 个 Koolson/Qure 高清彩色策略组图标
- `tools/sync-upstream.ps1`：上游同步、格式转换与白名单剔除脚本

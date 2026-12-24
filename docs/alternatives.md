# 候选内核对比（2026-12，实测于 H3C NX30 Pro / ImmortalWrt 24.10 / OpenClash 0.47.156）

## 结论

| 内核 | 语言 | 结果 | 说明 |
|---|---|---|---|
| mihomo 1.19.34（OpenClash 默认） | Go | 可用 | 内存 ~97MB；官方二进制 57MB（xz 13.7MB）放不进 64MB flash，需自行编 slim（34.7MB / xz 8.5MB） |
| clash-rs 0.14.0 | Rust | **不可用** | 对这批 VLESS-REALITY 节点报 `Reality authentication failed: the server sent an ordinary certificate` |
| **concord 0.1.1** | Rust | **可用** | 兼容 Clash 配置、支持 REALITY、自带 TUN/redir/tproxy、Clash REST API；32.7MB / xz 11.1MB |

### clash-rs 复现

同一份 OpenClash 生成配置：
- mihomo：`curl -x ... https://www.google.com/generate_204` → 204
- clash-rs：做 4 个变体（加/不加 `client-fingerprint: chrome`、是否保留 `support-x25519mlkem768`）全部失败，均为
  `Reality authentication failed`（日志来自 `clash-lib/src/proxy/transport/reality.rs` 的 `RejectNonRealityCert`）。
- 结论：clash-rs 当时的 REALITY 客户端与这类服务端不兼容（与配置写法无关）。

## 接入踩坑记录

1. **进程名**：OpenClash `check_core_status()` 用 `pidof clash` 判断内核存活；
   解压后的二进制必须命名为 `clash`（本方案放 `/tmp/clash`），否则 10 秒后判定 `Core Start Failed`。
2. **external-ui 路径**：concord 拒绝 home（`-d`）之外的字符串作为 `external-ui`
   （`config apply failed: external-ui: path is outside the home directory: /usr/share/openclash/ui`）。
   方案：`mount --bind /usr/share/openclash/ui /etc/openclash/ui` + 覆写 `external-ui: /etc/openclash/ui`。
3. **外部控制器 CORS**：concord（以及 clash-rs）不允许 `0.0.0.0:9090` 在未配置 CORS 时监听
   （clash-rs 直接 `API server: nothing to listen on`）。覆写：
   `external-controller-cors: {allow-origins: ['*'], allow-private-network: true}`。
4. **OpenClash 的 -age-secret-key**：`config_test` 会调用
   `$CLASH -t -d .. -f .. -age-secret-key ..`，包装脚本会丢掉不认识的参数，
   只把 `-t -c <cfg>` 传给 concord。
5. **geosite 路径**：concord 与 mihomo 一样在 home 中找 `GeoSite.dat` / `Country.mmdb`；
   本方案用 `/etc/openclash/GeoSite.dat -> /tmp/GeoSite.dat` 的软链（由 `clashcore` init 建立）。
6. **不要做**：在 OpenClash 页面里点「更新内核」，会覆盖 `/etc/openclash/clash_meta.xz` 与包装脚本。

## FlClash 的 Rust 部分（背景）

FlClash 0.9.5 的 Rust 代码分为：
- `plugins/native/rust`（`rust_api.dll`, flutter_rust_bridge）：窗口/托盘/热键/单实例/IPC/系统代理/PAC/WiFi SSID 等系统集成
- `services/helper`（`FlClashHelperService.exe`）：提权辅助服务，托管内核进程（`CoreManager`、`CORE_SHA256` 校验、JobObject）与 Windows ACL 检查
- `android/core/jni`：Android JNI 桥
- **`concord` submodule**：Rust 代理内核本体（本方案采用的正是它）

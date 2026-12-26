# openwrt-concord

把 [concord](https://github.com/concord-net/concord)（**Rust** 写的 Clash 兼容内核，FlClash 新版使用的核心）
装进 OpenWrt 的 [OpenClash](https://github.com/vernesong/OpenClash)，**替换原来的 mihomo（Go）内核**。

目标：**更低的内存/CPU 占用**，同时保留 VLESS-REALITY 等协议支持。

- 实测环境：H3C Magic NX30 Pro（MT7981 / ARM64 / 64MB flash）+ ImmortalWrt 24.10-SNAPSHOT（kernel 6.6）
  + OpenClash 0.47.156
- 内核：concord 0.1.1，`aarch64-unknown-linux-musl` 静态链接，32.7MB，xz 11.1MB
- 开机自启：已验证（reboot 后自动运行）

## 下载

- 预编译内核（`aarch64-unknown-linux-musl`，concord 0.1.1）：见 [Releases](https://github.com/2048lr/openwrt-concord/releases)
- 也可以自己编译：`./scripts/build-concord.sh`

## 实测对比（同一配置、同一批 VLESS-REALITY 节点）

| 指标 | mihomo 1.19.34 slim | concord 0.1.1 |
|---|---|---|
| 内核进程占用（ps 显示） | ≈97 MB | ≈54.5 MB |
| 可用内存（free） | ≈40 MB | ≈63 MB |
| 透明代理 | ✓ | ✓ |
| VLESS-REALITY 节点 | ✓ | ✓（clash-rs 做不了） |
| MetaCubeXD 面板 `/ui/` | ✓ | ✓ |
| Clash REST API `/version` `/group` | ✓ | ✓ |

透明代理、面板、API 等验证结果：
`google generate_204=204`、`github=200`、`baidu=200`、`/ui/=200`。

## 为什么不用别的内核

- **mihomo（Go）**：OpenClash 默认内核。功能没问题，只是内存占用偏高；官方最新版二进制 57MB（xz 13.7MB）塞不进 64MB flash，需要自行编 slim。
- **clash-rs（Rust）**：实测在你这类 REALITY 节点上认证失败
  （`Reality authentication failed: the server sent an ordinary certificate`），
  mihomo 用同一份配置正常，因此放弃。
- **concord（Rust）**：兼容 Clash 配置、支持 REALITY、自带 TUN/redir/tproxy 与 Clash REST API。✔ 采用

详细记录见 [docs/alternatives.md](docs/alternatives.md)。

## 仓库内容

```
scripts/build-concord.sh   交叉编译 concord（Linux / WSL2，x86_64 主机）
scripts/deploy.sh          上传 xz 并用 ssh 执行路由器安装脚本
scripts/update-dashboard.sh 更新 MetaCubeXD 面板（tgz 放 flash、解压到内存）
router/install.sh          在路由器上安装：内核 xz、init 脚本、包装脚本、覆写、bind mount
router/clashcore.init      /etc/init.d/clashcore（开机解压 + geosite + ui bind mount）
router/clash_meta.wrapper  /etc/openclash/core/clash_meta（参数翻译包装脚本）
router/custom_overwrite.snippet  OpenClash 自定义覆写要加的两行
docs/alternatives.md       候选内核对比与踩坑记录
docs/dashboard.md          控制面板（MetaCubeXD）的存放与更新方式
```

## 构建（Linux / WSL2）

```bash
./scripts/build-concord.sh ./out
# -> out/concord-aarch64      32.7MB 静态 aarch64
#    out/concord-aarch64.xz   11.1MB
```

脚本会自动准备（无需 root）：

- Rust `1.100.0`（concord 的 rust-toolchain.toml 锁定）+ `aarch64-unknown-linux-musl` target
- [cross-tools/musl-cross](https://github.com/cross-tools/musl-cross) 的 aarch64 工具链（release 20261001，带 sha256 校验）
- libclang（从 PyPI `libclang` wheel 取出，供 `boring-sys` 的 bindgen 使用）
- 构建参数：`--release --locked -p concord-desktop --bin concord --target aarch64-unknown-linux-musl --features jemalloc`

> 说明：release CI 的 musl 构建会关掉 `crt-static`（为加载 Tailscale/EasyTier 动态库），
> 本脚本保持静态链接；这两个库在运行时 dlopen，本方案用不到，不影响使用。

## 安装到路由器

前提：能 ssh 到路由器；OpenClash 已安装且工作正常；`/usr/share/openclash/ui` 存在（面板文件）。

```bash
# 1) 上传 concord xz
scp out/concord-aarch64.xz root@192.168.1.1:/tmp/concord.xz

# 2) 在路由器上执行安装脚本
ssh root@192.168.1.1 'sh -s' < router/install.sh
```

或一步：

```bash
ROUTER=root@192.168.1.1 ./scripts/deploy.sh out/concord-aarch64.xz
```

安装脚本做的事（可手工核对，见 router/install.sh）：

1. 把 `/etc/openclash/concord.xz` 放好；删除旧 `/etc/openclash/clash_meta.xz` 腾 flash
2. 写 `/etc/init.d/clashcore`（START=20）：解压 `concord.xz → /tmp/clash`、
   `GeoSite.dat.xz → /tmp/GeoSite.dat`；把 `/usr/share/openclash/ui` **bind-mount** 到 `/etc/openclash/ui`
3. 写包装脚本 `/etc/openclash/core/clash_meta`（`/etc/openclash/clash` 软链指向它）：
   把 OpenClash 的 `-d <dir> -f <cfg>` 翻译成 `concord run -d <dir> -c <cfg>`，
   `-t` 翻译成 `concord -t -c <cfg>`，`-v` 输出 `concord --version`
4. 在 `/etc/openclash/custom/openclash_custom_overwrite.sh` 的 `exit 0` 之前加两行覆写
   （CORS + `external-ui` 指向 home 内路径），见 [router/custom_overwrite.snippet](router/custom_overwrite.snippet)
5. 启动：`/etc/init.d/clashcore start` → `openclash.config.enable=1` → `/etc/init.d/openclash start`

验证：

```sh
pidof clash                                   # 应输出 pid
netstat -tlnp | grep :9090                    # API 已监听
tail -f /tmp/openclash.log                    # 看到 [INFO] started
```

面板：`http://<router>:9090/ui/`（MetaCubeXD）。

## 更新控制面板

面板文件以 2.6MB 的 tgz 放 flash，开机解压到内存再 bind 到 `/etc/openclash/ui`（省 flash）。
更新：`ROUTER=root@192.168.1.1 ./scripts/update-dashboard.sh`，细节见 [docs/dashboard.md](docs/dashboard.md)。

## 为什么需要这些改动（踩过的坑）

| 现象 | 原因 | 解法 |
|---|---|---|
| `Core Start Failed`，10 秒后内核被杀 | OpenClash 的 `check_core_status()` 用 **`pidof clash`** 判断存活 | 解压后的二进制必须叫 `clash`（`/tmp/clash`） |
| `config apply failed: external-ui: path is outside the home directory` | concord 要求 `external-ui` 路径在 home（`-d`）之内 | `mount --bind /usr/share/openclash/ui /etc/openclash/ui`，并把 `external-ui` 覆写为 `/etc/openclash/ui` |
| API 9090 不监听 / 面板连不上 | concord（和 clash-rs）对外部控制器（0.0.0.0）要求 CORS 配置 | 覆写 `external-controller-cors: {allow-origins: ['*'], allow-private-network: true}` |
| OpenClash 的启动检查卡在 `curl /group` | 检查在 300 秒内等 API 返回 200 | concord 的 Clash API 有 `/group`、`/version`，正常通过 |
| `check_core_status` 超时（非 TUN 模式） | 非 TUN 分支会 `curl http://<lan>:9090/group` | 同上，无需处理 |
| 风扇/负载高（偶发） | OpenClash LuCI 页面并发版本检查（curl） | 与本方案无关 |

OpenClash 的 CLI 与配置生成都不改，只加了覆写与 init 钩子；`/etc/init.d/openclash` 保持原样。

## 注意 / 回滚

- **不要在 OpenClash 页面点「更新内核/下载内核」** —— 它会把 mihomo 写回 `/etc/openclash/clash_meta.xz` 并覆盖包装脚本。
- 更新 OpenClash 版本后建议重新执行一次 `router/install.sh`（只会补缺，不改已有配置）。
- 回滚到 mihomo：
  1. 把原来的 mihomo xz 放回 `/etc/openclash/clash_meta.xz`
  2. 恢复 `/etc/openclash/core/clash_meta` 为指向 `/tmp/clash_meta` 的软链
  3. `/etc/init.d/clashcore` 改回解压 `clash_meta.xz → /tmp/clash_meta`
  4. 删掉覆写里的 `external-ui` 行（mihomo 的 `external-ui-name` 会把它拼成二层目录）

## 致谢与许可

- [concord-net/concord](https://github.com/concord-net/concord)（GPL-3.0-or-later）—— Rust 内核本体
- [vernesong/OpenClash](https://github.com/vernesong/OpenClash) —— OpenWrt 前端与管理脚本
- 本仓库的脚本与文档以 **MIT** 发布；发布的 concord 二进制按上游 **GPL-3.0-or-later** 分发。

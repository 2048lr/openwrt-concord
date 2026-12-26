# 控制面板（MetaCubeXD）更新与存放方式

路由器上的面板 = MetaCubeXD 静态站，由 concord 的 `/ui/` 提供（`external-ui: /etc/openclash/ui`）。

## 为什么要「tgz 在 flash、解压到内存」

- 面板解压后约 8.2MB，全塞进 overlay 会把 64MB flash 的剩余空间吃光
- 新版 MetaCubeXD release 自带 `compressed-dist.tgz`（2.6MB）→ 存 flash；开机解压到 `/tmp/ocui`（tmpfs），
  再 `mount --bind /tmp/ocui /etc/openclash/ui`
- `/etc/init.d/clashcore` 的 `start()` 已经包含这一步（若 tgz 不存在，则回退到 bind
  `/usr/share/openclash/ui/metacubexd`）

## 更新到最新版

```bash
ROUTER=root@192.168.1.1 ./scripts/update-dashboard.sh          # latest
ROUTER=root@192.168.1.1 ./scripts/update-dashboard.sh v1.281.1  # 指定版本
```

或手工：

```sh
# 1) 从 https://github.com/MetaCubeX/metacubexd/releases/latest 下载 compressed-dist.tgz
# 2) 上传到路由器
scp compressed-dist.tgz root@192.168.1.1:/etc/openclash/ui-metacubexd.tgz
# 3) 在路由器上解压到内存并 bind
ssh root@192.168.1.1 'sh -s' <<'EOF'
umount /etc/openclash/ui 2>/dev/null
mkdir -p /tmp/ocui /etc/openclash/ui
rm -rf /tmp/ocui/*
tar -xzf /etc/openclash/ui-metacubexd.tgz -C /tmp/ocui
mount --bind /tmp/ocui /etc/openclash/ui
EOF
```

浏览器请**强制刷新**（Ctrl+Shift+R）：旧版注册了 service worker（`sw.js`）可能缓存旧页面。

## 注意

- concord（和 clash-rs）**不支持 `external-ui-name`**：`external-ui` 指向的目录必须直接含 `index.html`。
  本方案把面板根目录（index.html、_nuxt、…）直接铺在 `/etc/openclash/ui` 下。
- 备份旧面板（可选）：
  `ssh root@router 'tar czf - -C /usr/share/openclash/ui metacubexd' > metacubexd-old.tar.gz`
- 不要用 OpenClash 页面里的「更新面板/切换面板」按钮：那是给 mihomo 路径设计的，会写
  `/usr/share/openclash/ui/metacubexd`，与本方案的面板位置无关。

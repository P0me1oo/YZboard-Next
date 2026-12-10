# YZboard Next

YZboard Next 官方安装脚本与正式发布包分发仓库。配套节点代理见 [YZAgent-Next](https://github.com/P0me1oo/YZAgent-Next)。

## 界面预览

### 管理台节点管理

![管理台节点列表与筛选](screenshots/nodes.png)

### 用户选购套餐

![用户查看套餐价格、流量及续费周期](screenshots/plans.png)

### 用户导入订阅

![用户选择设备和客户端导入订阅](screenshots/subscription.png)

## 运行要求

- 操作系统：Debian / Ubuntu（systemd）
- 架构：Linux `amd64` / `arm64`
- 权限：需要 `root` 权限执行安装与升级配置
- 依赖：安装脚本会自动检测并按需准备 PostgreSQL、Redis（可选本地缓存模式）与 HTTPS 证书

## 快速安装

下载最新正式版安装脚本并运行：

```sh
curl -fL --show-error -o install.sh https://github.com/P0me1oo/YZboard-Next/releases/latest/download/install.sh &&
sudo bash install.sh
```

也可指定固定版本安装：

```sh
sudo bash install.sh --version v0.90.0
```

查看全部可用参数（数据库、端口、后台入口、HTTPS 证书、非交互安装等）：

```sh
bash install.sh --help
```

## 在线升级与常用维护

新安装默认启用独立在线升级服务，可在管理台系统管理的面板升级页面检查更新、查看更新说明并一键升级（升级前自动备份，失败自动回滚）。

常用本机维护命令（需 `root`）：

```sh
yznextctl status             # 查看升级状态
yznextctl check              # 检查最新正式版本
yznextctl upgrade --confirm  # 命令行确认升级
yznextctl logs               # 查看面板与升级服务最近日志
yznextctl update port        # 修改面板监听端口
```

## 完整性校验

每次正式发布在 [Releases](https://github.com/P0me1oo/YZboard-Next/releases) 中提供：

- `yzboard-next-vX.Y.Z-linux-amd64.tar.gz` / `arm64.tar.gz`（面板后端、管理台前端、内置主题与升级维护程序）
- `install.sh`（配套安装脚本）
- `SHA256SUMS`（所有发布文件的 SHA-256 校验清单）
- `build-verification.json`（构建校验记录）

安装脚本与在线升级程序在解压前均会自动校验 `SHA256SUMS` 与包内清单文件哈希。

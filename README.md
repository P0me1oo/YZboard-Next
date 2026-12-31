# YZboard Next

YZboard Next 是使用 Rust 构建的管理面板，内置 Web 管理台、Clarity 和 Aurora 用户主题。支持用户与套餐管理、订单、订阅、服务器管理和工单。

本仓库提供 Linux 安装脚本和[正式发行包](https://github.com/P0me1oo/YZboard-Next/releases/latest)。支持 AMD64 和 ARM64，无需在服务器上编译。

## 安装

**从 v0.0.4 及更早版本切换至 v0.1.0 需全新安装。** 请使用独立空数据库。旧版请保留原环境，不要在线升级、复用旧库或导入旧备份。

安装和升级通过 `SHA256SUMS` 核对文件摘要，请使用可信的下载源。

在使用 systemd 或 OpenRC 的 Linux 服务器上，以 root 身份执行以下命令。

```sh
curl -fL --proto '=https' --proto-redir '=https' -o install.sh \
  https://github.com/P0me1oo/YZboard-Next/releases/latest/download/install.sh &&
sh install.sh
```

1. 选择数据库。默认安装本机 PostgreSQL，也可使用内置 SQLite 或已有 PostgreSQL 专用空库。
2. 选择访问方式。自动 HTTPS 需要域名已解析到本机，且公网可访问 80 和 443 端口。也可以导入证书或使用已有反向代理。
3. 确认安装设置，完成后妥善保存管理入口、账号和初始密码。

## 配套 Agent

请使用 [YZAgent-Next v0.1.0](https://github.com/P0me1oo/YZAgent-Next-Releases/releases/tag/v0.1.0)，在新面板中生成安装凭据。

## 界面预览

以下截图使用 v0.0.1 和演示数据。

### 管理台运行概览

![管理台运行概览](screenshots/runtime.png)

### Clarity 用户首页

![Clarity 用户首页](screenshots/clarity-home.png)

### Aurora 用户首页

![Aurora 用户首页](screenshots/aurora-home.png)

## 维护

运行 `yzctl` 打开维护菜单，也可直接执行以下命令。

| 命令 | 用途 |
| --- | --- |
| `yzctl status` | 查看服务状态 |
| `yzctl doctor` | 检查运行环境 |
| `yzctl update` | 检查并安装正式更新 |
| `yzctl rollback` | 回滚到上一次升级前的快照 |

执行更新前，请先在管理台的 **系统管理 → 面板升级** 查看更新说明，确认目标版本支持升级。

[更新日志](CHANGELOG.md)

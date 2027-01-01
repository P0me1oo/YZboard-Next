# YZboard Next

YZboard Next 是使用 Rust 构建的管理面板，内置 Web 管理台、Clarity 和 Aurora 用户主题。支持用户与套餐管理、订单、订阅、服务器管理和工单。

本仓库提供 Linux 安装脚本和[正式发行包](https://github.com/P0me1oo/YZboard-Next/releases/latest)。支持 AMD64 和 ARM64，无需在服务器上编译。

## 安装

```sh
curl -fsSL https://github.com/P0me1oo/YZboard-Next/releases/latest/download/install.sh -o install.sh && sh install.sh
```

1. 选择数据库。默认安装本机 PostgreSQL，也可使用内置 SQLite 或已有 PostgreSQL 专用空库。
2. 选择访问方式。自动 HTTPS 需要域名已解析到本机，且公网可访问 80 和 443 端口。也可以导入证书或使用已有反向代理。
3. 确认安装设置，完成后妥善保存管理入口、账号和初始密码。

## 配套 Agent

请使用 [YZAgent-Next v0.1.1](https://github.com/P0me1oo/YZAgent-Next/releases/tag/v0.1.1)，在新面板中生成安装凭据。

## 界面预览

### 管理台运行概览

<p align="center">
  <img src="screenshots/runtime.png" alt="管理台运行概览" width="800">
</p>

## 维护

运行 `yzctl` 打开维护菜单，也可直接执行以下命令。菜单和快捷命令都会显示当前步骤和进度。

| 命令 | 用途 |
| --- | --- |
| `yzctl status` | 查看服务状态 |
| `yzctl doctor` | 检查运行环境 |
| `yzctl update` | 检查并安装正式更新 |
| `yzctl backup` | 暂停服务并创建手动快照，完成后显示快照编号 |
| `yzctl rollback` | 选择手动快照，恢复程序、数据库和配置 |
| `yzctl admin username` | 单独更改管理员用户名，可自填或随机生成 |
| `yzctl admin password` | 修改管理员密码，两次输入均显示明文 |
| `yzctl admin recover` | 重置账号、密码和登录保护，新凭据仅在终端显示一次，不生成恢复文件 |

升级前建议先手动备份。升级使用的临时快照会在升级成功或恢复成功后清理。改密和完整恢复请使用可信终端，避免共享屏幕或录制会话。

[更新日志](CHANGELOG.md)

<div align="center">

# Shiroko-NapCat

_Modern OneBot 11 protocol-side framework, continuing Shiroko-NapCat._

社区续作 · Community continuation

</div>

---

## 项目状态

- 基于最后一份完整源码快照 **v4.18.42**（2026-10-30，commit `98d781d1`）继续维护。
- 短期目标：保持 OneBot 11、现有 HTTP / WebSocket / WebUI 接口与配置格式兼容，修复问题、补齐构建与发布流程。
- 中期目标：跟进 NTQQ 客户端更新，维护加载器、协议字段与平台适配。
- 本项目为社区续作，**非官方**，与腾讯无隶属关系。

> 仅用于学习、研究与个人自动化。请遵守当地法律法规及腾讯服务条款，自行承担使用风险。

## 来源与授权

| 项目 | 说明 |
|:-:|:--|
| 基线版本 | v4.18.42 / `98d781d19815d1625b24d717ce280ecf0a4f6d0c` |
| 授权 | 在原始作者许可下继续维护，详见 [NOTICE.md](NOTICE.md) |

原始 `LICENSE` 完整保留在仓库根目录。

## 快速开始

当前版本仍沿用 Shiroko-NapCat 的使用方式：

1. 安装并登录 NTQQ。
2. 使用本仓库构建的 Shell / Framework 加载 Shiroko-NapCat。
3. 通过 WebUI 配置 OneBot 11 网络（HTTP / WebSocket）。

构建产物与使用说明会随后续版本更新。历史版本结构与文档可参考上游快照。

```bash
# 安装依赖
pnpm install

# 构建 Shell
pnpm build:shell

# 构建 Framework
pnpm build:framework

# 构建 WebUI
pnpm build:webui

# 类型检查 / 测试 / Lint
pnpm typecheck
pnpm test
pnpm lint
```

## Linux 一键部署（推荐）

一键安装 Shiroko-NapCat（自动从 Release 下载并部署）：

```bash
curl -fsSL https://raw.githubusercontent.com/zhonghehui-team/Shiroko-NapCat/main/scripts/install.sh -o install.sh
sudo bash install.sh
```

如果 `raw.githubusercontent.com` 无法访问，可使用镜像下载脚本：

```bash
curl -fsSL https://ghproxy.imciel.com/https://raw.githubusercontent.com/zhonghehui-team/Shiroko-NapCat/main/scripts/install.sh -o install.sh
sudo bash install.sh
```

脚本会自动检测本地 QQ：未检测到时，若发布包内带有 `qq/` 内置 QQ 安装包会自动安装；若没有内置包，可加 `--install-qq` 联网下载官方最新版：

```bash
sudo bash install.sh --install-qq
```

### 常用参数

```bash
# 安装指定版本
sudo bash install.sh --version v5.0.0-shiroko.1 --install-qq

# Framework 模式
sudo bash install.sh --mode framework

# 自定义安装目录 / 不创建 systemd 服务
sudo bash install.sh --install-dir /srv/shiroko-napcat --no-service

# 指定 QQ 包格式（deb/rpm/appimage）
sudo bash install.sh --install-qq --qq-package deb

# 指定 QQ 安装包 URL（可配合镜像）
sudo bash install.sh --qq-url "https://ghproxy.imciel.com/https://github.com/zydou/QQ-Linux/releases/download/3.2.28-260429/QQ-3.2.28-260429-amd64.deb"
```

### 从发布包本地安装（离线/内置 QQ）

下载 [Releases](https://github.com/zhonghehui-team/Shiroko-NapCat/releases) 中的 `NapCat.Shell.zip`，解压后执行包内脚本：

```bash
unzip NapCat.Shell.zip -d Shiroko-NapCat.Shell
cd Shiroko-NapCat.Shell
sudo bash install.sh --local . --install-qq
```

### 安装流程说明

安装脚本会按以下顺序执行：

1. 检测系统环境（架构、包管理器、依赖命令）
2. 使用本地发布包/目录（`--local` 或自动检测当前目录）
3. 部署到安装目录（默认 `/opt/shiroko-napcat`，保留现有 `config/` 与 `logs/`）
4. 生成默认 `config/napcat.json`（首次安装）与 `run.sh`
5. 未检测到本地 QQ 时自动安装发布包内置 QQ；若无内置包且指定 `--install-qq`，则下载官方最新版 QQ
6. 创建 systemd 服务（可用 `--no-service` 跳过）

## 发布

推送形如 `vX.Y.Z-shiroko.N` 的 tag 会触发 `.github/workflows/release.yml`，
自动构建并发布 `NapCat.Shell.zip` 与 `NapCat.Framework.zip`。其他 tag 名称或手动发布
可以在 Actions 中运行 `Release` 工作流并填写版本号。

发布资产名称保持与上游一致，旧版 WebUI 的在线更新功能因此可以继续工作。

## 仓库结构

```
packages/
  napcat-core/          # 核心
  napcat-onebot/        # OneBot 11 实现
  napcat-protocol/      # 协议层
  napcat-shell/         # Shell 入口
  napcat-framework/     # Framework 入口
  napcat-webui-*/       # WebUI 前后端
  napcat-native/        # 原生模块
  napcat-napi-loader/   # N-API 加载器
  ...
```

## 参与贡献

- 提交前请先开 Issue 说明问题或方案，避免大改动直接 PR。
- 保持与现有代码风格、目录结构和 API 兼容性一致。
- 不要提交账号凭证、Cookie、日志中的隐私数据或任何未授权的第三方代码。
- 新增依赖请确认许可证兼容。

## 致谢

- 上游社区的所有贡献者
- [Lagrange.Core](https://github.com/LagrangeDev/Lagrange.Core)
- [AstrBot](https://github.com/AstrBotDevs/AstrBot)
- [MaiBot](https://github.com/MaiM-with-u/MaiBot)
- [qq-chat-exporter](https://github.com/shuakami/qq-chat-exporter/)
- 以及屏幕前的你

# event ![Swift](https://img.shields.io/badge/Swift-6.2+-F05138) ![Platforms](https://img.shields.io/badge/platforms-macOS%20%7C%20Linux-lightgrey)

[![License](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE) [![Twitter Follow](https://img.shields.io/twitter/follow/FradSer?style=social)](https://twitter.com/FradSer)

[English](README.md) | **简体中文**

一个纯 Swift 编写的 CLI 工具，用于管理 Apple 提醒事项和日历。在 macOS 上通过 EventKit 直接读写 Apple 数据；在 Linux 上则基于一个与 Cloudflare D1 后端保持同步的本地 SQLite 存储工作。

## 功能特性

- 创建、读取、更新和删除提醒事项
- 完整的日历事件 CRUD 操作
- 将提醒事项组织到列表中
- 在提醒事项中添加和管理子任务
- 为提醒事项添加标签以便组织
- Markdown（默认）和 JSON 输出
- 通过 `event sync` 用 Cloudflare D1 在多设备间云同步
- 同时支持 macOS（EventKit）和 Linux（本地 SQLite + 同步）

## 系统要求

- Swift 6.2 或更高版本
- **macOS** 14.0 或更高版本 —— 通过 EventKit 直接读写 Apple 提醒事项和日历
- **Linux** —— 没有 EventKit，因此 `event` 基于位于 `~/.local/share/event-sync/local.db` 的本地 SQLite 数据库工作。先运行 `event sync` 从 Cloudflare D1 填充数据，之后用相同的命令操作这些数据

## 安装方法

### Homebrew（推荐）

```bash
# 添加 tap
brew tap FradSer/brew

# 安装
brew install event
```

### 源码编译安装

```bash
# 克隆仓库
git clone https://github.com/FradSer/event.git
cd event

# Linux 编译安装（macOS 请使用下方的签名构建）
swift build -c release
cp .build/release/event /usr/local/bin/
```

### macOS 独立签名构建

在仓库根目录运行 `scripts/build-and-sign.sh`，即可构建并验证
`.build/standalone/event`。安装时使用此文件。脚本嵌入 EventKit 用途说明，
启用强化运行时，并使用 `me.frad.event` 作为签名标识符。默认构建当前机器的架构，
也可传入 `arm64` 或 `x86_64` 指定目标架构。发布包使用相同的临时签名，
不含 Developer ID 或公证。可通过 `APPLE_SIGNING_IDENTITY` 指定钥匙串中的签名身份。
运行 `scripts/verify-signature.sh .build/standalone/event` 可检查签名和元数据，
无需访问个人数据。

macOS 仍会判断哪个宿主进程负责请求权限。桌面启动器也需要相应的用途说明和授权项，
子进程的签名无法替宿主获得授权。请从实际使用的宿主验证访问权限。
加密同步需要在各设备配置相同的 `EVENT_ENCRYPTION_KEY`。

### 首次运行 - 授予权限（macOS）

首次运行时，工具会请求访问提醒事项和日历的权限。如果系统权限对话框没有弹出，你可以手动授予权限：

**推荐：使用 AdvancedReminderEdit 快捷指令**
- 下载 [AdvancedReminderEdit](https://www.icloud.com/shortcuts/b578334075754da9ba6e50b501515808)
- 打开「快捷指令」应用并运行一次该快捷指令
- 链接中的快捷指令可处理 URL 和父提醒事项，但可能忽略旗标或标签。即使快捷指令执行成功，CLI 也会在标准错误流提示你到「提醒事项」核实这些字段。

如需修复本地的 **AdvancedReminderEdit**，请用输入中的 `title` 和 `list`
查找提醒事项。只在匹配到唯一结果时继续，将该结果保存在变量中。
如果输入中有 `isFlagged`，用「编辑提醒事项」对该变量设置旗标，`Yes` 表示添加，
`No` 表示取消。如果输入中有 `tags`，按逗号拆分，并将标签设置到同一个变量上。
保留未传入的字段。EventKit 无法核实这些字段，请在「提醒事项」中确认。
CLI 不会替换已安装的快捷指令。

或者，你也可以在系统设置中手动开启权限：
- 系统设置 > 隐私与安全性 > 提醒事项 > 启用「终端」
- 系统设置 > 隐私与安全性 > 日历 > 启用「终端」

## 使用方法

### 提醒事项

```bash
# 列出提醒事项
event reminders list

# 按 ID 读取单个提醒事项（无需扫描列表）
event reminders get --id REMINDER_ID --json

# 创建提醒事项
event reminders create --title "购买日用品"

# 创建带标签的提醒事项
event reminders create --title "购买日用品" --tags "购物,紧急"

# 标记提醒事项为已完成
event reminders update --id <REMINDER_ID> --completed

# 在到期时及提前一小时提醒(需要带时间的截止日期;默认不添加提醒)
event reminders create --title "给银行打电话" --due "2026-10-01 09:00:00" --alarm 0 --alarm 60

# 替换、追加或清除定时提醒(保留位置提醒)
event reminders update --id <REMINDER_ID> --alarm 15
event reminders update --id <REMINDER_ID> --add-alarm 1440
event reminders update --id <REMINDER_ID> --clear-alarms

# 移动到另一个列表（仅 macOS）。若 EventKit 拒绝移动，则改用 AppleScript：
# macOS 会请求控制“提醒事项”的自动化权限，且 ID 可能改变
event reminders update --id <REMINDER_ID> --list "工作"

# 删除提醒事项
event reminders delete --id <REMINDER_ID>
```

### 日历

```bash
# 列出日历事件
event calendar list

# 列出指定日期范围内的事件
event calendar list --start "2026-03-01" --end "2026-03-31"

# 创建事件
event calendar create --title "会议" --start "2026-03-10 14:00:00" --end "2026-03-10 15:00:00"

# 在指定 IANA 时区创建定时事件
event calendar create --title "纽约会议" --start "2026-03-10 14:00:00" --end "2026-03-10 15:00:00" --timezone America/New_York

# 在 macOS 上，不改变开始或结束时刻即可更新定时事件的时区
event calendar update --id EVENT_ID --timezone America/Los_Angeles
```

`--timezone` 接受 IANA 时区标识符，仅适用于定时事件。在 macOS 上，创建和更新会按指定时区解析定时时间；没有新日期的更新会保留事件的开始和结束时刻。在 Linux 和同步后端中，该标识符会作为事件元数据保留。

日历同步 payload 会携带日期格式版本，使新客户端能够区分带事件时区的日期和旧客户端写入的记录。缺少该标记的旧记录会继续按之前的机器本地时间解释，直到由权威 macOS 设备重新序列化；仅凭旧 payload 无法恢复最初写入机器的时区。在多设备间依赖事件时区前，请先从该设备重新同步旧日历记录。

### 列表

```bash
# 列出所有提醒事项列表
event reminders lists list

# 创建列表
event reminders lists create --name "工作"
```

### 同步（Cloudflare D1）

`event sync` 通过 Cloudflare Worker（后端为 D1）在多台设备之间同步提醒事项、日历事件和列表。

**位置隐私**　请升级每台参与同步的设备。新版会在下次写入该条提醒时加密位置触发器，
包括地点名称和经纬度。安装更新不会重写远端已有记录或备份。旧版客户端仍可能上传
位置触发器的明文副本。服务器仍可看到提醒事项标题、列表名称和日期。

#### 1. 部署 Worker（一次性）

Worker 源码是 canonical [apple-sync-kit/worker](https://github.com/FradSer/apple-sync-kit/tree/main/worker)
的快照，已为 event 预配置（`ENTITIES="reminders,calendar_events,reminder_lists"`）。

```bash
cd skills/apple-events/references/worker
pnpm install
pnpm exec wrangler login
pnpm exec wrangler d1 create event-sync   # 把输出的 database_id 填入 wrangler.toml
pnpm run db:migrate:remote                # 创建 D1 数据表
openssl rand -hex 32 | pnpm exec wrangler secret put API_TOKEN   # 自动生成并设置一个强随机 token
pnpm run deploy                           # 输出 https://<worker>.workers.dev
```

> **升级已有部署：** 拉取游标现在使用迁移 `0002_events_seq_cursor` 新增的单调递增
> `seq` 列。拉取本次改动后，请重新运行 `pnpm run db:migrate:remote`，再运行
> `pnpm run deploy`。仍持有旧时间戳游标的设备会在下次拉取时自愈（从头重拉一次
> 并重新对齐），客户端无需任何操作。

#### 2. 在每台设备上配置

设置两个环境变量 —— 写入 `~/.zshrc`（或 `~/.bashrc`）以便跨终端持久生效：

```bash
export EVENT_SYNC_API_URL=https://<your-worker>.workers.dev
export EVENT_SYNC_API_TOKEN=<第 1 步设置的 API_TOKEN>
# EVENT_SYNC_DEVICE_ID 可选，未设置时默认使用主机名

event sync status   # 验证配置
```

环境变量优先。未设置时，`event` 会回退到 `event sync config --api-url <URL>
--api-token <TOKEN>` 写入的配置文件（`--device-id` 可选，默认使用主机名）。

> **注意：** 配置文件 `~/.config/event-sync/config.json` 以明文存储 API token
> （权限 `0600`，仅属主可读）。请勿提交到版本控制或复制到共享存储。

#### 3. 同步

```bash
event sync   # 完整双向同步：先拉取，再推送
```

在每台设备上运行即可。device id（默认用主机名）区分各设备，设备不会把自己刚推送的数据又拉回来。在 Linux 上，这是新机器上的第一步 —— 它会先填充本地 SQLite 存储，之后其他 `event` 命令才有数据可显示。

高级用法 —— 单向 / 按类型同步：

```bash
event sync push --type all      # 仅推送
event sync pull --type calendar # 仅拉取，且只同步一种类型
```

> **注意：** 日历同步仅覆盖过去一年到未来两年范围内的事件，超出该窗口的事件不会同步。
> 冲突按“最后写入优先”解决：拉取不会覆盖比服务器版本更新的本地副本，该副本会在下次同步时推送。
> 所有实体的游标、ID 映射和快照都会原子写入 `~/.config/event-sync/sync-state.json`。

更多命令请运行 `event --help`。

## Agent Skill

[`apple-events`](skills/apple-events/) skill 可让 AI agent 通过 `event` 直接管理你的 Apple 提醒事项和日历。

1. 确保 `event` CLI 已安装并在系统 PATH 中。
2. 安装 skill：
   ```bash
   npx skills add https://github.com/FradSer/event --skill apple-events
   ```

## 相关项目

- [apple-sync-kit](https://github.com/FradSer/apple-sync-kit) — 共享的同步库和
  canonical D1 Worker（`worker/`），驱动 `event sync`
- [note](https://github.com/FradSer/note) — Apple Notes 的配套 CLI；
  同样的架构，独立的后端

## 许可证

MIT License

## 作者

Frad Lee - [frad.me](https://frad.me)

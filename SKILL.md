---
name: windows-deep-cleaner
description: 排查 Windows C 盘空间占用并清理已确认的缓存、升级暂存和卸载残留。适用于 C 盘满、清理后仍占用很大、查找隐藏大文件，以及核实实际释放空间。
---

# Windows C 盘空间排查与清理

先找出大项，再按用户授权处理，最后核实释放量。用户说“刚清过”“还是很满”时，比较清理后仍存在的占用，不要重复执行一轮小缓存删除就结束。只询问原因时先报告占用，不把排查自动扩大为删除。

## 先盘点完整空间

使用 [scripts/Get-DiskHogs.ps1](scripts/Get-DiskHogs.ps1) 做只读元数据扫描，输出路径放在当前工作区：

```powershell
& '<skill-directory>\scripts\Get-DiskHogs.ps1' -ScanRoot 'C:\' -OutputPath '<workspace>\c-drive-space-report.json'
```

脚本记录卷容量、剩余空间、根目录占用、各级目录、大文件、访问失败及跳过的链接。不读取文件内容，不删除文件，不修改权限。通过当前环境实际可用的命令工具运行；读取受限时按环境的权限流程处理，不要把“拒绝访问”或空结果当作 0 字节。

盘点应覆盖下列类别，并先解释最大的几项：

| 类别 | 重点位置 | 判断要点 |
|---|---|---|
| 升级及旧系统 | `C:\$WINDOWS.~BT`、`C:\$WINDOWS.~WS`、`C:\Windows.old` | 普通缓存清理可能漏掉；走系统清理流程 |
| 回收站 | `C:\$Recycle.Bin` | 删除到回收站仍占空间；检查大型 ISO、安装包 |
| 当前系统 | `Windows`、`WinSxS`、`Installer`、`SoftwareDistribution` | 单列正常系统占用；不手动删除组件库、安装缓存或更新数据库 |
| 软件安装 | 两个 `Program Files`、`ProgramData`、`AppData\Local\Programs` | 占用大不代表是垃圾；不用的应用走卸载流程 |
| 用户数据 | `AppData\Local`、`Roaming`、`LocalLow`、下载、文档、桌面 | 拆出具体软件、下载包、缓存及真实数据 |
| 隐藏开发目录 | `.cache`、`.gemini`、`.codex`、`.vscode`、`.bun`、浏览器运行时 | 确认所属产品和用途；不能按名称把整个目录视为缓存 |

**区分三种数字：** 文件逻辑大小、系统清理工具预计可释放量、卷剩余空间的实际增量。硬链接、压缩、受保护内容会造成差异；不要把父子目录相加，也不要承诺“目录多大就能释放多大”。列出扫描盲区。实际占用与扫描和数差异较大时，再检查硬链接、保留存储或还原点。

## Windows 升级暂存：发现后不要漏处理

发现升级暂存很大、设置页没有对应条目，或用户提供磁盘清理截图时，读取 [references/windows-upgrade-cleanup.md](references/windows-upgrade-cleanup.md)。

关键路线是：**设置 → 系统 → 存储 → 临时文件；未列出升级安装文件时，继续打开管理员版“磁盘清理”，选择“临时 Windows 安装文件”。** 只清理已获授权的类别。不能因设置页只列出几十 MB，就判断升级目录已清空。

## 应用数据的处理边界

| 应用或目录 | 可调查的项目 | 不应默认执行的操作 |
|---|---|---|
| 飞书、微信、QQ、腾讯会议等 | 应用内存储管理、已确认的媒体缓存；即使聊天目录已迁至非 C 盘，也排查 `AppData\Roaming\Tencent` 下的 `WXWork\upgrade`、`WXWork\patch`、`xwechat\log` 等纯升级包与日志 | 整删聊天目录、数据库、附件、未同步数据，或 `xwechat\radium` / `xplugin` 运行组件 |
| 剪映 `JianyingPro\User Data` | 已确认可重下的 `Download` 素材、`Cache` | 把项目、草稿或用户素材当成缓存 |
| WPS `kingsoft` | `office6\cache`、核实用途后的插件下载缓存 | 宣称 `wps\addons` 全部“绝对安全”并整删；可能有在用插件 |
| Code、Trae、CodeBuddy、Antigravity 等 | `Cache`、`Code Cache`、`CachedData`、`CachedExtensionVSIXs`、`Crashpad`、`logs`、下载中断的 `.part` 文件；按**目录内最新文件修改时间**对比**当前运行进程路径**，排查停更数月的老版本扩展/历史迁移目录（如老版 `.antigravity\extensions`、已弃用 IDE 残留）及可重下的 `ms-playwright` / `npm-cache` / `pip` / `uv` | 整删当前在用版本的配置、扩展、活跃工作区/对话目录或运行本体 |
| 应用 updater、安装包与多版本残留 | 核实应用已更新且没有安装任务后，清理过期下载（如 `AppData\Local\*-updater\installer.exe`）、`AppData\Local\Programs\<App>` 中确认未在运行的旧版本号目录（如浏览器双版本）、以及 `AppData\Local\uv` 等可再生包缓存 | 删除正在应用的更新、当前运行的版本目录，或用户仍需保留的安装包 |
| Notion 等离线应用 | 应用内清理、已同步的可再生缓存 | 默认整删数据目录；可能丢失未同步编辑和登录状态 |
| 不再使用的软件 | 确认归属，运行官方卸载程序，再核对专属残留；若注册表已无卸载项但目录仍在（如已卸载浏览器的 `User Data` 与独立 `Updater`），先执行目录内官方 `uninstall.cmd` 再清残留目录 | 仅因名字像广告软件就强杀和整删 |

同名不代表同一产品。例如 `.gemini` 可能存放 Antigravity、CLI、浏览器配置和任务产物，并不等同于 Gemini 桌面应用的安装目录。卸载一个应用不授权删除所有同名目录。

## 执行及防止误删

- 依据已有会话授权处理明确的清理项；新增个人数据删除、卸载其他应用等范围需先说明具体对象。不要反复索要已给出的同一授权。
- 递归删除前验证解析后的绝对路径就是已确认目标，检查重解析点；不要跟随链接越界。使用同一 PowerShell 会话和 `-LiteralPath`，不要把枚举结果拼接成另一种 shell 的删除命令。若 PowerShell 5.1 因 `MAX_PATH`（260 字符限制）报 `Could not find a part of the path`，在已确认非重解析点且获授权的前提下，改用 `cmd /c rd /s /q "\\?\<绝对路径>"` 完成清理。
- 在用文件先正常关闭对应应用；只在必要且不损失未保存工作时终止其进程。删除失败要记录剩余项，不因命令输出了“完成”就算成功。
- 清理任务不应重置或扩大 `AppData`、用户目录、系统目录的 ACL，也不应删除运行库。若出现闪退，另行依据日志诊断；不能仅凭时间先后认定清理造成故障。
- 诊断文件和临时备份优先放在工作区所在非 C 盘；完成后清理本次生成的大型临时转储，保留必要的精简报告。

## 完成条件

1. 清理前后用相同来源读取 C 盘真实剩余空间（如 `Get-CimInstance Win32_LogicalDisk` 或 `Get-PSDrive C`）；读取失败明确说明，不能把空值四舍五入成 0。
2. 检查目标目录或清理项目是否仍存在、还占多少。系统清理提示需重启时，报告待完成状态，不强制重启。
3. 报告：处理了什么、实际释放多少、现在剩余多少、还有哪些大项未处理及原因。区分缓存、正常安装占用、个人数据和正在使用的升级文件。
4. 仅打开清理窗口、看到预计释放量或发出删除命令，都不等于已清理完成。大项仍在时继续排查，或明确给出具体待办；不能把几十 MB 的缓存清理说成“C 盘已清理干净”。
5. 用户反馈“以前清完剩更多 / 想长期优化”时，补充排查近期增长的 AI 工具历史会话目录（如 `.gemini\antigravity\conversations`）、可原生迁移至非 C 盘的 `Downloads` 与 `Documents\WXWork`，以及 `SoftwareDistribution\Download` 被更新服务锁死的情况（装完重启后清理，或在管理员终端执行 `DISM /Online /Cleanup-Image /StartComponentCleanup`）。

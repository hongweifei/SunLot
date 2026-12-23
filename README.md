# SunLot

SunLot 是中文表层与 MoonBit 语法面双向输入的编译器。`.sun` 与 `.mbt` 输入共享统一语法树、语义检查、中间表示、优化、后端与运行库；当前实现覆盖语言参考与测试列出的构造。

SunLot 的唯一可执行文件为 `sun`，在单个可执行文件中提供编译器、构建、运行、测试、格式化、工程创建与清理能力。`sun` 直接接受 `.sun` 与 `.mbt` 两种第一类源文件，通过原生后端输出目标产物；运行库与平台适配层使用 SunLot 编写，由 `sun` 编译；MoonBit 生态包（如 `moonbitlang/core`、`moonbitlang/x`）以本地目录或系统依赖解析目录提供，`sun` 读取其 `moon.mod`、`moon.pkg` 与 `.mbti`/`.suni` 接口摘要，按包选择 `.mbt` 源码编译或使用编译器内建原语与运行库映射。产品产物不链接 C 运行时，不依赖 `libc`。

## 架构

SunLot 的编译链为双前端到统一语法树，再经过语义检查、降级、中间表示、优化、校验、链接与后端输入。后端注册表当前包含 `原生`，提供 x86_64 与 AArch64 架构后端及 ELF64、PE32+、Mach-O 64、裸机 ELF64 格式写出，支持 `linux`、`windows`、`macos` 与裸机目标。目标解析接受 `wasm32`；构建阶段按后端注册表拒绝该目标。运行库与平台适配层随目标参与编译；可源码编译的 MoonBit 生态包以 `.mbt` 源码进入前端，其余包通过编译器内建原语或运行库映射链接。

```mermaid
flowchart TD
  SUN[".sun 中文源码"] --> FE["双前端<br/>SunLot 中文表层与 MoonBit 语法面"]
  MBT[".mbt MoonBit 源码"] --> FE
  STD["MoonBit 生态包<br/>本地目录、.mbt 源码与 .mbti 接口摘要"] --> FE
  FE --> AST["统一语法树"]
  AST --> SEM["语义分析与类型检查"]
  SEM --> LOWER["降级"]
  LOWER --> IR["自研中间表示"]
  IR --> OPT["优化"]
  OPT --> VERIFY["校验"]
  VERIFY --> LINK["链接与后端输入<br/>已链接并校验的 IR 模块"]
  LINK --> REG["后端内置注册表<br/>当前内置：原生"]
  REG --> API["编译后端接口<br/>生成产物(后端输入)"]
  API --> NAT["原生后端"]
  NAT --> X86["x86_64 架构后端"]
  NAT --> A64["AArch64 架构后端"]
  X86 --> FORMAT["格式写出<br/>ELF64 / PE32+ / Mach-O 64 / 裸机 ELF64"]
  A64 --> FORMAT
  FORMAT --> OUT["产品产物"]
  RT["自研运行库<br/>核心服务、内建原语与引用计数运行时"] --> FORMAT
  PLAT["平台适配层<br/>Linux / Windows / macOS / BareMetal x86_64 与 aarch64"] --> RT
```

MoonBit 生态包以本地目录导入。`sun` 读取 `moon.mod`、`moon.pkg` 与 `pkg.generated.mbti`/`.suni` 接口摘要，接口摘要装载函数、值、类型、特质与实现等签名信息；直接导入且可取得本地源码、未映射到运行库的生态包进入源码编译队列。驱动依据接口摘要创建链接桩，合并后按调用发现并编译传递源码依赖，最终将生态包 IR、用户包、运行库与平台适配层链接为后端输入。编译器内建原语与运行库映射覆盖不进入源码编译的包，当前源码编译、运行验证与剩余阻塞项以 [`测试/生态/能力矩阵.md`](测试/生态/能力矩阵.md) 为生态验证记录。

实现分层、前端与语义、中间表示、后端、运行库、测试边界与真实限制见 [`docs/实现.md`](docs/实现.md)。

## 目录结构

```text
SunLot/
├── src/       编译器实现（MoonBit 包）
├── 运行库/    产品运行库与平台适配（SunLot）
├── 测试/      统一测试入口、集成/单元套件与脚本包装
├── 工具/      版本与发布辅助脚本
├── docs/      最终设计与规范文档
└── 示例/      语言示例
```

`src/` 包含公共包、编译器各层与驱动包，包路径使用中文，父包与子包并存；`运行库/` 按核心、内建、平台与测试分组，作为一个运行时模块编译；`测试/` 提供统一入口 `测试/run.py`。`docs/` 当前只包含 `语言规范.md`、`实现.md` 与 `工具链.md`。

固定包别名为：`@pub`（公共）、`@ast`（前端父包）、`@lex`/`@parse`/`@mbt`/`@entry`/`@fmt`（前端子包）、`@sem`（语义父包）、`@builtin`/`@iface`/`@check`（语义子包）、`@ir`（中间表示父包）、`@lower`/`@opt`/`@verify`（中间表示子包）、`@backend`（后端父包）、`@bapi`/`@x64`/`@a64`/`@fmt`（后端子包）、`@driver`（驱动父包）、`@proj`/`@pipe`/`@cmd`（驱动子包）。

## 构建与测试

构建 SunLot 编译器需要 MoonBit 安装目录包含 `moon` 与 `moonc`。工具按以下顺序定位 `moon`：

1. 显式 `MOON_HOME` 下的 `bin/moon` 或 `bin/moon.exe`；
2. `PATH` 中的 `moon`；
3. 默认安装目录 `~/.moon/bin/moon` 或 `~/.moon/bin/moon.exe`。

找不到时安装 MoonBit，或设置 `MOON_HOME`。当前 Windows 安装位置为 `%USERPROFILE%\.moon\bin\moon.exe` 与 `%USERPROFILE%\.moon\bin\moonc.exe`；当前 `PATH` 未直接包含这两个命令。执行构建命令前确认 `moon` 已按上述顺序解析。

已验证版本：`moon 0.1.20261207 (454d7df 2026-12-07)`；`moonc v1.0.0-rc2+ca74ebe6d (2026-12-04)`；`moon version --all` 中 moon、moonc、moonrun 同版本。在仓库根目录执行：

```bash
moon check
moon test
moon build src/驱动/sun --target native
```

`moon` 用于构建编译器与运行测试，`moonc` 由 MoonBit 工具链提供；产品 `sun` 运行时只依赖自身产物，不调用 `moon` 或 `moonc`。`MOON_HOME` 作为安装目录的显式覆盖，不指向仓库内开发环境副本。

构建产物位于 `_build/native/debug/build/驱动/sun/sun.exe`；其他平台的产物名按 MoonBit CLI 的命名规则生成。`.gitignore` 忽略构建目录与缓存目录，源码树与文档目录不保留构建产物。

测试与脚本按同一顺序定位 `moon`：显式 `MOON_HOME` 的 `bin/moon[.exe]`、`PATH` 的 `moon`、默认 `~/.moon/bin/moon[.exe]`；找不到时提示安装 MoonBit 或设置 `MOON_HOME`。测试统一入口为 `测试/run.py`：

```bash
python 测试/run.py --全部
python 测试/run.py --套件 平台 --目标 windows-x86_64
python 测试/run.py --套件 生态
python 测试/run.py --套件 基准
python 基准/run.py --重复 3 --预热 1 --比较
```

`测试/辅助/` 提供环境、进程、工程与断言辅助；`测试/集成/` 覆盖驱动、运行库、平台、优化流程、内建原语、交叉验证与生态；`测试/单元/` 覆盖双语法、内建原语、优化与格式结构。`测试/脚本/验证.sh` 与 `测试/脚本/验证AArch64.sh` 是统一入口的薄包装，调用 `测试/run.py --套件 交叉验证`。

`基准/基线.json` 是仓库内的真实测量基线，记录环境指纹、样本结果、重复次数、阈值与不可用项。基准测量覆盖编译墙钟时间与 CPU 时间、运行墙钟时间与 CPU 时间、启动退出时间、峰值常驻内存（RSS）、产物字节与吞吐。当前明确不可用的基准项包括闭包样本（编译阶段返回 `SI1002`）、周期回收样本（语言层无法构造可回收周期对象），以及分配次数、释放次数与周期回收次数三项计数指标；运行器将不可用项记录并跳过。

持续集成在 Windows、Linux 与 macOS 主机上执行版本校验、`moon check`、`moon test` 与 `sun` 构建，并在 Windows 主机上运行不依赖 WSL/QEMU 的根检查、根测试、单元套件与生态套件；基准作为独立测量任务手动运行，不纳入持续集成；完整 `--全部` 在具备 WSL/QEMU 的本机或专用主机执行。

## 版本与发布

发布版本的权威来源是仓库根目录的 `VERSION` 文件。`moon.mod` 的 `version`、`src/公共/版本.mbt` 的 `COMPILER_VERSION`、`测试/moon.mod` 的模块版本与 `sunlot` 依赖版本由版本工具同步，`sun version` 输出的版本号同源：

```bash
python 工具/版本.py 校验            # 校验版本一致性与构建标识
python 工具/版本.py 提升 patch      # 提升主.次.修订并同步各版本位置
python 工具/版本.py 生成构建标识     # 按暂存内容重写构建标识
```

构建标识格式为 `sunlot/<版本>+<开发|发布>.<源码摘要>`，源码摘要取自已提交源码树（排除 `src/公共/版本.mbt`）的 SHA-256 前 12 位，同一提交的标识可复算。开发构建的标识由 `pre-commit` 钩子按暂存内容写入；发布构建由发布工作流在构建前执行 `生成构建标识 --发布`，两种通道的标识策略固定且可区分。

`python 工具/版本.py 校验 --不校验摘要` 只校验版本字段、语义版本格式与构建标识格式，供 `pull_request` 在合并提交树上执行；push 到 `main` 与 `release/X.Y` 分支使用完整校验。

发布流程：更新 `VERSION` 并提交，创建 annotated 标签 `v<版本>`，推送 `main` 与标签。`.github/workflows/release.yml` 校验标签与 `VERSION` 一致后，在 Windows x86_64、Linux x86_64、macOS AArch64 主机上构建 `sun`、生成 SHA-256 校验和并上传 GitHub Release。标签不可变；发布后需要维护时从标签创建 `release/X.Y` 分支。

## 分支与提交

`main` 是唯一主干，功能分支短生命周期并在合并后删除；已发布版本需要长期维护时创建 `release/X.Y` 分支，只接受缺陷修复。提交消息使用简明中文祈使句，必要时带范围前缀（如 `驱动：修正目标解析`），禁止只写版本号。发布标签只指向已发布提交，创建后不移动、不重用。远程仓库对 `main` 禁止强制推送与删除，对 `v*` 标签禁止更新与删除；规则不要求合并请求或状态检查，直接推送 `main` 的工作流保持可用。

## Git 钩子

钩子位于 `.githooks/`，在克隆后启用：

```bash
git config core.hooksPath .githooks
```

`pre-commit` 重写构建标识、校验版本一致性，并拒绝含冲突标记或空白错误的提交；`pre-push` 先执行版本校验，再运行 `python 测试/run.py --全部`。环境受限时用 `SUNLOT_PRE_PUSH_SUITE=基本` 运行根检查、根测试与单元套件；`SUNLOT_SKIP_TESTS=1` 跳过推送前测试，用于本机排查；完整套件在具备 WSL/QEMU 的机器上执行。

## 快速上手

### 检查与构建

检查当前工程或指定文件：

```bash
sun check --profile debug 示例/你好.sun
```

在工程目录构建 x86_64 Linux 静态 ELF64 产物；未指定 `-o` 时输出写入 `_build/<目标>/<配置档>/bin/<完整包路径><扩展名>`：

```bash
sun build --profile release --target linux-x86_64
```

调试中间表示时，`build` 与 `check` 支持 `--dump-ir <阶段>`，阶段取 `lowered`、`merged`、`linked`、`optimized`、`final` 或 `all`；`--dump-ir-function <名称>` 按函数名或符号精确筛选；`--ir-out <路径>` 将同一 UTF-8 转储写入文件，标准输出保持为空。`check --dump-ir` 与 `build --check --dump-ir` 执行真实降级与校验；其他命令拒绝这些选项：

```bash
sun build --profile release --dump-ir all --dump-ir-function 计算
sun check --dump-ir lowered --ir-out ir.txt
```

在 Linux 或 WSL 中运行工程产物：

```bash
sun run -- 程序参数
```

Windows 目标使用 `--target windows-x86_64` 并输出 `.exe` 产物：

```bash
sun build --profile release --target windows-x86_64
```

裸机目标使用 `bare-metal-x86_64` 或 `bare-metal-aarch64`，输出 `sunlot-native` 参考平台 ELF64 映像：

```bash
sun build --profile release --target bare-metal-x86_64
```

`测试/run.py --全部` 运行根检查、根测试与全部套件。运行验证覆盖 Windows x86_64 本机与 WSL 中的 Linux x86_64；AArch64 执行结构校验，并在存在 QEMU 时执行运行验证；裸机在存在 QEMU 时执行运行验证；macOS 运行验证在具备 macOS 主机时执行。详细边界见 [`docs/实现.md`](docs/实现.md)。

### 工程工作流

`sun` 内置工程创建、构建、运行、测试、格式化与清理，全部命令由单一可执行文件在进程内完成：

```bash
sun new 示例应用
cd 示例应用
sun check --profile debug
sun build --profile release --target linux-x86_64
sun run -- 程序参数
sun test --package 应用
sun fmt --check
sun tree
sun metadata --json
sun lock --locked
sun clean
```

工程与工作区使用统一区块 DSL 清单：

- `sun.mod` 位于模块根，包含 `[模块]` 与 `[依赖.<名称>]`；依赖目录自动识别 SunLot 模块（`sun.mod`）或只读 MoonBit 生态包（`moon.mod` 与 `moon.pkg`）。
- `sun.pkg` 位于每个包目录，包含 `[包]`（`类型 = "可执行" | "库"`）与 `[导入]`（完整包路径到导入名）；后端不写在 `sun.pkg` 中。
- `sun.work` 位于工作区根，可无自身 `sun.mod`；包含 `[工作区]` 成员、共享 `[依赖.<名称>]` 与共享 `[配置.<名称>]`。
- `sun.lock` 位于工程或工作区根，由构建自动生成/更新，记录确定性排序的模块、依赖、必需包与源码摘要；`sun lock` 与 `--locked` 控制生成和一致性校验。
- `[配置.<名称>]` 定义配置档，默认包含 `debug`（优化 0、调试信息真）与 `release`（优化 2、调试信息假），支持 `继承` 合并；命令行 `--profile`、`--target`、`--backend`、`-O0..-O2`、`--package/-p/--包`、`--all/--全部`、`--locked`、`-o`、`--error-format`、`--dump-ir`、`--dump-ir-function`、`--ir-out` 与 `sun new [--库]`、`sun add`、`sun remove`、`sun lock`、`sun tree`、`sun metadata` 均由 `sun` 内置。

依赖使用 `sun.mod` 的本地路径声明，MoonBit 生态包以本地目录方式提供 `moon.mod`、`moon.pkg`、接口摘要与按需 `.mbt` 源码。构建产物位于 `_build/<目标>/<配置档>/bin/<完整包路径><扩展名>`，对象文件与缓存位于 `_build/<目标>/<配置档>/obj/<完整包路径>/`。命令集、清单 schema、配置档、锁文件、工程配置诊断（`SJ1xxx`–`SJ4xxx`）、JSON 元数据与测试清单见 [`docs/工具链.md`](docs/工具链.md)。

## 示例与文档

示例文件位于 `示例/`：

| 示例 | 内容 |
| --- | --- |
| [`你好.sun`](示例/你好.sun) | 最小中文输出程序 |
| [`综合.sun`](示例/综合.sun) | 文本、整数与布尔值输出 |
| [`循环清理.sun`](示例/循环清理.sun) | 循环、清理动作与继续/跳出路径 |

验证脚本位于 `测试/脚本/`：

| 脚本 | 内容 |
| --- | --- |
| [`验证.sh`](测试/脚本/验证.sh) | 薄包装，调用 `python 测试/run.py --套件 交叉验证` |
| [`验证AArch64.sh`](测试/脚本/验证AArch64.sh) | 薄包装，调用 `python 测试/run.py --套件 交叉验证` |

`README.md` 是总览与文档入口。最终设计文档如下：

| 主题 | 文档 | 内容 |
| --- | --- | --- |
| 语言规范 | [`docs/语言规范.md`](docs/语言规范.md) | 中文词法、标点、四类句式、省略、实际支持的 MoonBit 语法映射、类型/错误/模块/测试规则 |
| 实现 | [`docs/实现.md`](docs/实现.md) | 编译器分层与源码组织、前端/语义、中间表示与优化/校验、后端与格式、运行库与平台、测试与验证边界 |
| 工具链 | [`docs/工具链.md`](docs/工具链.md) | `sun` 命令、工程清单 DSL、配置档、工作区、锁文件、产物布局、依赖、诊断 JSON 与退出码 |

## 许可与第三方声明

- 项目源代码以 Apache License 2.0 发布，全文见 [`LICENSE`](LICENSE)，版权行为 `Copyright 2026 SunLot 项目贡献者`；项目根模块在 `moon.mod` 中声明 `Apache-2.0` 许可。
- MoonBit 标准库与生态包（如 `moonbitlang/core`、`moonbitlang/x`）保留各自 Apache-2.0 版权、许可声明与修改说明；产品集成时保留对应许可证与归属文本。
- 编译后端、运行库、平台适配层与 `sun` 可执行文件由本项目源码构建，命令由 `sun` 进程内完成。

第三方组件授权与边界见 [`docs/实现.md`](docs/实现.md) 的“编译器分层与源码组织”与“后端与目标格式”。

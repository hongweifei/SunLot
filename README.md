# SunLot

SunLot 是中文表层与 MoonBit 语法面双向输入的编译器。`.sun` 与 `.mbt` 输入共享统一语法树、语义检查、中间表示、优化、后端与运行库；当前实现覆盖语言参考与测试中列出的构造，不承诺未列出的 MoonBit 构造。

SunLot 的唯一可执行文件为 `sun`，在单个可执行文件中提供编译器、构建、运行、测试、格式化、工程创建与清理能力。`sun` 直接接受 `.sun` 与 `.mbt` 两种第一类源文件，通过原生后端输出目标产物；运行库与平台适配层使用 SunLot 编写，由 `sun` 编译；标准库使用 MoonBit 生态包（如 `moonbitlang/core`、`moonbitlang/x`），由 `sun` 以本地目录形式消费其 `.mbt` 源码与 `moon.mod`/`moon.pkg` 元数据。产品产物不链接 C 运行时，不依赖 `libc`。

## 架构

SunLot 的编译链为双前端到统一语法树，再经过语义检查、降级、中间表示、优化、校验、链接与后端输入。当前注册的后端只有 `原生`，包含 x86_64 与 AArch64 架构后端及 ELF64、PE32+、Mach-O 64、裸机 ELF64 格式写出，支持 `linux`、`windows`、`macos` 与裸机目标。`wasm32` 可被目标解析，但当前没有注册 Wasm 后端。运行库与平台适配层随目标参与编译；MoonBit 生态包作为 `.mbt` 源码进入前端。

```mermaid
flowchart TD
  SUN[".sun 中文源码"] --> FE["双前端<br/>SunLot 中文表层与 MoonBit 语法面"]
  MBT[".mbt MoonBit 源码"] --> FE
  STD["MoonBit 标准库生态包<br/>moonbitlang/core、moonbitlang/x"] --> FE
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

实现分层、前端与语义、中间表示、后端、运行库、测试边界与真实限制见 [`docs/实现.md`](docs/实现.md)。

## 目录结构

仓库实际文档目录为 `docs/`。定稿目录布局如下：

```text
SunLot/
├── src/                   # 编译器实现（仅 MoonBit 包）
│   ├── 公共/              # 单包 sunlot/公共（@pub）
│   │   └── moon.pkg
│   ├── 编译器/
│   │   ├── 前端/          # 父包 sunlot/编译器/前端（@ast）：AST、NodeMeta、遍历、源位置与快照
│   │   │   ├── moon.pkg
│   │   │   ├── 快照/
│   │   │   ├── 词法/      # @lex
│   │   │   │   └── moon.pkg
│   │   │   ├── 语法/      # @parse
│   │   │   │   ├── moon.pkg
│   │   │   │   └── 快照/
│   │   │   ├── MoonBit/   # @mbt
│   │   │   │   ├── moon.pkg
│   │   │   │   └── 快照/
│   │   │   ├── 入口/      # @entry
│   │   │   │   └── moon.pkg
│   │   │   ├── 格式化/    # @fmt
│   │   │   │   ├── moon.pkg
│   │   │   │   └── 快照/
│   │   │   └── 语义/      # 父包 sunlot/编译器/前端/语义（@sem）：语义基础数据模型、符号表与诊断辅助
│   │   │       ├── moon.pkg
│   │   │       ├── 内建/  # @builtin
│   │   │       │   └── moon.pkg
│   │   │       ├── 接口摘要/ # @iface
│   │   │       │   └── moon.pkg
│   │   │       └── 检查/  # @check
│   │   │           └── moon.pkg
│   │   ├── 中间表示/      # 父包 sunlot/编译器/中间表示（@ir）：指令、模块、函数、类型、常量、对象布局、清理、合并与转储
│   │   │   ├── moon.pkg
│   │   │   ├── 降级/      # @lower
│   │   │   │   └── moon.pkg
│   │   │   ├── 优化/      # @opt
│   │   │   │   └── moon.pkg
│   │   │   └── 校验/      # @verify
│   │   │       └── moon.pkg
│   │   └── 后端/          # 父包 sunlot/编译器/后端（@backend）：映像材料、数据布局与编译结果
│   │       ├── moon.pkg
│   │       ├── 接口/      # @bapi
│   │       │   └── moon.pkg
│   │       ├── x86_64/    # @x64
│   │       │   └── moon.pkg
│   │       ├── aarch64/   # @a64
│   │       │   └── moon.pkg
│   │       └── 格式/      # @fmt
│   │           └── moon.pkg
│   └── 驱动/              # 父包 sunlot/驱动（@driver）：共享命令配置/选项、配置档与目标/后端选择、版本/构建标识、命令结果与退出码、诊断构造与格式化
│       ├── moon.pkg
│       ├── 工程/          # @proj：清单解析与工程模型
│       │   └── moon.pkg
│       ├── 管线/          # @pipe
│       │   └── moon.pkg
│       ├── 命令/          # @cmd
│       │   └── moon.pkg
│       └── sun/           # 可执行入口包
│           └── moon.pkg
├── 运行库/                # 产品运行库源码（仅 SunLot 源码与平台适配）
│   ├── 核心/
│   │   ├── 内存.sun
│   │   ├── 对象.sun
│   │   ├── 引用计数.sun
│   │   ├── 周期回收.sun
│   │   ├── 命令行.sun
│   │   ├── 字符串.sun
│   │   ├── 数组.sun
│   │   ├── 根帧.sun
│   │   ├── 模块初始化.sun
│   │   ├── 输出.sun
│   │   ├── 退出.sun
│   │   ├── 错误.sun
│   │   └── 闭包.sun
│   ├── 内建/
│   │   ├── 文本.sun
│   │   ├── 字节串.sun
│   │   ├── 数组.sun
│   │   ├── 视图.sun
│   │   ├── 迭代器.sun
│   │   ├── 浮点.sun
│   │   ├── 向量.sun
│   │   ├── 错误.sun
│   │   ├── 字符.sun
│   │   ├── 数值.sun
│   │   └── 外部调用.sun
│   ├── 平台/
│   │   ├── Linux/
│   │   │   ├── x86_64/系统调用.sun
│   │   │   └── aarch64/系统调用.sun
│   │   ├── Windows/
│   │   │   └── 系统调用.sun       # x86_64 与 aarch64 共用
│   │   ├── MacOS/
│   │   │   ├── x86_64/系统调用.sun
│   │   │   └── aarch64/系统调用.sun
│   │   └── BareMetal/
│   │       ├── x86_64/系统调用.sun
│   │       └── aarch64/系统调用.sun
│   └── 测试/
│       ├── 核心运行时_test.sun
│       ├── 命令行_test.sun
│       ├── 引用计数_test.sun
│       ├── 清理钩子_test.sun
│       ├── 错误处理_test.sun
│       ├── 退出码_test.sun
│       ├── 断言失败_test.sun
│       ├── 标准输出_test.sun
│       ├── 内存分配_test.sun
│       ├── 平台退出_test.sun
│       ├── Linux平台_test.sun
│       ├── Windows平台_test.sun
│       ├── Linux平台退出_test.sun
│       └── Windows平台退出_test.sun
├── 示例/                  # 语言示例
├── docs/                  # 最终设计与规范文档
├── 测试/                  # 统一测试入口、集成/单元套件、辅助模块与脚本包装
├── 工具/                  # 版本工具（工具/版本.py）
├── .githooks/             # Git 钩子（pre-commit、pre-push）
├── .github/workflows/     # 持续集成与发布工作流
├── VERSION                # 发布版本权威来源
├── LICENSE                # Apache-2.0 许可证文本
├── moon.mod               # 根模块清单（Apache-2.0）
├── README.md              # 项目总览
├── .editorconfig          # 编辑器编码与缩进约定
├── .gitattributes         # 行尾与二进制文件属性
└── .gitignore             # 忽略构建、缓存与本地开发目录
```

编译器实现源码（`src/`，MoonBit）与产品运行库源码（`运行库/`，SunLot）物理分离；`src/` 只包含 MoonBit 包，`运行库/` 只包含 SunLot 源码与平台适配。有 `moon.pkg` 的目录即一个 MoonBit 包，包名由 `sunlot/<相对路径>` 确定；父包与子包可以并存，父包源文件平铺在父目录根，子包源文件平铺在各自目录，父包不依赖自己的子包。`src/公共` 是单包；`src/编译器/前端` 是父包，含 AST、`NodeMeta`、遍历、源位置与快照，子包为 `词法`、`语法`、`MoonBit`、`入口`、`格式化` 与 `语义`；`src/编译器/前端/语义` 是父包，含语义基础数据模型、符号表与诊断辅助，子包为 `内建`、`接口摘要`、`检查`；`src/编译器/中间表示` 是父包，含指令、模块、函数、类型、常量、对象布局、清理、合并与转储，子包为 `降级`、`优化`、`校验`；`src/编译器/后端` 是父包，含映像材料、数据布局与编译结果，子包为 `接口`、`x86_64`、`aarch64`、`格式`；`src/驱动` 是父包 `sunlot/驱动`（`@driver`），提供共享命令配置与选项、配置档、目标与后端选择、版本与构建标识、命令结果与退出码、诊断构造与格式化；子包为 `工程`、`管线`、`命令` 与可执行入口 `sun`，工程子包承担清单解析与工程模型，管线子包承担编译编排，命令子包承担子命令分派。父包不依赖子包，子包依赖父包。`运行库/` 按 `核心/`、`内建/`、`平台/` 与 `测试/` 分组：`核心/` 提供运行时服务，`内建/` 提供编译器内建原语，`平台/` 按目标选择最小系统原语，`测试/` 集中存放运行库与平台测试；`核心/`、`内建/` 与选中平台的源文件作为一个运行时模块编译，平台测试与跨目标退出行为验证不进入产品运行时模块。源码包与测试目录只保留代码、测试与必要的生成接口文件，长期文档集中在 `README.md` 与 `docs/`。包模型、包边界、命名与禁止事项见 [`docs/实现.md`](docs/实现.md) 的“编译器分层与源码组织”。

SunLot 用户工程使用根目录 `sun.mod`、每个包目录的 `sun.pkg`、工作区根可选 `sun.work` 与自动生成的 `sun.lock`。清单统一使用 UTF-8 区块 DSL（`#` 注释、`[区块]`、`键 = 值`），`sun.pkg` 不声明后端；构建、检查、运行、测试、格式化、清理及工程管理命令全部由 `sun` 单二进制提供，详见 [`docs/工具链.md`](docs/工具链.md)。

MoonBit 包路径可以使用中文，但 `moon.pkg` 的包别名与 `sun.pkg` 的导入名必须使用 ASCII 标识符。编译器包固定别名如下：

| 包组 | 包路径 | 固定别名 |
| --- | --- | --- |
| 公共 | `sunlot/公共` | `@pub` |
| 前端父包 | `sunlot/编译器/前端` | `@ast` |
| 前端子包 | `sunlot/编译器/前端/{词法,语法,MoonBit,入口,格式化}` | `@lex`、`@parse`、`@mbt`、`@entry`、`@fmt` |
| 语义父包 | `sunlot/编译器/前端/语义` | `@sem` |
| 语义子包 | `sunlot/编译器/前端/语义/{内建,接口摘要,检查}` | `@builtin`、`@iface`、`@check` |
| 中间表示父包 | `sunlot/编译器/中间表示` | `@ir` |
| 中间表示子包 | `sunlot/编译器/中间表示/{降级,优化,校验}` | `@lower`、`@opt`、`@verify` |
| 后端父包 | `sunlot/编译器/后端` | `@backend` |
| 后端子包 | `sunlot/编译器/后端/{接口,x86_64,aarch64,格式}` | `@bapi`、`@x64`、`@a64`、`@fmt` |
| 驱动父包 | `sunlot/驱动` | `@driver` |
| 驱动子包 | `sunlot/驱动/{工程,管线,命令}` | `@proj`、`@pipe`、`@cmd` |

包路径与别名的完整对应关系见 [`docs/实现.md`](docs/实现.md) 的“编译器分层与源码组织”。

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
```

`测试/辅助/` 提供环境、进程、工程与断言辅助；`测试/集成/` 覆盖驱动、运行库、平台、优化流程、内建原语与交叉验证；`测试/单元/` 覆盖双语法、内建原语、优化与格式结构。`测试/脚本/验证.sh` 与 `测试/脚本/验证AArch64.sh` 是统一入口的薄包装，调用 `测试/run.py --套件 交叉验证`。

持续集成在 Windows、Linux 与 macOS 主机上执行版本校验、`moon check`、`moon test` 与 `sun` 构建，并在 Windows 主机上运行不依赖 WSL/QEMU 的根检查、根测试与单元套件；完整 `--全部` 在具备 WSL/QEMU 的本机或专用主机执行。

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

`pre-commit` 重写构建标识、校验版本一致性，并拒绝含冲突标记或空白错误的提交；`pre-push` 先执行版本校验，再运行 `python 测试/run.py --全部`。环境受限时用 `SUNLOT_PRE_PUSH_SUITE=基本` 运行根检查、根测试与单元套件；`SUNLOT_SKIP_TESTS=1` 跳过推送前测试，仅用于本机临时排查，推送前应在具备 WSL/QEMU 的机器上补跑完整套件。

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

`测试/run.py --全部` 运行根检查、根测试与全部套件。当前实际运行验证覆盖 Windows x86_64 本机与 WSL 中的 Linux x86_64；AArch64 依赖结构校验与可选 QEMU，裸机依赖可选 QEMU，macOS 当前没有运行验证记录。详细边界见 [`docs/实现.md`](docs/实现.md)。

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
- `[配置.<名称>]` 定义配置档，默认包含 `debug`（优化 0、调试信息真）与 `release`（优化 2、调试信息假），支持 `继承` 合并；命令行 `--profile`、`--target`、`--backend`、`-O0..-O2`、`--package/-p/--包`、`--all/--全部`、`--locked`、`-o`、`--error-format` 与 `sun new [--库]`、`sun add`、`sun remove`、`sun lock`、`sun tree`、`sun metadata` 均由 `sun` 内置。

依赖使用 `sun.mod` 的本地路径声明，MoonBit 生态包以本地目录方式消费其 `.mbt` 源码与 `moon.mod`/`moon.pkg` 元数据。构建产物位于 `_build/<目标>/<配置档>/bin/<完整包路径><扩展名>`，对象文件与缓存位于 `_build/<目标>/<配置档>/obj/<完整包路径>/`。命令集、清单 schema、配置档、锁文件、工程配置诊断（`SJ1xxx`–`SJ4xxx`）、JSON 元数据与测试清单见 [`docs/工具链.md`](docs/工具链.md)。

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

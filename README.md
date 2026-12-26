# SunLot

SunLot 采用超集语言定位：以中文自然语言语法为特色、以 MoonBit 语法与生态为基础的编程语言及一体化原生工具链。SunLot 直接支持中文语法（`.sun`）、SunLot 工程级 MoonBit 语法（`.moon`）与 MoonBit 生态源码（`.mbt`）；三类输入共享统一前端、类型化中间表示、优化器、原生后端与自研运行库，直接生成不依赖 C 运行时与 `libc` 的产品产物。

`sun` 是 SunLot 的唯一可执行文件，在单个可执行文件中提供编译器、构建、运行、测试、格式化、工程创建与清理能力。`.moon` 是 SunLot 工程内推荐的 MoonBit 语法源文件扩展名，适用于项目与本地包；`.mbt` 是 MoonBit 生态包使用的官方扩展名；两者共用同一 MoonBit 语法解析器、统一语法树与语义。`.sun`、`.moon` 与 `.mbt` 可在同一工程或同一包内按支持范围互调，`.mbti` 与 `.suni` 仍为接口摘要扩展名。MoonBit 生态包（如 `moonbitlang/core`、`moonbitlang/x`）通过本地目录或系统依赖解析目录提供，按接口摘要与本地源码按需接入；支持范围、源码编译与运行库映射边界及限制以 [`测试/生态/能力矩阵.md`](测试/生态/能力矩阵.md) 与测试记录为准。运行库与平台适配层使用 SunLot 编写，产品产物不链接 C 运行时，也不依赖 `libc`。

## 架构

SunLot 采用分层包结构：

- `src/编译器/语法树`（`@ast`）提供统一语法树、词法、语法、MoonBit 解析适配、入口分派与格式化；子包为 `词法`、`语法`、`MoonBit`、`入口`、`格式化`。
- `src/编译器/语义`（`@sem`）提供语义模型、类型与符号表、接口摘要与检查；子包为 `内建`、`检查`、`接口摘要`。
- `src/编译器/内建目录`（`@catalog`）是叶子目录包，集中登记内建名称、功能族、语义规则、降级方式与运行库符号，供语义检查、降级、后端查询与测试共同使用。
- `src/编译器/降级`（`@lower`）消费 `@sem.LoweringInput` 声明式降级契约并生成类型化中间表示，依赖中间表示、校验、语义与内建规则；该包直接消费语义层契约，不依赖语法树子包或检查器。
- `src/编译器/中间表示`（`@ir`）提供语义指令 `Instr`/`InstrKind`、强类型实体标识与指令契约、模块符号索引、目标布局契约与确定性文本转储；子包 `优化` 负责基于分析缓存的固定点优化管线，`校验` 负责严格结构校验。
- `src/编译器/后端`（`@backend`）提供基于 64 位小端 `TargetLayout` 的对象布局与映像材料；子包 `接口` 按公共目标枚举分派架构与格式，`x86_64`、`aarch64` 生成机器码，`共享` 提供安全点、活跃集合等代码生成分析，`格式` 写出 ELF64、PE32+、Mach-O 64 与裸机 ELF64。
- `src/驱动`（`@driver`）提供共享命令行选项、配置档、目标与后端选择、结果类型与诊断；子包 `工程`（`@proj`）是纯工程模型，`生态接口`（`@ecoiface`）负责 `.mbti`/`.suni`/生态源码装载，`编译器服务`（`@service`）是唯一跨层编译集成包，`命令`（`@cmd`）是命令处理层，`sun` 是可执行入口。

```mermaid
flowchart TD
  SRC[".sun、.mbt 与 .moon 源文件"] --> AST["编译器/语法树<br/>@ast"]
  ECO["MoonBit 生态包<br/>接口摘要与本地源码"] --> ECOIFACE["驱动/生态接口<br/>@ecoiface"]
  ECOIFACE --> AST
  AST --> SEM["编译器/语义<br/>@sem"]
  CAT["编译器/内建目录<br/>@catalog"] --> SEM
  CAT --> LOWER["编译器/降级<br/>@lower"]
  SEM --> LOWER
  LOWER --> IR["编译器/中间表示<br/>@ir"]
  IR --> OPT["中间表示/优化<br/>@opt"]
  OPT --> VERIFY["中间表示/校验<br/>@verify"]
  VERIFY --> SERVICE["驱动/编译器服务<br/>@service"]
  PROJ["驱动/工程<br/>@proj"] --> SERVICE
  SERVICE --> BIF["后端/接口<br/>@bapi"]
  CAT --> BIF
  BIF --> X64["后端/x86_64<br/>@x64"]
  BIF --> A64["后端/aarch64<br/>@a64"]
  X64 --> SHARED["后端/共享<br/>@gen"]
  A64 --> SHARED
  BIF --> FMT["后端/格式<br/>@fmt"]
  FMT --> OUT["产品产物"]
  RT["运行库核心、内建与平台适配"] --> SERVICE
```

`编译器服务` 组合工程检查、构建、运行、测试、中间表示转储、运行库适配与生态源码链接。后端接口按 `src/公共/目标.mbt` 中的目标枚举分派，校验由编译管线统一负责；直接调用方使用 `校验并编译到目标` 获得显式校验入口。目标到平台适配目录的映射同样集中在 `src/公共/目标.mbt`。

MoonBit 生态包以本地目录或系统依赖解析目录提供，按接口摘要与本地源码按需接入。`sun` 读取 `moon.mod`、`moon.pkg` 与 `pkg.generated.mbti`/`.suni` 接口摘要，接口摘要装载函数、值、类型、特质与实现等签名信息；直接导入且可取得本地源码、未映射到运行库的生态包进入源码编译队列。驱动依据接口摘要创建外部函数链接项，合并后按调用发现并编译传递源码依赖，最终将生态包 IR、用户包、运行库与平台适配层链接为后端输入。编译器内建原语与运行库映射覆盖不进入源码编译的包；当前支持范围、源码编译与运行库映射边界及限制以 [`测试/生态/能力矩阵.md`](测试/生态/能力矩阵.md) 与测试记录为准。

中间表示优化器以分析缓存保存 CFG、支配关系、定义使用链、活跃性、流深度、循环、别名与逃逸、模块效应、调用图与表达式分析，按遍声明的效应失效缓存并执行固定顺序遍集合：优化配置按级别选择启用的遍，级别零保持未优化；优化前后执行校验，运行库函数保持只读。全部受支持机器目标为 64 位小端，`TargetLayout` 只包含指针宽度、指针对齐与栈对齐；原生机器码生成覆盖标量指令及 128 位向量构造、广播、半部提取、按形状分派的向量二元/一元/移位/比较/规约运算族与 128 位向量参数、返回值、块参数和全局传递，未列入共享合法表的 SIMD 运算组合属于当前边界。

实现分层、语法树与语义、中间表示、后端、运行库与测试边界见 [`docs/实现.md`](docs/实现.md)。

## 目录结构

```text
SunLot/
├── src/       编译器实现（MoonBit 包）
├── 运行库/    产品运行库与平台适配（SunLot）
├── 测试/      统一测试入口、集成/单元套件与辅助模块
├── 基准/      基准样本、运行器与实测基线
├── 工具/      版本与发布辅助脚本
├── docs/      最终设计与规范文档
└── 示例/      语言示例
```

`src/` 包含公共包、编译器各层与驱动包，包路径使用中文，父包与子包并存；`运行库/` 按核心、内建、平台与测试分组；`测试/` 由 `测试/run.py` 按目录约定发现套件。`docs/` 包含 `语言规范.md`、`实现.md` 与 `工具链.md`。

固定包别名为：`@pub`（公共）、`@ast`（语法树父包）、`@lex`/`@parse`/`@mbt`/`@entry`/`@fmt`（语法树子包）、`@sem`（语义父包）、`@builtin`/`@iface`/`@check`（语义子包）、`@lower`（降级）、`@catalog`（内建目录）、`@ir`（中间表示父包）、`@opt`/`@verify`（中间表示子包）、`@backend`（后端父包）、`@bapi`/`@x64`/`@a64`/`@gen`/`@fmt`（后端子包）、`@driver`（驱动父包）、`@proj`/`@ecoiface`/`@service`/`@cmd`（驱动子包）。

## 构建与测试

构建 SunLot 编译器需要 MoonBit 安装目录包含 `moon`、`moonc` 与匹配的 `moonrun`；工具由 `MOON_HOME`、`MOON_TOOLCHAIN_ROOT` 或 `PATH` 解析，未显式配置时回退到用户主目录下的 `.moon`。产品 `sun` 运行时只依赖自身产物，不调用 `moon`、`moonc` 或系统下载/解压工具，核心库与注册表缓存直接读取 `MOON_HOME`（默认 `~/.moon`）布局。在仓库根目录执行：

```bash
moon check
moon test
moon build src/驱动/sun --target native
```

测试统一入口为 `测试/run.py`。入口自动发现 `测试/集成/<名称>/套件.py` 与 `测试/单元/<名称>/moon.pkg`，根检查、根测试与基准作为特殊套件；`测试/辅助/` 提供工程、进程、环境与断言辅助，套件通过结构化结果行向入口报告通过数与失败数，入口同时兼容既有中文汇总与 MoonBit 测试汇总。常用命令：

```bash
python 测试/run.py --全部
python 测试/run.py --套件 平台 --目标 windows-x86_64
python 测试/run.py --套件 生态
python 测试/run.py --套件 基准
python 基准/run.py --重复 3 --预热 1 --比较
python 基准/run.py --模式 验证 --并发 auto --重复 1 --预热 0
python 基准/run.py --编译器 moonc --语法 mbt --比较
python 基准/run.py --组合 moonc-native/debug/mbt --比较
python 基准/run.py --编译器 sun --语法 sun --比较
python 基准/自检.py
```

`基准/基线.json` 的模式为 `SunLot 编译器×语法形式×后端基准基线`，版本为 1。基准矩阵按固定顺序比较 `moonc-native/debug/mbt`（MoonBit 官方新 native 后端，debug）、`moonc-C/debug/mbt`（MoonBit 官方 C 后端，debug）、`moonc-C/release/mbt`（MoonBit 官方 C 后端，release，参考基准）、`sun/mbt`（SunLot 编译 MoonBit 语法）与 `sun/sun`（SunLot 编译中文语法）；MoonBit 官方组合列于 SunLot 组合之前，MoonBit 语法先于中文语法。运行器支持 `--组合 <组合键...>`、`--编译器`（`moonc` 或 `sun`）与 `--语法`（`mbt` 或 `sun`）筛选，无效组合返回退出码 2 并列出可用组合。

可测样本的 `.sun` 与 `.mbt` 实现相同的操作、类型、计数与输出；五个组合对每个样本使用同一份期望输出，样本输出可以直接对照。基准覆盖 9 个样本、`windows-x86_64` 与 `linux-x86_64` 两个目标、5 种组合，共 90 个样本-目标-组合单元；78 个有真实结果，12 个标记为不可用：周期回收在全部组合与两个目标上不可用（10 项，语言层没有周期回收入口），闭包在 `sun/sun` 的两个目标上因编译返回 `SI1002` 不可用（2 项）。分配次数、释放次数与周期回收次数三项计数指标统一标记为不可用。测量指标包括编译墙钟时间与 CPU 时间、产物字节、运行墙钟时间与 CPU 时间、启动退出时间、峰值常驻内存（RSS）与吞吐；阈值保持现有相对与绝对门限。

运行器通过 `--模式 严格|验证` 选择执行方式：严格模式串行测量，用于 `--比较` 与 `--写入基线`，`--并发` 固定为 1；验证模式并发校验编译、运行与输出，`--并发 auto|N` 指定任务数（`auto` 根据处理器数量取 1 至 4），不接受 `--比较` 或 `--写入基线`。`--自检` 运行基准模型自检。`测试/run.py --套件 基准` 以验证模式并发执行短程校验。`python 基准/自检.py` 执行 79 项模型检查，覆盖组合顺序、等价样本期望输出、后端证据、产物定位、非法组合与基线结构。

基线顶部 `组合` 以对象记录每个组合的 `键`、`编译器`、`后端`、`构建模式`、`语法形式`、`标签`、`构建命令` 与 `说明`，`moonc` 测量结果包含 `后端验证` 的 C 源文件与对象文件证据。Linux 测量由 `基准/WSL驱动.py` 在单次 WSL 调用内逐子进程测量墙钟、`ru_utime+ru_stime` CPU 与 `ru_maxrss`；基线的 `Linux测量口径` 明确该口径不含 `wsl.exe` 启动开销。MoonBit 官方 release 构建固定使用 C 后端与系统 C 编译器（`-O2`；Windows 自动探测 MSVC，Linux 经 WSL 使用 gcc）；新 native 后端仅在 debug 构建可用，已覆盖 Windows x86_64 与 Linux x86_64；`MOONBIT_NEW_NATIVE=1` 在 release 下仍生成 C 源码并调用系统 C 编译器；LLVM 后端关闭。`sun` 组合只调用 `sun`，产物不链接 C 运行时。基线的 `环境` 与 `WSL环境` 字段记录实际工具链版本、系统、架构、GCC 与内核元数据；运行器记录并跳过不可用项，`--比较` 在同一环境指纹下按基线与阈值比较可用指标。

持续集成在 Ubuntu、Windows 与 macOS 主机上执行版本校验、`moon check`、`moon test` 与 `moon build src/驱动/sun --target native`；Windows 测试作业执行根检查、根测试、单元套件与生态套件。基准作为独立测量任务运行，未纳入持续集成。

## 版本与发布

发布版本的权威来源是仓库根目录的 `VERSION` 文件。`moon.mod` 的 `version`、`src/公共/版本.mbt` 的 `COMPILER_VERSION`、`测试/moon.mod` 的模块版本与 `sunlot` 依赖版本由版本工具同步，`sun version` 输出的版本号同源：

```bash
python 工具/版本.py 校验            # 校验版本一致性与构建标识
python 工具/版本.py 提升 patch      # 提升主.次.修订并同步各版本位置
python 工具/版本.py 生成构建标识     # 按暂存内容重写构建标识
```

构建标识格式为 `sunlot/<版本>+<开发|发布>.<源码摘要>`，源码摘要取自已提交源码树（排除 `src/公共/版本.mbt`）的 SHA-256 前 12 位，同一提交的标识可复算。发布构建由发布工作流在构建前执行 `生成构建标识 --发布`。

`python 工具/版本.py 校验 --不校验摘要` 校验版本字段、语义版本格式与构建标识格式。发布流程为更新 `VERSION` 并提交，创建 annotated 标签 `v<版本>`，推送 `main` 与标签；`.github/workflows/release.yml` 校验标签与 `VERSION` 一致后，在 Windows x86_64、Linux x86_64、macOS AArch64 主机上构建 `sun`、生成 SHA-256 校验和并上传 GitHub Release。

## 分支与提交

`main` 是唯一主干，功能分支短生命周期并在合并后删除；已发布版本需要长期维护时创建 `release/X.Y` 分支，只接受缺陷修复。提交消息使用简明中文祈使句，必要时带范围前缀（如 `驱动：修正目标解析`），禁止只写版本号。发布标签只指向已发布提交，创建后不移动、不重用。

## Git 钩子

钩子位于 `.githooks/`，在克隆后启用：

```bash
git config core.hooksPath .githooks
```

`pre-commit` 生成构建标识、校验版本一致性，并拒绝含冲突标记或空白错误的提交；`pre-push` 先执行版本校验，再运行 `python 测试/run.py --全部`。

## 快速上手

### 检查与构建

检查当前工程或指定文件：

```bash
sun check --profile debug 示例/你好.sun
```

构建 x86_64 Linux 静态 ELF64 产物；未指定 `-o` 时输出写入 `_build/<目标>/<配置档>/bin/<完整包路径><扩展名>`：

```bash
sun build --profile release --target linux-x86_64
```

调试中间表示时，`build` 与 `check` 支持 `--dump-ir <阶段>`，阶段取 `lowered`、`merged`、`linked`、`optimized`、`final` 或 `all`；转储输出完整确定性的语义指令、强类型标识与 64 位小端目标布局信息。`--dump-ir-function <名称>` 按函数名或符号精确筛选，所选阶段无匹配函数时保留阶段头并输出 `（未找到函数：<名称>）`，`all` 保留全部阶段区段；`--ir-out <路径>` 将同一 UTF-8 转储写入文件，标准输出保持为空。`check --dump-ir` 与 `build --check --dump-ir` 执行真实降级与校验；其他命令拒绝这些选项：

```bash
sun build --profile release --dump-ir all --dump-ir-function 计算
sun check --dump-ir lowered --ir-out ir.txt
```

运行工程产物与构建其他目标：

```bash
sun run -- 程序参数
sun build --profile release --target windows-x86_64
sun build --profile release --target bare-metal-x86_64
```

`测试/run.py --全部` 运行根检查、根测试与全部套件。目标支持范围与格式边界见 [`docs/实现.md`](docs/实现.md)。

### 工程工作流

`sun` 内置工程创建、构建、运行、测试、格式化、清理与包管理，全部命令由单一可执行文件在进程内完成：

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

包管理命令包括 `sun add`、`sun remove`、`sun fetch`、`sun update`、`sun lock` 与 `sun tree`：在线模式在进程内访问 MoonBit 注册表元数据与归档接口（跟随 HTTP 重定向），校验 SHA-256 后原子安装到 `.mooncakes` 并刷新 `sun.lock`；`--offline` 与 `--frozen` 禁止网络并严格校验本地依赖、缓存归档与锁文件。`sun` 不调用外部 `moon` 命令或系统下载/解压工具。

工程与工作区使用统一区块 DSL 清单：

- `sun.mod` 位于模块根，包含 `[模块]` 与 `[依赖.<名称>]`；依赖目录自动识别 SunLot 模块（`sun.mod`）或只读 MoonBit 生态包（`moon.mod` 与 `moon.pkg`）。
- `sun.pkg` 位于每个包目录，包含 `[包]`（`类型 = "可执行" | "库"`）与 `[导入]`（完整包路径到导入名）；后端不写在 `sun.pkg` 中。
- `sun.work` 位于工作区根，可无自身 `sun.mod`；包含 `[工作区]` 成员、共享 `[依赖.<名称>]` 与共享 `[配置.<名称>]`。
- `sun.lock` 位于工程或工作区根，由构建自动生成或更新，记录确定性排序的模块、依赖、必需包与源码摘要；`sun lock` 与 `--locked` 控制生成和一致性校验。
- `[配置.<名称>]` 定义配置档，默认包含 `debug` 与 `release`，支持 `继承` 合并；命令行选项与清单字段见 [`docs/工具链.md`](docs/工具链.md)。

SunLot 模块依赖使用 `sun.mod` 的本地路径声明，MoonBit 模块依赖使用 `moon.mod` 的 `import { "owner/module@版本" }` 声明；`moon.work` 登记的成员模块参与工作区解析，`.mooncakes/<所有者>/<模块>` 是注册表依赖的唯一安装布局。MoonBit 安装目录由 `MOON_HOME` 或默认 `~/.moon` 统一解析，核心库位于 `$MOON_HOME/lib/core`，注册表索引与归档缓存位于 `$MOON_HOME/registry`。`moon.mod` 校验和与注册表缓存不一致时立即失败，不降级到陈旧缓存；`sun tree` 输出确定排序的依赖树并标注直接/传递依赖、版本、来源与缺失状态。构建产物位于 `_build/<目标>/<配置档>/bin/<完整包路径><扩展名>`，对象文件与缓存位于 `_build/<目标>/<配置档>/obj/<完整包路径>/`。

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

最终设计文档如下：

| 主题 | 文档 | 内容 |
| --- | --- | --- |
| 语言规范 | [`docs/语言规范.md`](docs/语言规范.md) | 中文词法、标点、四类句式、省略、类型/错误/模块/测试规则与 MoonBit 语法映射 |
| 实现 | [`docs/实现.md`](docs/实现.md) | 编译器与驱动包边界、语法树与语义、内建目录、降级契约、中间表示、后端、运行库与平台、测试与生态验证 |
| 工具链 | [`docs/工具链.md`](docs/工具链.md) | `sun` 命令、工程清单 DSL、配置档、工作区、锁文件、产物布局、依赖、中间表示转储、诊断 JSON 与退出码 |

## 许可与第三方声明

- 项目源代码以 Apache License 2.0 发布，全文见 [`LICENSE`](LICENSE)，版权行为 `Copyright 2026 SunLot 项目贡献者`；项目根模块在 `moon.mod` 中声明 `Apache-2.0` 许可。
- MoonBit 标准库与生态包（如 `moonbitlang/core`、`moonbitlang/x`）保留各自 Apache-2.0 版权、许可声明与修改说明；产品集成时保留对应许可证与归属文本。
- 编译后端、运行库、平台适配层与 `sun` 可执行文件由本项目源码构建，命令由 `sun` 进程内完成。

第三方组件授权与边界见 [`docs/实现.md`](docs/实现.md) 的“编译器包组织”与“后端与目标格式”。

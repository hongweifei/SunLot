/// 后端抽象、内置注册表与原生后端编排。

/// BackendConfig。
pub(all) struct BackendConfig {
  优化级别 : Int
  调试信息 : Bool
  栈映射 : Bool
  源位置元数据 : Bool
}

/// BackendInput。
pub(all) struct BackendInput {
  模块 : @ir.Module
  目标 : @pub.Target
  配置 : BackendConfig
}

/// 入口与启动信息。
pub(all) struct EntryInfo {
  入口符号 : String
  入口地址 : UInt64
  加载基址 : UInt64
  启动接口 : String
  静态栈顶 : UInt64
  堆起点 : UInt64
  堆终点 : UInt64
}

/// BackendCapability描述。
pub(all) struct BackendCapability {
  架构 : Array[String]
  目标三元组 : Array[String]
  输出格式 : Array[String]
  优化级别 : Array[String]
  调试信息 : Bool
  栈映射 : Bool
  源位置元数据 : Bool
  能力版本 : String
}

/// CompileBackend对象。
pub(all) struct CompileBackend {
  后端标识 : String
  后端名称 : String
  后端说明 : String
  后端版本 : String
  后端能力 : BackendCapability
  生成入口 : (BackendInput) -> Result[BackendArtifact, Array[@pub.Diagnostic]]
}

/// BackendArtifact。
pub(all) struct BackendArtifact {
  产物字节流 : Array[Byte]
  目标格式 : String
  架构 : String
  入口信息 : EntryInfo
  产物摘要 : String
  诊断 : Array[@pub.Diagnostic]
}

/// BackendSummary条目。
pub(all) struct BackendSummary {
  后端标识 : String
  后端名称 : String
  后端说明 : String
  后端版本 : String
  能力版本 : String
}

fn backend_config_diag(code : String, message : String) -> @pub.Diagnostic {
  {
    file: "<后端接口>",
    pos: { line: 1, column: 1 },
    end_pos: { line: 1, column: 1 },
    code,
    message,
    source_line: "",
    severity: @pub.Severity::Error,
    stage: @pub.Stage::Module,
    notes: [],
  }
}

fn backend_hex_digest(bytes : Array[Byte]) -> String {
  let digest = @fmt.mo_sha256(bytes, bytes.length())
  let digits = "0123456789abcdef"
  let builder = StringBuilder()
  for b in digest {
    let value = b.to_int() & 0xFF
    builder.write_char(Char::from_int(digits.at(value >> 4).to_int()))
    builder.write_char(Char::from_int(digits.at(value & 0x0F).to_int()))
  }
  builder.to_string()
}

fn backend_target_info(target : @pub.Target) -> (String, String, UInt64, String, UInt64, UInt64, UInt64) {
  match target {
    @pub.Target::LinuxX86_64 => ("ELF64", "x86_64", 0x400000UL, "SystemV", 0UL, 0UL, 0UL)
    @pub.Target::LinuxAarch64 => ("ELF64", "AArch64", 0x400000UL, "SystemV", 0UL, 0UL, 0UL)
    @pub.Target::WindowsX86_64 => ("PE32+", "x86_64", 0x140000000UL, "WindowsX64", 0UL, 0UL, 0UL)
    @pub.Target::WindowsAarch64 => ("PE32+", "AArch64", 0x140000000UL, "WindowsARM64", 0UL, 0UL, 0UL)
    @pub.Target::MacosX86_64 => ("Mach-O 64", "x86_64", 0x100000000UL, "MachO", 0UL, 0UL, 0UL)
    @pub.Target::MacosArm64 => ("Mach-O 64", "AArch64", 0x100000000UL, "MachO", 0UL, 0UL, 0UL)
    @pub.Target::BareMetalX86_64 => (
      "裸机 ELF64", "x86_64", 0x100000UL, "PVH", 0x8000000UL, 0x2000000UL, 0x6000000UL,
    )
    @pub.Target::BareMetalAarch64 => (
      "裸机 ELF64", "AArch64", 0x40100000UL, "ELF", 0x48000000UL, 0x42000000UL, 0x46000000UL,
    )
    @pub.Target::Wasm32 => ("", "", 0UL, "", 0UL, 0UL, 0UL)
  }
}

/// 构造内置原生后端对象。
pub fn 原生后端() -> CompileBackend {
  let native_targets : Array[String] = []
  for target in @pub.all_targets() {
    if @pub.target_is_native(target) {
      native_targets.push(@pub.target_text(target))
    }
  }
  let capabilities : BackendCapability = {
    架构: ["x86_64", "AArch64"],
    目标三元组: native_targets,
    输出格式: ["ELF64", "PE32+", "Mach-O 64", "裸机 ELF64"],
    优化级别: ["-O0", "-O1", "-O2", "-O3"],
    调试信息: true,
    栈映射: true,
    源位置元数据: true,
    能力版本: "1.0",
  }
  let generate = fn(input : BackendInput) -> Result[BackendArtifact, Array[@pub.Diagnostic]] {
    match 校验并编译到目标(input.模块, input.目标) {
      Ok(bytes) => {
        let (format_name, arch, base, abi, stack_top, heap_start, heap_end) =
          backend_target_info(input.目标)
        let entry : EntryInfo = {
          入口符号: "运行库_运行入口",
          入口地址: base,
          加载基址: base,
          启动接口: abi,
          静态栈顶: stack_top,
          堆起点: heap_start,
          堆终点: heap_end,
        }
        Ok({
          产物字节流: bytes,
          目标格式: format_name,
          架构: arch,
          入口信息: entry,
          产物摘要: backend_hex_digest(bytes),
          诊断: [],
        })
      }
      Err(diagnostics) => Err(diagnostics)
    }
  }
  {
    后端标识: @pub.canonical_backend_name(),
    后端名称: "原生后端",
    后端说明: "SunLot 原生后端：x86_64 与 AArch64，生成 ELF64、PE32+、Mach-O 64 与裸机参考平台 ELF64 静态映像。",
    后端版本: "0.1.0",
    后端能力: capabilities,
    生成入口: generate,
  }
}

let 内置后端注册表 : Array[CompileBackend] = [原生后端()]

/// 注册后端；标识冲突返回 SF1002。
pub fn 注册后端(backend : CompileBackend) -> Result[Unit, @pub.Diagnostic] {
  if backend.后端标识.length() == 0 {
    return Err(backend_config_diag("SF1001", "后端标识不能为空。"))
  }
  for existing in 内置后端注册表 {
    if existing.后端标识 == backend.后端标识 {
      return Err(
        backend_config_diag("SF1002", "后端标识「" + backend.后端标识 + "」已注册。"),
      )
    }
  }
  内置后端注册表.push(backend)
  Ok(())
}

fn backend_available_text() -> String {
  let names : Array[String] = []
  for backend in 内置后端注册表 {
    names.push(backend.后端标识)
  }
  "[" + names.join("、") + "]"
}

/// 按规范标识查找后端；注册表外目标返回 SF1001。
pub fn 查找后端(identifier : String) -> Result[CompileBackend, @pub.Diagnostic] {
  for backend in 内置后端注册表 {
    if backend.后端标识 == identifier {
      return Ok(backend)
    }
  }
  Err(
    backend_config_diag(
      "SF1001",
      "无法识别的后端「" + identifier + "」：可用后端为「" + backend_available_text() + "」。",
    ),
  )
}

/// 列出已注册后端的摘要信息。
pub fn 列出后端() -> Array[BackendSummary] {
  let result : Array[BackendSummary] = []
  for backend in 内置后端注册表 {
    result.push({
      后端标识: backend.后端标识,
      后端名称: backend.后端名称,
      后端说明: backend.后端说明,
      后端版本: backend.后端版本,
      能力版本: backend.后端能力.能力版本,
    })
  }
  result
}

/// 可用后端标识列表；本版本内置注册表返回 `[原生]`。
pub fn 可用后端枚举() -> Array[String] {
  let result : Array[String] = []
  for backend in 内置后端注册表 {
    result.push(backend.后端标识)
  }
  result
}

/// 调用后端的统一生成入口。
pub fn 生成产物(
  backend : CompileBackend,
  input : BackendInput,
) -> Result[BackendArtifact, Array[@pub.Diagnostic]] {
  (backend.生成入口)(input)
}

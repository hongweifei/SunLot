/// 后端驱动统一公开接口。
///
/// 消费已通过校验的中间表示模块，按公共目标枚举直接分派 x86_64 / AArch64
/// 架构后端与 ELF64 / PE32+ / Mach-O 64 / 裸机 ELF64 格式写出器。目标与后端
/// 标识均来自 `sunlot/公共`；校验由编译管线统一负责，直接调用方应先校验，
/// 或使用 `校验并编译到目标`。

fn backend_diag(code : String, message : String) -> @pub.Diagnostic {
  {
    file: "<后端驱动>",
    pos: { line: 1, column: 1 },
    end_pos: { line: 1, column: 1 },
    code,
    message,
    source_line: "",
    severity: @pub.Severity::Error,
    stage: @pub.Stage::Internal,
    notes: [],
  }
}

fn target_is_windows(target : @pub.Target) -> Bool {
  match target {
    @pub.Target::WindowsX86_64 | @pub.Target::WindowsAarch64 => true
    _ => false
  }
}

fn target_is_baremetal(target : @pub.Target) -> Bool {
  match target {
    @pub.Target::BareMetalX86_64 | @pub.Target::BareMetalAarch64 => true
    _ => false
  }
}

/// 目标格式能力预检：确保每个外部导入重定位都有匹配的导入项，
/// 并拒绝目标格式无法表达的动态导入。返回诊断而非中止编译。
fn preflight_imports(
  compiled : @backend.CompiledCode,
  target : @pub.Target,
) -> @pub.Diagnostic? {
  for fixup in compiled.fixups {
    if fixup.target is @backend.FExternal(index) {
      if index < 0 || index >= compiled.external_imports.length() {
        return Some(
          backend_diag(
            "SB1003",
            "外部导入重定位编号越界：目标「" +
            @pub.target_text(target) + "」无法解析外部声明编号 " +
            index.to_string() + "。",
          ),
        )
      }
      let entry = compiled.external_imports[index]
      let mut matched = false
      for item in compiled.imports {
        if item.library == entry.library && item.symbol == entry.symbol {
          matched = true
        }
      }
      if !matched {
        let qualified = if entry.library.length() > 0 {
          entry.library + "!" + entry.symbol
        } else {
          entry.symbol
        }
        return Some(
          backend_diag(
            "SB1003",
            "外部符号「" + qualified + "」缺少匹配的导入项，目标「" +
            @pub.target_text(target) + "」无法生成动态导入。",
          ),
        )
      }
    }
  }
  if target_is_baremetal(target) && compiled.imports.length() > 0 {
    return Some(
      backend_diag(
        "SB1004",
        "裸机目标「" + @pub.target_text(target) + "」不支持外部动态导入：请移除外部函数声明或改用系统目标。",
      ),
    )
  }
  None
}

fn compile_for_target(
  module : @ir.Module,
  target : @pub.Target,
) -> Result[@backend.CompiledCode, @pub.Diagnostic] {
  let operating_system = @pub.target_operating_system(target)
  match target {
    @pub.Target::LinuxX86_64
    | @pub.Target::WindowsX86_64
    | @pub.Target::MacosX86_64
    | @pub.Target::BareMetalX86_64 => Ok(@x64.compile_module(module, target=operating_system))
    @pub.Target::LinuxAarch64
    | @pub.Target::WindowsAarch64
    | @pub.Target::MacosArm64
    | @pub.Target::BareMetalAarch64 => Ok(@a64.compile_module(module, target=operating_system))
  }
}

fn write_for_target(
  compiled : @backend.CompiledCode,
  data : @backend.DataLayout,
  target : @pub.Target,
) -> Result[Array[Byte], @pub.Diagnostic] {
  match target {
    @pub.Target::LinuxX86_64 => Ok(@fmt.write_elf64(compiled, data))
    @pub.Target::LinuxAarch64 => Ok(@fmt.write_elf64_aarch64(compiled, data))
    @pub.Target::WindowsX86_64 => Ok(@fmt.write_pe32plus(compiled, data))
    @pub.Target::WindowsAarch64 => Ok(@fmt.write_pe32plus_aarch64(compiled, data))
    @pub.Target::MacosX86_64 => Ok(@fmt.write_macho64_x86_64(compiled, data))
    @pub.Target::MacosArm64 => Ok(@fmt.write_macho64_aarch64(compiled, data))
    @pub.Target::BareMetalX86_64 => Ok(@fmt.write_baremetal_elf64_x86_64(compiled, data))
    @pub.Target::BareMetalAarch64 => Ok(@fmt.write_baremetal_elf64_aarch64(compiled, data))
  }
}

/// 统一后端编译入口：从已校验的 IR 模块生成目标平台字节产物。
///
/// 目标使用 `sunlot/公共` 的 `Target` 枚举，由统一分派映射到架构后端与格式写出器。
/// 校验由调用方负责，调用方应传入已通过校验并合并运行库与平台适配层的模块；
/// 需要在此处校验时使用 `校验并编译到目标`。失败返回 SB1xxx 内部诊断列表。
pub fn 编译到目标(
  module : @ir.Module,
  target : @pub.Target,
) -> Result[Array[Byte], Array[@pub.Diagnostic]] {
  if target_is_windows(target) {
    let mut has_exit = false
    for ext in module.externals {
      if ext.symbol == "ExitProcess" {
        has_exit = true
      }
    }
    if !has_exit {
      return Err([
        backend_diag(
          "SB1002",
          "PE32+ 目标需要运行库平台适配层提供 ExitProcess 导入声明；请传入 Windows 平台源码清单。",
        ),
      ])
    }
  }
  let compiled = match compile_for_target(module, target) {
    Ok(value) => value
    Err(diag) => return Err([diag])
  }
  // 目标格式能力预检：每个外部导入重定位都必须有库名与符号名匹配的导入项，
  // 裸机映像不支持动态导入。预检失败返回诊断，不进入格式写出器。
  let preflight = preflight_imports(compiled, target)
  match preflight {
    Some(diag) => return Err([diag])
    None => ()
  }
  let data = @backend.build_data(module)
  match write_for_target(compiled, data, target) {
    Ok(bytes) => Ok(bytes)
    Err(diag) => Err([diag])
  }
}

/// 校验后编译入口：先校验 IR 模块，再生成目标平台字节产物。
///
/// 适用于尚未经过编译管线校验的直接调用方；编译管线已负责校验时应调用
/// `编译到目标`，避免重复校验。
pub fn 校验并编译到目标(
  module : @ir.Module,
  target : @pub.Target,
) -> Result[Array[Byte], Array[@pub.Diagnostic]] {
  let validation = @verify.校验(module)
  if !validation.通过 {
    return Err(validation.诊断列表)
  }
  编译到目标(module, target)
}

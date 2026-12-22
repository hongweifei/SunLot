/// 后端驱动统一公开接口。
///
/// 消费已通过校验的中间表示模块，按公共目标枚举分派 x86_64 / AArch64 架构后端
/// 与 ELF64 / PE32+ / Mach-O 64 / 裸机 ELF64 格式写出器。目标与后端标识来自
/// `sunlot/公共`，本包解析当前目标别名，仅依赖公共接口。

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

fn compile_for_target(
  module : @ir.Module,
  target : @pub.Target,
) -> Result[@backend.CompiledCode, @pub.Diagnostic] {
  if !@pub.target_is_native(target) {
    return Err(
      backend_diag(
        "SB1001",
        "后端驱动：目标“" + @pub.target_text(target) + "”未注册原生后端。",
      ),
    )
  }
  let operating_system = @pub.target_operating_system(target)
  match @pub.target_architecture(target) {
    "aarch64" => Ok(@a64.compile_module(module, target=operating_system))
    "x86_64" => Ok(@x64.compile_module(module, target=operating_system))
    arch =>
      Err(
        backend_diag(
          "SB1001",
          "后端驱动：目标“" + @pub.target_text(target) + "”使用未知架构“" + arch + "”。",
        ),
      )
  }
}

fn write_for_target(
  compiled : @backend.CompiledCode,
  data : @backend.DataLayout,
  target : @pub.Target,
) -> Result[Array[Byte], @pub.Diagnostic] {
  match (@pub.target_operating_system(target), @pub.target_architecture(target)) {
    ("linux", "x86_64") => Ok(@fmt.write_elf64(compiled, data))
    ("linux", "aarch64") => Ok(@fmt.write_elf64_aarch64(compiled, data))
    ("windows", "x86_64") => Ok(@fmt.write_pe32plus(compiled, data))
    ("windows", "aarch64") => Ok(@fmt.write_pe32plus_aarch64(compiled, data))
    ("macos", "x86_64") => Ok(@fmt.write_macho64_x86_64(compiled, data))
    ("macos", "aarch64") => Ok(@fmt.write_macho64_aarch64(compiled, data))
    ("bare-metal", "x86_64") => Ok(@fmt.write_baremetal_elf64_x86_64(compiled, data))
    ("bare-metal", "aarch64") => Ok(@fmt.write_baremetal_elf64_aarch64(compiled, data))
    _ =>
      Err(
        backend_diag(
          "SB1004",
          "后端驱动：目标“" + @pub.target_text(target) + "”与原生后端格式能力不匹配。",
        ),
      )
  }
}

/// 统一后端编译入口：从 IR 模块生成目标平台字节产物。
///
/// 目标使用 `sunlot/公共` 的 `Target` 枚举；Wasm 与注册表外目标在生成前拒绝。
/// 调用方应传入已合并运行库与平台适配层的中间表示模块。失败返回 SB1xxx 内部诊断列表。
pub fn 编译到目标(
  module : @ir.Module,
  target : @pub.Target,
) -> Result[Array[Byte], Array[@pub.Diagnostic]] {
  let validation = @verify.校验(module)
  if !validation.通过 {
    return Err(validation.诊断列表)
  }
  if @pub.target_operating_system(target) == "windows" {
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
  let data = @backend.build_data(module)
  match write_for_target(compiled, data, target) {
    Ok(bytes) => Ok(bytes)
    Err(diag) => Err([diag])
  }
}

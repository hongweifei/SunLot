///|
/// SunLot 目标三元组：覆盖全部文档规定的原生与 Wasm 目标。

///|
#derive(Eq, @debug.Debug)
pub(all) enum Target {
  WindowsX86_64
  WindowsAarch64
  LinuxX86_64
  LinuxAarch64
  MacosX86_64
  MacosArm64
  BareMetalX86_64
  BareMetalAarch64
  Wasm32
}

///|
/// 文档规定的全部目标。
pub fn all_targets() -> Array[Target] {
  [
    Target::WindowsX86_64,
    Target::WindowsAarch64,
    Target::LinuxX86_64,
    Target::LinuxAarch64,
    Target::MacosX86_64,
    Target::MacosArm64,
    Target::BareMetalX86_64,
    Target::BareMetalAarch64,
    Target::Wasm32,
  ]
}

///|
/// 目标三元组文本。
pub fn target_text(target : Target) -> String {
  match target {
    Target::WindowsX86_64 => "windows-x86_64"
    Target::WindowsAarch64 => "windows-aarch64"
    Target::LinuxX86_64 => "linux-x86_64"
    Target::LinuxAarch64 => "linux-aarch64"
    Target::MacosX86_64 => "macos-x86_64"
    Target::MacosArm64 => "macos-arm64"
    Target::BareMetalX86_64 => "bare-metal-x86_64"
    Target::BareMetalAarch64 => "bare-metal-aarch64"
    Target::Wasm32 => "wasm32"
  }
}

///|
/// 解析目标三元组；解析失败时返回 None。
pub fn parse_target(text : String) -> Target? {
  match text {
    "windows-x86_64" => Some(Target::WindowsX86_64)
    "windows-aarch64" => Some(Target::WindowsAarch64)
    "linux-x86_64" => Some(Target::LinuxX86_64)
    "linux-aarch64" => Some(Target::LinuxAarch64)
    "macos-x86_64" => Some(Target::MacosX86_64)
    "macos-arm64" => Some(Target::MacosArm64)
    "bare-metal-x86_64" => Some(Target::BareMetalX86_64)
    "bare-metal-aarch64" => Some(Target::BareMetalAarch64)
    "wasm32" => Some(Target::Wasm32)
    _ => None
  }
}

///|
/// 全部合法目标名称，按文档表格顺序排列。
pub fn target_names() -> Array[String] {
  [
    "windows-x86_64",
    "windows-aarch64",
    "linux-x86_64",
    "linux-aarch64",
    "macos-x86_64",
    "macos-arm64",
    "bare-metal-x86_64",
    "bare-metal-aarch64",
    "wasm32",
  ]
}

///|
/// 目标所属架构名称。
pub fn target_architecture(target : Target) -> String {
  match target {
    Target::WindowsX86_64 | Target::LinuxX86_64 | Target::MacosX86_64 |
    Target::BareMetalX86_64 => "x86_64"
    Target::WindowsAarch64 | Target::LinuxAarch64 | Target::MacosArm64 |
    Target::BareMetalAarch64 => "aarch64"
    Target::Wasm32 => "wasm32"
  }
}

///|
/// 目标操作系统名称。
pub fn target_operating_system(target : Target) -> String {
  match target {
    Target::WindowsX86_64 | Target::WindowsAarch64 => "windows"
    Target::LinuxX86_64 | Target::LinuxAarch64 => "linux"
    Target::MacosX86_64 | Target::MacosArm64 => "macos"
    Target::BareMetalX86_64 | Target::BareMetalAarch64 => "bare-metal"
    Target::Wasm32 => "wasm"
  }
}

///|
/// 目标对应的平台适配层源码目录列表（相对运行库/平台目录）。
/// 列表先列共享目录，再列目标专属目录；不支持的目标返回 None。
pub fn target_platform_source_directories(target : Target) -> Array[String]? {
  match target {
    Target::WindowsX86_64 | Target::WindowsAarch64 => Some(["windows"])
    Target::LinuxX86_64 => Some(["unix", "linux/x86_64"])
    Target::LinuxAarch64 => Some(["unix", "linux/aarch64"])
    Target::MacosX86_64 | Target::MacosArm64 => Some(["unix", "macos"])
    Target::BareMetalX86_64 => Some(["baremetal/x86_64"])
    Target::BareMetalAarch64 => Some(["baremetal/aarch64"])
    Target::Wasm32 => None
  }
}

///|
/// 目标输出格式名称。
pub fn target_format(target : Target) -> String {
  match target {
    Target::WindowsX86_64 | Target::WindowsAarch64 => "PE32+"
    Target::LinuxX86_64 | Target::LinuxAarch64 => "ELF64"
    Target::MacosX86_64 | Target::MacosArm64 => "Mach-O 64"
    Target::BareMetalX86_64 | Target::BareMetalAarch64 => "裸机映像"
    Target::Wasm32 => "Wasm 模块"
  }
}

///|
/// 目标指针宽度（位）。
pub fn target_pointer_bits(target : Target) -> Int {
  match target {
    Target::Wasm32 => 32
    _ => 64
  }
}

///|
/// 目标是否属于原生可执行目标。
pub fn target_is_native(target : Target) -> Bool {
  match target {
    Target::Wasm32 => false
    _ => true
  }
}

///|
/// 目标是否为宿主机原生目标推断默认值；宿主环境变量缺省时采用 Linux x86_64。
pub fn default_host_target() -> Target {
  match @env.get_env_var("OS") {
    Some(os) =>
      if os.contains("Windows") {
        Target::WindowsX86_64
      } else {
        Target::LinuxX86_64
      }
    None =>
      match @env.get_env_var("OSTYPE") {
        Some(kind) =>
          if kind.contains("darwin") {
            Target::MacosArm64
          } else {
            Target::LinuxX86_64
          }
        None => Target::LinuxX86_64
      }
  }
}

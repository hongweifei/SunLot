///|
test "目标列表覆盖全部受支持目标且可往返解析" {
  let targets = all_targets()
  assert_eq(targets.length(), 8)
  let names = target_names()
  assert_eq(names.length(), 8)
  for index, target in targets {
    let text = target_text(target)
    assert_eq(text, names[index])
    assert_eq(parse_target(text), Some(target))
  }
  assert_eq(parse_target("bare-metal"), None)
  assert_eq(parse_target("linux"), None)
  assert_eq(parse_target("wasm"), None)
  assert_eq(parse_target("wasm32"), None)
  assert_eq(parse_target("windows-x86_64-extra"), None)
  assert_eq(parse_target("linux-x86_64-big"), None)
  assert_eq(parse_target("大端-linux-x86_64"), None)
  assert_eq(parse_target(""), None)
}

///|
test "目标属性与文档映射一致" {
  assert_eq(target_architecture(Target::LinuxX86_64), "x86_64")
  assert_eq(target_architecture(Target::LinuxAarch64), "aarch64")
  assert_eq(target_architecture(Target::BareMetalX86_64), "x86_64")
  assert_eq(target_architecture(Target::BareMetalAarch64), "aarch64")
  assert_eq(target_architecture(Target::MacosArm64), "aarch64")
  assert_eq(target_operating_system(Target::WindowsAarch64), "windows")
  assert_eq(target_operating_system(Target::MacosX86_64), "macos")
  assert_eq(target_operating_system(Target::BareMetalAarch64), "bare-metal")
  assert_eq(target_format(Target::LinuxX86_64), "ELF64")
  assert_eq(target_format(Target::WindowsAarch64), "PE32+")
  assert_eq(target_format(Target::MacosArm64), "Mach-O 64")
  assert_eq(target_format(Target::BareMetalX86_64), "裸机映像")
  assert_eq(target_format(Target::BareMetalAarch64), "裸机映像")
  assert_eq(target_pointer_bits(Target::LinuxX86_64), 64)
  assert_eq(target_pointer_bits(Target::BareMetalAarch64), 64)
  assert_eq(target_pointer_bits(Target::MacosArm64), 64)
  assert_eq(target_is_native(Target::BareMetalX86_64), true)
  assert_eq(target_is_native(Target::BareMetalAarch64), true)
  assert_eq(target_is_native(Target::WindowsX86_64), true)
}

///|
/// 将平台目录映射拼接为可供断言的文本。
fn platform_directories_text(target : Target) -> String {
  match target_platform_source_directories(target) {
    Some(directories) => {
      let builder = StringBuilder()
      for index, directory in directories {
        if index > 0 {
          builder.write_string(",")
        }
        builder.write_string(directory)
      }
      builder.to_string()
    }
    None => ""
  }
}

///|
test "目标平台目录映射统一使用规范小写目录名" {
  assert_eq(platform_directories_text(Target::WindowsX86_64), "windows")
  assert_eq(platform_directories_text(Target::WindowsAarch64), "windows")
  assert_eq(platform_directories_text(Target::LinuxX86_64), "unix,linux/x86_64")
  assert_eq(platform_directories_text(Target::LinuxAarch64), "unix,linux/aarch64")
  assert_eq(platform_directories_text(Target::MacosX86_64), "unix,macos")
  assert_eq(platform_directories_text(Target::MacosArm64), "unix,macos")
  assert_eq(platform_directories_text(Target::BareMetalX86_64), "baremetal/x86_64")
  assert_eq(platform_directories_text(Target::BareMetalAarch64), "baremetal/aarch64")
}

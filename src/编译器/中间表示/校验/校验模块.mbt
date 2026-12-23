fn validate_module_inner(module : Module) -> Unit raise ValidationError {
  check(module.name.length() > 0, "模块名称不得为空。")
  // 类型编号唯一，类型描述内部一致。
  for i in 0..<module.types.length() {
    let desc = module.types[i]
    check(desc.id >= 0, "类型编号不得为负。")
    for j in (i + 1)..<module.types.length() {
      check(
        module.types[i].id != module.types[j].id,
        "类型编号 " + module.types[i].id.to_string() + " 重复。",
      )
    }
    match desc.kind {
      KStruct => {
        check(
          desc.ref_bitmap.length() == desc.fields.length(),
          "结构体类型“" + desc.name + "”引用位图长度与字段数量不一致。",
        )
        for f in 0..<desc.fields.length() {
          check(
            desc.ref_bitmap[f] == is_managed(desc.fields[f].ty),
            "结构体类型“" + desc.name + "”字段“" + desc.fields[f].name +
            "”的引用位图标志与类型不一致。",
          )
        }
      }
      KEnum => {
        for a in 0..<desc.cases.length() {
          check(desc.cases[a].tag >= 0, "枚举类型“" + desc.name + "”判别子不得为负。")
          for b in (a + 1)..<desc.cases.length() {
            check(
              desc.cases[a].tag != desc.cases[b].tag,
              "枚举类型“" + desc.name + "”判别子 " + desc.cases[a].tag.to_string() +
              " 重复。",
            )
          }
        }
      }
      _ => ()
    }
  }
  // 函数名与符号名唯一。
  for i in 0..<module.functions.length() {
    for j in (i + 1)..<module.functions.length() {
      check(
        module.functions[i].name != module.functions[j].name,
        "函数名“" + module.functions[i].name + "”重复。",
      )
      check(
        module.functions[i].symbol != module.functions[j].symbol,
        "函数符号“" + module.functions[i].symbol + "”重复。",
      )
    }
  }
  for global in module.globals {
    check(global.name.length() > 0, "全局变量名称不得为空。")
    check(global.root == is_managed(global.ty), "全局变量“" + global.name + "”的根标志与类型不一致。")
  }
  for i in 0..<module.functions.length() {
    validate_function(module, module.functions[i])
  }
  if module.entry_func >= 0 {
    check(
      module.entry_func < module.functions.length(),
      "入口函数编号 " + module.entry_func.to_string() + " 越界。",
    )
  }
  for init in module.initializers {
    check(init >= 0 && init < module.functions.length(), "初始化函数编号越界。")
  }
  for item in module.exports {
    check(
      item.func >= 0 && item.func < module.functions.length(),
      "导出项“" + item.name + "”指向的函数编号越界。",
    )
  }
}

/// 校验整个模块并返回结构化结果。
pub fn 校验(
  module : Module,
  校验点~ : String = "降级后",
  选项~ : ValidationOptions = default_validation_options(),
) -> ValidationResult {
  let _ = 选项
  try {
    validate_module_inner(module)
    { 通过: true, 诊断列表: [], 校验点 }
  } catch {
    ValidationError(message) => { 通过: false, 诊断列表: [内部诊断(message)], 校验点 }
  }
}

/// 校验入口：校验模块并返回校验结果。
pub fn validate_module(module : Module) -> ValidationResult {
  校验(module)
}

fn validate_module_inner(module : Module) -> Unit raise ValidationError {
  check(module.name.length() > 0, "模块名称不得为空。")
  let symbol_issues = module.symbol_table_issues()
  if symbol_issues.length() > 0 {
    raise ValidationError("模块索引不一致：" + symbol_issues[0])
  }
  validate_type_table(module)
  // 类型名、全局名、外部名唯一。
  let type_names : Map[String, Bool] = Map([])
  for desc in module.types {
    check(
      type_names.get(desc.name) is None,
      "类型名“" + desc.name + "”重复。",
    )
    type_names[desc.name] = true
  }
  let global_names : Map[String, Bool] = Map([])
  for global in module.globals {
    check(
      global_names.get(global.name) is None,
      "全局名“" + global.name + "”重复。",
    )
    global_names[global.name] = true
  }
  let external_names : Map[String, Bool] = Map([])
  for decl in module.externals {
    check(
      external_names.get(decl.name) is None,
      "外部声明名“" + decl.name + "”重复。",
    )
    external_names[decl.name] = true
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
  if module.entry_func.is_valid() {
    check(
      module.entry_func.to_int() < module.functions.length(),
      "入口函数编号 " + module.entry_func.text() + " 越界。",
    )
  }
  for init in module.initializers {
    check(
      init.is_valid() && init.to_int() < module.functions.length(),
      "初始化函数编号越界。",
    )
  }
  for item in module.exports {
    check(
      item.func.is_valid() && item.func.to_int() < module.functions.length(),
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

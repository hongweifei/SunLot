/// 内建目录到语义层类型的适配层。
///
/// 内建名称、规则、登记信息与降级元数据统一来自内建目录；
/// 本包只负责转换为语义层使用的规则类型并保留现有公开查询入口。

///|
/// 目录条目转换为语义规则。
fn spec_to_rule(spec : @catalog.BuiltinSpec) -> BuiltinTypeRule {
  {
    name: spec.name,
    source: spec.source,
    params: spec.params,
    result: spec.result,
    purpose: spec.purpose,
    error_effect: spec.error_effect,
    constant: spec.constant,
  }
}

///|
/// 返回全部内建类型规则。
pub fn builtin_type_rules() -> Array[BuiltinTypeRule] {
  let rules : Array[BuiltinTypeRule] = []
  for spec in @catalog.builtin_specs() {
    rules.push(spec_to_rule(spec))
  }
  rules
}

///|
/// 按内建名查询类型规则。
pub fn lookup_builtin_type_rule(name : String) -> BuiltinTypeRule? {
  match @catalog.lookup_builtin_spec(name) {
    Some(spec) => Some(spec_to_rule(spec))
    None => None
  }
}

///|
/// 内建运算对应的参数与返回类型规则。
pub fn builtin_function_rule(func : BuiltinFunction) -> BuiltinTypeRule? {
  lookup_builtin_type_rule(builtin_function_rule_name(func))
}

///|
/// 补充目录中尚未登记函数种类、但已有规范原语规则的定长数组别名，
/// 让 `UninitializedArray` 与 `%fixedarray.unsafe_*` 复用统一定长数组降级。
pub fn resolve_builtin_function(name : String) -> BuiltinFunction? {
  match name {
    "UninitializedArray::make" | "%fixedarray.make_uninit" =>
      Some(@catalog.BuiltinFunction::FixedArrayMake)
    "%fixedarray.unsafe_get" | "UninitializedArray::at" =>
      Some(@catalog.BuiltinFunction::FixedArrayGet)
    "%fixedarray.unsafe_set" | "UninitializedArray::set" =>
      Some(@catalog.BuiltinFunction::FixedArraySet)
    _ => @catalog.resolve_builtin_function(name)
  }
}

///|
/// 复用内建目录的登记数据与分派查询。
pub using @catalog {
  type BuiltinEntry,
  type BuiltinFunction,
  builtin_constructor_entries,
  builtin_function_entries,
  builtin_function_rule_name,
  builtin_primitive_entries,
  builtin_type_entries,
  resolve_builtin_method,
}

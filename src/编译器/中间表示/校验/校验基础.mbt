/// SunLot 中间表示校验器基础辅助。
///
/// 校验规则覆盖静态单赋值、基本块终止、支配关系、槽位类型与初始化、
/// 指令类型、调用签名、控制流目标、错误与清理标记、引用计数与根协议。
/// 校验失败返回带 SI1xxx 内部错误码的诊断列表，调用进程继续运行。

pub(all) struct ValidationOptions {
  收集全部 : Bool
}

pub fn default_validation_options() -> ValidationOptions {
  { 收集全部: true }
}

pub(all) struct ValidationResult {
  通过 : Bool
  诊断列表 : Array[@pub.Diagnostic]
  校验点 : String
}

suberror ValidationError {
  ValidationError(String)
}

pub fn 内部诊断(message : String) -> @pub.Diagnostic {
  {
    file: "<中间表示>",
    pos: { line: 1, column: 1 },
    end_pos: { line: 1, column: 1 },
    code: "SI1001",
    message: "中间表示校验：" + message,
    source_line: "",
    severity: @pub.Severity::Error,
    stage: @pub.Stage::Internal,
    notes: [],
  }
}

fn check(cond : Bool, msg : String) -> Unit raise ValidationError {
  if !cond {
    raise ValidationError(msg)
  }
}

fn check_value_index(func : Function, value : Int, msg : String) -> Unit raise ValidationError {
  check(
    value >= 0 && value < func.values.length(),
    msg + "：值编号 " + value.to_string() + " 越界。",
  )
}

fn check_slot_index(func : Function, slot : Int, msg : String) -> Unit raise ValidationError {
  check(
    slot >= 0 && slot < func.slots.length(),
    msg + "：槽位编号 " + slot.to_string() + " 越界。",
  )
}

fn value_type(func : Function, value : Int, msg : String) -> Ty raise ValidationError {
  check_value_index(func, value, msg)
  func.values[value]
}

fn require_result(
  func : Function,
  result : Int,
  expected : Ty,
  msg : String,
) -> Unit raise ValidationError {
  check_value_index(func, result, msg)
  check(
    ty_equal(func.values[result], expected),
    msg + "：结果类型应为 " + ty_name(expected) + "，实际为 " +
    ty_name(func.values[result]) + "。",
  )
}

fn require_result_compatible(
  func : Function,
  result : Int,
  expected : Ty,
  msg : String,
) -> Unit raise ValidationError {
  check_value_index(func, result, msg)
  check(
    ty_compatible(expected, func.values[result]),
    msg + "：结果类型应兼容 " + ty_name(expected) + "，实际为 " +
    ty_name(func.values[result]) + "。",
  )
}

fn require_integer_result(func : Function, result : Int, msg : String) -> Unit raise ValidationError {
  check_value_index(func, result, msg)
  check(
    is_integer(func.values[result]),
    msg + "：结果必须为整数类型，实际为 " + ty_name(func.values[result]) + "。",
  )
}

fn check_operand_type(
  func : Function,
  value : Int,
  expected : Ty,
  msg : String,
) -> Unit raise ValidationError {
  let actual = value_type(func, value, msg)
  check(
    ty_equal(actual, expected),
    msg + "：值 " + value.to_string() + " 的类型应为 " + ty_name(expected) +
    "，实际为 " + ty_name(actual) + "。",
  )
}

fn check_operand_compatible(
  func : Function,
  value : Int,
  expected : Ty,
  msg : String,
) -> Unit raise ValidationError {
  let actual = value_type(func, value, msg)
  check(
    ty_compatible(expected, actual),
    msg + "：值 " + value.to_string() + " 的类型应兼容 " + ty_name(expected) +
    "，实际为 " + ty_name(actual) + "。",
  )
}

fn check_integer_operand(func : Function, value : Int, msg : String) -> Unit raise ValidationError {
  let actual = value_type(func, value, msg)
  check(
    is_integer(actual) || ty_equal(actual, TChar),
    msg + "：值 " + value.to_string() + " 必须为整数或字符类型，实际为 " +
    ty_name(actual) + "。",
  )
}

fn ty_list_compatible(expected : Array[Ty], actual : Array[Ty]) -> Bool {
  if expected.length() != actual.length() {
    return false
  }
  for i in 0..<expected.length() {
    if !ty_compatible(expected[i], actual[i]) {
      return false
    }
  }
  true
}

fn ty_errors_equal(a : Array[TypeId], b : Array[TypeId]) -> Bool {
  if a.length() != b.length() {
    return false
  }
  for i in 0..<a.length() {
    if a[i] != b[i] {
      return false
    }
  }
  true
}

/// 判断实际类型是否兼容声明类型；原始指针声明作为不透明字位置可承载任意非单元值。
fn ty_compatible(declared : Ty, actual : Ty) -> Bool {
  match (declared, actual) {
    (TRawPtr, _) => !ty_equal(actual, TUnit)
    (TRefCell(d), TRefCell(a)) => ty_compatible(d, a)
    (TOption(d), TOption(a)) => ty_compatible(d, a)
    (TArray(d), TArray(a)) => ty_compatible(d, a)
    (TFixedArray(d, _), TFixedArray(a, _)) => ty_compatible(d, a)
    (TArrayView(d, dm), TArrayView(a, am)) =>
      dm == am && ty_compatible(d, a)
    (TTable(dk, dv), TTable(ak, av)) =>
      ty_compatible(dk, ak) && ty_compatible(dv, av)
    (TMap(dk, dv), TMap(ak, av)) =>
      ty_compatible(dk, ak) && ty_compatible(dv, av)
    (TTuple(ds), TTuple(actuals)) => ty_list_compatible(ds, actuals)
    (TError(None), TError(_)) => true
    (TError(Some(i)), TError(Some(j))) => i == j
    (TFunc(dp, dr, de), TFunc(ap, ar, ae)) =>
      ty_list_compatible(dp, ap) && ty_compatible(dr, ar) &&
      ty_errors_equal(de, ae)
    (TErrorResult(do_, de), TErrorResult(ao, ae)) =>
      ty_compatible(do_, ao) && ty_errors_equal(de, ae)
    _ => ty_equal(declared, actual)
  }
}

fn require_type_desc(module : Module, type_id : TypeId, msg : String) -> TypeDesc raise ValidationError {
  check(type_id.is_valid(), msg + "：类型编号不得为负。")
  match module.find_type(type_id) {
    Some(desc) => desc
    None =>
      raise ValidationError(
        msg + "：类型编号 " + type_id.text() + " 未在模块类型表中定义。",
      )
  }
}

fn require_type_kind(
  module : Module,
  type_id : TypeId,
  kind : ObjectKind,
  msg : String,
) -> TypeDesc raise ValidationError {
  let desc = require_type_desc(module, type_id, msg)
  check(
    desc.kind == kind,
    msg + "：类型#" + type_id.text() + " 的种类为" +
    object_kind_name(desc.kind) + "，期望" + object_kind_name(kind) + "。",
  )
  desc
}

fn require_struct_field(
  desc : TypeDesc,
  index : Int,
  msg : String,
) -> StructFieldDesc raise ValidationError {
  check(
    index >= 0 && index < desc.fields.length(),
    msg + "：结构体“" + desc.name + "”字段索引 " + index.to_string() +
    " 越界，共 " + desc.fields.length().to_string() + " 个字段。",
  )
  desc.fields[index]
}

fn find_enum_case(desc : TypeDesc, tag : Int, msg : String) -> EnumCaseDesc raise ValidationError {
  for item in desc.cases {
    if item.tag == tag {
      return item
    }
  }
  raise ValidationError(
    msg + "：枚举“" + desc.name + "”不存在判别子 " + tag.to_string() + "。",
  )
}

fn enum_max_payload(desc : TypeDesc) -> Int {
  let mut max_len = 0
  for item in desc.cases {
    if item.payload.length() > max_len {
      max_len = item.payload.length()
    }
  }
  max_len
}

/// 判断枚举载荷索引是否存在兼容的构造子载荷类型。
fn enum_payload_accepts(desc : TypeDesc, index : Int, actual : Ty) -> Bool {
  if index < 0 {
    return false
  }
  let mut found = false
  for item in desc.cases {
    if index < item.payload.length() && ty_compatible(item.payload[index], actual) {
      found = true
    }
  }
  found
}

fn check_branch_block(func : Function, block : BlockId, msg : String) -> Unit raise ValidationError {
  check(
    block.is_valid() && block.to_int() < func.blocks.length(),
    msg + "：目标基本块 " + block.to_int().to_string() + " 越界。",
  )
}

fn check_plain_block_target(func : Function, block : BlockId, msg : String) -> Unit raise ValidationError {
  check_branch_block(func, block, msg)
  check(
    func.block_at(block).params.length() == 0,
    msg + "：目标基本块 " + block.to_int().to_string() + " 不应携带块参数。",
  )
}

fn check_block_target(
  func : Function,
  target : BranchTarget,
  msg : String,
) -> Unit raise ValidationError {
  check_branch_block(func, target.block, msg)
  let params = func.block_at(target.block).params
  check(
    target.args.length() == params.length(),
    msg + "：目标基本块 " + target.block.to_int().to_string() + " 参数数量不匹配，期望 " +
    params.length().to_string() + "，实际 " + target.args.length().to_string() + "。",
  )
  for i in 0..<target.args.length() {
    let arg_ty = value_type(func, target.args[i].to_int(), msg)
    let param_ty = value_type(func, params[i].to_int(), msg)
    check(
      ty_equal(arg_ty, param_ty),
      msg + "：目标块第 " + (i + 1).to_string() + " 个块实参类型不匹配，期望 " +
      ty_name(param_ty) + "，实际 " + ty_name(arg_ty) + "。",
    )
  }
}

fn check_call_operands(
  func : Function,
  args : Array[Int],
  params : Array[Ty],
  msg : String,
) -> Unit raise ValidationError {
  check(
    args.length() == params.length(),
    msg + "：实参数量应为 " + params.length().to_string() + "，实际为 " +
    args.length().to_string() + "。",
  )
  for i in 0..<params.length() {
    let actual = value_type(func, args[i], msg)
    check(
      ty_equal(actual, params[i]),
      msg + "：第 " + (i + 1).to_string() + " 个实参类型不匹配，期望 " +
      ty_name(params[i]) + "，实际 " + ty_name(actual) + "。",
    )
  }
}

fn check_optional_call_result(
  func : Function,
  result : Int?,
  ret : Ty,
  msg : String,
) -> Unit raise ValidationError {
  match ret {
    TUnit =>
      check(
        result is None,
        msg + "：无返回值调用不应产生结果值。",
      )
    _ => match result {
      Some(value) => require_result(func, value, ret, msg)
      None =>
        raise ValidationError(
          msg + "：调用缺少结果值，期望类型 " + ty_name(ret) + "。",
        )
    }
  }
}

fn check_call_signature(
  func : Function,
  args : Array[Int],
  result : Int?,
  params : Array[Ty],
  ret : Ty,
  msg : String,
) -> Unit raise ValidationError {
  check_call_operands(func, args, params, msg)
  check_optional_call_result(func, result, ret, msg)
}

fn function_param_types(callee : Function) -> Array[Ty] {
  let params : Array[Ty] = []
  for p in callee.params {
    params.push(p.ty)
  }
  params
}

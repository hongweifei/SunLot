/// SunLot 中间表示校验器。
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
  instr : Instr,
  expected : Ty,
  msg : String,
) -> Unit raise ValidationError {
  check(instr.result >= 0, msg + "：缺少结果值。")
  check_value_index(func, instr.result, msg)
  check(
    ty_equal(func.values[instr.result], expected),
    msg + "：结果类型应为 " + ty_name(expected) + "，实际为 " +
    ty_name(func.values[instr.result]) + "。",
  )
}

fn require_no_result(instr : Instr, msg : String) -> Unit raise ValidationError {
  check(instr.result < 0, msg + "：不应产生结果值。")
}

fn operand(func : Function, instr : Instr, index : Int, msg : String) -> Ty raise ValidationError {
  check(
    index >= 0 && index < instr.operands.length(),
    msg + "：缺少第 " + (index + 1).to_string() + " 个操作数。",
  )
  value_type(func, instr.operands[index], msg)
}

fn operand_count(instr : Instr, count : Int, msg : String) -> Unit raise ValidationError {
  check(
    instr.operands.length() == count,
    msg + "：操作数数量应为 " + count.to_string() + "，实际为 " +
    instr.operands.length().to_string() + "。",
  )
}

fn check_int_binary(func : Function, instr : Instr, msg : String) -> Unit raise ValidationError {
  operand_count(instr, 2, msg)
  let left = operand(func, instr, 0, msg)
  let right = operand(func, instr, 1, msg)
  check(is_integer(left), msg + "：左操作数必须为整数类型。")
  check(ty_equal(left, right), msg + "：两侧整数类型不一致。")
  require_result(func, instr, left, msg)
}

fn check_float_binary(func : Function, instr : Instr, msg : String) -> Unit raise ValidationError {
  operand_count(instr, 2, msg)
  let left = operand(func, instr, 0, msg)
  let right = operand(func, instr, 1, msg)
  check(is_float(left), msg + "：左操作数必须为浮点类型。")
  check(ty_equal(left, right), msg + "：两侧浮点类型不一致。")
  require_result(func, instr, left, msg)
}

fn check_compare(
  func : Function,
  instr : Instr,
  float : Bool,
  msg : String,
) -> Unit raise ValidationError {
  operand_count(instr, 2, msg)
  let left = operand(func, instr, 0, msg)
  let right = operand(func, instr, 1, msg)
  if float {
    check(is_float(left), msg + "：比较操作数必须为浮点类型。")
  } else {
    check(
      is_integer(left) || ty_equal(left, TChar),
      msg + "：比较操作数必须为整数或字符类型。",
    )
  }
  check(ty_equal(left, right), msg + "：比较两侧类型不一致。")
  require_result(func, instr, TBool, msg)
}

fn scalar_width_bits(ty : Ty) -> Int {
  match ty {
    TInt(I8, _) => 8
    TInt(I16, _) => 16
    TInt(I32, _) => 32
    TInt(I64, _) => 64
    TFloat(F32) => 32
    TFloat(F64) => 64
    TChar => 32
    TRawPtr => 64
    _ => -1
  }
}

fn check_conversion(func : Function, instr : Instr, msg : String) -> Unit raise ValidationError {
  operand_count(instr, 1, msg)
  let src = operand(func, instr, 0, msg)
  check(instr.result >= 0, msg + "：缺少结果值。")
  let dst = value_type(func, instr.result, msg)
  match instr.op {
    IntTrunc | IntExtend | IntZext | IntCast => {
      check(
        is_integer(src) || ty_equal(src, TChar),
        msg + "：源类型必须为整数或字符类型。",
      )
      check(
        is_integer(dst) || ty_equal(dst, TChar),
        msg + "：目标类型必须为整数或字符类型。",
      )
    }
    FloatToInt => {
      check(is_float(src), msg + "：源类型必须为浮点类型。")
      check(is_integer(dst), msg + "：目标类型必须为整数类型。")
    }
    IntToFloat => {
      check(is_integer(src), msg + "：源类型必须为整数类型。")
      check(is_float(dst), msg + "：目标类型必须为浮点类型。")
    }
    FloatCast => {
      check(is_float(src), msg + "：源类型必须为浮点类型。")
      check(is_float(dst), msg + "：目标类型必须为浮点类型。")
    }
    Bitcast => {
      let sw = scalar_width_bits(src)
      let dw = scalar_width_bits(dst)
      check(sw > 0 && sw == dw, msg + "：位重解释两端必须为等宽标量类型。")
    }
    _ => ()
  }
}

fn check_block_target(
  func : Function,
  target : Int,
  args : Array[Int],
  msg : String,
) -> Unit raise ValidationError {
  check(
    target >= 0 && target < func.blocks.length(),
    msg + "：目标基本块 " + target.to_string() + " 越界。",
  )
  let params = func.blocks[target].params
  check(
    args.length() == params.length(),
    msg + "：目标基本块参数数量不匹配，期望 " + params.length().to_string() +
    "，实际 " + args.length().to_string() + "。",
  )
  for i in 0..<args.length() {
    let arg_ty = value_type(func, args[i], msg)
    let param_ty = value_type(func, params[i], msg)
    check(
      ty_equal(arg_ty, param_ty),
      msg + "：第 " + (i + 1).to_string() + " 个块实参类型不匹配。",
    )
  }
}

fn check_call_args(
  func : Function,
  instr : Instr,
  params : Array[Ty],
  ret : Ty,
  msg : String,
) -> Unit raise ValidationError {
  check(
    instr.operands.length() == params.length(),
    msg + "：实参数量应为 " + params.length().to_string() + "，实际为 " +
    instr.operands.length().to_string() + "。",
  )
  for i in 0..<params.length() {
    let actual = value_type(func, instr.operands[i], msg)
    check(
      ty_equal(actual, params[i]),
      msg + "：第 " + (i + 1).to_string() + " 个实参类型不匹配，期望 " +
      ty_name(params[i]) + "，实际 " + ty_name(actual) + "。",
    )
  }
  match ret {
    TUnit => check(instr.result < 0, msg + "：无返回值调用不应产生结果值。")
    _ => require_result(func, instr, ret, msg)
  }
}

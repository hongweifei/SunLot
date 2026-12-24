/// 调用、系统调用与平台原语指令校验。

fn require_function(
  module : Module,
  index : Int,
  msg : String,
) -> Function raise ValidationError {
  check(
    index >= 0 && index < module.functions.length(),
    msg + "：函数下标 " + index.to_string() + " 越界。",
  )
  module.functions[index]
}

fn check_call(
  module : Module,
  func : Function,
  result : Int?,
  target : Int,
  args : Array[Int],
  msg : String,
) -> Unit raise ValidationError {
  let callee = require_function(module, target, msg)
  check_call_signature(
    func,
    args,
    result,
    function_param_types(callee),
    callee.ret_ty,
    msg,
  )
}

fn check_tail_call(
  module : Module,
  func : Function,
  target : Int,
  args : Array[Int],
  msg : String,
) -> Unit raise ValidationError {
  let callee = require_function(module, target, msg)
  check_call_operands(func, args, function_param_types(callee), msg)
  check(
    ty_equal(func.ret_ty, callee.ret_ty),
    msg + "：尾调用目标返回类型应为 " + ty_name(func.ret_ty) + "，实际为 " +
    ty_name(callee.ret_ty) + "。",
  )
}

fn check_call_indirect(
  func : Function,
  result : Int?,
  callee : Int,
  args : Array[Int],
  msg : String,
) -> Unit raise ValidationError {
  let callee_ty = value_type(func, callee, msg)
  let (params, ret, errors) = match callee_ty {
    TFunc(params, ret, errors) => (params, ret, errors)
    _ =>
      raise ValidationError(
        msg + "：间接调用被调值必须为函数类型，实际为 " + ty_name(callee_ty) + "。",
      )
  }
  let effective_ret = if errors.length() > 0 {
    @ir.TErrorResult(ret, errors)
  } else {
    ret
  }
  check_call_signature(func, args, result, params, effective_ret, msg)
}

fn check_call_external(
  module : Module,
  func : Function,
  result : Int?,
  external : Int,
  args : Array[Int],
  msg : String,
) -> Unit raise ValidationError {
  check(
    external >= 0 && external < module.externals.length(),
    msg + "：外部函数声明下标 " + external.to_string() + " 越界。",
  )
  let decl = module.externals[external]
  check_call_signature(func, args, result, decl.params, decl.ret_ty, msg)
}

fn check_syscall(
  func : Function,
  result : Int?,
  number : Int,
  args : Array[Int],
  msg : String,
) -> Unit raise ValidationError {
  check_count_operand(func, number, msg)
  for value in args {
    check_count_operand(func, value, msg)
  }
  match result {
    Some(found) => require_integer_result(func, found, msg)
    None => ()
  }
}

fn check_platform_prim(
  module : Module,
  func : Function,
  result : Int?,
  intrinsic : PlatformPrimitive,
  target : FunctionId,
  args : Array[Int],
  msg : String,
) -> Unit raise ValidationError {
  let canonical = platform_primitive_name(intrinsic)
  check(
    target.is_valid() && target.to_int() < module.functions.length(),
    msg + "：平台原语“" + canonical + "”目标函数编号越界。",
  )
  let callee = module.function_at(target)
  check(
    callee.is_platform || callee.is_runtime || callee.is_external ||
    callee.is_syscall_bridge,
    msg + "：平台原语“" + canonical + "”目标函数未标记为平台、运行库、外部或系统调用入口。",
  )
  check(
    callee.name == canonical,
    msg + "：平台原语“" + canonical + "”绑定的目标函数名为“" + callee.name + "”。",
  )
  check_call_signature(
    func,
    args,
    result,
    function_param_types(callee),
    callee.ret_ty,
    msg,
  )
}

fn check_call_fallible(
  module : Module,
  func : Function,
  result : Int,
  target : Int,
  args : Array[Int],
  msg : String,
) -> Unit raise ValidationError {
  let callee = require_function(module, target, msg)
  check_call_operands(func, args, function_param_types(callee), msg)
  match callee.ret_ty {
    TErrorResult(_, _) => ()
    _ =>
      raise ValidationError(
        msg + "：可错调用目标返回类型必须为错误结果，实际为 " +
        ty_name(callee.ret_ty) + "。",
      )
  }
  require_result(func, result, callee.ret_ty, msg)
}

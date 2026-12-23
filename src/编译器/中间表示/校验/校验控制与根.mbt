/// 控制流、错误结果与引用计数根协议指令校验。

fn check_jump(func : Function, target : BranchTarget, msg : String) -> Unit raise ValidationError {
  check_block_target(func, target, msg)
}

fn check_cond_jump(
  func : Function,
  cond : Int,
  then_target : BranchTarget,
  else_target : BranchTarget,
  msg : String,
) -> Unit raise ValidationError {
  check_operand_type(func, cond, TBool, msg)
  check_block_target(func, then_target, msg)
  check_block_target(func, else_target, msg)
}

fn check_switch(
  func : Function,
  scrutinee : Int,
  cases : Array[SwitchCase],
  msg : String,
) -> Unit raise ValidationError {
  let scrutinee_ty = value_type(func, scrutinee, msg)
  check(is_integer(scrutinee_ty), msg + "：多路跳转判别值必须为整数类型。")
  check(cases.length() > 0, msg + "：多路跳转至少需要一个目标块。")
  for i in 0..<cases.length() {
    check(
      cases[i].tag == i,
      msg + "：多路跳转判别标签必须按 0 起连续编号，第 " + i.to_string() +
      " 项标签为 " + cases[i].tag.to_string() + "。",
    )
    check_block_target(func, cases[i].target, msg)
  }
}

fn check_return(func : Function, value : Int?, msg : String) -> Unit raise ValidationError {
  match (func.ret_ty, value) {
    (TUnit, None) => ()
    (TUnit, Some(_)) =>
      raise ValidationError(msg + "：无返回值函数不应携带返回值。")
    (_, Some(found)) => check_operand_type(func, found, func.ret_ty, msg)
    (_, None) =>
      raise ValidationError(
        msg + "：缺少返回值，期望类型 " + ty_name(func.ret_ty) + "。",
      )
  }
}

fn check_branch_error(
  func : Function,
  error : Int,
  ok_block : BlockId,
  err_block : BlockId,
  msg : String,
) -> Unit raise ValidationError {
  let error_ty = value_type(func, error, msg)
  check(
    match error_ty {
      TErrorResult(_, _) | TOption(_) => true
      _ => false
    },
    msg + "：分支错误操作数必须为错误结果或可选类型。",
  )
  check_plain_block_target(func, ok_block, msg)
  check_plain_block_target(func, err_block, msg)
}

fn check_new_error_result(
  func : Function,
  result : Int,
  ok : Int,
  error : Int,
  msg : String,
) -> Unit raise ValidationError {
  let result_ty = value_type(func, result, msg)
  let ok_ty = match result_ty {
    TErrorResult(ok_ty, _) | TOption(ok_ty) => ok_ty
    _ =>
      raise ValidationError(
        msg + "：新建错误结果结果类型必须为错误结果或可选类型，实际为 " +
        ty_name(result_ty) + "。",
      )
  }
  let err_ty = value_type(func, error, msg)
  check(
    match err_ty {
      TError(_) => true
      _ => false
    },
    msg + "：新建错误结果错误操作数必须为错误类型，实际为 " +
    ty_name(err_ty) + "。",
  )
  if !ty_equal(ok_ty, TUnit) {
    check_operand_type(func, ok, ok_ty, msg)
  } else {
    ignore(value_type(func, ok, msg))
  }
}

fn check_unwrap_normal(
  func : Function,
  result : Int,
  error_result : Int,
  msg : String,
) -> Unit raise ValidationError {
  let er_ty = value_type(func, error_result, msg)
  let ok_ty = match er_ty {
    TErrorResult(ok, _) | TOption(ok) => ok
    _ =>
      raise ValidationError(
        msg + "：拆正常结果操作数必须为错误结果或可选类型，实际为 " + ty_name(er_ty) + "。",
      )
  }
  require_result(func, result, ok_ty, msg)
}

fn check_get_error(
  func : Function,
  result : Int,
  error_result : Int,
  msg : String,
) -> Unit raise ValidationError {
  let er_ty = value_type(func, error_result, msg)
  let errors = match er_ty {
    TErrorResult(_, errors) => errors
    TOption(_) => []
    _ =>
      raise ValidationError(
        msg + "：取错误值操作数必须为错误结果或可选类型，实际为 " + ty_name(er_ty) + "。",
      )
  }
  let result_ty = value_type(func, result, msg)
  match result_ty {
    TError(None) => ()
    TError(Some(id)) => {
      let mut listed = errors.length() == 0
      for item in errors {
        if item == id {
          listed = true
        }
      }
      check(
        listed,
        msg + "：取错误值结果错误类型#" + id.text() +
        " 未列于错误结果的错误集合中。",
      )
    }
    _ =>
      raise ValidationError(
        msg + "：取错误值结果必须为错误类型，实际为 " + ty_name(result_ty) + "。",
      )
  }
}

fn check_raise(func : Function, error : Int, msg : String) -> Unit raise ValidationError {
  let err_ty = value_type(func, error, msg)
  check(
    match err_ty {
      TError(_) => true
      _ => false
    },
    msg + "：抛出值必须为错误类型。",
  )
}

fn check_return_error(func : Function, value : Int, msg : String) -> Unit raise ValidationError {
  let value_ty = value_type(func, value, msg)
  match func.ret_ty {
    TErrorResult(_, _) => ()
    _ =>
      raise ValidationError(
        msg + "：返回错误要求函数返回类型为错误结果，实际为 " +
        ty_name(func.ret_ty) + "。",
      )
  }
  check(
    ty_equal(value_ty, func.ret_ty),
    msg + "：返回错误的值类型应为 " + ty_name(func.ret_ty) + "，实际为 " +
    ty_name(value_ty) + "。",
  )
}

fn check_ref_count_op(func : Function, value : Int, msg : String) -> Unit raise ValidationError {
  let ty = value_type(func, value, msg)
  check(is_managed(ty), msg + "：引用计数操作数必须为受管理引用。")
}

fn check_ref_replace(
  func : Function,
  slot : Int,
  value : Int,
  msg : String,
) -> Unit raise ValidationError {
  check_slot_index(func, slot, msg)
  check(func.slots[slot].root, msg + "：引用替换目标必须为根槽位。")
  check_operand_type(func, value, func.slots[slot].ty, msg)
}

fn check_safepoint(
  func : Function,
  kind : String,
  live_slots : Array[Int],
  msg : String,
) -> Unit raise ValidationError {
  check(kind.length() > 0, msg + "：安全点种类名称不得为空。")
  for slot in live_slots {
    check_slot_index(func, slot, msg)
    check(func.slots[slot].root, msg + "：安全点根映射引用了非根槽位 " + slot.to_string() + "。")
  }
}

fn check_cleanup_push(func : Function, action : Int, msg : String) -> Unit raise ValidationError {
  check(
    action >= 0 && action < func.cleanups.length(),
    msg + "：清理动作下标 " + action.to_string() + " 越界。",
  )
}

fn check_cleanup_exit_to(depth : Int, msg : String) -> Unit raise ValidationError {
  check(depth >= 0, msg + "：清理退出深度不得为负。")
}

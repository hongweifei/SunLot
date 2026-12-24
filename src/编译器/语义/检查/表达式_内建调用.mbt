// SunLot 语义层 · 职责：内建原语调用的参数、返回类型与错误效应检查。

///|
/// 检查内建调用参数个数。
fn Checker::require_builtin_args(
  self : Checker,
  args : Array[@ast.Expr],
  count : Int,
  label : String,
  meta : @ast.NodeMeta,
) -> Unit raise SemanticError {
  if args.length() != count {
    raise SemanticError(
      meta_diagnostic(
        meta, SE_ARGUMENT_COUNT,
        "内建函数“" + label + "”需要 " + count.to_string() + " 个参数，实际为 " +
        args.length().to_string() + " 个",
      ),
    )
  }
}

///|
/// 检查动态数组参数并返回元素类型。
fn Checker::check_array_arg(
  self : Checker,
  expr : @ast.Expr,
  label : String,
) -> (Type, Array[ErrorEffect]) raise SemanticError {
  let info = self.check_expr(expr, None)
  let ty = self.subst.apply(info.ty)
  match ty {
    Array(elem) => (elem, info.effects)
    TypeVar(_) => {
      let elem = self.fresh_var()
      let _ = self.subst.unify(ty, Array(elem))
      (self.subst.apply(elem), info.effects)
    }
    _ => raise SemanticError(
      meta_diagnostic(
        expr.meta, SE_TYPE_MISMATCH,
        "内建函数“" + label + "”的第 1 个参数应为数组类型，实际为“" +
        type_text(ty) + "”",
      ),
    )
  }
}

///|
/// 检查定长数组参数并返回元素类型。
fn Checker::check_fixed_array_arg(
  self : Checker,
  expr : @ast.Expr,
  label : String,
) -> (Type, Array[ErrorEffect]) raise SemanticError {
  let info = self.check_expr(expr, None)
  let ty = self.subst.apply(info.ty)
  match ty {
    FixedArray(elem) => (elem, info.effects)
    TypeVar(_) => {
      let elem = self.fresh_var()
      let _ = self.subst.unify(ty, FixedArray(elem))
      (self.subst.apply(elem), info.effects)
    }
    _ => raise SemanticError(
      meta_diagnostic(
        expr.meta, SE_TYPE_MISMATCH,
        "内建函数“" + label + "”的第 1 个参数应为定长数组类型，实际为“" +
        type_text(ty) + "”",
      ),
    )
  }
}

///|
/// 检查表视图参数并返回元素类型。
fn Checker::check_array_view_arg(
  self : Checker,
  expr : @ast.Expr,
  label : String,
) -> (Type, Array[ErrorEffect]) raise SemanticError {
  let info = self.check_expr(expr, None)
  let ty = self.subst.apply(info.ty)
  match ty {
    ArrayView(elem) | ArrayViewMut(elem) => (elem, info.effects)
    TypeVar(_) => {
      let elem = self.fresh_var()
      let _ = self.subst.unify(ty, ArrayView(elem))
      (self.subst.apply(elem), info.effects)
    }
    _ => raise SemanticError(
      meta_diagnostic(
        expr.meta, SE_TYPE_MISMATCH,
        "内建函数“" + label + "”的第 1 个参数应为表视图类型，实际为“" +
        type_text(ty) + "”",
      ),
    )
  }
}

///|
/// 检查可变表视图参数并返回元素类型。
fn Checker::check_mut_array_view_arg(
  self : Checker,
  expr : @ast.Expr,
  label : String,
) -> (Type, Array[ErrorEffect]) raise SemanticError {
  let info = self.check_expr(expr, None)
  let ty = self.subst.apply(info.ty)
  match ty {
    ArrayViewMut(elem) => (elem, info.effects)
    TypeVar(_) => {
      let elem = self.fresh_var()
      let _ = self.subst.unify(ty, ArrayViewMut(elem))
      (self.subst.apply(elem), info.effects)
    }
    _ => raise SemanticError(
      meta_diagnostic(
        expr.meta, SE_TYPE_MISMATCH,
        "内建函数“" + label + "”的第 1 个参数应为可变表视图类型，实际为“" +
        type_text(ty) + "”",
      ),
    )
  }
}

///|
/// 检查引用参数并返回内部值类型。
fn Checker::check_ref_arg(
  self : Checker,
  expr : @ast.Expr,
  label : String,
) -> (Type, Array[ErrorEffect]) raise SemanticError {
  let info = self.check_expr(expr, None)
  let ty = self.subst.apply(info.ty)
  match ty {
    Ref(inner) => (inner, info.effects)
    TypeVar(_) => {
      let inner = self.fresh_var()
      let _ = self.subst.unify(ty, Ref(inner))
      (self.subst.apply(inner), info.effects)
    }
    _ => raise SemanticError(
      meta_diagnostic(
        expr.meta, SE_TYPE_MISMATCH,
        "内建函数“" + label + "”的第 1 个参数应为引用类型，实际为“" +
        type_text(ty) + "”",
      ),
    )
  }
}

///|
/// 检查整数转换参数：必须为整数或字节类型。
fn Checker::check_integer_conversion_arg(
  self : Checker,
  expr : @ast.Expr,
  label : String,
) -> Array[ErrorEffect] raise SemanticError {
  let info = self.check_expr(expr, None)
  let ty = self.subst.apply(info.ty)
  if !is_integer_like(ty) {
    raise SemanticError(
      meta_diagnostic(
        expr.meta, SE_TYPE_MISMATCH,
        "转换函数“" + label + "”的参数必须为整数或字节类型，实际为“" +
        type_text(ty) + "”",
      ),
    )
  }
  info.effects
}

///|
/// 检查数值转换参数：必须为整数、字节或浮点类型。
fn Checker::check_numeric_conversion_arg(
  self : Checker,
  expr : @ast.Expr,
  label : String,
) -> Array[ErrorEffect] raise SemanticError {
  let info = self.check_expr(expr, None)
  let ty = self.subst.apply(info.ty)
  if !is_numeric(ty) {
    raise SemanticError(
      meta_diagnostic(
        expr.meta, SE_TYPE_MISMATCH,
        "转换函数“" + label + "”的参数必须为数值类型，实际为“" +
        type_text(ty) + "”",
      ),
    )
  }
  info.effects
}

///|
/// 检查内建函数调用。
fn Checker::check_builtin_call(
  self : Checker,
  func : BuiltinFunction,
  callee_key : String,
  args : Array[@ast.Expr],
  meta : @ast.NodeMeta,
  expected : Type?,
) -> ExprInfo raise SemanticError {
  self.record_call_resolution({
    callee_symbol_key: callee_key,
    callee_display_name: callee_key,
    is_builtin: true,
    type_arguments: [],
    trait_dispatch: false,
    trait_id: None,
    trait_method_name: None,
    impl_target: None,
  })
  match func {
    ArrayLength => {
      self.require_builtin_args(args, 1, "数组长度", meta)
      let (_, effects) = self.check_array_arg(args[0], "数组长度")
      { ty: signed_int(Bits32), effects: effects }
    }
    ArrayPush => {
      self.require_builtin_args(args, 2, "数组压入", meta)
      let (elem, effects0) = self.check_array_arg(args[0], "数组压入")
      let value_info = self.check_expr(args[1], Some(elem))
      {
        ty: Unit,
        effects: merge_effects(effects0, value_info.effects),
      }
    }
    ArrayPop => {
      self.require_builtin_args(args, 1, "数组弹出", meta)
      let (elem, effects) = self.check_array_arg(args[0], "数组弹出")
      { ty: Option(self.subst.apply(elem)), effects: effects }
    }
    ArrayMake => {
      self.require_builtin_args(args, 2, "数组初始化", meta)
      let len_info = self.check_expr(args[0], Some(signed_int(Bits32)))
      let value_info = self.check_expr(args[1], None)
      {
        ty: Array(self.subst.apply(value_info.ty)),
        effects: merge_effects(len_info.effects, value_info.effects),
      }
    }
    ArrayGet => {
      self.require_builtin_args(args, 2, "数组取值", meta)
      let (elem, effects0) = self.check_array_arg(args[0], "数组取值")
      let index_info = self.check_expr(args[1], Some(signed_int(Bits32)))
      {
        ty: self.subst.apply(elem),
        effects: merge_effects(effects0, index_info.effects),
      }
    }
    ArraySet => {
      self.require_builtin_args(args, 3, "数组置值", meta)
      let (elem, effects0) = self.check_array_arg(args[0], "数组置值")
      let index_info = self.check_expr(args[1], Some(signed_int(Bits32)))
      let value_info = self.check_expr(args[2], Some(elem))
      {
        ty: Unit,
        effects: merge_effects(
          merge_effects(effects0, index_info.effects), value_info.effects,
        ),
      }
    }
    FixedArrayLength => {
      self.require_builtin_args(args, 1, "定长数组长度", meta)
      let (_, effects) = self.check_fixed_array_arg(args[0], "定长数组长度")
      { ty: signed_int(Bits32), effects: effects }
    }
    FixedArrayMake => {
      self.require_builtin_args(args, 2, "定长数组新建", meta)
      let len_info = self.check_expr(args[0], Some(signed_int(Bits32)))
      let value_info = self.check_expr(args[1], None)
      {
        ty: FixedArray(self.subst.apply(value_info.ty)),
        effects: merge_effects(len_info.effects, value_info.effects),
      }
    }
    FixedArrayMakeAndBlit => {
      if args.length() < 4 || args.length() > 6 {
        raise SemanticError(
          meta_diagnostic(
            meta, SE_ARGUMENT_COUNT,
            "定长数组分配复制需要 4 到 6 个参数，实际为 " +
            args.length().to_string() + " 个",
          ),
        )
      }
      let (elem, effects0) = self.check_fixed_array_arg(args[0], "定长数组分配复制")
      let len_info = self.check_expr(args[1], Some(signed_int(Bits32)))
      let init_info = self.check_expr(args[2], Some(self.subst.apply(elem)))
      let copy_info = self.check_expr(args[3], Some(signed_int(Bits32)))
      let mut effects = merge_effects(
        merge_effects(effects0, len_info.effects),
        merge_effects(init_info.effects, copy_info.effects),
      )
      for i in 4..<args.length() {
        let info = self.check_expr(args[i], Some(signed_int(Bits32)))
        effects = merge_effects(effects, info.effects)
      }
      { ty: FixedArray(self.subst.apply(elem)), effects: effects }
    }
    BytesFromArray => {
      self.require_builtin_args(args, 1, "字节串自数组", meta)
      let (_, effects) = self.check_array_view_arg(args[0], "字节串自数组")
      { ty: Bytes, effects: effects }
    }
    FixedArrayGet => {
      self.require_builtin_args(args, 2, "定长数组取值", meta)
      let (elem, effects0) = self.check_fixed_array_arg(args[0], "定长数组取值")
      let index_info = self.check_expr(args[1], Some(signed_int(Bits32)))
      {
        ty: self.subst.apply(elem),
        effects: merge_effects(effects0, index_info.effects),
      }
    }
    FixedArraySet => {
      self.require_builtin_args(args, 3, "定长数组置值", meta)
      let (elem, effects0) = self.check_fixed_array_arg(args[0], "定长数组置值")
      let index_info = self.check_expr(args[1], Some(signed_int(Bits32)))
      let value_info = self.check_expr(args[2], Some(elem))
      {
        ty: Unit,
        effects: merge_effects(
          merge_effects(effects0, index_info.effects), value_info.effects,
        ),
      }
    }
    ArrayViewLength => {
      self.require_builtin_args(args, 1, "表视图长度", meta)
      let (_, effects) = self.check_array_view_arg(args[0], "表视图长度")
      { ty: signed_int(Bits32), effects: effects }
    }
    ArrayViewGet => {
      self.require_builtin_args(args, 2, "表视图取值", meta)
      let (elem, effects0) = self.check_array_view_arg(args[0], "表视图取值")
      let index_info = self.check_expr(args[1], Some(signed_int(Bits32)))
      {
        ty: self.subst.apply(elem),
        effects: merge_effects(effects0, index_info.effects),
      }
    }
    MutArrayViewSet => {
      self.require_builtin_args(args, 3, "可变表视图置值", meta)
      let (elem, effects0) = self.check_mut_array_view_arg(
        args[0], "可变表视图置值",
      )
      let index_info = self.check_expr(args[1], Some(signed_int(Bits32)))
      let value_info = self.check_expr(args[2], Some(elem))
      {
        ty: Unit,
        effects: merge_effects(
          merge_effects(effects0, index_info.effects), value_info.effects,
        ),
      }
    }
    BytesViewLength => {
      self.require_builtin_args(args, 1, "字节视图长度", meta)
      let info = self.check_expr(args[0], Some(BytesView))
      { ty: signed_int(Bits32), effects: info.effects }
    }
    StringViewLength => {
      self.require_builtin_args(args, 1, "文本视图长度", meta)
      let info = self.check_expr(args[0], Some(StringView))
      { ty: signed_int(Bits32), effects: info.effects }
    }
    V128Make => {
      self.require_builtin_args(args, 2, "新建向量", meta)
      let low = self.check_expr(args[0], Some(signed_int(Bits64)))
      let high = self.check_expr(args[1], Some(signed_int(Bits64)))
      { ty: V128, effects: merge_effects(low.effects, high.effects) }
    }
    V128Splat => {
      self.require_builtin_args(args, 1, "向量广播", meta)
      let effects = self.check_numeric_conversion_arg(args[0], "向量广播")
      { ty: V128, effects: effects }
    }
    TextLength => {
      self.require_builtin_args(args, 1, "文本长度", meta)
      let info = self.check_expr(args[0], Some(Text))
      { ty: signed_int(Bits32), effects: info.effects }
    }
    TextConcat => {
      self.require_builtin_args(args, 2, "文本连接", meta)
      let info0 = self.check_expr(args[0], Some(Text))
      let info1 = self.check_expr(args[1], Some(Text))
      { ty: Text, effects: merge_effects(info0.effects, info1.effects) }
    }
    TextSubstring => {
      self.require_builtin_args(args, 3, "文本切片", meta)
      let info0 = self.check_expr(args[0], Some(Text))
      let info1 = self.check_expr(args[1], Some(signed_int(Bits32)))
      let info2 = self.check_expr(args[2], Some(signed_int(Bits32)))
      {
        ty: Text,
        effects: merge_effects(
          merge_effects(info0.effects, info1.effects), info2.effects,
        ),
      }
    }
    TextCharAt => {
      self.require_builtin_args(args, 2, "文本取码元", meta)
      let info0 = self.check_expr(args[0], Some(Text))
      let info1 = self.check_expr(args[1], Some(signed_int(Bits32)))
      {
        ty: unsigned_int(Bits16),
        effects: merge_effects(info0.effects, info1.effects),
      }
    }
    TextCompare => {
      self.require_builtin_args(args, 2, "文本比较", meta)
      let info0 = self.check_expr(args[0], Some(Text))
      let info1 = self.check_expr(args[1], Some(Text))
      {
        ty: signed_int(Bits32),
        effects: merge_effects(info0.effects, info1.effects),
      }
    }
    BytesLength => {
      self.require_builtin_args(args, 1, "字节串长度", meta)
      let info = self.check_expr(args[0], Some(Bytes))
      { ty: signed_int(Bits32), effects: info.effects }
    }
    BytesGet => {
      self.require_builtin_args(args, 2, "字节串取字节", meta)
      let info0 = self.check_expr(args[0], Some(Bytes))
      let info1 = self.check_expr(args[1], Some(signed_int(Bits32)))
      {
        ty: Byte,
        effects: merge_effects(info0.effects, info1.effects),
      }
    }
    RefNew => {
      self.require_builtin_args(args, 1, "引用新建", meta)
      match expected {
        Some(exp) => match self.subst.apply(exp) {
          Ref(inner) => {
            let value_info = self.check_expr(args[0], Some(inner))
            {
              ty: Ref(self.subst.apply(inner)),
              effects: value_info.effects,
            }
          }
          TypeVar(_) => {
            let inner = self.fresh_var()
            let _ = self.subst.unify(exp, Ref(inner))
            let value_info = self.check_expr(args[0], Some(inner))
            {
              ty: Ref(self.subst.apply(inner)),
              effects: value_info.effects,
            }
          }
          _ => {
            let value_info = self.check_expr(args[0], None)
            {
              ty: Ref(self.subst.apply(value_info.ty)),
              effects: value_info.effects,
            }
          }
        }
        None => {
          let value_info = self.check_expr(args[0], None)
          {
            ty: Ref(self.subst.apply(value_info.ty)),
            effects: value_info.effects,
          }
        }
      }
    }
    RefGet => {
      self.require_builtin_args(args, 1, "引用读取", meta)
      let (inner, effects) = self.check_ref_arg(args[0], "引用读取")
      { ty: self.subst.apply(inner), effects: effects }
    }
    ToInt16 => {
      self.require_builtin_args(args, 1, "转为十六位有符号整数", meta)
      let effects = self.check_integer_conversion_arg(args[0], "转为十六位有符号整数")
      { ty: signed_int(Bits16), effects: effects }
    }
    ToInt32 => {
      self.require_builtin_args(args, 1, "转为整数", meta)
      let effects = self.check_integer_conversion_arg(args[0], "转为整数")
      { ty: signed_int(Bits32), effects: effects }
    }
    ToInt64 => {
      self.require_builtin_args(args, 1, "转为长整数", meta)
      let effects = self.check_integer_conversion_arg(args[0], "转为长整数")
      { ty: signed_int(Bits64), effects: effects }
    }
    FloatToInt32 => {
      self.require_builtin_args(args, 1, "转为整数", meta)
      let effects = self.check_numeric_conversion_arg(args[0], "转为整数")
      { ty: signed_int(Bits32), effects: effects }
    }
    FloatToInt64 => {
      self.require_builtin_args(args, 1, "转为长整数", meta)
      let effects = self.check_numeric_conversion_arg(args[0], "转为长整数")
      { ty: signed_int(Bits64), effects: effects }
    }
    ToUInt8 => {
      self.require_builtin_args(args, 1, "转为八位无符号整数", meta)
      let effects = self.check_integer_conversion_arg(args[0], "转为八位无符号整数")
      { ty: Byte, effects: effects }
    }
    ToUInt16 => {
      self.require_builtin_args(args, 1, "转为十六位无符号整数", meta)
      let effects = self.check_integer_conversion_arg(args[0], "转为十六位无符号整数")
      { ty: unsigned_int(Bits16), effects: effects }
    }
    ToUInt32 => {
      self.require_builtin_args(args, 1, "转为三十二位无符号整数", meta)
      let effects = self.check_integer_conversion_arg(args[0], "转为三十二位无符号整数")
      { ty: unsigned_int(Bits32), effects: effects }
    }
    ToUInt64 => {
      self.require_builtin_args(args, 1, "转为六十四位无符号整数", meta)
      let effects = self.check_integer_conversion_arg(args[0], "转为六十四位无符号整数")
      { ty: unsigned_int(Bits64), effects: effects }
    }
    ToFloat => {
      self.require_builtin_args(args, 1, "转为单精度数值", meta)
      let effects = self.check_numeric_conversion_arg(args[0], "转为单精度数值")
      { ty: Float(Single), effects: effects }
    }
    ToDouble => {
      self.require_builtin_args(args, 1, "转为数值", meta)
      let effects = self.check_numeric_conversion_arg(args[0], "转为数值")
      { ty: Float(Double), effects: effects }
    }
    MemReadByte => {
      self.require_builtin_args(args, 1, "读内存字节", meta)
      let info = self.check_expr(args[0], Some(Address))
      { ty: Byte, effects: info.effects }
    }
    MemWriteByte => {
      self.require_builtin_args(args, 2, "写内存字节", meta)
      let info0 = self.check_expr(args[0], Some(Address))
      let info1 = self.check_expr(args[1], Some(Byte))
      { ty: Unit, effects: merge_effects(info0.effects, info1.effects) }
    }
    MemReadHalf => {
      self.require_builtin_args(args, 1, "读内存半字", meta)
      let info = self.check_expr(args[0], Some(Address))
      { ty: unsigned_int(Bits16), effects: info.effects }
    }
    MemWriteHalf => {
      self.require_builtin_args(args, 2, "写内存半字", meta)
      let info0 = self.check_expr(args[0], Some(Address))
      let info1 = self.check_expr(args[1], Some(unsigned_int(Bits16)))
      { ty: Unit, effects: merge_effects(info0.effects, info1.effects) }
    }
    MemReadWord => {
      self.require_builtin_args(args, 1, "读内存双字", meta)
      let info = self.check_expr(args[0], Some(Address))
      { ty: signed_int(Bits32), effects: info.effects }
    }
    MemWriteWord => {
      self.require_builtin_args(args, 2, "写内存双字", meta)
      let info0 = self.check_expr(args[0], Some(Address))
      let info1 = self.check_expr(args[1], Some(signed_int(Bits32)))
      { ty: Unit, effects: merge_effects(info0.effects, info1.effects) }
    }
    MemReadLong => {
      self.require_builtin_args(args, 1, "读内存长字", meta)
      let info = self.check_expr(args[0], Some(Address))
      { ty: signed_int(Bits64), effects: info.effects }
    }
    MemWriteLong => {
      self.require_builtin_args(args, 2, "写内存长字", meta)
      let info0 = self.check_expr(args[0], Some(Address))
      let info1 = self.check_expr(args[1], Some(signed_int(Bits64)))
      { ty: Unit, effects: merge_effects(info0.effects, info1.effects) }
    }
    MemReadNumber => {
      self.require_builtin_args(args, 1, "读内存数值", meta)
      let info = self.check_expr(args[0], Some(Address))
      { ty: Float(Double), effects: info.effects }
    }
    MemWriteNumber => {
      self.require_builtin_args(args, 2, "写内存数值", meta)
      let info0 = self.check_expr(args[0], Some(Address))
      let info1 = self.check_expr(args[1], Some(Float(Double)))
      { ty: Unit, effects: merge_effects(info0.effects, info1.effects) }
    }
    PortReadByte => {
      self.require_builtin_args(args, 1, "读端口字节", meta)
      let info = self.check_expr(args[0], Some(unsigned_int(Bits16)))
      { ty: Byte, effects: with_error_effect(info.effects, ErrorType, meta) }
    }
    PortWriteByte => {
      self.require_builtin_args(args, 2, "写端口字节", meta)
      let info0 = self.check_expr(args[0], Some(unsigned_int(Bits16)))
      let info1 = self.check_expr(args[1], Some(Byte))
      {
        ty: Unit,
        effects: with_error_effect(
          merge_effects(info0.effects, info1.effects), ErrorType, meta,
        ),
      }
    }
    PortReadWord => {
      self.require_builtin_args(args, 1, "读端口双字", meta)
      let info = self.check_expr(args[0], Some(unsigned_int(Bits16)))
      { ty: signed_int(Bits32), effects: with_error_effect(info.effects, ErrorType, meta) }
    }
    PortWriteWord => {
      self.require_builtin_args(args, 2, "写端口双字", meta)
      let info0 = self.check_expr(args[0], Some(unsigned_int(Bits16)))
      let info1 = self.check_expr(args[1], Some(signed_int(Bits32)))
      {
        ty: Unit,
        effects: with_error_effect(
          merge_effects(info0.effects, info1.effects), ErrorType, meta,
        ),
      }
    }
    MemBarrier => {
      self.require_builtin_args(args, 0, "内存屏障", meta)
      { ty: Unit, effects: [] }
    }
    TextAddress => {
      self.require_builtin_args(args, 1, "文本地址", meta)
      let info = self.check_expr(args[0], Some(Text))
      { ty: Address, effects: info.effects }
    }
    RawAllocate => {
      self.require_builtin_args(args, 2, "申请原始内存", meta)
      let info0 = self.check_expr(args[0], Some(unsigned_int(Bits64)))
      let info1 = self.check_expr(args[1], Some(unsigned_int(Bits32)))
      {
        ty: RawPtr,
        effects: with_error_effect(
          merge_effects(info0.effects, info1.effects), ErrorType, meta,
        ),
      }
    }
    RawResize => {
      self.require_builtin_args(args, 3, "调整原始内存", meta)
      let info0 = self.check_expr(args[0], Some(RawPtr))
      let info1 = self.check_expr(args[1], Some(unsigned_int(Bits64)))
      let info2 = self.check_expr(args[2], Some(unsigned_int(Bits32)))
      {
        ty: RawPtr,
        effects: with_error_effect(
          merge_effects(
            merge_effects(info0.effects, info1.effects), info2.effects,
          ),
          ErrorType, meta,
        ),
      }
    }
    RawFree => {
      self.require_builtin_args(args, 1, "释放原始内存", meta)
      let info = self.check_expr(args[0], Some(RawPtr))
      { ty: Unit, effects: info.effects }
    }
    RawOffset => {
      self.require_builtin_args(args, 2, "指针偏移", meta)
      let info0 = self.check_expr(args[0], Some(RawPtr))
      let info1 = self.check_expr(args[1], Some(unsigned_int(Bits64)))
      {
        ty: RawPtr,
        effects: with_error_effect(
          merge_effects(info0.effects, info1.effects), ErrorType, meta,
        ),
      }
    }
    RawLength => {
      self.require_builtin_args(args, 1, "指针长度", meta)
      let info = self.check_expr(args[0], Some(RawPtr))
      { ty: unsigned_int(Bits64), effects: info.effects }
    }
    RawAddress => {
      self.require_builtin_args(args, 1, "指针地址", meta)
      let info = self.check_expr(args[0], Some(RawPtr))
      { ty: Address, effects: info.effects }
    }
    RawReadByte => {
      self.require_builtin_args(args, 2, "读指针字节", meta)
      let info0 = self.check_expr(args[0], Some(RawPtr))
      let info1 = self.check_expr(args[1], Some(unsigned_int(Bits64)))
      {
        ty: Byte,
        effects: with_error_effect(
          merge_effects(info0.effects, info1.effects), ErrorType, meta,
        ),
      }
    }
    RawWriteByte => {
      self.require_builtin_args(args, 3, "写指针字节", meta)
      let info0 = self.check_expr(args[0], Some(RawPtr))
      let info1 = self.check_expr(args[1], Some(unsigned_int(Bits64)))
      let info2 = self.check_expr(args[2], Some(Byte))
      {
        ty: Unit,
        effects: with_error_effect(
          merge_effects(
            merge_effects(info0.effects, info1.effects), info2.effects,
          ),
          ErrorType, meta,
        ),
      }
    }
    RawCopy => {
      self.require_builtin_args(args, 3, "复制原始内存", meta)
      let info0 = self.check_expr(args[0], Some(RawPtr))
      let info1 = self.check_expr(args[1], Some(RawPtr))
      let info2 = self.check_expr(args[2], Some(unsigned_int(Bits64)))
      {
        ty: Unit,
        effects: with_error_effect(
          merge_effects(
            merge_effects(info0.effects, info1.effects), info2.effects,
          ),
          ErrorType, meta,
        ),
      }
    }
    RawFill => {
      self.require_builtin_args(args, 3, "填充原始内存", meta)
      let info0 = self.check_expr(args[0], Some(RawPtr))
      let info1 = self.check_expr(args[1], Some(Byte))
      let info2 = self.check_expr(args[2], Some(unsigned_int(Bits64)))
      {
        ty: Unit,
        effects: with_error_effect(
          merge_effects(
            merge_effects(info0.effects, info1.effects), info2.effects,
          ),
          ErrorType, meta,
        ),
      }
    }
    RawExternal => {
      self.require_builtin_args(args, 2, "外部裸指针", meta)
      let info0 = self.check_expr(args[0], Some(Address))
      let info1 = self.check_expr(args[1], Some(unsigned_int(Bits64)))
      { ty: RawPtr, effects: merge_effects(info0.effects, info1.effects) }
    }
    MemRead64 => {
      self.require_builtin_args(args, 1, "读内存六十四位", meta)
      let info = self.check_expr(args[0], Some(Address))
      { ty: signed_int(Bits64), effects: info.effects }
    }
    MemWrite64 => {
      self.require_builtin_args(args, 2, "写内存六十四位", meta)
      let info0 = self.check_expr(args[0], Some(Address))
      let info1 = self.check_expr(args[1], Some(signed_int(Bits64)))
      { ty: Unit, effects: merge_effects(info0.effects, info1.effects) }
    }
    MemRead16 => {
      self.require_builtin_args(args, 1, "读内存十六位", meta)
      let info = self.check_expr(args[0], Some(Address))
      { ty: signed_int(Bits32), effects: info.effects }
    }
    MemWrite16 => {
      self.require_builtin_args(args, 2, "写内存十六位", meta)
      let info0 = self.check_expr(args[0], Some(Address))
      let info1 = self.check_expr(args[1], Some(signed_int(Bits32)))
      { ty: Unit, effects: merge_effects(info0.effects, info1.effects) }
    }
    MemRead8 => {
      self.require_builtin_args(args, 1, "读内存八位", meta)
      let info = self.check_expr(args[0], Some(Address))
      { ty: signed_int(Bits32), effects: info.effects }
    }
    MemWrite8 => {
      self.require_builtin_args(args, 2, "写内存八位", meta)
      let info0 = self.check_expr(args[0], Some(Address))
      let info1 = self.check_expr(args[1], Some(signed_int(Bits32)))
      { ty: Unit, effects: merge_effects(info0.effects, info1.effects) }
    }
    AddressToInt64 => {
      self.require_builtin_args(args, 1, "地址转长整数", meta)
      let info = self.check_expr(args[0], Some(Address))
      { ty: signed_int(Bits64), effects: info.effects }
    }
    Int64ToAddress => {
      self.require_builtin_args(args, 1, "长整数转地址", meta)
      let info = self.check_expr(args[0], Some(signed_int(Bits64)))
      { ty: Address, effects: info.effects }
    }
    TextToInt64 => {
      self.require_builtin_args(args, 1, "文本转长整数", meta)
      let info = self.check_expr(args[0], Some(Text))
      { ty: signed_int(Bits64), effects: info.effects }
    }
    Int64ToText => {
      self.require_builtin_args(args, 1, "长整数转文本", meta)
      let info = self.check_expr(args[0], Some(signed_int(Bits64)))
      { ty: Text, effects: info.effects }
    }
    TextCodeUnit => {
      self.require_builtin_args(args, 2, "文本取码元", meta)
      let info0 = self.check_expr(args[0], Some(Text))
      let info1 = self.check_expr(args[1], Some(signed_int(Bits32)))
      { ty: signed_int(Bits32), effects: merge_effects(info0.effects, info1.effects) }
    }
    StringParseInt | StringParseInt64 | StringParseUint | StringParseUint64 => {
      if args.length() < 1 || args.length() > 2 {
        self.require_builtin_args(args, 1, "文本整数解析", meta)
      }
      let info0 = self.check_expr(args[0], None)
      let mut effects = info0.effects
      if args.length() > 1 {
        let info1 = self.check_expr(args[1], Some(signed_int(Bits32)))
        effects = merge_effects(effects, info1.effects)
      }
      let result = match func {
        StringParseInt => signed_int(Bits32)
        StringParseInt64 => signed_int(Bits64)
        StringParseUint => unsigned_int(Bits32)
        _ => unsigned_int(Bits64)
      }
      { ty: result, effects }
    }
    StringParseBool => {
      self.require_builtin_args(args, 1, "布尔解析", meta)
      let info = self.check_expr(args[0], None)
      { ty: Bool, effects: info.effects }
    }
    StringParseDouble => {
      self.require_builtin_args(args, 1, "浮点解析", meta)
      let info = self.check_expr(args[0], None)
      { ty: Float(Double), effects: info.effects }
    }
    Int64ToDouble => {
      self.require_builtin_args(args, 1, "长整数转数值", meta)
      let info = self.check_expr(args[0], Some(signed_int(Bits64)))
      { ty: Float(Double), effects: info.effects }
    }
    IntAbs32 => {
      self.require_builtin_args(args, 1, "整数绝对值", meta)
      let info = self.check_expr(args[0], Some(signed_int(Bits32)))
      { ty: signed_int(Bits32), effects: info.effects }
    }
    Panic => {
      if args.length() == 1 {
        let info = self.check_expr(args[0], Some(Text))
        { ty: Bottom, effects: info.effects }
      } else {
        self.require_builtin_args(args, 0, "恐慌", meta)
        { ty: Bottom, effects: [] }
      }
    }
    Assert => {
      self.require_builtin_args(args, 1, "断言", meta)
      let info = self.check_expr(args[0], Some(Bool))
      { ty: Unit, effects: info.effects }
    }
    AssertEq => {
      self.require_builtin_args(args, 2, "断言相等", meta)
      let info0 = self.check_expr(args[0], None)
      let info1 = self.check_expr(args[1], Some(self.subst.apply(info0.ty)))
      let unified = self.subst.apply(info0.ty)
      self.require_equality_type(unified, meta)
      {
        ty: Unit,
        effects: merge_effects(info0.effects, info1.effects),
      }
    }
    Println | Eprintln => {
      let label = if func == Println { "输出" } else { "错误输出" }
      self.require_builtin_args(args, 1, label, meta)
      let info = self.check_expr(args[0], None)
      self.require_showable_type(info.ty, args[0].meta)
      { ty: Unit, effects: info.effects }
    }
    WriteError => {
      self.require_builtin_args(args, 1, "写出错误", meta)
      let info = self.check_expr(args[0], Some(Text))
      { ty: Unit, effects: info.effects }
    }
    Ignore => {
      self.require_builtin_args(args, 1, "忽略", meta)
      let info = self.check_expr(args[0], None)
      { ty: Unit, effects: info.effects }
    }
    Exit => {
      self.require_builtin_args(args, 1, "设置退出码", meta)
      let info = self.check_expr(args[0], Some(signed_int(Bits32)))
      { ty: Unit, effects: info.effects }
    }
  }
}

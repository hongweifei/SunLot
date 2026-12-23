///|
/// 构造可选值的空值表示。
fn LowerCtx::lower_option_none(
  self : LowerCtx,
  b : FuncBuilder,
  ty : Ty,
  meta : @sem.NodeMeta,
) -> Int {
  let ok_ty = match ty {
    @ir.TErrorResult(ok, _) => ok
    _ => @ir.TRawPtr
  }
  let ok = lower_default_value(self, b, ok_ty, meta)
  let empty_index = self.module.add_constant(@ir.CText(""))
  let message = b.new_value(@ir.TText)
  b.emit(instr_const_text(message, empty_index))
  let payload = self.int_const(b, ty_i64(), 0L)
  let err = b.new_value(@ir.TError(None))
  b.emit(instr_error_new(err, 0, message, payload))
  let result = b.new_value(ty)
  b.emit(instr_new_error_result(result, ok, err))
  result
}

///|
/// 构造可选值的有值表示。
fn LowerCtx::lower_option_some(
  self : LowerCtx,
  b : FuncBuilder,
  value : Int,
  ty : Ty,
  meta : @sem.NodeMeta,
) -> Int {
  let zero = lower_default_value(self, b, @ir.TError(None), meta)
  let result = b.new_value(ty)
  b.emit(instr_new_error_result(result, value, zero))
  result
}

///|
/// 按标签、默认值与可选值规则生成调用实参。
fn LowerCtx::lower_call_sig_arguments(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  sig : LowerSig,
  args : Array[@sem.Expr],
  labels : Array[String?],
  receiver : Int?,
  meta : @sem.NodeMeta,
) -> (Array[Int], Array[Ty]) {
  let count = sig.params.length()
  let specs = sig.param_specs
  let mapping : Array[Int] = []
  let bound : Array[Bool] = []
  for _ in 0..<count {
    mapping.push(-1)
    bound.push(false)
  }
  let use_labels = labels.length() == args.length()
  if receiver is Some(_) && count > 0 {
    mapping[0] = -2
    bound[0] = true
  }
  let mut next_positional = 0
  for i in 0..<args.length() {
    let label : String? = if use_labels { labels[i] } else { None }
    match label {
      Some(name) => {
        let mut found = -1
        for j in 0..<count {
          let spec_label = if j < specs.length() { specs[j].label } else { None }
          match spec_label {
            Some(candidate) => if candidate == name && !bound[j] {
              found = j
            }
            None => ()
          }
        }
        if found < 0 {
          self.report(args[i].meta, "未定义或重复的参数标签“" + name + "”。")
        } else {
          mapping[found] = i
          bound[found] = true
        }
      }
      None => {
        let mut found = -1
        while next_positional < count && found < 0 {
          let kind = if next_positional < specs.length() {
            specs[next_positional].kind
          } else {
            @sem.ParamKind::Positional
          }
          if !bound[next_positional] && kind == @sem.ParamKind::Positional {
            found = next_positional
          }
          next_positional = next_positional + 1
        }
        if found < 0 {
          self.report(args[i].meta, "位置实参超出形参列表。")
        } else {
          mapping[found] = i
          bound[found] = true
        }
      }
    }
  }
  let values : Array[Int] = []
  let tys : Array[Ty] = []
  for j in 0..<count {
    let param_ty = sig.params[j]
    let kind = if j < specs.length() { specs[j].kind } else { @sem.ParamKind::Positional }
    let actual = mapping[j]
    if actual == -2 {
      match receiver {
        Some(rv) => {
          values.push(rv)
          tys.push(param_ty)
        }
        None => ()
      }
    } else if actual >= 0 {
      match kind {
        @sem.ParamKind::Optional => {
          let inner_ty = match param_ty {
            @ir.TErrorResult(inner, _) => inner
            _ => param_ty
          }
          let (v, vt) = self.lower_expr(b, env, args[actual], Some(inner_ty))
          let coerced = lower_coerce(self, b, v, vt, inner_ty, meta)
          let wrapped = self.lower_option_some(b, coerced, param_ty, meta)
          values.push(wrapped)
          tys.push(param_ty)
        }
        _ => {
          let (v, vt) = self.lower_expr(b, env, args[actual], Some(param_ty))
          values.push(lower_coerce(self, b, v, vt, param_ty, meta))
          tys.push(param_ty)
        }
      }
    } else {
      match kind {
        @sem.ParamKind::Default => {
          match (if j < specs.length() { specs[j].default_value } else { None }) {
            Some(default_expr) => {
              let (v, vt) = self.lower_expr(b, env, default_expr, Some(param_ty))
              values.push(lower_coerce(self, b, v, vt, param_ty, meta))
              tys.push(param_ty)
            }
            None => {
              self.report(meta, "参数缺少默认值。")
              values.push(lower_default_value(self, b, param_ty, meta))
              tys.push(param_ty)
            }
          }
        }
        @sem.ParamKind::Optional => {
          values.push(self.lower_option_none(b, param_ty, meta))
          tys.push(param_ty)
        }
        _ => {
          self.report(meta, "缺少必需实参。")
          values.push(lower_default_value(self, b, param_ty, meta))
          tys.push(param_ty)
        }
      }
    }
  }
  (values, tys)
}

///|
/// 由小于与大于谓词构造三路比较结果。
fn LowerCtx::lower_three_way(
  self : LowerCtx,
  b : FuncBuilder,
  less : Int,
  greater : Int,
  meta : @sem.NodeMeta,
) -> Int {
  let _ = self
  let _ = meta
  let slot = b.add_slot("三路比较", ty_i32(), true, false)
  let less_block = b.add_block(b.fresh_label("比较小"))
  let greater_block = b.add_block(b.fresh_label("比较大"))
  let equal_block = b.add_block(b.fresh_label("比较等"))
  let merge = b.add_block(b.fresh_label("比较合"))
  b.emit(instr_cond_jump(less, less_block, [], greater_block, []))
  b.set_block(less_block)
  let minus = self.int_const(b, ty_i32(), -1L)
  b.emit(instr_slot_write(slot, minus))
  b.emit(instr_jump(merge, []))
  b.set_block(greater_block)
  let gt_slot = b.add_block(b.fresh_label("比较更大"))
  b.emit(instr_cond_jump(greater, gt_slot, [], equal_block, []))
  b.set_block(gt_slot)
  let one = self.int_const(b, ty_i32(), 1L)
  b.emit(instr_slot_write(slot, one))
  b.emit(instr_jump(merge, []))
  b.set_block(equal_block)
  let zero = self.int_const(b, ty_i32(), 0L)
  b.emit(instr_slot_write(slot, zero))
  b.emit(instr_jump(merge, []))
  b.set_block(merge)
  let out = b.new_value(ty_i32())
  b.emit(instr_slot_read(out, slot))
  out
}

///|
/// 把布尔值转换为 0 或 1。
fn LowerCtx::lower_bool_int(
  self : LowerCtx,
  b : FuncBuilder,
  value : Int,
) -> Int {
  let slot = b.add_slot("布尔整数", ty_i32(), true, false)
  let true_block = b.add_block(b.fresh_label("布尔真"))
  let false_block = b.add_block(b.fresh_label("布尔假"))
  let merge = b.add_block(b.fresh_label("布尔合"))
  b.emit(instr_cond_jump(value, true_block, [], false_block, []))
  b.set_block(true_block)
  let one = self.int_const(b, ty_i32(), 1L)
  b.emit(instr_slot_write(slot, one))
  b.emit(instr_jump(merge, []))
  b.set_block(false_block)
  let zero = self.int_const(b, ty_i32(), 0L)
  b.emit(instr_slot_write(slot, zero))
  b.emit(instr_jump(merge, []))
  b.set_block(merge)
  let out = b.new_value(ty_i32())
  b.emit(instr_slot_read(out, slot))
  out
}

fn LowerCtx::canonical_spec_name(self : LowerCtx, base : String, args : Array[Ty]) -> String {
  if args.length() > 0 {
    self.spec_type_name(base, args)
  } else {
    base
  }
}

fn LowerCtx::semantic_struct_args_at(
  self : LowerCtx,
  meta : @sem.NodeMeta,
) -> Array[Ty] {
  let result : Array[Ty] = []
  match self.checked_semantic_types.get(checked_meta_key(meta)) {
    Some(@sem.Type::StructInst(_, args)) => for arg in args {
      result.push(self.semantic_ty_to_ir(arg))
    }
    Some(@sem.Type::EnumInst(_, args)) => for arg in args {
      result.push(self.semantic_ty_to_ir(arg))
    }
    _ => ()
  }
  result
}

fn LowerCtx::semantic_enum_args_at(
  self : LowerCtx,
  meta : @sem.NodeMeta,
) -> Array[Ty] {
  let result : Array[Ty] = []
  match self.checked_enum_constructs.get(checked_meta_key(meta)) {
    Some(resolution) => {
      for arg in resolution.type_arguments {
        result.push(self.semantic_ty_to_ir(arg))
      }
    }
    None => ()
  }
  if result.length() == 0 {
    return self.semantic_struct_args_at(meta)
  }
  result
}

///|
/// 构造导入结构体实例。
fn LowerCtx::lower_imported_struct_call(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  base : String,
  decl : @sem.StructDecl,
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (Int, Ty) {
  let args = self.semantic_struct_args_at(meta)
  if args.length() == 0 && decl.type_params.length() > 0 {
    self.report(
      meta,
      "无法确定导入泛型结构体“" + base + "”的具体类型实参。",
    )
    let ty = match expected { Some(t) => t; None => @ir.TRawPtr }
    return (lower_default_value(self, b, ty, meta), ty)
  }
  let layout_id = self.ensure_imported_layout(base, args)
  let spec_name = self.canonical_spec_name(base, args)
  let field_types = match self.struct_field_types.get(spec_name) {
    Some(found) => found
    None => []
  }
  if call.args.length() != field_types.length() {
    self.report(
      meta,
      "导入结构体“" + base + "”需要 " + field_types.length().to_string() +
      " 个字段实参，实际为 " + call.args.length().to_string() + " 个。",
    )
  }
  let vals : Array[Int] = []
  for i in 0..<call.args.length() {
    let fty = if i < field_types.length() { field_types[i] } else { @ir.TRawPtr }
    let (v, vt) = self.lower_expr(b, env, call.args[i], Some(fty))
    vals.push(lower_coerce(self, b, v, vt, fty, meta))
  }
  let rty = @ir.TStruct(layout_id)
  let r = b.new_value(rty)
  b.emit(instr_struct_new(r, layout_id, vals))
  (r, rty)
}

fn LowerCtx::find_imported_enum_variant(
  self : LowerCtx,
  package_path : String,
  variant_name : String,
) -> (String, @sem.EnumDecl, Int)? {
  for key in self.imported_types.keys() {
    if !@pub.text_starts_with(key, package_path + "::") {
      continue
    }
    match self.imported_types.get(key) {
      Some(item) => match item.kind {
        @sem.TopItemKind::Enum(decl) => {
          for i in 0..<decl.variants.length() {
            if decl.variants[i].name == variant_name {
              return Some((key, decl, i))
            }
          }
        }
        _ => ()
      }
      None => ()
    }
  }
  None
}

///|
/// 构造导入枚举构造子实例。
fn LowerCtx::lower_imported_enum_ctor_call(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  base : String,
  decl : @sem.EnumDecl,
  variant_index : Int,
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (Int, Ty) {
  let args = self.semantic_enum_args_at(meta)
  if args.length() == 0 && decl.type_params.length() > 0 {
    self.report(
      meta,
      "无法确定导入泛型枚举“" + base + "”的具体类型实参。",
    )
    let ty = match expected { Some(t) => t; None => @ir.TRawPtr }
    return (lower_default_value(self, b, ty, meta), ty)
  }
  let layout_id = self.ensure_imported_layout(base, args)
  let spec_name = self.canonical_spec_name(base, args)
  let variant = decl.variants[variant_index]
  let payload_types = match self.specialized_enum_payload_types.get(
    spec_name + "::" + variant.name,
  ) {
    Some(found) => found
    None => []
  }
  if call.args.length() != payload_types.length() {
    self.report(
      meta,
      "导入枚举构造子“" + variant.name + "”需要 " +
      payload_types.length().to_string() + " 个载荷实参，实际为 " +
      call.args.length().to_string() + " 个。",
    )
  }
  let vals : Array[Int] = []
  for i in 0..<call.args.length() {
    let pty = if i < payload_types.length() { payload_types[i] } else { @ir.TRawPtr }
    let (v, vt) = self.lower_expr(b, env, call.args[i], Some(pty))
    vals.push(lower_coerce(self, b, v, vt, pty, meta))
  }
  let rty = @ir.TEnum(layout_id)
  let r = b.new_value(rty)
  b.emit(instr_enum_new(r, layout_id, variant_index, vals))
  (r, rty)
}

///|
/// 尝试按位置构造元组结构体；字段名须为连续数字字符串。
fn LowerCtx::try_lower_tuple_struct_ctor(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  name : String,
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
) -> (Int, Ty)? {
  let base_id = match self.struct_ids.get(name) {
    Some(id) => id
    None => return None
  }
  let mut type_id = base_id
  let mut type_name = name
  match self.checked_semantic_types.get(checked_meta_key(meta)) {
    Some(@sem.Type::StructInst(_, args)) => if args.length() > 0 {
      let ir_args : Array[Ty] = []
      for arg in args {
        ir_args.push(self.semantic_ty_to_ir(arg))
      }
      type_id = self.specialize_struct_type(name, ir_args)
      type_name = self.spec_type_name(name, ir_args)
    }
    _ => ()
  }
  let fields = match self.struct_fields.get(type_name) {
    Some(found) => found
    None => return None
  }
  let field_types = match self.struct_field_types.get(type_name) {
    Some(found) => found
    None => []
  }
  let mut positional = fields.length() > 0
  for index, field in fields {
    if field != index.to_string() {
      positional = false
    }
  }
  if !positional {
    return None
  }
  if call.args.length() != fields.length() {
    self.report(
      meta,
      "元组结构体“" + name + "”需要 " + fields.length().to_string() +
      " 个实参，实际为 " + call.args.length().to_string() + " 个。",
    )
    let rty = @ir.TStruct(type_id)
    return Some((lower_default_value(self, b, rty, meta), rty))
  }
  let vals : Array[Int] = []
  for index, arg in call.args {
    let fty = if index < field_types.length() {
      field_types[index]
    } else {
      @ir.TRawPtr
    }
    let (value, actual) = self.lower_expr(b, env, arg, Some(fty))
    vals.push(lower_coerce(self, b, value, actual, fty, meta))
  }
  let rty = @ir.TStruct(type_id)
  let result = b.new_value(rty)
  b.emit(instr_struct_new(result, type_id, vals))
  Some((result, rty))
}

fn LowerCtx::linked_method_call(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  receiver : Int,
  method_name : String,
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (Int, Ty)? {
  match receiver {
    _ => {
      let rv_ty = b.value_ty(receiver)
      match self.generic_type_origin(rv_ty) {
        Some((base, _)) => {
          let type_name = base_type_name(base)
          let key = base_package_of(base) + "::#impl:" + type_name + "::" +
            method_name
          match self.linked_signatures.get(key) {
            Some(decl) => {
              let temp_name = self.fresh("方法接收者")
              let temp_slot = b.add_slot(temp_name, rv_ty, true, false)
              b.emit(instr_slot_write(temp_slot, receiver))
              let synthetic_args : Array[@sem.Expr] = [{
                kind: @sem.ExprKind::Var(temp_name),
                meta,
              }]
              for arg in call.args {
                synthetic_args.push(arg)
              }
              let synthetic_labels : Array[String?] = [None]
              for label in call.arg_labels {
                synthetic_labels.push(label)
              }
              let synthetic_call : @sem.CallExpr = {
                callee: { kind: @sem.ExprKind::Var(temp_name), meta },
                args: synthetic_args,
                arg_labels: synthetic_labels,
                style: @sem.CallStyle::Direct,
                type_args: [],
                meta,
              }
              let temp_env = env.copy()
              temp_env.push({
                name: temp_name,
                slot: temp_slot,
                ty: rv_ty,
                mutable: true,
              })
              let result = self.lower_linked_call(
                b, temp_env, key, decl, synthetic_call, meta,
              )
              return Some(result)
            }
            None => return None
          }
        }
        None => return None
      }
    }
  }
}

fn base_type_name(base : String) -> String {
  let chars = base.to_array()
  let mut cut = chars.length()
  let mut i = chars.length() - 2
  while i >= 0 {
    if chars[i] == ':' && chars[i + 1] == ':' {
      cut = i
      break
    }
    i = i - 1
  }
  String::from_array(chars[(cut + 2):chars.length()])
}

fn base_package_of(base : String) -> String {
  let chars = base.to_array()
  let mut cut = -1
  let mut i = chars.length() - 2
  while i >= 0 {
    if chars[i] == ':' && chars[i + 1] == ':' {
      cut = i
      break
    }
    i = i - 1
  }
  if cut < 0 {
    ""
  } else {
    String::from_array(chars[0:cut])
  }
}

fn LowerCtx::lower_choose_value(
  self : LowerCtx,
  b : FuncBuilder,
  condition : Int,
  left : Int,
  right : Int,
  ty : Ty,
  meta : @sem.NodeMeta,
) -> Int {
  let left_block = b.add_block(b.fresh_label("选择左"))
  let right_block = b.add_block(b.fresh_label("选择右"))
  let merge_block = b.add_block(b.fresh_label("选择合"))
  let slot = b.add_slot(self.fresh("选择值"), ty, true, false)
  b.emit(instr_cond_jump(condition, left_block, [], right_block, []))
  b.set_block(left_block)
  b.emit(instr_slot_write(slot, left))
  b.emit(instr_jump(merge_block, []))
  b.set_block(right_block)
  b.emit(instr_slot_write(slot, right))
  b.emit(instr_jump(merge_block, []))
  b.set_block(merge_block)
  let result = b.new_value(ty)
  b.emit(instr_slot_read(result, slot))
  let _ = meta
  result
}

fn LowerCtx::is_string_builder_ty(self : LowerCtx, ty : Ty) -> Bool {
  match ty {
    @ir.TStruct(id) => id == self.string_builder_layout
    _ => false
  }
}

fn LowerCtx::lower_string_builder_method(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  receiver : Int,
  name : String,
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
) -> (Int, Ty)? {
  if !self.is_string_builder_ty(b.value_ty(receiver)) {
    return None
  }
  match name {
    "to_string" => {
      let text = b.new_value(@ir.TText)
      b.emit(instr_struct_get(text, receiver, 0))
      Some((text, @ir.TText))
    }
    "is_empty" => {
      let text = b.new_value(@ir.TText)
      b.emit(instr_struct_get(text, receiver, 0))
      let idx = self.module.add_constant(@ir.CText(""))
      let empty = b.new_value(@ir.TText)
      b.emit(instr_const_text(empty, idx))
      let result = self.runtime_call(
        b, "运行库_文本相等", [text, empty], @ir.TBool, meta,
      )
      Some((result, @ir.TBool))
    }
    "reset" => {
      let idx = self.module.add_constant(@ir.CText(""))
      let empty = b.new_value(@ir.TText)
      b.emit(instr_const_text(empty, idx))
      b.emit(instr_struct_set(receiver, 0, empty))
      Some((-1, @ir.TUnit))
    }
    "write_char" => if call.args.length() > 0 {
      let (ch, _) = self.lower_expr(b, env, call.args[0], Some(@ir.TChar))
      let piece = self.runtime_call(
        b, "运行库_字符转文本", [ch], @ir.TText, meta,
      )
      let current = b.new_value(@ir.TText)
      b.emit(instr_struct_get(current, receiver, 0))
      let next = b.new_value(@ir.TText)
      b.emit(instr_text_concat(next, current, piece))
      b.emit(instr_struct_set(receiver, 0, next))
      Some((-1, @ir.TUnit))
    } else {
      None
    }
    "write_string" | "write_view" | "write_stringview" => if call.args.length() > 0 {
      let (piece, _) = self.lower_expr(b, env, call.args[0], Some(@ir.TText))
      let current = b.new_value(@ir.TText)
      b.emit(instr_struct_get(current, receiver, 0))
      let next = b.new_value(@ir.TText)
      b.emit(instr_text_concat(next, current, piece))
      b.emit(instr_struct_set(receiver, 0, next))
      Some((-1, @ir.TUnit))
    } else {
      None
    }
    _ => None
  }
}

fn scalar_conversion_target(name : String) -> Ty? {
  match name {
    "Int8" => Some(@ir.TInt(@ir.I8, @ir.Signed))
    "UInt8" | "Byte" => Some(@ir.TInt(@ir.I8, @ir.Unsigned))
    "Int16" => Some(@ir.TInt(@ir.I16, @ir.Signed))
    "UInt16" => Some(@ir.TInt(@ir.I16, @ir.Unsigned))
    "Int32" | "Int" => Some(@ir.TInt(@ir.I32, @ir.Signed))
    "UInt32" | "UInt" => Some(@ir.TInt(@ir.I32, @ir.Unsigned))
    "Int64" => Some(@ir.TInt(@ir.I64, @ir.Signed))
    "UInt64" => Some(@ir.TInt(@ir.I64, @ir.Unsigned))
    "Float" => Some(@ir.TFloat(@ir.F32))
    "Double" => Some(@ir.TFloat(@ir.F64))
    "Char" => Some(@ir.TChar)
    "Bool" => Some(@ir.TBool)
    _ => None
  }
}

///|
/// 按标签查找调用实参。
fn call_optional_arg_label(
  call : @sem.CallExpr,
  label_name : String,
) -> @sem.Expr? {
  for i in 0..<call.args.length() {
    if i < call.arg_labels.length() {
      match call.arg_labels[i] {
        Some(label) => if label == label_name {
          return Some(call.args[i])
        }
        None => ()
      }
    }
  }
  None
}

///|
/// 降低内建数组与映射的类型构造调用。
fn LowerCtx::lower_builtin_container_constructor(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  callee_name : String,
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (Int, Ty)? {
  let resolution = match self.checked_calls.get(checked_meta_key(meta)) {
    Some(found) => found
    None => return None
  }
  if resolution.impl_target is None {
    return None
  }
  let result_ty = match self.checked_type_of(meta) {
    Some(found) => found
    None => match expected {
      Some(found) => found
      None => @ir.TRawPtr
    }
  }
  if callee_name == "Array" {
    let cap_expr = match call_optional_arg_label(call, "capacity") {
      Some(found) => Some(found)
      None => None
    }
    let cap = match cap_expr {
      Some(expr) => {
        let (v, vt) = self.lower_expr(b, env, expr, Some(ty_i32()))
        lower_coerce(self, b, v, vt, ty_i64(), meta)
      }
      None => self.int_const(b, ty_i64(), 0L)
    }
    let raw = self.runtime_call(
      b, "运行库_数组按容量新建", [cap], @ir.TRawPtr, meta,
    )
    if result_ty is @ir.TArray(_) {
      let result = lower_coerce(self, b, raw, @ir.TRawPtr, result_ty, meta)
      return Some((result, result_ty))
    }
    return Some((raw, @ir.TRawPtr))
  }
  if callee_name == "Map" {
    let (key_ty, value_ty) = match result_ty {
      @ir.TMap(k, v) => (k, v)
      _ => match expected {
        Some(@ir.TMap(k, v)) => (k, v)
        _ => (@ir.TRawPtr, @ir.TRawPtr)
      }
    }
    let map_ty = @ir.TMap(key_ty, value_ty)
    let mut view_expr : @sem.Expr? = None
    for i in 0..<call.args.length() {
      let is_positional = if i < call.arg_labels.length() {
        match call.arg_labels[i] {
          None => true
          Some(_) => false
        }
      } else {
        true
      }
      if is_positional && view_expr is None {
        view_expr = Some(call.args[i])
      }
    }
    let entries : Array[@sem.Expr] = []
    match view_expr {
      Some(expr) => match expr.kind {
        @sem.ExprKind::ArrayLiteral(arr) => {
          for item in arr.elements {
            entries.push(item)
          }
        }
        _ => {
          self.report(meta, "映射构造仅支持空表或表字面量实参。")
        }
      }
      None => ()
    }
    let cap = match call_optional_arg_label(call, "capacity") {
      Some(expr) => {
        let (v, vt) = self.lower_expr(b, env, expr, Some(ty_i32()))
        lower_coerce(self, b, v, vt, ty_i64(), meta)
      }
      None => {
        let count = if entries.length() > 0 {
          entries.length().to_int64()
        } else {
          0L
        }
        self.int_const(b, ty_i64(), count)
      }
    }
    let result = b.new_value(map_ty)
    b.emit(instr_map_new(result, cap))
    for item in entries {
      match item.kind {
        @sem.ExprKind::Tuple(items) if items.length() == 2 => {
          let (k, kt) = self.lower_expr(b, env, items[0], Some(key_ty))
          let key_val = lower_coerce(self, b, k, kt, key_ty, meta)
          let (v, vt) = self.lower_expr(b, env, items[1], Some(value_ty))
          let val_val = lower_coerce(self, b, v, vt, value_ty, meta)
          b.emit(instr_map_set(result, key_val, val_val))
        }
        _ => {
          self.report(meta, "映射构造条目必须为键值二元组。")
        }
      }
    }
    return Some((result, map_ty))
  }
  None
}

fn LowerCtx::lower_call(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (Int, Ty) {
  match call.callee.kind {
    @sem.ExprKind::Var(callee_name) => {
      match find_lower_var(env, callee_name) {
        Some((_, item)) => match item.ty {
          @ir.TFunc(_, _, _) =>
            return self.lower_function_value_call(b, env, call, meta, item.ty)
          _ => ()
        }
        None => ()
      }
      match self.lower_builtin_container_constructor(
        b, env, callee_name, call, meta, expected,
      ) {
        Some(found) => return found
        None => ()
      }
      match self.lower_generic_associated_call(
        b, env, callee_name, call, meta, expected,
      ) {
        Some(found) => return found
        None => ()
      }
      match self.lower_qualified_scalar_call(
        b, env, callee_name, call, meta,
      ) {
        Some(found) => return found
        None => ()
      }
      match scalar_conversion_target(callee_name) {
        Some(target_ty) if call.args.length() == 1 &&
          find_lower_var(env, callee_name) is None &&
          self.find_sig(callee_name) is None => {
          let (value, value_ty) = self.lower_expr(b, env, call.args[0], None)
          let out = lower_coerce(self, b, value, value_ty, target_ty, meta)
          return (out, target_ty)
        }
        _ => ()
      }
      if callee_name == "Iter" &&
        self.find_sig(callee_name) is None &&
        find_lower_var(env, callee_name) is None && call.args.length() >= 1 {
        let (closure, closure_ty) = self.lower_expr(b, env, call.args[0], None)
        if call.args.length() > 1 {
          let _ = self.lower_expr(b, env, call.args[1], None)
        }
        let result_ty = match self.checked_type_of(meta) {
          Some(found) => found
          None => closure_ty
        }
        let result = if ty_equal(closure_ty, result_ty) {
          closure
        } else {
          lower_coerce(self, b, closure, closure_ty, result_ty, meta)
        }
        return (result, result_ty)
      }
      if callee_name == "StringBuilder" &&
        self.find_sig(callee_name) is None &&
        self.struct_ids.get(callee_name) is None &&
        find_lower_var(env, callee_name) is None {
        let layout_id = self.ensure_string_builder_layout()
        let idx = self.module.add_constant(@ir.CText(""))
        let initial = b.new_value(@ir.TText)
        b.emit(instr_const_text(initial, idx))
        let result = b.new_value(@ir.TStruct(layout_id))
        b.emit(instr_struct_new(result, layout_id, [initial]))
        return (result, @ir.TStruct(layout_id))
      }
      match self.trait_function_decls.get(callee_name) {
        Some(trait_decl) => {
          let is_param = find_lower_var(env, callee_name) is Some(_)
          if !is_param {
            return self.lower_trait_object_function_call(
              b, env, call, trait_decl, meta, expected,
            )
          }
        }
        None => ()
      }
      if self.local_call_targets.length() > 0 {
        let targets = self.local_call_targets[self.local_call_targets.length() - 1]
        match targets.get(callee_name) {
          Some(target_name) =>
            return self.lower_local_direct_call(
              b, env, call, target_name, meta, expected,
            )
          None => ()
        }
      }
    }
    _ => ()
  }
  let mut name = ""
  let mut receiver : Int? = None
  match call.callee.kind {
    @sem.ExprKind::Var(n) => name = n
    @sem.ExprKind::Member(member) => {
      match member.object.kind {
        @sem.ExprKind::Var(type_name) => {
          let is_trait = self.trait_names.get(type_name) is Some(_) ||
            type_name == "Debug" || type_name == "Show"
          if is_trait && call.args.length() > 0 {
            let (rv, rv_ty) = self.lower_expr(b, env, call.args[0], None)
            match self.lower_trait_method_dispatch(
              b, env, rv, rv_ty, member.member_name, call, meta, expected,
            ) {
              Some(found) => return found
              None => ()
            }
          }
        }
        _ => ()
      }
      match member.object.kind {
        @sem.ExprKind::PackageRef(alias) =>
          return self.lower_package_call(
            b, env, alias, member.member_name, call, meta, expected,
          )
        @sem.ExprKind::Var(type_name) =>
          match @builtin.resolve_builtin_function(type_name + "::" + member.member_name) {
            Some(func) =>
              return self.lower_semantic_builtin(b, env, func, call.args, meta, expected)
            None => ()
          }
        _ => ()
      }
      name = member.member_name
      if self.ctor_owner.get(member.member_name) is Some(_) {
        // 枚举构造子的类型名前缀用于限定，运行时直接使用构造子值。
      } else {
        match member.object.kind {
          @sem.ExprKind::Var(type_name) => {
            let mut is_type = self.struct_ids.get(type_name) is Some(_) ||
              self.enum_ids.get(type_name) is Some(_) ||
              self.aliases.get(type_name) is Some(_)
            match self.impl_methods.get(type_name + "::" + member.member_name) {
              Some(symbol) => {
                name = symbol
                is_type = true
              }
              None => ()
            }
            if is_type {
              let combined = type_name + "." + member.member_name
              if name.length() == 0 && self.find_sig(combined) is Some(_) {
                name = combined
              }
            } else {
              let (rv, rv_ty) = self.lower_expr(b, env, member.object, None)
              receiver = Some(rv)
              let type_key = self.lower_value_type_key(rv_ty)
              match self.impl_methods.get(type_key + "::" + member.member_name) {
                Some(symbol) => name = symbol
                None => ()
              }
            }
          }
          _ => {
            let (rv, rv_ty) = self.lower_expr(b, env, member.object, None)
            receiver = Some(rv)
            let type_key = self.lower_value_type_key(rv_ty)
            match self.impl_methods.get(type_key + "::" + member.member_name) {
              Some(symbol) => name = symbol
              None => ()
            }
          }
        }
      }
    }
    @sem.ExprKind::FunctionRef(inner) => match inner.kind {
      @sem.ExprKind::Var(n) => name = n
      _ => ()
    }
    _ => ()
  }
  match call.callee.kind {
    @sem.ExprKind::Var(callee_name) => if callee_name.contains("::") &&
      @builtin.resolve_builtin_function(callee_name) is None &&
      self.find_sig(callee_name) is None && call.args.length() > 0 {
      let method_name = lower_last_name_segment(callee_name)
      let qualifier = lower_name_prefix(callee_name)
      match self.impl_methods.get(qualifier + "::" + method_name) {
        Some(symbol) => match self.find_sig(symbol) {
          Some(sig) => {
            let (vals, tys) = self.lower_call_sig_arguments(
              b, env, sig, call.args, call.arg_labels, None, meta,
            )
            return self.call_named(b, sig.name, vals, tys, meta, expected)
          }
          None => ()
        }
        None => ()
      }
      match self.infer_expr_type(env, call.args[0]) {
        Some(arg_ty) => {
          let type_key = self.lower_value_type_key(arg_ty)
          match self.impl_methods.get(type_key + "::" + method_name) {
            Some(symbol) => match self.find_sig(symbol) {
              Some(sig) => {
                let (vals, tys) = self.lower_call_sig_arguments(
                  b, env, sig, call.args, call.arg_labels, None, meta,
                )
                return self.call_named(b, sig.name, vals, tys, meta, expected)
              }
              None => ()
            }
            None => ()
          }
        }
        None => ()
      }
    }
    _ => ()
  }
  if name.length() == 0 {
    self.report(meta, "无法解析调用目标。")
    let ty = match expected { Some(t) => t; None => @ir.TRawPtr }
    return (lower_default_value(self, b, ty, meta), ty)
  }
  match receiver {
    Some(rv) => {
      let rv_ty = b.value_ty(rv)
      match rv_ty {
        @ir.TStruct(id) => {
          let idx = self.field_index(self.struct_name_of(id), name)
          if idx >= 0 {
            let fty = self.struct_field_ty(id, idx)
            match fty {
              @ir.TFunc(_, _, _) => {
                let callee_val = b.new_value(fty)
                b.emit(instr_struct_get(callee_val, rv, idx))
                return self.lower_indirect_value_call(
                  b, env, call, meta, callee_val, fty,
                )
              }
              _ => ()
            }
          }
        }
        _ => ()
      }
      match self.generic_type_origin(rv_ty) {
        Some((base, type_args)) => {
          let generic_key = self.current_package_path + "::" + base + "::" + name
          let mut resolved_key = ""
          if self.generic_sources.get(generic_key) is Some(_) {
            resolved_key = generic_key
          } else if self.generic_sources.get(base + "::" + name) is Some(_) {
            resolved_key = base + "::" + name
          } else {
            let suffix = "::" + base + "::" + name
            for candidate in self.generic_sources.keys() {
              if @pub.text_ends_with(candidate, suffix) && resolved_key.length() == 0 {
                resolved_key = candidate
              }
            }
          }
          if resolved_key.length() > 0 {
            match self.specialize_generic_method(
              resolved_key, name, type_args, rv_ty, meta,
            ) {
              Some(sig) => {
                let (vals, tys) = self.lower_call_sig_arguments(
                  b, env, sig, call.args, call.arg_labels, Some(rv), meta,
                )
                return self.call_named(b, sig.name, vals, tys, meta, expected)
              }
              None => ()
            }
          }
        }
        None => ()
      }
    }
    None => ()
  }
  match receiver {
    Some(rv) => {
      match self.lower_builtin_receiver_method(
        b, env, rv, name, call, meta, expected,
      ) {
        Some(found) => return found
        None => ()
      }
      match self.lower_string_builder_method(b, env, rv, name, call, meta) {
        Some(result) => return result
        None => ()
      }
      match self.linked_method_call(b, env, rv, name, call, meta, expected) {
        Some(result) => return result
        None => ()
      }
      match @builtin.resolve_builtin_function(name) {
        Some(func) =>
          return self.lower_semantic_builtin(b, env, func, call.args, meta, expected)
        None => ()
      }
    }
    None => match @builtin.resolve_builtin_function(name) {
      Some(func) =>
        return self.lower_semantic_builtin(b, env, func, call.args, meta, expected)
      None => ()
    }
  }
  if name == "报错" || name == "Failure" {
    if call.args.length() < 1 {
      self.report(meta, "报错构造需要说明文本。")
      let ty = @ir.TError(None)
      return (lower_default_value(self, b, ty, meta), ty)
    }
    let (arg, arg_ty) = self.lower_expr(b, env, call.args[0], Some(@ir.TText))
    if is_managed(arg_ty) && !ty_equal(arg_ty, @ir.TText) {
      return (arg, arg_ty)
    }
    let msg = lower_coerce(self, b, arg, arg_ty, @ir.TText, meta)
    let payload = self.int_const(b, ty_i64(), 0L)
    let result = b.new_value(@ir.TError(None))
    b.emit(instr_error_new(result, 0, msg, payload))
    return (result, @ir.TError(None))
  }
  if name == "Err" {
    if call.args.length() != 1 {
      self.report(meta, "失败构造需要一个实参。")
      let ty = match expected {
        Some(@ir.TErrorResult(_, _) as result_ty) => result_ty
        _ => @ir.TErrorResult(@ir.TRawPtr, [])
      }
      return (lower_default_value(self, b, ty, meta), ty)
    }
    let ty = match expected {
      Some(@ir.TErrorResult(_, _) as result_ty) => result_ty
      _ => @ir.TErrorResult(@ir.TRawPtr, [])
    }
    let (err_value, _) = self.lower_expr(b, env, call.args[0], None)
    let result = b.new_value(ty)
    let ok = self.int_const(b, ty_i32(), 0L)
    b.emit(instr_new_error_result(result, ok, err_value))
    return (result, ty)
  }
  if name == "Ok" || name == "Success" || name == "成功" {
    let value_ty = if call.args.length() > 0 {
      let (arg, ty) = self.lower_expr(b, env, call.args[0], None)
      let zero = lower_default_value(self, b, @ir.TError(None), meta)
      let ok = if arg < 0 {
        let dummy = b.new_value(ty_i32())
        b.emit(instr_const_int(dummy, 0L))
        dummy
      } else {
        arg
      }
      let res = b.new_value(@ir.TErrorResult(ty, []))
      b.emit(instr_new_error_result(res, ok, zero))
      return (res, @ir.TErrorResult(ty, []))
    } else {
      @ir.TUnit
    }
    let dummy = b.new_value(ty_i32())
    b.emit(instr_const_int(dummy, 0L))
    let zero = lower_default_value(self, b, @ir.TError(None), meta)
    let res = b.new_value(@ir.TErrorResult(value_ty, []))
    b.emit(instr_new_error_result(res, dummy, zero))
    return (res, @ir.TErrorResult(value_ty, []))
  }
  if name == "Some" || name == "有值" {
    if call.args.length() != 1 {
      self.report(meta, "有值构造需要一个实参。")
      let ty = match expected { Some(t) => t; None => @ir.TErrorResult(@ir.TRawPtr, []) }
      return (lower_default_value(self, b, ty, meta), ty)
    }
    let inner_ty = match expected {
      Some(@ir.TErrorResult(inner, _)) => inner
      Some(other) => other
      None => @ir.TRawPtr
    }
    let (value, value_ty) = self.lower_expr(b, env, call.args[0], Some(inner_ty))
    let coerced = lower_coerce(self, b, value, value_ty, inner_ty, meta)
    let ty = @ir.TErrorResult(inner_ty, [])
    let result = self.lower_option_some(b, coerced, ty, meta)
    return (result, ty)
  }
  if name == "None" || name == "无值" {
    if call.args.length() != 0 {
      self.report(meta, "无值构造不接受实参。")
    }
    let ty = match expected {
      Some(@ir.TErrorResult(_, _) as result_ty) => result_ty
      _ => @ir.TErrorResult(@ir.TRawPtr, [])
    }
    let result = self.lower_option_none(b, ty, meta)
    return (result, ty)
  }
  if self.try_lower_tuple_struct_ctor(b, env, name, call, meta) is Some(result) {
    return result
  }
  if name == "设置退出码" {
    if call.args.length() == 1 {
      let (value, _) = self.lower_expr(b, env, call.args[0], Some(ty_i32()))
      let _ = self.runtime_call(b, "退出", [value], @ir.TUnit, meta)
    } else {
      self.report(meta, "设置退出码需要且仅需要一个整数实参。")
    }
    return (-1, @ir.TUnit)
  }
  match receiver {
    Some(rv) => {
      if name == "length" || name == "长度" {
        let rv_ty = b.value_ty(rv)
        let result = match rv_ty {
          @ir.TText => self.runtime_call(b, "运行库_文本长度", [rv], ty_i32(), meta)
          @ir.TBytes => self.runtime_call(b, "运行库_字节串长度", [rv], ty_i32(), meta)
          @ir.TArray(_) => self.runtime_call(b, "运行库_数组长度", [rv], ty_i32(), meta)
          @ir.TTable(_, _) => self.runtime_call(b, "运行库_数组长度", [rv], ty_i32(), meta)
          @ir.TFixedArray(_, _) =>
            self.runtime_call(b, "运行库_定长数组长度", [rv], ty_i32(), meta)
          @ir.TMap(_, _) => self.runtime_call(b, "运行库_映射长度", [rv], ty_i32(), meta)
          _ => {
            self.report(meta, "类型“" + ty_name(rv_ty) + "”没有长度成员。")
            lower_default_value(self, b, ty_i32(), meta)
          }
        }
        return (result, ty_i32())
      }
      let rv_ty = b.value_ty(rv)
      match name {
        "to_byte" | "to_int" | "to_int16" | "to_int64" | "to_uint" |
        "to_uint16" | "to_uint64" | "to_double" | "to_float" => {
          if call.args.length() == 0 {
            let target : Ty = match name {
              "to_byte" => @ir.TInt(@ir.I8, @ir.Unsigned)
              "to_int" => ty_i32()
              "to_int16" => @ir.TInt(@ir.I16, @ir.Signed)
              "to_int64" => ty_i64()
              "to_uint" => @ir.TInt(@ir.I32, @ir.Unsigned)
              "to_uint16" => @ir.TInt(@ir.I16, @ir.Unsigned)
              "to_uint64" => ty_u64()
              "to_double" => ty_f64()
              _ => @ir.TFloat(@ir.F32)
            }
            let converted = if rv_ty is @ir.TBool && name == "to_int" {
              self.lower_bool_int(b, rv)
            } else {
              lower_coerce(self, b, rv, rv_ty, target, meta)
            }
            return (converted, target)
          }
        }
        "reinterpret_as_uint" | "reinterpret_as_int" |
        "reinterpret_as_uint64" | "reinterpret_as_int64" |
        "reinterpret_as_uint16" | "reinterpret_as_int16" |
        "reinterpret_as_uint8" | "reinterpret_as_int8" |
        "reinterpret_as_double" | "reinterpret_as_float" => {
          if call.args.length() == 0 {
            let target = match name {
              "reinterpret_as_double" => ty_f64()
              "reinterpret_as_float" => @ir.TFloat(@ir.F32)
              "reinterpret_as_uint64" | "reinterpret_as_int64" =>
                @ir.TInt(@ir.I64, @ir.Unsigned)
              "reinterpret_as_uint16" => @ir.TInt(@ir.I16, @ir.Unsigned)
              "reinterpret_as_int16" => @ir.TInt(@ir.I16, @ir.Signed)
              "reinterpret_as_uint8" => @ir.TInt(@ir.I8, @ir.Unsigned)
              "reinterpret_as_int8" => @ir.TInt(@ir.I8, @ir.Signed)
              "reinterpret_as_uint" => @ir.TInt(@ir.I32, @ir.Unsigned)
              _ => @ir.TInt(@ir.I32, @ir.Signed)
            }
            let result = b.new_value(target)
            match (rv_ty, target) {
              (@ir.TFloat(_), @ir.TInt(_, _)) | (@ir.TInt(_, _), @ir.TFloat(_)) =>
                b.emit(instr_convert(@ir.Bitcast, result, rv, true))
              _ => b.emit(instr_convert(@ir.IntCast, result, rv, false))
            }
            return (result, target)
          }
        }
        "lnot" => if call.args.length() == 0 {
          let minus_one = self.int_const(b, rv_ty, -1L)
          let result = b.new_value(rv_ty)
          b.emit(instr_bin(@ir.IntXor, result, rv, minus_one))
          return (result, rv_ty)
        }
        "clz" | "ctz" | "popcnt" => if call.args.length() == 0 {
          let value = lower_coerce(self, b, rv, rv_ty, ty_i32(), meta)
          let runtime_name = match name {
            "clz" => "运行库_整数前导零"
            "ctz" => "运行库_整数尾随零"
            _ => "运行库_整数置位数"
          }
          let result = self.runtime_call(b, runtime_name, [value], ty_i32(), meta)
          return (result, ty_i32())
        }
        "pow" => if call.args.length() == 1 && (rv_ty is @ir.TFloat(_)) {
          let (arg, arg_ty) = self.lower_expr(b, env, call.args[0], Some(ty_f64()))
          let right = lower_coerce(self, b, arg, arg_ty, ty_f64(), meta)
          let left = if rv_ty is @ir.TFloat(@ir.F32) {
            let wide = b.new_value(ty_f64())
            b.emit(instr_convert(@ir.FloatCast, wide, rv, true))
            wide
          } else { rv }
          let powered = self.runtime_call(
            b, "运行库_数值幂", [left, right], ty_f64(), meta,
          )
          let result = if rv_ty is @ir.TFloat(@ir.F32) {
            let narrow = b.new_value(@ir.TFloat(@ir.F32))
            b.emit(instr_convert(@ir.FloatCast, narrow, powered, true))
            narrow
            } else { powered }
          return (result, rv_ty)
        }
        "max" | "min" => if call.args.length() == 1 {
          let (other, other_ty) = self.lower_expr(b, env, call.args[0], Some(rv_ty))
          let right = lower_coerce(self, b, other, other_ty, rv_ty, meta)
          let cond = b.new_value(@ir.TBool)
          let pred = if name == "max" {
            match rv_ty {
              @ir.TFloat(_) => @ir.PGreaterEqual
              _ => @ir.PGreaterEqual
            }
          } else {
            @ir.PLessEqual
          }
          match rv_ty {
            @ir.TFloat(_) => b.emit(instr_float_cmp(pred, cond, rv, right))
            _ => b.emit(instr_int_cmp(pred, cond, rv, right))
          }
          let chosen = self.lower_choose_value(b, cond, rv, right, rv_ty, meta)
          return (chosen, rv_ty)
        }
        _ => ()
      }
      if rv_ty is @ir.TText {
        match name {
          "code_units" => {
            let raw = self.runtime_call(b, "运行库_文本转码元数组", [rv], @ir.TRawPtr, meta)
            let ty_elem = @ir.TInt(@ir.I16, @ir.Unsigned)
            let result_ty = @ir.TArray(ty_elem)
            let result = lower_coerce(self, b, raw, @ir.TRawPtr, result_ty, meta)
            return (result, result_ty)
          }
          "to_owned" => { return (rv, @ir.TText) }
          _ => ()
        }
      }
      if rv_ty is @ir.TBytes {
        match name {
          "data" => return (rv, @ir.TBytes)
          "start_offset" => return (self.int_const(b, ty_i32(), 0L), ty_i32())
          "to_array" => {
            let raw = self.runtime_call(b, "运行库_字节串转数组", [rv], @ir.TRawPtr, meta)
            let ty_elem = @ir.TInt(@ir.I8, @ir.Unsigned)
            let result_ty = @ir.TArray(ty_elem)
            let result = lower_coerce(self, b, raw, @ir.TRawPtr, result_ty, meta)
            return (result, result_ty)
          }
          "to_unchecked_string" => {
            let result = self.runtime_call(b, "运行库_字节串转文本", [rv], @ir.TText, meta)
            return (result, @ir.TText)
          }
          _ => ()
        }
      }
      match rv_ty {
        @ir.TStruct(id) => if id == self.hasher_layout &&
          (name.starts_with("combine_") || name == "finalize") {
          let current = b.new_value(ty_i64())
          b.emit(instr_struct_get(current, rv, 0))
          if name == "finalize" {
            let result = lower_coerce(self, b, current, ty_i64(), ty_i32(), meta)
            return (result, ty_i32())
          }
          let mut piece = self.int_const(b, ty_i64(), 0L)
          if call.args.length() > 0 {
            let (arg, arg_ty) = self.lower_expr(b, env, call.args[0], None)
            piece = match arg_ty {
              @ir.TInt(_, _) | @ir.TChar =>
                lower_coerce(self, b, arg, arg_ty, ty_i64(), meta)
              @ir.TBool => {
                let extended = lower_coerce(self, b, arg, @ir.TBool, ty_i64(), meta)
                extended
              }
              @ir.TFloat(_) => {
                let bits = b.new_value(ty_i64())
                b.emit(instr_convert(@ir.Bitcast, bits, arg, false))
                bits
              }
              _ => self.int_const(b, ty_i64(), 1L)
            }
          }
          let multiplier = self.int_const(b, ty_i64(), 31L)
          let mixed = b.new_value(ty_i64())
          b.emit(instr_bin(@ir.IntMul, mixed, current, multiplier))
          let next = b.new_value(ty_i64())
          b.emit(instr_bin(@ir.IntAdd, next, mixed, piece))
          b.emit(instr_struct_set(rv, 0, next))
          return (-1, @ir.TUnit)
        }
        _ => ()
      }
      match rv_ty {
        @ir.TFixedArray(elem_ty, _) => {
          if (name == "blit_from_bytes" || name == "blit_from_bytesview") &&
            call.args.length() >= 4 {
            let (dst, dst_ty) = self.lower_expr(b, env, call.args[0], Some(ty_i32()))
            let dst64 = lower_coerce(self, b, dst, dst_ty, ty_i64(), meta)
            let (src, _) = self.lower_expr(b, env, call.args[1], None)
            let (src_off, src_off_ty) = self.lower_expr(b, env, call.args[2], Some(ty_i32()))
            let src_off64 = lower_coerce(self, b, src_off, src_off_ty, ty_i64(), meta)
            let (count, count_ty) = self.lower_expr(b, env, call.args[3], Some(ty_i32()))
            let count64 = lower_coerce(self, b, count, count_ty, ty_i64(), meta)
            let _ = self.runtime_call(
              b, "运行库_定长数组从字节串复制",
              [rv, dst64, src, src_off64, count64], @ir.TUnit, meta,
            )
            return (-1, @ir.TUnit)
          }
          if (name == "unsafe_get" || name == "get") && call.args.length() >= 1 {
            let (index, index_ty) = self.lower_expr(b, env, call.args[0], Some(ty_i32()))
            let index64 = lower_coerce(self, b, index, index_ty, ty_i64(), meta)
            let raw = self.runtime_call(
              b, "运行库_定长数组取", [rv, index64], ty_i64(), meta,
            )
            let result = self.ty_from_i64_bits(b, raw, elem_ty, meta)
            return (result, elem_ty)
          }
          if (name == "unsafe_set" || name == "set") && call.args.length() >= 2 {
            let (index, index_ty) = self.lower_expr(b, env, call.args[0], Some(ty_i32()))
            let index64 = lower_coerce(self, b, index, index_ty, ty_i64(), meta)
            let (value, value_ty) = self.lower_expr(b, env, call.args[1], Some(elem_ty))
            let word = lower_coerce(self, b, value, value_ty, ty_i64(), meta)
            let _ = self.runtime_call(
              b, "运行库_定长数组置", [rv, index64, word], @ir.TUnit, meta,
            )
            return (-1, @ir.TUnit)
          }
        }
        _ => ()
      }
      if name == "to_string" {
        let text = self.to_text(b, rv, rv_ty, meta)
        return (text, @ir.TText)
      }
      if name == "hash" {
        let result = match rv_ty {
          @ir.TInt(_, _) => lower_coerce(self, b, rv, rv_ty, ty_i32(), meta)
          @ir.TChar => lower_coerce(self, b, rv, rv_ty, ty_i32(), meta)
          @ir.TBool => self.lower_bool_int(b, rv)
          @ir.TText => self.runtime_call(
            b, "运行库_文本哈希", [rv], ty_i32(), meta,
          )
          _ => {
            self.report(meta, "类型“" + ty_name(rv_ty) + "”没有哈希成员。")
            self.int_const(b, ty_i32(), 0L)
          }
        }
        return (result, ty_i32())
      }
      if name == "equal" || name == "compare" {
        if call.args.length() != 1 {
          self.report(meta, "标量方法需要且仅需要一个实参。")
          let out = lower_default_value(self, b, @ir.TBool, meta)
          return (out, @ir.TBool)
        }
        let (other, other_ty) = self.lower_expr(b, env, call.args[0], Some(rv_ty))
        let right = lower_coerce(self, b, other, other_ty, rv_ty, meta)
        if name == "equal" {
          let out = b.new_value(@ir.TBool)
          match rv_ty {
            @ir.TText => {
              let eq = self.runtime_call(
                b, "运行库_文本相等", [rv, right], @ir.TBool, meta,
              )
              return (eq, @ir.TBool)
            }
            @ir.TFloat(_) => b.emit(instr_float_cmp(@ir.PEqual, out, rv, right))
            _ => b.emit(instr_int_cmp(@ir.PEqual, out, rv, right))
          }
          return (out, @ir.TBool)
        }
        let result = match rv_ty {
          @ir.TText => self.runtime_call(
            b, "运行库_文本比较", [rv, right], ty_i32(), meta,
          )
          @ir.TFloat(_) => {
            let less = b.new_value(@ir.TBool)
            b.emit(instr_float_cmp(@ir.PLess, less, rv, right))
            let greater = b.new_value(@ir.TBool)
            b.emit(instr_float_cmp(@ir.PGreater, greater, rv, right))
            self.lower_three_way(b, less, greater, meta)
          }
          _ => {
            let less = b.new_value(@ir.TBool)
            b.emit(instr_int_cmp(@ir.PLess, less, rv, right))
            let greater = b.new_value(@ir.TBool)
            b.emit(instr_int_cmp(@ir.PGreater, greater, rv, right))
            self.lower_three_way(b, less, greater, meta)
          }
        }
        return (result, ty_i32())
      }
    }
    None => ()
  }
  if lower_builtin_name(name) {
    let expected_args : Array[Ty] = match name {
      "文本长度" => [@ir.TText]
      "文本取码元" => [@ir.TText, ty_i32()]
      "读内存长整数" | "读内存双字节" | "读内存字节" => [@ir.TRawPtr]
      "写内存长整数" => [@ir.TRawPtr, ty_i64()]
      "写内存双字节" | "写内存字节" => [@ir.TRawPtr, ty_i32()]
      "地址转长整数" => [@ir.TRawPtr]
      "长整数转地址" => [ty_i64()]
      "文本转长整数" => [@ir.TText]
      "长整数转文本" => [ty_i64()]
      "整数转长整数" => [ty_i32()]
      "长整数转整数" => [ty_i64()]
      "数值转长整数" => [ty_f64()]
      "长整数转数值" => [ty_i64()]
      _ => []
    }
    let vals : Array[Int] = []
    for i in 0..<call.args.length() {
      let exp = if i < expected_args.length() { Some(expected_args[i]) } else { None }
      let (v, vt) = self.lower_expr(b, env, call.args[i], exp)
      let coerced = if i < expected_args.length() {
        lower_coerce(self, b, v, vt, expected_args[i], meta)
      } else {
        v
      }
      vals.push(coerced)
    }
    return self.lower_builtin(b, name, vals, meta)
  }
  if self.ctor_owner.get(name) is Some(base_owner) {
    let tag = self.enum_case_tag(name)
    let fields = self.enum_case_fields(name)
    let mut owner = base_owner
    let mut payload_types = self.enum_payload_types_for(base_owner, name)
    match self.checked_enum_constructs.get(checked_meta_key(meta)) {
      Some(resolution) => if resolution.type_arguments.length() > 0 {
        let ir_args : Array[Ty] = []
        for arg in resolution.type_arguments {
          ir_args.push(self.semantic_ty_to_ir(arg))
        }
        let base_name = resolution.enum_type_id.display_name
        if self.enum_ids.get(base_name) is Some(_) {
          owner = self.specialize_enum_type(base_name, ir_args)
          let spec_variant = self.spec_type_name(base_name, ir_args) + "::" + name
          match self.specialized_enum_payload_types.get(spec_variant) {
            Some(types) => payload_types = types
            None => ()
          }
        }
      }
      None => ()
    }
    let ordered_args : Array[@sem.Expr?] = []
    let used_args : Array[Bool] = []
    for _ in payload_types {
      ordered_args.push(None)
      used_args.push(false)
    }
    for i in 0..<call.args.length() {
      let label = if i < call.arg_labels.length() {
        call.arg_labels[i]
      } else {
        None
      }
      let mut target = -1
      match label {
        Some(name) => {
          for k in 0..<fields.length() {
            if fields[k] == name {
              target = k
            }
          }
        }
        None => {
          for k in 0..<used_args.length() {
            if target < 0 && !used_args[k] {
              target = k
            }
          }
        }
      }
      if target >= 0 && target < used_args.length() && !used_args[target] {
        used_args[target] = true
        ordered_args[target] = Some(call.args[i])
      } else if i < ordered_args.length() && ordered_args[i] is None {
        used_args[i] = true
        ordered_args[i] = Some(call.args[i])
      }
    }
    let vals : Array[Int] = []
    for j in 0..<payload_types.length() {
      let pty = payload_types[j]
      let coerced = match ordered_args[j] {
        Some(arg_expr) => {
          let (v, vt) = self.lower_expr(b, env, arg_expr, Some(pty))
          lower_coerce(self, b, v, vt, pty, meta)
        }
        None => lower_default_value(self, b, pty, meta)
      }
      vals.push(coerced)
    }
    if self.is_error_owner(owner) {
      let msg_index = self.module.add_constant(@ir.CText(name))
      let message = b.new_value(@ir.TText)
      b.emit(instr_const_text(message, msg_index))
      let payload = if vals.length() == 0 {
        self.int_const(b, ty_i64(), 0L)
      } else if vals.length() == 1 {
        let value_ty = b.value_ty(vals[0])
        if ty_equal(value_ty, @ir.TUnit) {
          self.int_const(b, ty_i64(), 0L)
        } else {
          vals[0]
        }
      } else {
        let tuple_ty = @ir.TTuple(payload_types)
        let tuple_val = b.new_value(tuple_ty)
        b.emit(instr_tuple_new(tuple_val, vals))
        tuple_val
      }
      let code = self.error_variant_code(owner, tag)
      let rty = match self.checked_type_of(meta) {
        Some(@ir.TError(_) as found) => found
        _ => @ir.TError(Some(owner))
      }
      let r = b.new_value(rty)
      b.emit(instr_error_new(r, code, message, payload))
      return (r, rty)
    }
    let rty = @ir.TEnum(owner)
    let r = b.new_value(rty)
    b.emit(instr_enum_new(r, owner, tag, vals))
    let _ = fields
    return (r, rty)
  }
  match self.struct_ids.get(name) {
    Some(id) => {
      let vals : Array[Int] = []
      for arg in call.args {
        let (v, _) = self.lower_expr(b, env, arg, None)
        vals.push(v)
      }
      let rty = @ir.TStruct(id)
      let r = b.new_value(rty)
      b.emit(instr_struct_new(r, id, vals))
      return (r, rty)
    }
    None => ()
  }
  let sig_opt = match self.find_sig(name) {
    Some(s) => Some(s)
    None => if receiver is Some(_) {
      match self.find_sig(name) {
        Some(s) => Some(s)
        None => None
      }
    } else { None }
  }
  match sig_opt {
    Some(sig) => {
      let (vals, tys) = self.lower_call_sig_arguments(
        b, env, sig, call.args, call.arg_labels, receiver, meta,
      )
      self.call_named(b, name, vals, tys, meta, expected)
    }
    None => {
      self.report(meta, "未定义的函数“" + name + "”。")
      let ty = match expected { Some(t) => t; None => @ir.TRawPtr }
      (lower_default_value(self, b, ty, meta), ty)
    }
  }
}

fn LowerCtx::raw_field_load(
  self : LowerCtx,
  b : FuncBuilder,
  object : Int,
  object_ty : Ty,
  offset : Int,
  result_ty : Ty,
  meta : @sem.NodeMeta,
) -> Int {
  let ptr = lower_coerce(self, b, object, object_ty, @ir.TRawPtr, meta)
  let off = self.int_const(b, ty_i64(), offset.to_int64())
  let addr = b.new_value(@ir.TRawPtr)
  b.emit(instr_bin(@ir.PtrOffset, addr, ptr, off))
  let r = b.new_value(result_ty)
  b.emit(instr_mem_load(r, addr, @ir.W64, true))
  r
}

fn LowerCtx::enum_variant_names(self : LowerCtx, id : Int) -> Array[String] {
  let enum_name = self.enum_name_of(id)
  match self.enum_variants.get(enum_name) {
    Some(names) => names
    None => []
  }
}

fn LowerCtx::enum_payload_field(
  self : LowerCtx,
  id : Int,
  field : String,
) -> (Int, Ty) {
  for variant in self.enum_variant_names(id) {
    match self.ctor_fields.get(variant) {
      Some(fields) => {
        for i in 0..<fields.length() {
          if fields[i] == field {
            let payload_types = self.enum_payload_types_for(id, variant)
            let ty = if i < payload_types.length() {
              payload_types[i]
            } else {
              @ir.TRawPtr
            }
            return (i, ty)
          }
        }
      }
      None => ()
    }
  }
  (-1, @ir.TRawPtr)
}

fn LowerCtx::lower_enum_name(
  self : LowerCtx,
  b : FuncBuilder,
  id : Int,
  obj : Int,
  meta : @sem.NodeMeta,
) -> (Int, Ty) {
  let names = self.enum_variant_names(id)
  let slot = b.add_slot(self.fresh("枚举名"), @ir.TText, true, false)
  let empty_index = self.module.add_constant(@ir.CText(""))
  let empty = b.new_value(@ir.TText)
  b.emit(instr_const_text(empty, empty_index))
  b.emit(instr_slot_write(slot, empty))
  let tag = b.new_value(ty_i32())
  b.emit(instr_enum_tag(tag, obj))
  let merge = b.add_block(b.fresh_label("枚举名合"))
  for i in 0..<names.length() {
    let idx_val = self.int_const(b, ty_i32(), i.to_int64())
    let cond = b.new_value(@ir.TBool)
    b.emit(instr_int_cmp(@ir.PEqual, cond, tag, idx_val))
    let arm = b.add_block(b.fresh_label("枚举名臂"))
    let next = b.add_block(b.fresh_label("枚举名下"))
    b.emit(instr_cond_jump(cond, arm, [], next, []))
    b.set_block(arm)
    let text_index = self.module.add_constant(@ir.CText(names[i]))
    let text = b.new_value(@ir.TText)
    b.emit(instr_const_text(text, text_index))
    b.emit(instr_slot_write(slot, text))
    b.emit(instr_jump(merge, []))
    b.set_block(next)
  }
  if !b.current_terminated() {
    b.emit(instr_jump(merge, []))
  }
  b.set_block(merge)
  let out = b.new_value(@ir.TText)
  b.emit(instr_slot_read(out, slot))
  let _ = meta
  (out, @ir.TText)
}

///|
/// 通过取值链接桩读取外部源码包的全局值。
fn LowerCtx::lower_linked_value(
  self : LowerCtx,
  b : FuncBuilder,
  key : String,
  decl : @sem.LinkedValueSignature,
  meta : @sem.NodeMeta,
) -> (Int, Ty) {
  let value_ty = self.semantic_ty_to_ir(decl.ty)
  let sig = match self.linked_value_stubs.get(key) {
    Some(found) => found
    None => {
      let name = "__外部取值:" + key
      let stub_builder = new_func_builder(name, "sunlot_" + name, @ir.CInternal)
      stub_builder.set_return_type(value_ty)
      let default_value = lower_default_value(self, stub_builder, value_ty, meta)
      if ty_equal(value_ty, @ir.TUnit) {
        stub_builder.emit(instr_return_unit())
      } else {
        stub_builder.emit(instr_return(default_value))
      }
      let index = self.module.add_function(stub_builder.finish())
      let found : LowerSig = {
        name,
        index,
        params: [],
        ret: value_ty,
        fallible: false,
        errors: [],
        is_external: false,
        external_index: -1,
        is_syscall: false,
        param_specs: [],
      }
      self.linked_value_stubs[key] = found
      found
    }
  }
  let result = if ty_equal(sig.ret, @ir.TUnit) {
    -1
  } else {
    b.new_value(sig.ret)
  }
  b.emit(instr_call(sig.index, [], result))
  (result, sig.ret)
}

fn LowerCtx::lower_member(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  member : @sem.MemberExpr,
  meta : @sem.NodeMeta,
) -> (Int, Ty) {
  match member.object.kind {
    @sem.ExprKind::PackageRef(alias) => {
      match self.resolve_package_target(alias) {
        Some(target) => {
          let actual = self.resolve_package_member(alias, member.member_name)
          let key = target + "::" + actual
          match self.linked_values.get(key) {
            Some(decl) => return self.lower_linked_value(b, key, decl, meta)
            None => ()
          }
          match self.find_imported_enum_variant(target, actual) {
            Some((base, decl, variant_index)) => {
              let variant = decl.variants[variant_index]
              match variant.payload {
                @sem.EnumPayload::Unit => ()
                _ => {
                  self.report(
                    meta,
                    "导入枚举构造子“" + actual + "”带载荷，需要以调用形式构造。",
                  )
                  return (lower_default_value(self, b, @ir.TRawPtr, meta), @ir.TRawPtr)
                }
              }
              let args = self.semantic_enum_args_at(meta)
              let layout_id = self.ensure_imported_layout(base, args)
              let rty = @ir.TEnum(layout_id)
              let r = b.new_value(rty)
              b.emit(instr_enum_new(r, layout_id, variant_index, []))
              return (r, rty)
            }
            None => ()
          }
        }
        None => ()
      }
    }
    _ => ()
  }
  match member.object.kind {
    @sem.ExprKind::Var(type_name) =>
      match self.enum_ids.get(type_name) {
        Some(owner) => match self.ctor_owner.get(member.member_name) {
          Some(ctor_owner) => if ctor_owner == owner {
            let tag = self.enum_case_tag(member.member_name)
            let rty = @ir.TEnum(owner)
            let r = b.new_value(rty)
            b.emit(instr_enum_new(r, owner, tag, []))
            return (r, rty)
          }
          None => ()
        }
        None => ()
      }
    _ => ()
  }
  let (obj, obj_ty) = self.lower_expr(b, env, member.object, None)
  let name = member.member_name
  if name == "length" || name == "长度" {
    match obj_ty {
      @ir.TText => {
        let r = b.new_value(ty_i32())
        b.emit(instr_text_len(r, obj))
        return (r, ty_i32())
      }
      @ir.TBytes => {
        let r = b.new_value(ty_i32())
        b.emit({ ..new_instr(@ir.BytesLen), result: r, operands: [obj] })
        return (r, ty_i32())
      }
      @ir.TArray(_) => {
        let r = b.new_value(ty_i32())
        b.emit(instr_array_len(r, obj))
        return (r, ty_i32())
      }
      @ir.TFixedArray(_, _) => {
        let r = b.new_value(ty_i32())
        b.emit(instr_fixed_array_len(r, obj))
        return (r, ty_i32())
      }
      @ir.TTuple(_) => {
        let r = b.new_value(ty_i32())
        b.emit(instr_tuple_len(r, obj))
        return (r, ty_i32())
      }
      @ir.TMap(_, _) => {
        let r = b.new_value(ty_i32())
        b.emit(instr_map_len(r, obj))
        return (r, ty_i32())
      }
      _ => ()
    }
  }
  if name == "start" || name == "end" {
    let r = self.raw_field_load(b, obj, obj_ty, if name == "start" { 24 } else { 32 }, ty_i64(), meta)
    return (r, ty_i64())
  }
  if name == "str" || name == "text" {
    let r = self.raw_field_load(b, obj, obj_ty, 16, @ir.TRawPtr, meta)
    let out = b.new_value(@ir.TText)
    b.emit(instr_convert(@ir.PtrToRef, out, r, true))
    return (out, @ir.TText)
  }
  if name == "bytes" {
    let r = self.raw_field_load(b, obj, obj_ty, 16, @ir.TRawPtr, meta)
    let out = b.new_value(@ir.TBytes)
    b.emit(instr_convert(@ir.PtrToRef, out, r, true))
    return (out, @ir.TBytes)
  }
  match obj_ty {
    @ir.TEnum(id) => {
      if name == "枚举名" {
        return self.lower_enum_name(b, id, obj, meta)
      }
      if name == "枚举序" {
        let r = b.new_value(ty_i32())
        b.emit(instr_enum_tag(r, obj))
        return (r, ty_i32())
      }
      let (field_index, field_ty) = self.enum_payload_field(id, name)
      if field_index >= 0 {
        let result_ty = match field_ty {
          @ir.TRawPtr => match self.checked_type_of(meta) {
            Some(t) => t
            None => @ir.TRawPtr
          }
          _ => field_ty
        }
        let r = b.new_value(result_ty)
        b.emit(instr_enum_payload(r, obj, field_index))
        return (r, result_ty)
      }
      self.report(meta, "枚举“" + self.enum_name_of(id) + "”没有字段“" + name + "”。")
      let result_ty = match self.checked_type_of(meta) { Some(t) => t; None => @ir.TRawPtr }
      (lower_default_value(self, b, result_ty, meta), result_ty)
    }
    @ir.TError(_) => {
      if name == "说明" || name == "message" {
        let r = b.new_value(@ir.TText)
        b.emit(instr_error_message(r, obj))
        return (r, @ir.TText)
      }
      if name == "代码" || name == "code" {
        let idv = b.new_value(ty_i64())
        b.emit(instr_error_type_id(idv, obj))
        let text = self.runtime_call(b, "运行库_长整数转文本", [idv], @ir.TText, meta)
        return (text, @ir.TText)
      }
      self.report(meta, "错误值没有字段“" + name + "”。")
      let result_ty = match self.checked_type_of(meta) { Some(t) => t; None => @ir.TRawPtr }
      (lower_default_value(self, b, result_ty, meta), result_ty)
    }
    @ir.TStruct(id) => {
      let type_name = self.struct_name_of(id)
      let idx = self.field_index(type_name, name)
      if idx < 0 {
        self.report(meta, "结构体“" + type_name + "”没有字段“" + name + "”。")
        return (lower_default_value(self, b, @ir.TRawPtr, meta), @ir.TRawPtr)
      }
      let declared_ty = self.struct_field_ty(id, idx)
      let fty = match declared_ty {
        @ir.TRawPtr => match self.checked_type_of(meta) {
          Some(t) => t
          None => @ir.TRawPtr
        }
        _ => declared_ty
      }
      let r = b.new_value(fty)
      b.emit(instr_struct_get(r, obj, idx))
      (r, fty)
    }
    _ => {
      self.report(meta, "不支持对类型“" + ty_name(obj_ty) + "”访问成员“" + name + "”。")
      (lower_default_value(self, b, @ir.TRawPtr, meta), @ir.TRawPtr)
    }
  }
}

fn LowerCtx::lower_index(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  index : @sem.IndexExpr,
  meta : @sem.NodeMeta,
) -> (Int, Ty) {
  let (obj, obj_ty) = self.lower_expr(b, env, index.object, None)
  let (idx, idx_ty) = self.lower_expr(b, env, index.index, None)
  match obj_ty {
    @ir.TArray(elem) => {
      let i = lower_coerce(self, b, idx, idx_ty, ty_i64(), meta)
      let r = b.new_value(elem)
      b.emit(instr_array_get(r, obj, i))
      (r, elem)
    }
    @ir.TFixedArray(elem, _) => {
      let i = lower_coerce(self, b, idx, idx_ty, ty_i64(), meta)
      let r = b.new_value(elem)
      b.emit(instr_fixed_array_get(r, obj, i))
      (r, elem)
    }
    @ir.TText => {
      let i = lower_coerce(self, b, idx, idx_ty, ty_i32(), meta)
      let r = b.new_value(ty_i32())
      b.emit(instr_text_code_unit_at(r, obj, i))
      (r, ty_i32())
    }
    @ir.TBytes => {
      let i = lower_coerce(self, b, idx, idx_ty, ty_i32(), meta)
      let r = b.new_value(ty_i32())
      b.emit(instr_bytes_byte_at(r, obj, i))
      (r, ty_i32())
    }
    @ir.TStruct(id) => {
      let field_index = match index.index.kind {
        @sem.ExprKind::Literal(@sem.Literal::Int(value)) => value
        _ => {
          self.report(meta, "元组结构体字段下标必须为常量整数。")
          -1
        }
      }
      let type_name = self.struct_name_of(id)
      let field_types = match self.struct_field_types.get(type_name) {
        Some(found) => found
        None => []
      }
      let field_ty = if field_index >= 0 && field_index < field_types.length() {
        field_types[field_index]
      } else {
        @ir.TRawPtr
      }
      if field_index < 0 {
        return (lower_default_value(self, b, field_ty, meta), field_ty)
      }
      let r = b.new_value(field_ty)
      b.emit(instr_struct_get(r, obj, field_index))
      (r, field_ty)
    }
    @ir.TTuple(elements) => {
      let field_index = match index.index.kind {
        @sem.ExprKind::Literal(@sem.Literal::Int(value)) => value
        _ => {
          self.report(meta, "元组字段下标必须为常量整数。")
          -1
        }
      }
      let field_ty = if field_index >= 0 && field_index < elements.length() {
        elements[field_index]
      } else {
        self.report(meta, "元组字段下标超出范围。")
        @ir.TRawPtr
      }
      if field_index < 0 || field_index >= elements.length() {
        return (lower_default_value(self, b, field_ty, meta), field_ty)
      }
      let r = b.new_value(field_ty)
      b.emit(instr_tuple_get(r, obj, field_index))
      (r, field_ty)
    }
    @ir.TMap(key_ty, value_ty) => {
      let k = lower_coerce(self, b, idx, idx_ty, key_ty, meta)
      let r = b.new_value(value_ty)
      b.emit(instr_map_get(r, obj, k))
      (r, value_ty)
    }
    @ir.TTable(key_ty, value_ty) => {
      let k = lower_coerce(self, b, idx, idx_ty, key_ty, meta)
      let r = b.new_value(value_ty)
      b.emit(instr_table_get(r, obj, k))
      (r, value_ty)
    }
    _ => {
      self.report(meta, "类型“" + ty_name(obj_ty) + "”不支持下标访问。")
      (lower_default_value(self, b, @ir.TRawPtr, meta), @ir.TRawPtr)
    }
  }
}

fn LowerCtx::lower_array_literal(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  arr : @sem.ArrayLiteral,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (Int, Ty) {
  if expected is Some(@ir.TBytes) {
    let len = self.int_const(b, ty_i64(), arr.elements.length().to_int64())
    let raw = self.runtime_call(b, "运行库_字节串新建", [len], @ir.TRawPtr, meta)
    let bytes = lower_coerce(self, b, raw, @ir.TRawPtr, @ir.TBytes, meta)
    for i in 0..<arr.elements.length() {
      let (v, vt) = self.lower_expr(b, env, arr.elements[i], Some(@ir.TInt(@ir.I8, @ir.Unsigned)))
      let byte_val = lower_coerce(self, b, v, vt, @ir.TInt(@ir.I8, @ir.Unsigned), meta)
      let byte_i32 = lower_coerce(self, b, byte_val, @ir.TInt(@ir.I8, @ir.Unsigned), ty_i32(), meta)
      let index = self.int_const(b, ty_i64(), i.to_int64())
      let _ = self.runtime_call(
        b, "运行库_字节串设置字节", [bytes, index, byte_i32], @ir.TUnit, meta,
      )
    }
    return (bytes, @ir.TBytes)
  }
  let mut elem_ty = @ir.TRawPtr
  match expected {
    Some(@ir.TArray(t)) => elem_ty = t
    Some(@ir.TFixedArray(t, _)) => elem_ty = t
    _ => ()
  }
  if arr.elements.length() > 0 && ty_equal(elem_ty, @ir.TRawPtr) {
    match self.infer_expr_type(env, arr.elements[0]) {
      Some(t) => elem_ty = t
      None => ()
    }
  }
  let expected_fixed = if arr.elements.length() == 0 {
    match expected {
      Some(@ir.TFixedArray(_, _)) => true
      _ => false
    }
  } else {
    false
  }
  let use_fixed = arr.is_fixed || expected_fixed
  let len = self.int_const(b, ty_i64(), arr.elements.length().to_int64())
  let rty = if use_fixed {
    @ir.TFixedArray(elem_ty, arr.elements.length())
  } else {
    @ir.TArray(elem_ty)
  }
  let result = b.new_value(rty)
  if use_fixed {
    b.emit(instr_fixed_array_new(result, len))
  } else {
    b.emit(instr_array_new(result, len))
  }
  for i in 0..<arr.elements.length() {
    let (v, vt) = self.lower_expr(b, env, arr.elements[i], Some(elem_ty))
    let val = lower_coerce(self, b, v, vt, elem_ty, meta)
    let idx = self.int_const(b, ty_i64(), i.to_int64())
    if use_fixed {
      b.emit(instr_fixed_array_set(result, idx, val))
    } else {
      b.emit(instr_array_set(result, idx, val))
    }
  }
  (result, rty)
}

fn LowerCtx::lower_map_literal(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  map : @sem.MapLiteral,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (Int, Ty) {
  let mut key_ty = @ir.TRawPtr
  let mut value_ty = @ir.TRawPtr
  match expected {
    Some(@ir.TMap(k, v)) => {
      key_ty = k
      value_ty = v
    }
    _ => ()
  }
  if map.entries.length() > 0 && ty_equal(key_ty, @ir.TRawPtr) {
    match self.infer_expr_type(env, map.entries[0].key) {
      Some(t) => key_ty = t
      None => ()
    }
    match self.infer_expr_type(env, map.entries[0].value) {
      Some(t) => value_ty = t
      None => ()
    }
  }
  let cap = self.int_const(b, ty_i64(), map.entries.length().to_int64())
  let rty = @ir.TMap(key_ty, value_ty)
  let result = b.new_value(rty)
  b.emit(instr_map_new(result, cap))
  for entry in map.entries {
    let (k, kt) = self.lower_expr(b, env, entry.key, Some(key_ty))
    let kv = lower_coerce(self, b, k, kt, key_ty, meta)
    let (v, vt) = self.lower_expr(b, env, entry.value, Some(value_ty))
    let vv = lower_coerce(self, b, v, vt, value_ty, meta)
    b.emit(instr_map_set(result, kv, vv))
  }
  (result, rty)
}

fn LowerCtx::lower_struct_literal(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  lit : @sem.StructLiteral,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (Int, Ty) {
  let mut type_name = match lit.type_name {
    Some(n) => n
    None => ""
  }
  let mut type_id = -1
  if type_name.length() > 0 {
    match self.struct_ids.get(type_name) {
      Some(id) => type_id = id
      None => ()
    }
  } else {
    match expected {
      Some(@ir.TStruct(id)) => {
        type_id = id
        type_name = self.struct_name_of(id)
      }
      _ => ()
    }
  }
  if type_id < 0 {
    match expected {
      Some(@ir.TStruct(id)) => {
        type_id = id
        type_name = self.struct_name_of(id)
      }
      _ => ()
    }
  }
  if type_id < 0 {
    self.report(meta, "无法确定结构体字面量类型。")
    return (lower_default_value(self, b, @ir.TRawPtr, meta), @ir.TRawPtr)
  }
  let fields = match self.struct_fields.get(type_name) {
    Some(f) => f
    None => []
  }
  let field_types = match self.struct_field_types.get(type_name) {
    Some(t) => t
    None => []
  }
  let spread_val = match lit.spread {
    Some(e) => {
      let (v, _) = self.lower_expr(b, env, e, Some(@ir.TStruct(type_id)))
      Some(v)
    }
    None => None
  }
  let vals : Array[Int] = []
  for i in 0..<fields.length() {
    let mut found = -1
    for j in 0..<lit.fields.length() {
      if lit.fields[j].name == fields[i] {
        found = j
      }
    }
    let fty = if i < field_types.length() { field_types[i] } else { @ir.TRawPtr }
    let val = if found >= 0 {
      let (v, vt) = self.lower_expr(b, env, lit.fields[found].value, Some(fty))
      lower_coerce(self, b, v, vt, fty, meta)
    } else {
      match spread_val {
        Some(sv) => {
          let r = b.new_value(fty)
          b.emit(instr_struct_get(r, sv, i))
          r
        }
        None => lower_default_value(self, b, fty, meta)
      }
    }
    vals.push(val)
  }
  let rty = @ir.TStruct(type_id)
  let result = b.new_value(rty)
  b.emit(instr_struct_new(result, type_id, vals))
  (result, rty)
}

fn LowerCtx::lower_enum_literal(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  lit : @sem.EnumLiteralExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (Int, Ty) {
  let mut owner = self.enum_case_owner(lit.constructor)
  if owner < 0 {
    match lit.type_name {
      Some(name) => match self.enum_ids.get(name) {
        Some(id) => owner = id
        None => ()
      }
      None => match expected {
        Some(@ir.TEnum(id)) => owner = id
        _ => ()
      }
    }
  }
  let tag = self.enum_case_tag(lit.constructor)
  if owner < 0 || tag < 0 {
    self.report(meta, "无法解析枚举构造子“" + lit.constructor + "”。")
    return (lower_default_value(self, b, @ir.TRawPtr, meta), @ir.TRawPtr)
  }
  let field_names = self.enum_case_fields(lit.constructor)
  let vals : Array[Int] = []
  for i in 0..<lit.fields.length() {
    let mut value_expr = lit.fields[i].value
    if field_names.length() == lit.fields.length() {
      for j in 0..<lit.fields.length() {
        if lit.fields[j].name == field_names[i] {
          value_expr = lit.fields[j].value
        }
      }
    }
    let (v, _) = self.lower_expr(b, env, value_expr, None)
    vals.push(v)
  }
  let rty = @ir.TEnum(owner)
  let result = b.new_value(rty)
  b.emit(instr_enum_new(result, owner, tag, vals))
  (result, rty)
}

struct PatternBind {
  name : String
  value : Int
  ty : Ty
}

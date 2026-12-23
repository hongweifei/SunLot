///|
/// 降级构造调用：泛型参数推导、导入类型/枚举/元组构造与内建容器构造。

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
) -> (@ir.ValueId, Ty) {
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
  let vals : Array[@ir.ValueId] = []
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
) -> (@ir.ValueId, Ty) {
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
  let vals : Array[@ir.ValueId] = []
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
) -> (@ir.ValueId, Ty)? {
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
  let vals : Array[@ir.ValueId] = []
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
) -> (@ir.ValueId, Ty)? {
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

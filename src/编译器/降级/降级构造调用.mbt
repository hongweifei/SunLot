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

fn variant_matches_member(variant_name : String, member : String) -> Bool {
  variant_name == member ||
  @sem.map_constructor_name(variant_name) == member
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
        @sem.TopItemKind::Enum(decl) | @sem.TopItemKind::ErrorType(decl) => {
          for i in 0..<decl.variants.length() {
            if variant_matches_member(decl.variants[i].name, variant_name) {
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
/// 按字段名与位置将构造子实参排列到载荷顺序。
fn LowerCtx::ordered_constructor_args(
  self : LowerCtx,
  args : Array[@sem.Expr],
  labels : Array[String?],
  fields : Array[String],
  count : Int,
  meta : @sem.NodeMeta,
) -> Array[@sem.Expr?] {
  let ordered : Array[@sem.Expr?] = []
  let used : Array[Bool] = []
  for _ in 0..<count {
    ordered.push(None)
    used.push(false)
  }
  for i in 0..<args.length() {
    let label : String? = if i < labels.length() { labels[i] } else { None }
    let mut target = -1
    match label {
      Some(name) => for k in 0..<fields.length() {
        if fields[k] == name {
          target = k
        }
      }
      None => for k in 0..<count {
        if target < 0 && !used[k] {
          target = k
        }
      }
    }
    if target < 0 || target >= count || used[target] {
      let arg_meta = if i < args.length() { args[i].meta } else { meta }
      let label_text = match label {
        Some(name) => "标签“" + name + "”"
        None => "位置实参"
      }
      self.report(arg_meta, "构造子" + label_text + "无法对应到载荷字段。")
    } else {
      used[target] = true
      ordered[target] = Some(args[i])
    }
  }
  for j in 0..<count {
    if ordered[j] is None {
      self.report(meta, "构造子缺少第 " + (j + 1).to_string() + " 个载荷实参。")
    }
  }
  ordered
}

///|
/// 在指定导入包的指定枚举类型中查找变体，返回枚举键、声明与变体下标。
/// 先查直键（`包::类型`），直键为再导出项时按类型名后缀回退到定义包的枚举声明。
fn LowerCtx::find_imported_enum_variant_of_type(
  self : LowerCtx,
  package_path : String,
  type_name : String,
  variant_name : String,
) -> (String, @sem.EnumDecl, Int)? {
  let direct = package_path + "::" + type_name
  let suffix = "::" + type_name
  let keys : Array[String] = [direct]
  for key in self.imported_types.keys() {
    if key != direct && @pub.text_ends_with(key, suffix) {
      keys.push(key)
    }
  }
  for key in keys {
    match self.imported_types.get(key) {
      Some(item) => match item.kind {
        @sem.TopItemKind::Enum(decl) | @sem.TopItemKind::ErrorType(decl) => {
          for i in 0..<decl.variants.length() {
            if variant_matches_member(decl.variants[i].name, variant_name) {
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
/// 构造导入枚举或错误类型的变体值。
fn LowerCtx::lower_imported_variant_construct(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  base : String,
  decl : @sem.EnumDecl,
  variant_index : Int,
  args : Array[@sem.Expr],
  labels : Array[String?],
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty) {
  let type_args = self.semantic_enum_args_at(meta)
  if type_args.length() == 0 && decl.type_params.length() > 0 {
    self.report(
      meta,
      "无法确定导入泛型" + (if decl.is_error { "错误类型" } else { "枚举" }) +
      "“" + base + "”的具体类型实参。",
    )
    let ty = match expected { Some(t) => t; None => @ir.TRawPtr }
    return (lower_default_value(self, b, ty, meta), ty)
  }
  let layout_id = self.ensure_imported_layout(base, type_args)
  let variant = decl.variants[variant_index]
  let payload_types = self.enum_payload_types_for(layout_id, variant.name)
  let fields = self.variant_fields_for(layout_id, variant.name)
  let ordered = self.ordered_constructor_args(
    args, labels, fields, payload_types.length(), meta,
  )
  let vals : Array[@ir.ValueId] = []
  for j in 0..<payload_types.length() {
    let pty = payload_types[j]
    let value = match ordered[j] {
      Some(arg_expr) => {
        let (v, vt) = self.lower_expr(b, env, arg_expr, Some(pty))
        lower_coerce(self, b, v, vt, pty, meta)
      }
      None => lower_default_value(self, b, pty, meta)
    }
    vals.push(value)
  }
  if decl.is_error {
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
    let message = b.new_value(@ir.TText)
    let msg_index = self.module.add_constant(@ir.CText(variant.name))
    b.emit(instr_const_text(message, msg_index))
    let type_id = @ir.TypeId::from_int(
      self.error_variant_code(layout_id, variant_index),
    )
    let code_text = b.new_value(@ir.TText)
    b.emit(instr_const_text(code_text, msg_index))
    let rty = match self.checked_type_of(meta) {
      Some(@ir.TError(Some(id))) if id == layout_id => @ir.TError(Some(id))
      _ => @ir.TError(Some(layout_id))
    }
    let r = b.new_value(rty)
    b.emit(instr_error_new(r, type_id, code_text, message, payload))
    return (r, rty)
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
/// 从期望布局类型解析同名类型的基础名与类型实参。
fn LowerCtx::expected_type_base_and_args(
  self : LowerCtx,
  type_name : String,
  expected : Ty?,
) -> (String, Array[Ty])? {
  match expected {
    Some(@ir.TStruct(id)) => {
      match self.specialized_type_base.get(id) {
        Some(base) => if base == type_name ||
          last_type_name_segment(base) == type_name {
          let args = match self.specialized_type_args.get(id) {
            Some(found) => found
            None => []
          }
          return Some((base, args))
        } else {
          ()
        }
        None => ()
      }
      let layout_name = self.struct_name_of(id)
      if layout_name == type_name ||
        last_type_name_segment(layout_name) == type_name {
        Some((layout_name, []))
      } else {
        None
      }
    }
    _ => None
  }
}

///|
/// 在同包或导入泛型源码中查找类型关联构造方法并按其类型参数单态化。
fn LowerCtx::lower_generic_type_constructor_call(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  type_name : String,
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty)? {
  let (base, concrete_args) = match self.expected_type_base_and_args(
    type_name, expected,
  ) {
    Some(found) => found
    None => return None
  }
  let candidates : Array[String] = []
  candidates.push(base + "::" + type_name)
  if !@pub.text_ends_with(base, "::" + type_name) &&
    self.current_package_path.length() > 0 {
    candidates.push(
      self.current_package_path + "::" + base + "::" + type_name,
    )
  }
  let suffix = "::" + type_name + "::" + type_name
  let mut found_key = ""
  let mut required_params = 0
  for candidate in candidates {
    if found_key.length() > 0 {
      continue
    }
    match self.generic_sources.get(candidate) {
      Some(item) => match item.kind {
        @sem.TopItemKind::Impl(impl_decl) => {
          let mut found = false
          let mut params = impl_decl.type_params.length()
          for method in impl_decl.methods {
            if method.name == type_name {
              found = true
              if params == 0 {
                params = method.type_params.length()
              }
            }
          }
          if found && params > 0 {
            found_key = candidate
            required_params = params
          }
        }
        _ => ()
      }
      None => ()
    }
  }
  if found_key.length() == 0 {
    for key in self.generic_sources.keys() {
      if found_key.length() > 0 ||
        !@pub.text_ends_with(key, suffix) {
        continue
      }
      match self.generic_sources.get(key) {
        Some(item) => match item.kind {
          @sem.TopItemKind::Impl(impl_decl) => {
            let mut found = false
            let mut params = impl_decl.type_params.length()
            for method in impl_decl.methods {
              if method.name == type_name {
                found = true
                if params == 0 {
                  params = method.type_params.length()
                }
              }
            }
            if found && params > 0 {
              found_key = key
              required_params = params
            }
          }
          _ => ()
        }
        None => ()
      }
    }
  }
  if found_key.length() == 0 {
    return None
  }
  let type_args : Array[Ty] = []
  for i in 0..<required_params {
    if i < concrete_args.length() {
      type_args.push(concrete_args[i])
    } else {
      type_args.push(@ir.TRawPtr)
    }
  }
  match self.specialize_generic_method(
    found_key, type_name, type_args, @ir.TRawPtr, meta,
  ) {
    Some(sig) => {
      let (vals, tys) = self.lower_call_sig_arguments(
        b, env, sig, call.args, call.arg_labels, call.arg_optionals,
        None, meta,
      )
      Some(self.call_named(b, sig.name, vals, tys, meta, expected))
    }
    None => None
  }
}

///|
/// 取映射构造实参中的键值二元组表达式（首个位置实参为表字面量）。
fn LowerCtx::map_constructor_entries(
  self : LowerCtx,
  meta : @sem.NodeMeta,
  call : @sem.CallExpr,
) -> Array[@sem.Expr] {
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
  entries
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
    // 源码 `Map` 结构体：按 `Map::Map(视图)` 构造，与映射字面量同一表示。
    match self.source_map_target_ty(meta, expected) {
      Some(found) => {
        let (key_ty, value_ty) = match self.source_map_struct_args(found) {
          Some(pair) => pair
          None => (@ir.TRawPtr, @ir.TRawPtr)
        }
        let entries = self.map_constructor_entries(meta, call)
        let pairs : Array[(@ir.ValueId, @ir.ValueId)] = []
        for item in entries {
          match item.kind {
            @sem.ExprKind::Tuple(items) if items.length() == 2 => {
              let (k, kt) = self.lower_expr(b, env, items[0], Some(key_ty))
              let key_val = lower_coerce(self, b, k, kt, key_ty, meta)
              let (v, vt) = self.lower_expr(b, env, items[1], Some(value_ty))
              let val_val = lower_coerce(self, b, v, vt, value_ty, meta)
              pairs.push((key_val, val_val))
            }
            _ => {
              self.report(meta, "映射构造条目必须为键值二元组。")
            }
          }
        }
        let result = self.lower_source_map_from_pairs(
          b, env, pairs, key_ty, value_ty, found, meta,
        )
        return Some((result, found))
      }
      None => ()
    }
    let (key_ty, value_ty) = match result_ty {
      @ir.TMap(k, v) => (k, v)
      _ => match expected {
        Some(@ir.TMap(k, v)) => (k, v)
        _ => (@ir.TRawPtr, @ir.TRawPtr)
      }
    }
    let map_ty = @ir.TMap(key_ty, value_ty)
    let entries = self.map_constructor_entries(meta, call)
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
          self.lower_map_set_value(b, result, key_ty, value_ty, key_val, val_val, meta)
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

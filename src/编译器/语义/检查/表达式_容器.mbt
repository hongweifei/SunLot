// SunLot 语义层 · 职责：下标、切片、表、映射、记录、枚举与元组表达式检查。

///|
/// 实例化实现方法的类型参数并把接收者参数与已确定的接收者类型统一。
fn Checker::instantiate_impl_method_call(
  self : Checker,
  impl_info : ImplMethodInfo,
  receiver_ty : Type,
) -> (FuncType, Array[Type]) {
  let mut func_type = impl_info.func_type
  let call_type_arguments = impl_info.trait_arguments.copy()
  let parameters = call_type_arguments
  if impl_info.type_params.length() > 0 {
    let type_args = self.fresh_type_args(impl_info.type_params.length())
    let mapping = build_type_mapping(impl_info.type_params, type_args)
    let mapped_params : Array[Type] = []
    for param_ty in func_type.params {
      mapped_params.push(self.instantiate_generic_type(param_ty, mapping))
    }
    func_type = FuncType::{
      params: mapped_params,
      ret: self.instantiate_generic_type(func_type.ret, mapping),
      errors: instantiate_type_array(self, func_type.errors, mapping),
    }
    for ty in type_args {
      parameters.push(self.subst.apply(ty))
    }
  }
  if func_type.params.length() > 0 {
    let _ = self.subst.unify(func_type.params[0], receiver_ty)
  }
  for i in 0..<parameters.length() {
    parameters[i] = self.subst.apply(parameters[i])
  }
  (func_type, parameters)
}

///|
/// 记录自定义下标别名方法调用解析结果。
fn Checker::record_subscript_resolution(
  self : Checker,
  impl_info : ImplMethodInfo,
  method_name : String,
  type_arguments : Array[Type],
) -> Unit {
  self.record_call_resolution({
    callee_symbol_key: impl_info.symbol_key,
    callee_display_name: method_name,
    is_builtin: false,
    type_arguments,
    trait_dispatch: impl_info.trait_id is Some(_),
    trait_id: impl_info.trait_id,
    trait_method_name: Some(method_name),
    impl_target: Some(impl_info.symbol_key),
  })
}

///|
/// 按接收者类型上的 `_[_]` 别名方法检查自定义下标取值。
fn Checker::check_custom_index_get(
  self : Checker,
  object_info : ExprInfo,
  object_ty : Type,
  index_expr : @ast.Expr,
) -> ExprInfo? raise SemanticError {
  let key = type_identity_key(object_ty) + "::_[_]"
  let impl_info = match self.impl_methods.get(key) {
    Some(found) => found
    None => return None
  }
  if impl_info.func_type.params.length() < 2 {
    return None
  }
  let (func_type, type_arguments) = self.instantiate_impl_method_call(
    impl_info, object_ty,
  )
  let index_expected = self.subst.apply(func_type.params[1])
  let index_info = self.check_expr(index_expr, Some(index_expected))
  let effects = merge_effects(object_info.effects, index_info.effects)
  self.record_subscript_resolution(impl_info, "_[_]", type_arguments)
  Some({ ty: self.subst.apply(func_type.ret), effects })
}

///|
/// 按接收者类型上的 `_[_]=_` 别名方法检查自定义下标改写目标。
fn Checker::check_custom_index_set(
  self : Checker,
  object_info : ExprInfo,
  object_ty : Type,
  index_expr : @ast.Expr,
) -> (Type, Array[ErrorEffect])? raise SemanticError {
  let key = type_identity_key(object_ty) + "::_[_]=_"
  let impl_info = match self.impl_methods.get(key) {
    Some(found) => found
    None => return None
  }
  if impl_info.func_type.params.length() < 3 {
    return None
  }
  let (func_type, type_arguments) = self.instantiate_impl_method_call(
    impl_info, object_ty,
  )
  let index_expected = self.subst.apply(func_type.params[1])
  let index_info = self.check_expr(index_expr, Some(index_expected))
  let effects = merge_effects(object_info.effects, index_info.effects)
  self.record_subscript_resolution(impl_info, "_[_]=_", type_arguments)
  Some((self.subst.apply(func_type.params[2]), effects))
}

///|
/// 检查下标表达式。
fn Checker::check_index(
  self : Checker,
  index : @ast.IndexExpr,
  meta : @ast.NodeMeta,
) -> ExprInfo raise SemanticError {
  let object_info = self.check_expr(index.object, None)
  let object_ty = self.strip_refined(object_info.ty)
  match object_ty {
    Struct(id) | StructInst(id, _) => {
      let info = match self.structs.get(id.key()) {
        Some(found) => found
        None => abort("内部错误：记录类型信息缺失")
      }
      let fields = match object_ty {
        StructInst(_, args) => self.instantiate_struct_fields(info, args)
        _ => info.fields
      }
      // `_[_]` 别名优先于元组结构体的位置字段：声明了别名的类型按下标方法取值。
      match self.check_custom_index_get(object_info, object_ty, index.index) {
        Some(result) => return result
        None => ()
      }
      let mut field_index : Int? = None
      match index.index.kind {
        @ast.ExprKind::Literal(@ast.Literal::Int(found)) => field_index = Some(found)
        _ => ()
      }
      match field_index {
        Some(found) => {
          let field_name = found.to_string()
          for field in fields {
            if field.name == field_name {
              return { ty: self.subst.apply(field.ty), effects: object_info.effects }
            }
          }
        }
        None => ()
      }
      match field_index {
        Some(found) => raise SemanticError(
          meta_diagnostic(
            meta, SE_MEMBER_ERROR,
            "元组结构体“" + id.display_name + "”没有字段“" + found.to_string() + "”",
          ),
        )
        None => raise SemanticError(
          meta_diagnostic(
            meta, SE_TYPE_MISMATCH,
            "元组结构体“" + id.display_name + "”只支持常量数字字段下标",
          ),
        )
      }
    }
    _ => ()
  }
  // 接口摘要里的抽象（私有记录）类型以枚举形态出现，同样支持 `_[_]` 别名。
  match object_ty {
    Enum(_) | EnumInst(_, _) =>
      match self.check_custom_index_get(object_info, object_ty, index.index) {
        Some(result) => return result
        None => ()
      }
    _ => ()
  }
  match object_ty {
    Tuple(elements) => match index.index.kind {
      @ast.ExprKind::Literal(@ast.Literal::Int(field_index)) => {
        if field_index >= 0 && field_index < elements.length() {
          return {
            ty: self.subst.apply(elements[field_index]),
            effects: object_info.effects,
          }
        }
        raise SemanticError(
          meta_diagnostic(
            index.index.meta, SE_TYPE_MISMATCH,
            "元组下标“" + field_index.to_string() + "”超出长度 " +
            elements.length().to_string(),
          ),
        )
      }
      _ => raise SemanticError(
        meta_diagnostic(
          index.index.meta, SE_TYPE_MISMATCH,
          "类型“" + type_text(object_ty) + "”没有方法“op_get”，不能用非常量下标访问",
        ),
      )
    }
    _ => ()
  }
  if object_ty is Any {
    let index_info = self.check_expr(index.index, None)
    return {
      ty: Any,
      effects: merge_effects(object_info.effects, index_info.effects),
    }
  }
  let expected_index : Type = match object_ty {
    Array(_) | FixedArray(_) | ArrayView(_) | ArrayViewMut(_) | Text | Bytes |
    BytesView | StringView => signed_int(Bits32)
    Map(key, _) => self.subst.apply(key)
    _ => raise SemanticError(
      meta_diagnostic(
        meta, SE_TYPE_MISMATCH,
        "类型“" + type_text(object_ty) + "”不支持下标访问",
      ),
    )
  }
  let index_info = self.check_expr(index.index, Some(expected_index))
  let effects = merge_effects(object_info.effects, index_info.effects)
  match object_ty {
    Array(elem) | FixedArray(elem) | ArrayView(elem) | ArrayViewMut(elem) => {
      ty: self.subst.apply(elem),
      effects: effects,
    }
    Map(_, value) => { ty: self.subst.apply(value), effects: effects }
    Text | StringView => { ty: unsigned_int(Bits16), effects: effects }
    Bytes | BytesView => { ty: Byte, effects: effects }
    _ => raise SemanticError(
      meta_diagnostic(
        meta, SE_TYPE_MISMATCH,
        "类型“" + type_text(object_ty) + "”不支持下标访问",
      ),
    )
  }
}

///|
/// 检查数组或字节数组切片表达式：对象须为表、定长表、文本或字节串。
fn Checker::check_slice(
  self : Checker,
  slice : @ast.SliceExpr,
  meta : @ast.NodeMeta,
) -> ExprInfo raise SemanticError {
  let object_info = self.check_expr(slice.object, None)
  let object_ty = self.strip_refined(object_info.ty)
  let result_ty : Type = match object_ty {
    Array(elem) | FixedArray(elem) | ArrayView(elem) =>
      ArrayView(self.subst.apply(elem))
    ArrayViewMut(elem) => ArrayView(self.subst.apply(elem))
    Text | StringView => StringView
    Bytes | BytesView => BytesView
    _ =>
      raise SemanticError(
        meta_diagnostic(
          meta, SE_TYPE_MISMATCH,
          "类型“" + type_text(object_ty) + "”不支持切片",
        ),
      )
  }
  let mut effects = object_info.effects
  let index_ty = signed_int(Bits32)
  match slice.start_index {
    Some(start) => {
      let start_info = self.check_expr(start, Some(index_ty))
      effects = merge_effects(effects, start_info.effects)
    }
    None => ()
  }
  match slice.end_index {
    Some(end) => {
      let end_info = self.check_expr(end, Some(index_ty))
      effects = merge_effects(effects, end_info.effects)
    }
    None => ()
  }
  { ty: result_ty, effects: effects }
}

///|
/// 检查数组字面量；元素类型由期望类型或首个元素推断。
fn Checker::check_array_literal(
  self : Checker,
  array_lit : @ast.ArrayLiteral,
  expected : Type?,
  meta : @ast.NodeMeta,
) -> ExprInfo raise SemanticError {
  let json_array = match expected {
    Some(exp) => is_json_enum(self.strip_refined(exp))
    None => false
  }
  let expected_elem : Type? = match expected {
    None => None
    Some(exp) => match self.strip_refined(exp) {
      found if is_json_enum(found) => None
      Array(elem) => Some(elem)
      FixedArray(elem) => Some(elem)
      ArrayView(elem) | ArrayViewMut(elem) => Some(elem)
      Bytes => Some(Byte)
      TypeVar(_) => {
        let elem = self.fresh_var()
        let container = if array_lit.is_fixed {
          Type::FixedArray(elem)
        } else {
          Type::Array(elem)
        }
        let _ = self.subst.unify(exp, container)
        Some(elem)
      }
      _ => None
    }
  }
  let mut effects : Array[ErrorEffect] = []
  if expected_elem is None && !json_array && !array_lit.is_fixed &&
    meta.lang == @ast.SourceLang::SunLot {
    for element in array_lit.elements {
      let info = self.check_expr(element, Some(Type::Any))
      effects = merge_effects(effects, info.effects)
    }
    return { ty: Type::Array(Type::Any), effects: effects }
  }
  let elem_ty = match expected_elem {
    None if json_array => self.fresh_var()
    Some(expected_type) if json_array => {
      // JSON 数组元素按自身类型检查，降级时经 ToJson 转换。
      for element in array_lit.elements {
        let info = self.check_expr(element, None)
        effects = merge_effects(effects, info.effects)
      }
      self.subst.apply(expected_type)
    }
    Some(expected_type) => {
      for element in array_lit.elements {
        let info = self.check_expr(element, Some(expected_type))
        effects = merge_effects(effects, info.effects)
      }
      self.subst.apply(expected_type)
    }
    None => if array_lit.elements.length() == 0 {
      self.fresh_var()
    } else {
      let first = self.check_expr(array_lit.elements[0], None)
      effects = merge_effects(effects, first.effects)
      let inferred = self.subst.apply(first.ty)
      for i in 1..<array_lit.elements.length() {
        let info = self.check_expr(array_lit.elements[i], Some(inferred))
        effects = merge_effects(effects, info.effects)
      }
      self.subst.apply(inferred)
    }
  }
  let expected_is_bytes = match expected {
    Some(exp) => self.subst.apply(exp) is Bytes
    None => false
  }
  let expected_fixed = match expected {
    Some(exp) => self.subst.apply(exp) is FixedArray(_)
    None => false
  }
  let mut json_target : Type? = None
  match expected {
    Some(exp) => {
      let base = self.strip_refined(exp)
      if is_json_enum(base) {
        json_target = Some(base)
      }
    }
    None => ()
  }
  let result_ty = match json_target {
    Some(found) => found
    None => if expected_is_bytes {
      Type::Bytes
    } else if array_lit.is_fixed || expected_fixed {
      Type::FixedArray(elem_ty)
    } else {
      Type::Array(elem_ty)
    }
  }
  { ty: result_ty, effects: effects }
}

///|
/// 判断表达式是否可作为映射键常量。
fn expr_is_constant_key(expr : @ast.Expr) -> Bool {
  match expr.kind {
    @ast.ExprKind::Literal(_) => true
    @ast.ExprKind::Unary(unary) => match unary.op {
      @ast.UnaryOp::Neg | @ast.UnaryOp::Pos => expr_is_constant_key(unary.operand)
      _ => false
    }
    _ => false
  }
}

///|
/// 检查映射字面量；键必须为常量表达式。期望 core/json 的 Json 时
/// 构造 JSON 对象，键为文本、值为 Json。
fn Checker::check_map_literal(
  self : Checker,
  map_lit : @ast.MapLiteral,
  expected : Type?,
  meta : @ast.NodeMeta,
) -> ExprInfo raise SemanticError {
  let expected_kv : (Type, Type, Type)? = match expected {
    None => None
    Some(exp) => match self.strip_refined(exp) {
      found if is_json_enum(found) => Some((found, Type::Text, found))
      Map(key, value) => Some((Map(key, value), key, value))
      TypeVar(_) => {
        let key = self.fresh_var()
        let value = self.fresh_var()
        let _ = self.subst.unify(exp, Map(key, value))
        Some((
          Map(self.subst.apply(key), self.subst.apply(value)),
          self.subst.apply(key),
          self.subst.apply(value),
        ))
      }
      _ => None
    }
  }
  if map_lit.entries.length() == 0 {
    match expected_kv {
      Some((container, _, _)) => { ty: self.subst.apply(container), effects: [] }
      None => raise SemanticError(
        meta_diagnostic(
          meta, SE_TYPE_MISMATCH,
          "无法推断空映射的类型，请显式标注类型",
        ),
      )
    }
  } else {
    let mut effects : Array[ErrorEffect] = []
    let result = match expected_kv {
      Some((container, key, value)) => {
        let json_object = is_json_enum(self.subst.apply(container))
        for entry in map_lit.entries {
          if !expr_is_constant_key(entry.key) {
            raise SemanticError(
              meta_diagnostic(
                entry.key.meta, SE_TYPE_MISMATCH,
                "映射字面量的键必须为常量表达式",
              ),
            )
          }
          let key_info = self.check_expr(entry.key, Some(key))
          let value_info = if json_object {
            self.check_expr(entry.value, None)
          } else {
            self.check_expr(entry.value, Some(value))
          }
          effects = merge_effects(
            merge_effects(effects, key_info.effects), value_info.effects,
          )
        }
        self.subst.apply(container)
      }
      None => {
        let first_entry = map_lit.entries[0]
        if !expr_is_constant_key(first_entry.key) {
          raise SemanticError(
            meta_diagnostic(
              first_entry.key.meta, SE_TYPE_MISMATCH,
              "映射字面量的键必须为常量表达式",
            ),
          )
        }
        let first_key = self.check_expr(first_entry.key, None)
        let first_value = self.check_expr(first_entry.value, None)
        effects = merge_effects(
          merge_effects(effects, first_key.effects), first_value.effects,
        )
        let inferred_key = self.subst.apply(first_key.ty)
        let inferred_value = self.subst.apply(first_value.ty)
        for i in 1..<map_lit.entries.length() {
          let entry = map_lit.entries[i]
          if !expr_is_constant_key(entry.key) {
            raise SemanticError(
              meta_diagnostic(
                entry.key.meta, SE_TYPE_MISMATCH,
                "映射字面量的键必须为常量表达式",
              ),
            )
          }
          let key_info = self.check_expr(entry.key, Some(inferred_key))
          let value_info = self.check_expr(entry.value, Some(inferred_value))
          effects = merge_effects(
            merge_effects(effects, key_info.effects), value_info.effects,
          )
        }
        Map(self.subst.apply(inferred_key), self.subst.apply(inferred_value))
      }
    }
    { ty: result, effects: effects }
  }
}

///|
/// 检查元组字面量。
fn Checker::check_tuple_expr(
  self : Checker,
  items : Array[@ast.Expr],
  expected : Type?,
  meta : @ast.NodeMeta,
) -> ExprInfo raise SemanticError {
  if items.length() == 0 {
    return { ty: Unit, effects: [] }
  }
  let expected_types : Array[Type]? = match expected {
    None => None
    Some(exp) => match self.subst.apply(exp) {
      Tuple(types) => if types.length() == items.length() {
        Some(types)
      } else {
        None
      }
      TypeVar(_) => {
        let fresh_types : Array[Type] = []
        for _ in items {
          fresh_types.push(self.fresh_var())
        }
        let _ = self.subst.unify(exp, Tuple(fresh_types))
        Some(fresh_types)
      }
      _ => None
    }
  }
  let mut accumulated : Array[ErrorEffect] = []
  let result_types : Array[Type] = []
  match expected_types {
    Some(types) => for i in 0..<items.length() {
      let info = self.check_expr(items[i], Some(types[i]))
      accumulated = merge_effects(accumulated, info.effects)
      result_types.push(self.subst.apply(types[i]))
    }
    None => for item in items {
      let info = self.check_expr(item, None)
      accumulated = merge_effects(accumulated, info.effects)
      result_types.push(self.subst.apply(info.ty))
    }
  }
  { ty: Tuple(result_types), effects: accumulated }
}

///|
/// 判断记录类型字段集合与字面量提供字段名集合是否完整且一一对应。
fn struct_fields_match_literal(
  info : StructInfo,
  fields : Array[@ast.FieldInit],
) -> Bool {
  if info.fields.length() != fields.length() {
    return false
  }
  for field in info.fields {
    let mut found = false
    for provided in fields {
      if provided.name == field.name {
        found = true
      }
    }
    if !found {
      return false
    }
  }
  for provided in fields {
    let mut found = false
    for field in info.fields {
      if field.name == provided.name {
        found = true
      }
    }
    if !found {
      return false
    }
  }
  true
}

///|
/// 在可见记录类型中按完整字段集合查找唯一候选。
fn Checker::infer_struct_by_fields(
  self : Checker,
  fields : Array[@ast.FieldInit],
  meta : @ast.NodeMeta,
) -> StructInfo? raise SemanticError {
  let mut found : StructInfo? = None
  let mut count = 0
  for key in self.structs.keys() {
    match self.structs.get(key) {
      Some(info) => if struct_fields_match_literal(info, fields) {
        count = count + 1
        found = Some(info)
      } else {
        ()
      }
      None => ()
    }
  }
  if count > 1 {
    raise SemanticError(
      meta_diagnostic(
        meta,
        SE_CONSTRUCT_ERROR,
        "无法唯一推断记录字面量类型：多个记录类型拥有相同字段集合",
      ),
    )
  }
  found
}

fn Checker::check_struct_literal(
  self : Checker,
  struct_lit : @ast.StructLiteral,
  expected : Type?,
  meta : @ast.NodeMeta,
) -> ExprInfo raise SemanticError {
  let mut pre_spread : ExprInfo? = None
  // 期望类型为内建容器时，记录字面量按源码结构体布局检查，结果类型取期望类型本身。
  let mut builtin_result : Type? = None
  let expected_concrete = match expected {
    Some(exp) => match self.subst.apply(exp) {
      Refined(_, inner) => match self.subst.apply(inner) {
        Struct(_) | StructInst(_, _) => true
        _ => false
      }
      Struct(_) | StructInst(_, _) => true
      _ => false
    }
    None => false
  }
  // 期望类型本身是内建容器（`Array`、`ArrayView` 等）时，按源码结构体布局检查，
  // 结果类型取内建类型本身；内建类型没有结构体符号，须在此单独取布局。
  let builtin_expected : (StructInfo, Type)? = if struct_lit.type_name is Some(_) ||
    expected_concrete {
    None
  } else {
    match expected {
      Some(exp) => {
        let subject = self.subst.apply(exp)
        match self.builtin_source_layout(subject) {
          Some(found) => Some((found, subject))
          None => None
        }
      }
      None => None
    }
  }
  let effective_expected : Type? = if struct_lit.type_name is None &&
    !expected_concrete {
    match struct_lit.spread {
      Some(base) => {
        let base_info = self.check_expr(base, None)
        let subject = match self.subst.apply(base_info.ty) {
          Refined(_, inner) => self.subst.apply(inner)
          other => other
        }
        match subject {
          Struct(_) | StructInst(_, _) => {
            pre_spread = Some(base_info)
            Some(subject)
          }
          _ => raise SemanticError(
            meta_diagnostic(
              meta, SE_CONSTRUCT_ERROR,
              "记录字面量缺少类型名时必须能从期望类型推断记录类型",
            ),
          )
        }
      }
      None => None
    }
  } else {
    expected
  }
  let info : StructInfo = match struct_lit.type_name {
    Some(name) => {
      let resolution = self.table.resolve_type(
        self.current_pkg, name, struct_lit.package_alias,
      )
      match resolution {
        Found(symbol) => match symbol.kind {
          StructType => {
            let id : NamedTypeId = {
              pkg: symbol.pkg,
              name: symbol.name,
              display_name: symbol.display_name,
            }
            match self.structs.get(id.key()) {
              Some(found) => found
              None => abort("内部错误：记录信息缺失")
            }
          }
          _ => raise SemanticError(
            meta_diagnostic(
              struct_lit.meta, SE_CONSTRUCT_ERROR,
              "名称“" + symbol.display_name + "”不属于记录类型",
            ),
          )
        }
        Invisible(symbol) => raise SemanticError(
          meta_diagnostic(
            struct_lit.meta, SE_MEMBER_ERROR,
            "记录“" + symbol.display_name + "”在当前包不可见",
          ),
        )
        NotAType(symbol) => raise SemanticError(
          meta_diagnostic(
            struct_lit.meta, SE_CONSTRUCT_ERROR,
            "名称“" + symbol.display_name + "”不属于记录类型",
          ),
        )
        NotFound => raise SemanticError(
          meta_diagnostic(
            struct_lit.meta, SE_UNDEFINED_NAME,
            "未定义的记录类型：“" + name + "”",
          ),
        )
      }
    }
    None => {
      match builtin_expected {
        Some((found, subject)) => {
          builtin_result = Some(subject)
          found
        }
        None => match effective_expected {
          Some(exp) => {
            let subject = match self.subst.apply(exp) {
              Refined(_, base) => self.subst.apply(base)
              other => other
            }
            match subject {
              Struct(id) => match self.structs.get(id.key()) {
                Some(found) => found
                None => abort("内部错误：记录信息缺失")
              }
              StructInst(id, _) => match self.structs.get(id.key()) {
                Some(found) => found
                None => abort("内部错误：记录信息缺失")
              }
              TypeVar(_) | GenericParam(_) | Any =>
                self.infer_struct_from_fields(struct_lit)
              _ => raise SemanticError(
                meta_diagnostic(
                  meta, SE_CONSTRUCT_ERROR,
                  "记录字面量缺少类型名时必须能从期望类型推断记录类型",
                ),
              )
            }
          }
          None => match self.infer_builtin_source_layout_by_fields(struct_lit.fields) {
            Some(found) => {
              builtin_result = builtin_type_of_source_name(
                found.id.name, self.fresh_type_args(found.type_params.length()),
              )
              found
            }
            None => match self.infer_struct_by_fields(struct_lit.fields, meta) {
            Some(found) => found
            None => raise SemanticError(
              meta_diagnostic(
                meta, SE_CONSTRUCT_ERROR,
                "记录字面量缺少类型名时必须能从期望类型推断记录类型",
              ),
            )
          }
          }
        }
      }
    }
  }
  let type_args : Array[Type] = match builtin_result {
    Some(ty) => builtin_source_type_args(ty)
    None => match self.expected_named_args(effective_expected, info.id) {
      Some(found) => found
      None => self.fresh_type_args(info.type_params.length())
    }
  }
  let fields = self.instantiate_struct_fields(info, type_args)
  // 内建容器按期望类型出结果时取内建类型本身；摘要里按抽象类型提供的核心类型
  // （`Iter`、`StringBuilder`、`Hasher`）同样按抽象类型出结果，其余按结构体类型。
  let result_ty = match builtin_result {
    Some(ty) => ty
    None => match abstract_core_type_of_source_name(info.id.name, type_args) {
      Some(ty) => ty
      None => make_struct_type(info.id, type_args)
    }
  }
  if info.id.pkg != self.current_pkg {
    match info.visibility {
      @ast.Visibility::PublicAll => ()
      _ => raise SemanticError(
        meta_diagnostic(
          meta, SE_CONSTRUCT_ERROR,
          "记录“" + info.id.display_name +
          "”在当前包不可直接构造（需要完全公开可见性）",
        ),
      )
    }
  }
  let mut effects : Array[ErrorEffect] = []
  match struct_lit.spread {
    Some(base) => match pre_spread {
      Some(base_info) => {
        let _ = self.subst.unify(base_info.ty, result_ty)
        effects = merge_effects(effects, base_info.effects)
      }
      None => {
        let base_info = self.check_expr(base, Some(result_ty))
        effects = merge_effects(effects, base_info.effects)
      }
    }
    None => ()
  }
  let provided : Map[String, Bool] = Map([])
  for field_init in struct_lit.fields {
    match provided.get(field_init.name) {
      Some(_) => raise SemanticError(
        meta_diagnostic(
          field_init.meta, SE_DUPLICATE_DEFINITION,
          "记录字面量中字段“" + field_init.name + "”重复初始化",
        ),
      )
      None => ()
    }
    match find_field_info(fields, field_init.name) {
      None => raise SemanticError(
        meta_diagnostic(
          field_init.meta, SE_CONSTRUCT_ERROR,
          "记录“" + info.id.display_name + "”没有字段“" + field_init.name + "”",
        ),
      )
      Some(field) => {
        self.check_field_access_visibility(info, field, field_init.meta)
        let value_info = self.check_expr(
          field_init.value, Some(self.subst.apply(field.ty)),
        )
        effects = merge_effects(effects, value_info.effects)
      }
    }
    provided[field_init.name] = true
  }
  match struct_lit.spread {
    Some(_) => ()
    None => for field in fields {
      match provided.get(field.name) {
        Some(_) => ()
        None => raise SemanticError(
          meta_diagnostic(
            meta, SE_CONSTRUCT_ERROR,
            "记录“" + info.id.display_name + "”的字段“" + field.name +
            "”缺少初始化",
          ),
        )
      }
    }
  }
  let final_type_args : Array[Type] = []
  for type_arg in type_args {
    final_type_args.push(self.subst.apply(type_arg))
  }
  let field_mappings : Array[PayloadFieldMapping] = []
  for i in 0..<fields.length() {
    field_mappings.push({
      field_name: fields[i].name,
      payload_index: i,
      ty: self.subst.apply(fields[i].ty),
      binding_name: None,
    })
  }
  self.record_struct_construct_resolution({
    struct_type_id: info.id,
    type_arguments: final_type_args,
    fields: field_mappings,
  })
  { ty: self.subst.apply(result_ty), effects: effects }
}

///|
/// 按记录字面量提供的字段集合查找当前包中唯一匹配的记录类型。
fn Checker::infer_struct_from_fields(
  self : Checker,
  struct_lit : @ast.StructLiteral,
) -> StructInfo raise SemanticError {
  let provided_names : Array[String] = []
  for field_init in struct_lit.fields {
    provided_names.push(field_init.name)
  }
  let matches : Array[StructInfo] = []
  for _, info in self.structs {
    let visible = info.id.pkg == self.current_pkg ||
      info.visibility == @ast.Visibility::PublicAll
    if !visible {
      continue
    }
    let fields = self.instantiate_struct_fields(
      info, self.fresh_type_args(info.type_params.length()),
    )
    if struct_lit.spread is None && fields.length() != provided_names.length() {
      continue
    }
    let mut matched = true
    for provided in provided_names {
      if find_field_info(fields, provided) is None {
        matched = false
      }
    }
    if matched {
      matches.push(info)
    }
  }
  match matches.length() {
    1 => matches[0]
    0 => raise SemanticError(
      meta_diagnostic(
        struct_lit.meta, SE_CONSTRUCT_ERROR,
        "记录字面量缺少类型名时必须能从期望类型推断记录类型",
      ),
    )
    _ => {
      let names : Array[String] = []
      for found in matches {
        names.push(found.id.display_name)
      }
      raise SemanticError(
        meta_diagnostic(
          struct_lit.meta, SE_CONSTRUCT_ERROR,
          "记录字面量的字段同时匹配多个记录类型：" + join_text(names, "、") +
          "，请补充类型标注",
        ),
      )
    }
  }
}

///|
/// 在字段列表中按名称查找字段。
fn find_field_info(fields : Array[FieldInfo], name : String) -> FieldInfo? {
  let mut found : FieldInfo? = None
  for field in fields {
    if field.name == name {
      found = Some(field)
    }
  }
  found
}

///|
/// 检查枚举字面量：类型名可选，构造子与命名字段初始化。
fn Checker::check_enum_literal(
  self : Checker,
  lit : @ast.EnumLiteralExpr,
  expected : Type?,
  meta : @ast.NodeMeta,
) -> ExprInfo raise SemanticError {
  let qualifier : String? = match (lit.type_name, lit.package_alias) {
    (Some(name), Some(alias)) => Some(alias + "::" + name)
    (Some(name), None) => Some(name)
    (None, Some(alias)) => Some(alias)
    (None, None) => None
  }
  let entity = self.resolve_ctor_entity(lit.constructor, qualifier, lit.meta)
  match entity {
    UserCtor(ctor) => {
      self.ensure_ctor_usable(ctor, lit.meta)
      let info = match self.enums.get(ctor.enum_id.key()) {
        Some(found) => found
        None => abort("内部错误：枚举信息缺失")
      }
      let variant = match find_variant(info, ctor.name) {
        Some(found) => found
        None => abort("内部错误：枚举案例信息缺失")
      }
      let type_args : Array[Type] = match self.expected_named_args(expected, info.id) {
        Some(found) => found
        None => self.fresh_type_args(info.type_params.length())
      }
      let value_ty = enum_value_type(info, type_args)
      match expected {
        Some(exp) => {
          let target = self.subst.apply(exp)
          if !self.subst.unify(target, value_ty) {
            raise SemanticError(
              type_mismatch_diag(lit.meta, target, value_ty, "枚举字面量"),
            )
          }
        }
        None => ()
      }
      let payload = self.instantiate_variant_payload(info, variant, type_args)
      let result = match payload {
        UnitPayload => if lit.fields.length() != 0 {
          raise SemanticError(
            meta_diagnostic(
              lit.meta, SE_ARGUMENT_COUNT,
              "枚举案例“" + ctor.display_name + "”不接受字段初始化",
            ),
          )
        } else {
          { ty: self.subst.apply(value_ty), effects: [] }
        }
        TuplePayload(types) => {
          if lit.fields.length() != types.length() {
            raise SemanticError(
              meta_diagnostic(
                lit.meta, SE_ARGUMENT_COUNT,
                "枚举案例“" + ctor.display_name + "”需要 " +
                types.length().to_string() + " 个字段，实际为 " +
                lit.fields.length().to_string() + " 个",
              ),
            )
          }
          let mut effects : Array[ErrorEffect] = []
          for i in 0..<lit.fields.length() {
            let value_info = self.check_expr(
              lit.fields[i].value, Some(self.subst.apply(types[i])),
            )
            effects = merge_effects(effects, value_info.effects)
          }
          { ty: self.subst.apply(value_ty), effects: effects }
        }
        RecordPayload(fields) => {
          let provided : Map[String, Bool] = Map([])
          let mut effects : Array[ErrorEffect] = []
          for init in lit.fields {
            match provided.get(init.name) {
              Some(_) => raise SemanticError(
                meta_diagnostic(
                  init.meta, SE_DUPLICATE_DEFINITION,
                  "枚举案例“" + ctor.display_name + "”的字段“" + init.name +
                  "”重复初始化",
                ),
              )
              None => ()
            }
            match find_field_info(fields, init.name) {
              None => raise SemanticError(
                meta_diagnostic(
                  init.meta, SE_CONSTRUCT_ERROR,
                  "枚举案例“" + ctor.display_name + "”没有字段“" + init.name + "”",
                ),
              )
              Some(field) => {
                let value_info = self.check_expr(
                  init.value, Some(self.subst.apply(field.ty)),
                )
                effects = merge_effects(effects, value_info.effects)
              }
            }
            provided[init.name] = true
          }
          for field in fields {
            match provided.get(field.name) {
              Some(_) => ()
              None => raise SemanticError(
                meta_diagnostic(
                  lit.meta, SE_CONSTRUCT_ERROR,
                  "枚举案例“" + ctor.display_name + "”的字段“" + field.name +
                  "”缺少初始化",
                ),
              )
            }
          }
          { ty: self.subst.apply(value_ty), effects: effects }
        }
      }
      let final_type_args : Array[Type] = []
      for type_arg in type_args {
        final_type_args.push(self.subst.apply(type_arg))
      }
      self.record_enum_construct_resolution({
        enum_type_id: info.id,
        variant_name: variant.name,
        variant_display_name: variant.display_name,
        variant_symbol_key: full_key(ctor.pkg, ctor.name),
        discriminant: enum_variant_discriminant(info, variant.name),
        type_arguments: final_type_args,
        payload_fields: self.payload_field_mappings(payload),
      })
      result
    }
    PreludeCtor(ctor) => {
      let args : Array[@ast.Expr] = []
      for init in lit.fields {
        args.push(init.value)
      }
      self.check_prelude_constructor_call(ctor, args, lit.meta, expected)
    }
  }
}

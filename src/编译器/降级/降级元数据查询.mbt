///|
/// 降级检查元数据与查询：已检查类型装载、声明类型解析及字段/枚举查询。

fn LowerCtx::populate_checked_types(
  self : LowerCtx,
  semantic_output : @sem.SemanticOutput,
) -> Unit {
  // 语义节点按节点标识升序导出，外层表达式先于合成子节点登记标识；
  // 合成子节点可能与外层共享同一源码位置，因此逆序装载让外层类型最终生效。
  let nodes = semantic_output.checked_declarations.nodes
  for offset in 0..<nodes.length() {
    let node = nodes[nodes.length() - 1 - offset]
    let key = checked_meta_key(node.meta)
    let ty = self.semantic_ty_to_ir(node.ty)
    self.checked_types[key] = ty
    self.checked_semantic_types[key] = node.ty
    if node.effects.length() > 0 {
      self.checked_semantic_errors[key] = node.effects
    }
    let node_errors = self.semantic_error_type_ids(node.effects)
    if node_errors.length() > 0 {
      self.checked_errors[key] = node_errors
    }
    match node.semantic {
      Some(metadata) => {
        match metadata.call {
          Some(resolution) => self.checked_calls[key] = resolution
          None => ()
        }
        match metadata.enum_construct {
          Some(resolution) => self.checked_enum_constructs[key] = resolution
          None => ()
        }
        match metadata.struct_construct {
          Some(resolution) => self.checked_struct_constructs[key] = resolution
          None => ()
        }
      }
      None => ()
    }
  }
  for body in semantic_output.checked_declarations.functions {
    self.checked_function_types[checked_meta_key(body.meta)] = body.signature
  }
}

///|
/// 装载同一模块其他源码包的检查元数据；同键已有本包结果时不覆盖。
fn LowerCtx::populate_shared_checked_declarations(
  self : LowerCtx,
  declarations : Array[@sem.CheckedDeclarations],
) -> Unit {
  for declaration in declarations {
    for node in declaration.nodes {
      let key = checked_meta_key(node.meta)
      if self.checked_semantic_types.get(key) is None {
        // 只保存原始语义类型与元数据，待实际单态化用到该节点时再转换；
        // 预先转换其他包的类型会提前建立导入布局并覆盖本包构造子标签。
        self.checked_semantic_types[key] = node.ty
        if node.effects.length() > 0 {
          self.checked_semantic_errors[key] = node.effects
        }
        match node.semantic {
          Some(metadata) => {
            match metadata.call {
              Some(resolution) => self.checked_calls[key] = resolution
              None => ()
            }
            match metadata.enum_construct {
              Some(resolution) => self.checked_enum_constructs[key] = resolution
              None => ()
            }
            match metadata.struct_construct {
              Some(resolution) => self.checked_struct_constructs[key] = resolution
              None => ()
            }
          }
          None => ()
        }
      }
    }
    for body in declaration.functions {
      let key = checked_meta_key(body.meta)
      if self.checked_function_types.get(key) is None {
        self.checked_function_types[key] = body.signature
      }
    }
  }
}

///|
/// 判断链接签名是否仅携带多态错误占位，表示当前调用点无需传播错误。
fn LowerCtx::linked_signature_is_error_polymorphic(
  self : LowerCtx,
  key : String,
) -> Bool {
  match self.linked_signatures.get(key) {
    Some(linked) => if linked.errors.length() > 0 {
      for error_ty in linked.errors {
        match error_ty {
          @sem.Type::GenericParam(name) if name == "__raise_polymorphic__" => ()
          _ => return false
        }
      }
      true
    } else {
      false
    }
    None => false
  }
}

///|
/// 判断声明是否为多态错误效应且当前链接签名无实际错误。
fn LowerCtx::decl_effect_info_with_key(
  self : LowerCtx,
  decl : @sem.FunctionDecl,
  key : String,
) -> (Bool, Array[@ir.TypeId]) {
  self.decl_effect_info_impl(decl, Some(key))
}

fn LowerCtx::decl_effect_info(
  self : LowerCtx,
  decl : @sem.FunctionDecl,
) -> (Bool, Array[@ir.TypeId]) {
  self.decl_effect_info_impl(decl, None)
}

fn LowerCtx::decl_effect_info_impl(
  self : LowerCtx,
  decl : @sem.FunctionDecl,
  explicit_key : String?,
) -> (Bool, Array[@ir.TypeId]) {
  let meta_key = checked_meta_key(decl.meta)
  let has_checked_function = !self.ignore_checked_metadata &&
    self.checked_function_types.get(meta_key) is Some(_)
  let semantic_errors : Array[@ir.TypeId]? = if self.ignore_checked_metadata {
    None
  } else {
    match self.checked_function_types.get(meta_key) {
      Some(sig) => Some(self.semantic_error_type_ids(sig.errors))
      None => None
    }
  }
  match decl.effect {
    Some(@sem.EffectSpec::RaiseAny) => (true, match semantic_errors {
      Some(found) => found
      None => []
    })
    Some(@sem.EffectSpec::RaisePolymorphic) =>
      if has_checked_function {
        match self.checked_semantic_errors.get(meta_key) {
          Some(effects) if effects.length() > 0 =>
            (true, self.semantic_error_type_ids(effects))
          _ =>
            if self.generic_sources.get(
                match explicit_key {
                  Some(key) => key
                  None => self.current_package_path + "::" + decl.name
                },
              ) is Some(_) {
              // 有源码可降级且未记录具体错误：`raise?` 仍按可失败处理。
              (true, match semantic_errors {
                Some(found) => found
                None => []
              })
            } else {
              (false, [])
            }
        }
      } else if self.generic_sources.get(
          match explicit_key {
            Some(key) => key
            None => self.current_package_path + "::" + decl.name
          },
        ) is Some(_) {
        // 有源码可降级时 `raise?` 按可失败处理，避免特化体里的可失败调用被当成普通调用。
        (true, match semantic_errors {
          Some(found) => found
          None => []
        })
      } else if self.linked_signature_is_error_polymorphic(
          match explicit_key {
            Some(key) => key
            None => self.current_package_path + "::" + decl.name
          },
        ) {
        (false, [])
      } else {
        (true, match semantic_errors {
          Some(found) => found
          None => []
        })
      }
    Some(@sem.EffectSpec::RaiseTypes(types)) => {
      let ids = match semantic_errors {
        Some(found) => if found.length() > 0 {
          found
        } else {
          self.effect_spec_error_ids(decl.effect, decl.meta).1
        }
        None => self.effect_spec_error_ids(decl.effect, decl.meta).1
      }
      (true, ids)
    }
    _ => match semantic_errors {
      Some(found) => if found.length() > 0 {
        (true, found)
      } else if decl.effect is Some(@sem.EffectSpec::NoRaise) {
        (false, [])
      } else {
        (false, [])
      }
      None => (false, [])
    }
  }
}

fn LowerCtx::impl_linked_signature_for(
  self : LowerCtx,
  decl : @sem.FunctionDecl,
) -> @sem.LinkedFunctionSignature? {
  // 外部包实现方法（如 `#impl:Float::neg`）的签名由接口摘要链接表提供，
  // 源码声明可能省略返回类型或 `self` 类型，因此按当前包与合成名称查询。
  if self.current_package_path.length() > 0 && decl.name.has_prefix("#impl:") {
    let key = self.current_package_path + "::" + decl.name
    if self.linked_signatures.get(key) is Some(found) {
      return Some(found)
    }
  }
  None
}

fn LowerCtx::resolve_decl_type(self : LowerCtx, decl : @sem.FunctionDecl) -> (Ty, Array[Ty]) {
  // 单态化时仍要查已检查的函数签名：局部函数没有返回标注，推断签名只在这里，
  // 跳过会让局部调用退化成单元类型。
  let semantic = self.checked_function_types.get(checked_meta_key(decl.meta))
  let params : Array[Ty] = []
  for i in 0..<decl.params.length() {
    let p = decl.params[i]
    let linked_param_ty : Ty? = match self.impl_linked_signature_for(decl) {
      Some(linked) if i < linked.params.length() =>
        Some(self.semantic_ty_to_ir(linked.params[i]))
      _ => None
    }
    let ty = if self.param_is_trait_object(decl, i) {
      match self.active_trait_concrete_type(self.param_trait_name(decl, i)) {
        Some(concrete) => concrete
        None => match p.type_expr {
          Some(te) => self.resolve_type(te)
          None => match semantic {
            Some(sig) if i < sig.params.length() => self.semantic_ty_to_ir(sig.params[i])
            _ => @ir.TAny
          }
        }
      }
    } else {
      match p.type_expr {
        Some(te) => self.resolve_type(te)
        None => match semantic {
          Some(sig) if i < sig.params.length() => self.semantic_ty_to_ir(sig.params[i])
          _ => @ir.TAny
        }
      }
    }
    let ty = match linked_param_ty {
      Some(found) if ty_equal(ty, @ir.TRawPtr) || ty_equal(ty, @ir.TAny) => found
      _ => ty
    }
    params.push(ty)
  }
  let linked_ret : Ty? = match self.impl_linked_signature_for(decl) {
    Some(linked) => Some(self.semantic_ty_to_ir(linked.ret))
    None => None
  }
  let ret = match decl.return_type {
    Some(te) => self.resolve_type(te)
    None => match semantic {
      Some(sig) => self.semantic_ty_to_ir(sig.ret)
      None => match linked_ret {
        Some(found) => found
        None => @ir.TUnit
      }
    }
  }
  let ret = match (decl.return_type, linked_ret) {
    (Some(_), _) => ret
    (None, Some(found)) if ty_equal(ret, @ir.TUnit) || ty_equal(ret, @ir.TRawPtr) =>
      if ty_equal(ret, @ir.TUnit) { found } else { ret }
    _ => ret
  }

  (ret, params)
}


fn LowerCtx::field_index(self : LowerCtx, type_name : String, field : String) -> Int {
  match self.struct_fields.get(type_name) {
    Some(fields) => {
      for i in 0..<fields.length() {
        if fields[i] == field {
          return i
        }
      }
      -1
    }
    None => -1
  }
}

fn LowerCtx::struct_field_ty(self : LowerCtx, id : @ir.TypeId, index : Int) -> Ty {
  for name in self.struct_ids.keys() {
    if self.struct_ids.get(name) is Some(found) && found == id {
      match self.struct_field_types.get(name) {
        Some(tys) => if index >= 0 && index < tys.length() { return tys[index] }
        None => ()
      }
    }
  }
  let layout_name = self.layout_type_name(id)
  if layout_name.length() > 0 {
    match self.struct_field_types.get(layout_name) {
      Some(tys) => if index >= 0 && index < tys.length() {
        return tys[index]
      }
      None => ()
    }
  }
  @ir.TRawPtr
}

fn LowerCtx::struct_name_of(self : LowerCtx, id : @ir.TypeId) -> String {
  for name in self.struct_ids.keys() {
    if self.struct_ids.get(name) is Some(found) && found == id {
      return name
    }
  }
  self.layout_type_name(id)
}

fn LowerCtx::enum_name_of(self : LowerCtx, id : @ir.TypeId) -> String {
  for name in self.enum_ids.keys() {
    if self.enum_ids.get(name) is Some(found) && found == id {
      return name
    }
  }
  self.layout_type_name(id)
}

///|
/// 解析构造子所属枚举布局：语义构造解析优先，未记录时退回名称登记表。
fn LowerCtx::ctor_resolution_owner(
  self : LowerCtx,
  ctor : String,
  meta : @sem.NodeMeta,
) -> @ir.TypeId? {
  match self.checked_enum_constructs.get(checked_meta_key(meta)) {
    Some(resolution) => {
      let id = resolution.enum_type_id
      let args : Array[Ty] = []
      for arg in resolution.type_arguments {
        args.push(self.semantic_ty_to_ir(arg))
      }
      if id.pkg == self.current_package_path || id.pkg.length() == 0 {
        let local_key = match self.enum_ids.get(id.display_name) {
          Some(_) => id.display_name
          None => match self.enum_ids.get(id.name) {
            Some(_) => id.name
            None => ""
          }
        }
        if local_key.length() > 0 {
          if args.length() > 0 {
            match self.enum_decls.get(local_key) {
              Some(decl) => if decl.type_params.length() == args.length() {
                let layout = self.specialize_enum_type(local_key, args)
                if layout.to_int() > 0 {
                  return Some(layout)
                }
              }
              None => ()
            }
          }
          match self.enum_ids.get(local_key) {
            Some(found) => return Some(found)
            None => ()
          }
        }
      }
      let base = match self.imported_base_for_semantic(id) {
        Some(found) => found
        None => id.pkg + "::" + id.display_name
      }
      match self.imported_types.get(base) {
        Some(_) => {
          let layout = self.ensure_imported_layout(base, args)
          if layout.to_int() > 0 {
            Some(layout)
          } else {
            None
          }
        }
        None => None
      }
    }
    None => match self.ctor_owner.get(ctor) {
      Some(found) => Some(found)
      None => None
    }
  }
}

fn LowerCtx::enum_case_fields(self : LowerCtx, ctor : String) -> Array[String] {
  match self.ctor_fields.get(ctor) {
    Some(fields) => fields
    None => []
  }
}

fn LowerCtx::enum_case_owner(self : LowerCtx, ctor : String) -> @ir.TypeId {
  match self.ctor_owner.get(ctor) {
    Some(id) => id
    None => @ir.TypeId::from_int(-1)
  }
}

fn LowerCtx::enum_case_tag(self : LowerCtx, ctor : String) -> Int {
  match self.ctor_tag.get(ctor) {
    Some(tag) => tag
    None => -1
  }
}

///|
/// 降级检查元数据与查询：已检查类型装载、声明类型解析及字段/枚举查询。

fn LowerCtx::populate_checked_types(
  self : LowerCtx,
  semantic_output : @sem.SemanticOutput,
) -> Unit {
  for node in semantic_output.checked_declarations.nodes {
    let key = checked_meta_key(node.meta)
    let ty = self.semantic_ty_to_ir(node.ty)
    self.checked_types[key] = ty
    self.checked_semantic_types[key] = node.ty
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

fn LowerCtx::decl_effect_info(
  self : LowerCtx,
  decl : @sem.FunctionDecl,
) -> (Bool, Array[@ir.TypeId]) {
  match decl.effect {
    Some(@sem.EffectSpec::RaiseAny) | Some(@sem.EffectSpec::RaisePolymorphic) =>
      (true, [])
    Some(@sem.EffectSpec::RaiseTypes(types)) => {
      let ids : Array[@ir.TypeId] = []
      for te in types {
        match te.kind {
          @sem.TypeKind::Named(name, _, _) =>
            match self.error_ids.get(name) {
              Some(id) => ids.push(id)
              None => ids.push(@ir.TypeId::from_int(0))
            }
          _ => ids.push(@ir.TypeId::from_int(0))
        }
      }
      (true, ids)
    }
    _ => (false, [])
  }
}

fn LowerCtx::resolve_decl_type(self : LowerCtx, decl : @sem.FunctionDecl) -> (Ty, Array[Ty]) {
  let semantic = if self.ignore_checked_metadata {
    None
  } else {
    self.checked_function_types.get(checked_meta_key(decl.meta))
  }
  let params : Array[Ty] = []
  for i in 0..<decl.params.length() {
    let p = decl.params[i]
    let ty = match p.type_expr {
      Some(te) => self.resolve_type(te)
      None => match semantic {
        Some(sig) if i < sig.params.length() => self.semantic_ty_to_ir(sig.params[i])
        _ => @ir.TRawPtr
      }
    }
    params.push(ty)
  }
  let ret = match decl.return_type {
    Some(te) => self.resolve_type(te)
    None => match semantic {
      Some(sig) => self.semantic_ty_to_ir(sig.ret)
      None => @ir.TUnit
    }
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
  @ir.TRawPtr
}

fn LowerCtx::struct_name_of(self : LowerCtx, id : @ir.TypeId) -> String {
  for name in self.struct_ids.keys() {
    if self.struct_ids.get(name) is Some(found) && found == id {
      return name
    }
  }
  ""
}

fn LowerCtx::enum_name_of(self : LowerCtx, id : @ir.TypeId) -> String {
  for name in self.enum_ids.keys() {
    if self.enum_ids.get(name) is Some(found) && found == id {
      return name
    }
  }
  ""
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

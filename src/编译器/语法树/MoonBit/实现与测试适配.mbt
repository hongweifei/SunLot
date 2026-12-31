///|
fn mb_trait_decl(
  file : String,
  source : String,
  decl : @mb_ast.TraitDecl,
) -> @ast.TraitDecl raise @pub.CompileError {
  let super_traits : Array[@ast.TypeExpr] = []
  for constraint in decl.supers.to_array() {
    let (package_alias, name) = mb_long_ident_name(constraint.trait_)
    let ty : @ast.TypeExpr = {
      kind: @ast.TypeKind::Named(name, package_alias, []),
      meta: mb_meta(file, source, constraint.loc),
    }
    super_traits.push(ty)
  }
  let methods : Array[@ast.MethodSig] = []
  for method_item in decl.methods.to_array() {
    let return_type = match method_item.return_type {
      None => None
      Some(value) => Some(mb_type(file, source, value))
    }
    let type_params = mb_type_params(file, source, method_item.quantifiers)
    let params = mb_parameters(file, source, Some(method_item.params))
    methods.push({
      name: method_item.name.name,
      type_params: type_params,
      params: params,
      return_type: return_type,
      effect: mb_effect(file, source, method_item.error_type),
      meta: mb_meta(file, source, method_item.loc),
    })
  }
  {
    name: decl.name.name,
    type_params: [],
    super_traits: super_traits,
    methods: methods,
    visibility: mb_visibility(decl.vis),
    meta: mb_meta(file, source, decl.loc),
  }
}

///|
fn mb_impl_decl(
  file : String,
  source : String,
  self_ty~ : @mb_ast.Type?,
  trait_~ : @mb_ast.TypeName,
  quantifiers~ : @list.List[@mb_ast.TypeVarBinder],
  method_name~ : @mb_ast.Binder?,
  method_quantifiers~ : @list.List[@mb_ast.TypeVarBinder],
  params~ : @mb_ast.Parameters?,
  ret_ty~ : @mb_ast.Type?,
  err_ty~ : @mb_ast.ErrorType?,
  body~ : @mb_ast.DeclBody?,
  visibility~ : @ast.Visibility,
  loc~ : @mb_basic.Location,
  relation_only~ : Bool,
) -> @ast.ImplDecl raise @pub.CompileError {
  let trait_expr = mb_type_name_expr(file, source, trait_)
  // 省略实现目标的写法为特质缺省方法体：以 `Self` 为抽象自身类型，
  // 签名按特质声明推断，方法体在具体类型上按需单态化。
  let trait_default = self_ty is None
  let self_type_expr : @ast.TypeExpr = {
    kind: @ast.TypeKind::Named("Self", None, []),
    meta: mb_meta(file, source, loc),
  }
  let for_type : @ast.TypeExpr = match self_ty {
    Some(ty) => mb_type(file, source, ty)
    None => self_type_expr
  }
  let trait_type : @ast.TypeExpr? = match self_ty {
    Some(_) => if trait_expr.kind == @ast.TypeKind::Infer {
      None
    } else {
      Some(trait_expr)
    }
    None => Some(trait_expr)
  }
  let type_params = mb_type_params(file, source, quantifiers)
  if trait_default {
    // `impl X with fn ...` 省略实现目标：X 为特质时按特质声明推断签名，
    // 为类型时是本类型实现；约束由语义层按符号种类确定。
    type_params.push({
      name: "Self",
      constraints: [],
      meta: mb_meta(file, source, loc),
    })
  }
  let methods : Array[@ast.FunctionDecl] = []
  if !relation_only {
    let name = match method_name {
      Some(binder) => binder.name
      None => unsupported_node(file, source, loc, "缺少方法名的实现声明")
    }
    let method_params = mb_parameters(file, source, params)
    let return_type = match ret_ty {
      None => None
      Some(value) => Some(mb_type(file, source, value))
    }
    let mut method_kind = @ast.FunctionKind::Normal
    let mut extern_platform : String? = None
    let mut extern_name : @ast.ExternName? = None
    let method_body : @ast.Block? = match body {
      None => None
      Some(decl_body) =>
        match decl_body {
          @mb_ast.DeclBody::DeclBody(expr~) => Some(mb_block_of_expr(file, source, expr))
          @mb_ast.DeclBody::DeclNone => None
          @mb_ast.DeclBody::DeclStubs(stubs) => {
            match stubs {
              @mb_ast.FuncStubs::Import(..) => {
                method_kind = @ast.FunctionKind::Extern
                let (platform, stub_name) = mb_fun_stub_info(stubs)
                extern_platform = platform
                extern_name = stub_name
              }
              @mb_ast.FuncStubs::Embedded(code=@mb_ast.EmbeddedCode::CodeString(_), ..) => {
                method_kind = @ast.FunctionKind::Extern
                let (platform, stub_name) = mb_fun_stub_info(stubs)
                extern_platform = platform
                extern_name = stub_name
              }
              @mb_ast.FuncStubs::Embedded(..) =>
                unsupported_node(file, source, loc, "实现方法的多行内嵌代码函数")
            }
            None
          }
        }
    }
    let method_type_params = mb_type_params(file, source, method_quantifiers)
    let effect = match err_ty {
      None => None
      Some(value) => mb_effect(file, source, value)
    }
    methods.push({
      name: name,
      kind: method_kind,
      type_params: method_type_params,
      params: method_params,
      return_type: return_type,
      body: method_body,
      visibility: visibility,
      is_async: false,
      effect: effect,
      extern_platform: extern_platform,
      extern_name: extern_name,
      intrinsic: None,
      autofill_labels: [],
      meta: mb_meta(file, source, loc),
    })
  }
  {
    type_params: type_params,
    trait_type,
    for_type: for_type,
    methods: methods,
    meta: mb_meta(file, source, loc),
  }
}

///|
fn mb_import_kind(kind : String?) -> @ast.ImportKind {
  match kind {
    Some("test") => @ast.ImportKind::Test
    Some("wbtest") => @ast.ImportKind::WbTest
    _ => @ast.ImportKind::Normal
  }
}

///|
/// 把 MoonBit 测试选项转换为统一测试过滤信息。
fn mb_test_filter(
  file : String,
  source : String,
  loc : @mb_basic.Location,
  params : @mb_ast.Parameters?,
) -> @ast.TestFilter raise @pub.CompileError {
  let mut ignored = false
  let mut expects_failure = false
  match params {
    None => ()
    Some(list) =>
      for param in list.to_array() {
        match param {
          @mb_ast.Parameter::Positional(binder~, ty~) => {
            let is_option = ty is None
            if is_option && binder.name == "skip" {
              ignored = true
            } else if is_option && binder.name == "fail" {
              expects_failure = true
            } else {
              unsupported_node(file, source, binder.loc, "带参数的测试声明")
            }
          }
          _ => unsupported_node(file, source, loc, "带标签参数的测试声明")
        }
      }
  }
  if ignored && expects_failure {
    let meta = mb_meta(file, source, loc)
    raise @pub.CompileError(
      @pub.diagnostic(
        file,
        source,
        meta.span.start,
        @pub.SL_SYNTAX,
        "同一测试声明不能同时使用「忽略」与「期望失败」标记。",
      ),
    )
  }
  {
    ignored: ignored,
    expects_failure: expects_failure,
  }
}

///|
/// 把一个 MoonBit 顶层项转换为统一语法树顶层项数组。
/// 引入语句包含多个包时展开为多条引入项。
fn mb_impl_items(
  file : String,
  source : String,
  impl_ : @mb_ast.Impl,
  include_tests : Bool,
) -> Array[@ast.TopItem] raise @pub.CompileError {
  let items : Array[@ast.TopItem] = []
  match impl_ {
    @mb_ast.Impl::TopImport(kind~, packages~, loc~, ..) => {
      let import_kind = mb_import_kind(kind)
      for pkg_item in packages.to_array() {
        let meta = mb_meta(file, source, pkg_item.loc)
        let decl : @ast.ImportDecl = {
          path: pkg_item.path,
          package_alias: pkg_item.alias_,
          member_aliases: [],
          kind: import_kind,
          meta: meta,
        }
        items.push({
          kind: @ast.TopItemKind::Import(decl),
          meta: meta,
        })
      }
      let _ = loc
    }
    @mb_ast.Impl::TopFuncDef(fun_decl~, decl_body~, where_clause~, loc~) => {
      if !mb_attrs_target_enabled(fun_decl.attrs) {
        return []
      }
      if where_clause is Some(_) {
        unsupported_node(file, source, fun_decl.loc, "带 where 子句的函数定义")
      }
      let decl = mb_function_from_top(file, source, fun_decl, decl_body, loc)
      let meta = decl.meta
      let aliases = mb_alias_names(fun_decl.attrs)
      let free_aliases = mb_as_free_fn_names(fun_decl.name.name, fun_decl.attrs)
      match fun_decl.type_name {
        Some(type_name) => {
          // 类型关联函数 `fn[A] T::f(...)` 的类型参数属于接收者类型实现，
          // 方法体签名与接收者解析共用同一批类型参数，避免重复声明。
          let associated_params = decl.type_params
          let method_decl : @ast.FunctionDecl = { ..decl, type_params: [] }
          let methods : Array[@ast.FunctionDecl] = [method_decl]
          for alias in aliases {
            methods.push({ ..method_decl, name: alias })
          }
          let impl_decl : @ast.ImplDecl = {
            type_params: associated_params,
            trait_type: None,
            for_type: mb_type_name_expr(file, source, type_name),
            methods: methods,
            meta: meta,
          }
          items.push({
            kind: @ast.TopItemKind::Impl(impl_decl),
            meta: meta,
          })
          // `#as_free_fn` 把类型关联函数导出为同包顶层自由函数；源码模态
          // 直接复制函数体并替换签名中的自生类型为接收者类型。
          let (_, receiver_name) = mb_type_name_parts(type_name)
          for free_name in free_aliases {
            if free_name == receiver_name {
              continue
            }
            let free_decl = mb_free_fn_alias_decl(
              file, source, decl, type_name, free_name,
            )
            items.push({
              kind: @ast.TopItemKind::Function(free_decl),
              meta: meta,
            })
          }
        }
        None => {
          items.push({
            kind: @ast.TopItemKind::Function(decl),
            meta: meta,
          })
          for alias in aliases {
            items.push({
              kind: @ast.TopItemKind::Function({ ..decl, name: alias }),
              meta: meta,
            })
          }
        }
      }
    }
    @mb_ast.Impl::TopLetDef(binder~, ty~, expr~, vis~, is_constant~, loc~, attrs~, ..) => {
      if !mb_attrs_target_enabled(attrs) {
        return []
      }
      let meta = mb_meta(file, source, loc)
      let type_expr = match ty {
        None => None
        Some(value) => Some(mb_type(file, source, value))
      }
      let value = mb_value_expr(file, source, expr)
      let visibility = mb_visibility(vis)
      if is_constant {
        let decl : @ast.ConstDecl = {
          name: binder.name,
          type_expr: type_expr,
          value: value,
          visibility: visibility,
          meta: meta,
        }
        items.push({
          kind: @ast.TopItemKind::ConstDecl(decl),
          meta: meta,
        })
      } else {
        let decl : @ast.VarDecl = {
          name: binder.name,
          pattern: None,
          type_expr: type_expr,
          value: Some(value),
          is_mut: false,
          visibility: visibility,
          meta: meta,
        }
        items.push({
          kind: @ast.TopItemKind::VarDecl(decl),
          meta: meta,
        })
      }
    }
    @mb_ast.Impl::TopTypeDef(decl) => {
      if !mb_attrs_target_enabled(decl.attrs) {
        return []
      }
      match mb_type_decl(file, source, decl) {
        Some(item) => items.push(item)
        None => ()
      }
    }
    @mb_ast.Impl::TopTrait(decl) => {
      let trait_decl = mb_trait_decl(file, source, decl)
      let meta = trait_decl.meta
      items.push({
        kind: @ast.TopItemKind::Trait(trait_decl),
        meta: meta,
      })
    }
    @mb_ast.Impl::TopImpl(
      self_ty~,
      trait_~,
      method_name~,
      quantifiers~,
      method_quantifiers~,
      params~,
      ret_ty~,
      err_ty~,
      body~,
      vis~,
      attrs~,
      loc~,
      ..
    ) => {
      if !mb_attrs_target_enabled(attrs) {
        return []
      }
      let visibility = mb_visibility(vis)
      let impl_decl = mb_impl_decl(
        file,
        source,
        self_ty~,
        trait_~,
        quantifiers~,
        method_name=Some(method_name),
        method_quantifiers~,
        params=Some(params),
        ret_ty~,
        err_ty=Some(err_ty),
        body=Some(body),
        visibility~,
        loc~,
        relation_only=false,
      )
      let meta = impl_decl.meta
      items.push({
        kind: @ast.TopItemKind::Impl(impl_decl),
        meta: meta,
      })
    }
    @mb_ast.Impl::TopImplRelation(self_ty~, trait_~, quantifiers~, vis~, loc~, ..) => {
      let visibility = mb_visibility(vis)
      let impl_decl = mb_impl_decl(
        file,
        source,
        self_ty=Some(self_ty),
        trait_~,
        quantifiers~,
        method_name=None,
        method_quantifiers=@list.List([]),
        params=None,
        ret_ty=None,
        err_ty=None,
        body=None,
        visibility~,
        loc~,
        relation_only=true,
      )
      let meta = impl_decl.meta
      items.push({
        kind: @ast.TopItemKind::Impl(impl_decl),
        meta: meta,
      })
    }
    @mb_ast.Impl::TopExpr(expr~, loc~, ..) => {
      let meta = mb_meta(file, source, loc)
      let stmt : @ast.Stmt = {
        kind: @ast.StmtKind::ExprStmt(mb_value_expr(file, source, expr)),
        meta: meta,
      }
      items.push({
        kind: @ast.TopItemKind::Statement(stmt),
        meta: meta,
      })
    }
    @mb_ast.Impl::TopTest(
      expr~,
      name~,
      params~,
      is_async~,
      loc~,
      ..
    ) => {
      // 外部依赖包只做库分析，模块加载阶段本就会丢弃测试声明；
      // 在适配前跳过测试体，避免测试专用语法节点阻塞生态包源码装载。
      if !include_tests {
        return []
      }
      if is_async is Some(_) {
        unsupported_node(file, source, loc, "异步测试声明")
      }
      let test_name = match name {
        Some((text, _)) => text
        None => ""
      }
      let filter = mb_test_filter(file, source, loc, params)
      let meta = mb_meta(file, source, loc)
      let body = mb_block_of_expr(file, source, expr)
      let decl : @ast.TestDecl = {
        name: test_name,
        filter: filter,
        body: body,
        meta: meta,
      }
      items.push({
        kind: @ast.TopItemKind::Test(decl),
        meta: meta,
      })
    }
    @mb_ast.Impl::TopUsing(pkg~, names~, vis~, loc~, ..) => {
      let values : Array[String] = []
      let types : Array[String] = []
      let traits : Array[String] = []
      for item in names.to_array() {
        let (alias_target, kind) = item
        let local_name = alias_target.binder.name
        let target_name = match alias_target.target {
          Some(target) => target.name
          None => local_name
        }
        match kind {
          @mb_ast.UsingKind::Value => values.push(target_name)
          @mb_ast.UsingKind::Type => types.push(target_name)
          @mb_ast.UsingKind::Trait => traits.push(target_name)
        }
      }
      let decl : @ast.UsingDecl = {
        path: pkg.name,
        package_alias: None,
        values,
        types,
        traits,
        visibility: mb_visibility(vis),
        meta: mb_meta(file, source, loc),
      }
      items.push({
        kind: @ast.TopItemKind::Using(decl),
        meta: decl.meta,
      })
    }
    @mb_ast.Impl::TopExtend(loc~, ..) => {
      let _ = loc
      let _ = source
      let _ = file
    }
    @mb_ast.Impl::TopView(loc~, ..) =>
      unsupported_node(file, source, loc, "视图声明")
  }
  items
}

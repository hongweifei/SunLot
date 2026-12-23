/// 类型描述与目标布局校验。

fn check_error_type_ref(
  module : Module,
  id : TypeId,
  msg : String,
) -> Unit raise ValidationError {
  check(id >= 0, msg + "：错误类型编号不得为负。")
  match module.find_type(id) {
    Some(desc) =>
      check(
        desc.kind == KError,
        msg + "：类型编号 " + id.to_string() + " 不是错误类型描述。",
      )
    None =>
      raise ValidationError(
        msg + "：错误类型编号 " + id.to_string() + " 未在模块类型表中定义。",
      )
  }
}

fn validate_ty_references(
  module : Module,
  ty : Ty,
  msg : String,
) -> Unit raise ValidationError {
  match ty {
    TArray(inner) | TOption(inner) | TRefCell(inner) | TArrayView(inner, _) =>
      validate_ty_references(module, inner, msg)
    TFixedArray(inner, length) => {
      check(length >= 0, msg + "：定长数组长度不得为负。")
      validate_ty_references(module, inner, msg)
    }
    TTable(key, value) | TMap(key, value) => {
      validate_ty_references(module, key, msg)
      validate_ty_references(module, value, msg)
    }
    TTuple(items) => for item in items {
      validate_ty_references(module, item, msg)
    }
    TStruct(id) => {
      check(
        module.find_type(id) is Some(_),
        msg + "：结构体类型编号 " + id.to_string() + " 未在模块类型表中定义。",
      )
      match module.find_type(id) {
        Some(desc) =>
          check(
            desc.kind == KStruct,
            msg + "：类型编号 " + id.to_string() + " 不是结构体类型描述。",
          )
        None => ()
      }
    }
    TEnum(id) => {
      check(
        module.find_type(id) is Some(_),
        msg + "：枚举类型编号 " + id.to_string() + " 未在模块类型表中定义。",
      )
      match module.find_type(id) {
        Some(desc) =>
          check(
            desc.kind == KEnum,
            msg + "：类型编号 " + id.to_string() + " 不是枚举类型描述。",
          )
        None => ()
      }
    }
    TError(Some(id)) => {
      check(
        module.find_type(id) is Some(_),
        msg + "：错误类型编号 " + id.to_string() + " 未在模块类型表中定义。",
      )
      match module.find_type(id) {
        Some(desc) =>
          check(
            desc.kind == KError,
            msg + "：类型编号 " + id.to_string() + " 不是错误类型描述。",
          )
        None => ()
      }
    }
    TFunc(params, ret, errors) => {
      for param_ty in params {
        validate_ty_references(module, param_ty, msg)
      }
      validate_ty_references(module, ret, msg)
      for id in errors {
        check_error_type_ref(module, id, msg + "函数错误集合")
      }
    }
    TErrorResult(ok, errors) => {
      validate_ty_references(module, ok, msg)
      for id in errors {
        check_error_type_ref(module, id, msg + "错误结果集合")
      }
    }
    _ => ()
  }
}

fn validate_type_desc(
  module : Module,
  desc : TypeDesc,
) -> Unit raise ValidationError {
  let msg = "类型描述“" + desc.name + "”"
  check(desc.id >= 0, "类型编号不得为负。")
  check(desc.name.length() > 0, "类型名称不得为空。")
  let layout = module.layout
  match desc.kind {
    KStruct => {
      check(desc.cases.length() == 0, msg + "：结构体类型不得包含构造子描述。")
      for field in desc.fields {
        validate_ty_references(module, field.ty, msg + "字段“" + field.name + "”")
      }
      let info = struct_layout_info(layout, desc.fields)
      check(
        desc.size == info.size,
        msg + "：结构体大小 " + desc.size.to_string() + " 与布局计算值 " +
        info.size.to_string() + " 不一致。",
      )
      check(
        desc.align == info.align,
        msg + "：结构体对齐 " + desc.align.to_string() + " 与布局计算值 " +
        info.align.to_string() + " 不一致。",
      )
      check(
        desc.ref_bitmap.length() == desc.fields.length(),
        msg + "：结构体引用位图长度与字段数量不一致，期望 " +
        desc.fields.length().to_string() + "，实际为 " +
        desc.ref_bitmap.length().to_string() + "。",
      )
      for i in 0..<desc.fields.length() {
        check(
          desc.ref_bitmap[i] == is_managed(desc.fields[i].ty),
          msg + "：结构体字段“" + desc.fields[i].name +
          "”的引用位图标志与类型不一致。",
        )
      }
    }
    KEnum => {
      check(desc.fields.length() == 0, msg + "：枚举类型不得包含字段描述。")
      for a in 0..<desc.cases.length() {
        check(desc.cases[a].tag >= 0, msg + "：枚举判别子不得为负。")
        for b in (a + 1)..<desc.cases.length() {
          check(
            desc.cases[a].tag != desc.cases[b].tag,
            msg + "：判别子 " + desc.cases[a].tag.to_string() + " 重复。",
          )
        }
        for payload_ty in desc.cases[a].payload {
          validate_ty_references(
            module, payload_ty,
            msg + "构造子“" + desc.cases[a].name + "”",
          )
        }
      }
      let info = enum_layout_info(layout, desc.cases)
      check(
        desc.size == info.size,
        msg + "：枚举大小 " + desc.size.to_string() + " 与布局计算值 " +
        info.size.to_string() + " 不一致。",
      )
      check(
        desc.align == info.align,
        msg + "：枚举对齐 " + desc.align.to_string() + " 与布局计算值 " +
        info.align.to_string() + " 不一致。",
      )
      check(
        desc.ref_bitmap.length() == info.ref_bitmap.length(),
        msg + "：枚举引用位图长度 " + desc.ref_bitmap.length().to_string() +
        " 与最大载荷槽数 " + info.ref_bitmap.length().to_string() + " 不一致。",
      )
      for i in 0..<info.ref_bitmap.length() {
        check(
          desc.ref_bitmap[i] == info.ref_bitmap[i],
          msg + "：枚举引用位图第 " + i.to_string() + " 项与载荷类型不一致。",
        )
      }
    }
    KError => {
      check(desc.fields.length() == 0, msg + "：错误类型不得包含字段描述。")
      check(desc.error_name.length() > 0, msg + "：错误名不得为空。")
      check(
        desc.name == desc.error_name ||
        desc.name.ends_with("::" + desc.error_name) ||
        desc.name.ends_with("/" + desc.error_name) ||
        desc.name.ends_with("." + desc.error_name),
        msg + "：错误名“" + desc.error_name + "”未对应类型名称“" + desc.name + "”的末段。",
      )
      for a in 0..<desc.cases.length() {
        check(desc.cases[a].tag >= 0, msg + "：错误构造子判别子不得为负。")
        for b in (a + 1)..<desc.cases.length() {
          check(
            desc.cases[a].tag != desc.cases[b].tag,
            msg + "：错误判别子 " + desc.cases[a].tag.to_string() + " 重复。",
          )
        }
        for payload_ty in desc.cases[a].payload {
          validate_ty_references(
            module, payload_ty,
            msg + "错误构造子“" + desc.cases[a].name + "”",
          )
        }
      }
      let info = error_layout_info(layout, desc.cases)
      check(
        desc.size == info.size,
        msg + "：错误对象大小 " + desc.size.to_string() + " 与布局计算值 " +
        info.size.to_string() + " 不一致。",
      )
      check(
        desc.align == info.align,
        msg + "：错误对象对齐 " + desc.align.to_string() + " 与布局计算值 " +
        info.align.to_string() + " 不一致。",
      )
      check(
        desc.ref_bitmap.length() == info.ref_bitmap.length(),
        msg + "：错误引用位图长度 " + desc.ref_bitmap.length().to_string() +
        " 与错误载荷槽数 " + info.ref_bitmap.length().to_string() + " 不一致。",
      )
      for i in 0..<info.ref_bitmap.length() {
        check(
          desc.ref_bitmap[i] == info.ref_bitmap[i],
          msg + "：错误引用位图第 " + i.to_string() + " 项与错误布局不一致。",
        )
      }
    }
    _ =>
      raise ValidationError(
        msg + "：命名类型描述不支持对象种类“" + object_kind_name(desc.kind) + "”。",
      )
  }
}

fn validate_type_table(module : Module) -> Unit raise ValidationError {
  check(
    module.layout.is_valid(),
    "目标布局契约无效：指针宽度须为 4 或 8 字节。",
  )
  for i in 0..<module.types.length() {
    let desc = module.types[i]
    for j in (i + 1)..<module.types.length() {
      check(
        module.types[i].id != module.types[j].id,
        "类型编号 " + module.types[i].id.to_string() + " 重复。",
      )
    }
    validate_type_desc(module, desc)
  }
  for global_item in module.globals {
    validate_ty_references(module, global_item.ty, "全局变量“" + global_item.name + "”")
  }
  for decl in module.externals {
    for param_ty in decl.params {
      validate_ty_references(module, param_ty, "外部声明“" + decl.name + "”")
    }
    validate_ty_references(module, decl.ret_ty, "外部声明“" + decl.name + "”")
  }
}

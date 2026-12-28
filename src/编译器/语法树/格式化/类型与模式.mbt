///|
/// SunLot 字面量、类型与模式的规范文本输出。

///|
fn quote_text_content(text : String, escape_interpolation : Bool) -> String {
  let builder = StringBuilder()
  for ch in text.to_array() {
    if ch == '\\' {
      builder.write_string("\\\\")
    } else if ch == '”' {
      builder.write_string("\\”")
    } else if ch == '’' {
      builder.write_string("\\’")
    } else if ch == '\n' {
      builder.write_string("\\n")
    } else if ch == '\r' {
      builder.write_string("\\r")
    } else if ch == '\t' {
      builder.write_string("\\t")
    } else if escape_interpolation && ch == '［' {
      builder.write_string("［［")
    } else if escape_interpolation && ch == '］' {
      builder.write_string("］］")
    } else {
      builder.write_char(ch)
    }
  }
  builder.to_string()
}

///|
fn string_plain_literal(text : String) -> String {
  "“" + quote_text_content(text, false) + "”"
}

///|
fn char_literal(ch : Char) -> String {
  let content = quote_text_content(ch.to_string(), false)
  "字符‘" + content + "’"
}

///|
fn signed_decimal_text(value : Int) -> String {
  if value < 0 {
    let magnitude : Int64 = 0L - value.to_int64()
    "负" + magnitude.to_string()
  } else {
    value.to_string()
  }
}

///|
fn float_text(value : Double) -> String {
  let text = value.to_string()
  let mut has_dot = false
  for ch in text.to_array() {
    if ch == '.' || ch == 'e' || ch == 'E' {
      has_dot = true
    }
  }
  if has_dot {
    text
  } else {
    text + ".0"
  }
}

///|
fn literal_text(literal : @ast.Literal) -> String {
  match literal {
    @ast.Literal::Unit => "空"
    @ast.Literal::Bool(value) => if value { "真" } else { "假" }
    @ast.Literal::Int(value) => signed_decimal_text(value)
    @ast.Literal::UInt(value) => value.to_string()
    @ast.Literal::Byte(value) => value.to_string() + "字节"
    @ast.Literal::Int64(value) =>
      if value < 0L {
        "负" + (0L - value).to_string()
      } else {
        value.to_string()
      }
    @ast.Literal::UInt64(value) => value.to_string()
    @ast.Literal::Float(value) =>
      if value < 0.0 {
        "负" + float_text(-value)
      } else {
        float_text(value)
      }
    @ast.Literal::Char(value) => char_literal(value)
    @ast.Literal::String(value) =>
      "“" + quote_text_content(value, true) + "”"
    @ast.Literal::Bytes(value) => string_plain_literal(value)
    @ast.Literal::BigInt(value) => value + "N"
  }
}

///|
fn binary_op_text(op : @ast.BinaryOp) -> String {
  match op {
    @ast.BinaryOp::Add => "加"
    @ast.BinaryOp::Sub => "减"
    @ast.BinaryOp::Mul => "乘"
    @ast.BinaryOp::Div => "除以"
    @ast.BinaryOp::Mod => "余数"
    @ast.BinaryOp::Eq => "等于"
    @ast.BinaryOp::Ne => "不等于"
    @ast.BinaryOp::Lt => "小于"
    @ast.BinaryOp::Le => "小于等于"
    @ast.BinaryOp::Gt => "大于"
    @ast.BinaryOp::Ge => "大于等于"
    @ast.BinaryOp::And => "且"
    @ast.BinaryOp::Or => "或"
    @ast.BinaryOp::BitAnd => "按位与"
    @ast.BinaryOp::BitOr => "按位或"
    @ast.BinaryOp::BitXor => "按位异或"
    @ast.BinaryOp::Shl => "左移"
    @ast.BinaryOp::Shr => "右移"
  }
}

///|
fn assign_op_surface(op : @ast.AssignOp) -> String {
  match op {
    @ast.AssignOp::Assign => "变为"
    @ast.AssignOp::AddAssign => "变为"
    @ast.AssignOp::SubAssign => "变为"
    @ast.AssignOp::MulAssign => "变为"
    @ast.AssignOp::DivAssign => "变为"
    @ast.AssignOp::ModAssign => "变为"
    @ast.AssignOp::BitAndAssign => "变为"
    @ast.AssignOp::BitOrAssign => "变为"
    @ast.AssignOp::BitXorAssign => "变为"
    @ast.AssignOp::ShlAssign => "变为"
    @ast.AssignOp::ShrAssign => "变为"
  }
}

///|
fn range_kind_text(kind : @ast.RangeKind) -> String {
  match kind {
    @ast.RangeKind::Inclusive | @ast.RangeKind::Exclusive => "到"
    @ast.RangeKind::ReverseInclusive | @ast.RangeKind::ReverseExclusive => "到"
  }
}

///|
fn type_name_surface(name : String) -> String {
  match name {
    "Unit" => "空"
    "Bool" => "真伪"
    "Int8" => "八位有符号整数"
    "Byte" => "字节"
    "Int16" => "十六位有符号整数"
    "UInt16" => "十六位无符号整数"
    "Int32" => "整数"
    "UInt32" => "三十二位无符号整数"
    "Int64" => "长整数"
    "UInt64" => "六十四位无符号整数"
    "Float" => "单精度数值"
    "Double" => "数值"
    "Char" => "字符"
    "String" => "文本"
    "Bytes" => "字节串"
    "Address" => "地址"
    "Any" => "任意"
    "Error" => "错误"
    "Json" => "数据"
    "Regex" => "正则"
    "表" => "表"
    "映射" => "映射"
    "元组" => "元组"
    "自身类型" => "自身类型"
    other => other
  }
}

///|
fn qualified_type_name_text(name : String, package_alias : String?) -> String {
  match package_alias {
    Some(alias) => alias + "·" + name
    None => type_name_surface(name)
  }
}

///|
fn type_text(type_expr : @ast.TypeExpr) -> String {
  match type_expr.kind {
    @ast.TypeKind::Unit => "空"
    @ast.TypeKind::Infer => "任意"
    @ast.TypeKind::SelfType => "自身类型"
    @ast.TypeKind::Named(name, package_alias, args) => {
      let base = qualified_type_name_text(name, package_alias)
      if args.length() == 0 {
        base
      } else {
        let rendered : Array[String] = []
        for arg in args {
          rendered.push(type_text(arg))
        }
        base + "【" + rendered.join("、") + "】"
      }
    }
    @ast.TypeKind::Tuple(items) => {
      let rendered : Array[String] = []
      for item in items {
        rendered.push(type_text(item))
      }
      "元组（" + rendered.join("、") + "）"
    }
    @ast.TypeKind::Function(params, ret, effect) => {
      let rendered : Array[String] = []
      for param in params {
        rendered.push(type_text(param))
      }
      let result = match ret {
        Some(value) => type_text(value)
        None => "空"
      }
      let core = if rendered.length() == 0 {
        "函数类型返回" + result
      } else {
        "函数类型接受" + rendered.join("、") + "，返回" + result
      }
      let effect_text = effect_clause(effect)
      if effect_text.length() == 0 {
        core
      } else {
        core + "，" + effect_text
      }
    }
    @ast.TypeKind::Array(inner) => "表（" + type_text(inner) + "）"
    @ast.TypeKind::FixedArray(inner) => "定长表（" + type_text(inner) + "）"
    @ast.TypeKind::Map(key, value) =>
      "映射（" + type_text(key) + "，" + type_text(value) + "）"
    @ast.TypeKind::Option(inner) => "可选（" + type_text(inner) + "）"
    @ast.TypeKind::Result(ok_type, err_type) =>
      "成败（" + type_text(ok_type) + "、" + type_text(err_type) + "）"
    @ast.TypeKind::Ref(inner) => "引用（" + type_text(inner) + "）"
  }
}

///|
fn type_params_clause(type_params : Array[@ast.TypeParam]) -> String {
  if type_params.length() == 0 {
    return ""
  }
  let rendered : Array[String] = []
  for param in type_params {
    if param.constraints.length() == 0 {
      rendered.push(param.name)
    } else {
      let constraints : Array[String] = []
      for constraint in param.constraints {
        constraints.push(type_text(constraint))
      }
      rendered.push(param.name + "属于" + constraints.join("和"))
    }
  }
  "具有类型参数" + rendered.join("、")
}

///|
fn field_pattern_text(
  ctx : FormatContext,
  field : @ast.FieldPattern,
  indent : Int,
) -> String {
  match field.pattern {
    Some(pattern) => field.name + "为" + pattern_text(ctx, pattern, indent)
    None => field.name
  }
}

///|
fn pattern_text(
  ctx : FormatContext,
  pattern : @ast.Pattern,
  indent : Int,
) -> String {
  match pattern.kind {
    @ast.PatternKind::Wildcard => "其余"
    @ast.PatternKind::Var(name) => name
    @ast.PatternKind::Literal(literal) => literal_text(literal)
    @ast.PatternKind::Constructor(name, package_alias, patterns) => {
      if package_alias is None && (name == "Some" || name == "None") {
        if name == "None" {
          "可选：无值"
        } else if patterns.length() == 0 {
          "可选：有值"
        } else {
          "可选：有值、值为" + pattern_text(ctx, patterns[0], indent)
        }
      } else if package_alias is None && (name == "Ok" || name == "Err") {
        if name == "Ok" {
          if patterns.length() == 0 {
            "成败：成功"
          } else {
            "成败：成功、值为" + pattern_text(ctx, patterns[0], indent)
          }
        } else if patterns.length() == 0 {
          "成败：失败"
        } else {
          "成败：失败、原因为" + pattern_text(ctx, patterns[0], indent)
        }
      } else {
        let rendered : Array[String] = []
        for item in patterns {
          rendered.push(pattern_text(ctx, item, indent))
        }
        let head = qualified_type_name_text(name, package_alias)
        if rendered.length() == 0 {
          head
        } else {
          head + "：" + rendered.join("、")
        }
      }
    }
    @ast.PatternKind::ConstructorFields(name, package_alias, fields) => {
      if package_alias is None && name == "Some" {
        let value = if fields.length() > 0 {
          pattern_text(ctx, fields[0].pattern.unwrap(), indent)
        } else {
          "其余"
        }
        "可选：有值、值为" + value
      } else if package_alias is None && name == "Ok" {
        let value = if fields.length() > 0 {
          pattern_text(ctx, fields[0].pattern.unwrap(), indent)
        } else {
          "其余"
        }
        "成败：成功、值为" + value
      } else if package_alias is None && name == "Err" {
        let value = if fields.length() > 0 {
          pattern_text(ctx, fields[0].pattern.unwrap(), indent)
        } else {
          "其余"
        }
        "成败：失败、原因为" + value
      } else {
        let head = qualified_type_name_text(name, package_alias)
        if fields.length() == 0 {
          head
        } else {
          let rendered : Array[String] = []
          for field in fields {
            rendered.push(field_pattern_text(ctx, field, indent))
          }
          head + "、" + rendered.join("、")
        }
      }
    }
    @ast.PatternKind::ConstructorFieldsOpen(name, package_alias, fields) => {
      let head = qualified_type_name_text(name, package_alias)
      let rendered : Array[String] = []
      for field in fields {
        rendered.push(field_pattern_text(ctx, field, indent))
      }
      if rendered.length() == 0 {
        head + "、其余"
      } else {
        head + "、" + rendered.join("、") + "、其余"
      }
    }
    @ast.PatternKind::With(inner, bindings) => {
      let parts : Array[String] = [
        pattern_text(ctx, inner, indent),
      ]
      for binding in bindings {
        parts.push(
          binding.name + "等于" + expr_text(ctx, binding.value, indent),
        )
      }
      parts.join("、")
    }
    @ast.PatternKind::RecordTyped(name, fields) => {
      let rendered : Array[String] = []
      for field in fields {
        rendered.push(field_pattern_text(ctx, field, indent))
      }
      name + "：" + rendered.join("、")
    }
    @ast.PatternKind::Tuple(items) => {
      let rendered : Array[String] = []
      for item in items {
        rendered.push(pattern_text(ctx, item, indent))
      }
      "元组：" + rendered.join("、")
    }
    @ast.PatternKind::Array(items, has_rest) => {
      let rendered : Array[String] = []
      for item in items {
        rendered.push(pattern_text(ctx, item, indent))
      }
      if has_rest {
        rendered.push("其余")
      }
      "表：" + rendered.join("、")
    }
    @ast.PatternKind::BitString(name, inner) =>
      name + "(" + pattern_text(ctx, inner, indent) + ")"
    @ast.PatternKind::ArrayRest(before, after, binder) => {
      let rendered : Array[String] = []
      for item in before {
        rendered.push(pattern_text(ctx, item, indent))
      }
      match binder {
        Some(name) => rendered.push("其余记作" + name)
        None => rendered.push("其余")
      }
      for item in after {
        rendered.push(pattern_text(ctx, item, indent))
      }
      "表：" + rendered.join("、")
    }
    @ast.PatternKind::Map(elems, has_rest) => {
      let rendered : Array[String] = []
      for elem in elems {
        rendered.push(
          literal_text(elem.key) + "：" + pattern_text(ctx, elem.pattern, indent),
        )
      }
      if has_rest {
        rendered.push("其余")
      }
      "映射：" + rendered.join("、")
    }
    @ast.PatternKind::Record(fields, has_rest) => {
      let rendered : Array[String] = []
      for field in fields {
        rendered.push(field_pattern_text(ctx, field, indent))
      }
      if has_rest {
        rendered.push("其余")
      }
      "记录：" + rendered.join("、")
    }
    @ast.PatternKind::Range(start, end, _) => {
      let start_text = match start {
        Some(value) => expr_text(ctx, value, indent)
        None => "起点"
      }
      let end_text = match end {
        Some(value) => expr_text(ctx, value, indent)
        None => "终点"
      }
      "从" + start_text + "到" + end_text
    }
    @ast.PatternKind::Or(left, right) =>
      pattern_text(ctx, left, indent) + "或" + pattern_text(ctx, right, indent)
    @ast.PatternKind::As(inner, name) =>
      pattern_text(ctx, inner, indent) + "记作" + name
    @ast.PatternKind::Typed(inner, ty) =>
      pattern_text(ctx, inner, indent) + "（" + type_text(ty) + "）"
  }
}

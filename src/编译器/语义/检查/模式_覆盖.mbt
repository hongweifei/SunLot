///|
/// 模式覆盖分析：不可反驳性、构造子/数组/元组覆盖与缺失分支计算。

// SunLot 语义层 · 职责：模式覆盖集合计算、穷尽性检查与模式匹配表达式、语句。

///|
/// 字段模式列表是否全部不可反驳。
fn field_patterns_all_irrefutable(
  field_patterns : Array[@ast.FieldPattern],
) -> Bool {
  let mut all = true
  for field_pattern in field_patterns {
    match field_pattern.pattern {
      Some(inner) => if !pattern_irrefutable(inner) {
        all = false
      }
      None => ()
    }
  }
  all
}

///|
/// 内置构造子中文名称。
fn pattern_ctor_text(ctor : BuiltinConstructor) -> String {
  match ctor {
    OptionSome => "有值"
    OptionNone => "无值"
    ResultOk => "成功"
    ResultErr => "失败"
    FailureCtor => "报错"
  }
}

///|
/// 判断模式是否不可反驳（覆盖该类型全部值）。
fn pattern_irrefutable(pattern : @ast.Pattern) -> Bool {
  match pattern.kind {
    @ast.PatternKind::Wildcard | @ast.PatternKind::Var(_) => true
    @ast.PatternKind::Tuple(subpatterns) => patterns_all_irrefutable(subpatterns)
    @ast.PatternKind::Record(field_patterns, _) |
    @ast.PatternKind::RecordTyped(_, field_patterns) =>
      field_patterns_all_irrefutable(field_patterns)
    @ast.PatternKind::As(inner, _) => pattern_irrefutable(inner)
    @ast.PatternKind::Typed(inner, _) => pattern_irrefutable(inner)
    @ast.PatternKind::With(inner, _) => pattern_irrefutable(inner)
    @ast.PatternKind::Or(left, right) => pattern_irrefutable(left) ||
      pattern_irrefutable(right)
    _ => false
  }
}

///|
/// 判断子模式列表是否全部不可反驳。
fn patterns_all_irrefutable(patterns : Array[@ast.Pattern]) -> Bool {
  let mut all = true
  for pattern in patterns {
    if !pattern_irrefutable(pattern) {
      all = false
    }
  }
  all
}

///|
/// 收集布尔模式的覆盖结果。
fn pattern_bool_coverage(pattern : @ast.Pattern) -> (Bool, Bool) {
  match pattern.kind {
    @ast.PatternKind::Literal(@ast.Literal::Bool(value)) => if value {
      (true, false)
    } else {
      (false, true)
    }
    @ast.PatternKind::Or(left, right) => {
      let (left_true, left_false) = pattern_bool_coverage(left)
      let (right_true, right_false) = pattern_bool_coverage(right)
      (left_true || right_true, left_false || right_false)
    }
    @ast.PatternKind::As(inner, _) | @ast.PatternKind::Typed(inner, _) =>
      pattern_bool_coverage(inner)
    @ast.PatternKind::With(inner, _) => pattern_bool_coverage(inner)
    _ => (false, false)
  }
}

///|
/// 判断模式是否覆盖单元字面量。
fn pattern_unit_coverage(pattern : @ast.Pattern) -> Bool {
  match pattern.kind {
    @ast.PatternKind::Literal(@ast.Literal::Unit) => true
    @ast.PatternKind::Or(left, right) => pattern_unit_coverage(left) ||
      pattern_unit_coverage(right)
    @ast.PatternKind::As(inner, _) | @ast.PatternKind::Typed(inner, _) =>
      pattern_unit_coverage(inner)
    @ast.PatternKind::With(inner, _) => pattern_unit_coverage(inner)
    _ => false
  }
}

///|
/// 收集模式覆盖的内置构造子。
fn pattern_prelude_coverage(pattern : @ast.Pattern) -> Array[BuiltinConstructor] {
  let result : Array[BuiltinConstructor] = []
  match pattern.kind {
    @ast.PatternKind::Constructor(name, qualifier, subpatterns) => {
      match qualifier {
        None => if patterns_all_irrefutable(subpatterns) {
          match resolve_builtin_constructor(name) {
            Some(ctor) => result.push(ctor)
            None => ()
          }
        }
        Some(_) => ()
      }
    }
    @ast.PatternKind::ConstructorFields(name, qualifier, field_patterns) |
    @ast.PatternKind::ConstructorFieldsOpen(name, qualifier, field_patterns) => {
      match qualifier {
        None => if field_patterns_all_irrefutable(field_patterns) {
          match resolve_builtin_constructor(name) {
            Some(ctor) => result.push(ctor)
            None => ()
          }
        }
        Some(_) => ()
      }
    }
    @ast.PatternKind::Or(left, right) => {
      for ctor in pattern_prelude_coverage(left) {
        result.push(ctor)
      }
      for ctor in pattern_prelude_coverage(right) {
        result.push(ctor)
      }
    }
    @ast.PatternKind::As(inner, _) | @ast.PatternKind::Typed(inner, _) |
    @ast.PatternKind::With(inner, _) => {
      for ctor in pattern_prelude_coverage(inner) {
        result.push(ctor)
      }
    }
    _ => ()
  }
  result
}

///|
/// 判断构造子数组是否包含指定内置构造子。
fn contains_prelude_ctor(
  items : Array[BuiltinConstructor],
  ctor : BuiltinConstructor,
) -> Bool {
  let mut found = false
  for item in items {
    if item == ctor {
      found = true
    }
  }
  found
}

///|
/// 收集匹配指定枚举变体的模式载荷分量，并把嵌套子模式并回对应载荷位置。
fn collect_variant_payload_parts(
  pattern : @ast.Pattern,
  variant : VariantInfo,
  payload_names : Array[String],
  component_patterns : Array[Array[@ast.Pattern]],
) -> Bool {
  let matches_name = fn(name : String) -> Bool {
    map_constructor_name(name) == variant.name ||
      name == variant.display_name
  }
  match pattern.kind {
    @ast.PatternKind::Or(left, right) => {
      let matched_left = collect_variant_payload_parts(
        left, variant, payload_names, component_patterns,
      )
      let matched_right = collect_variant_payload_parts(
        right, variant, payload_names, component_patterns,
      )
      matched_left || matched_right
    }
    @ast.PatternKind::As(inner, _) | @ast.PatternKind::Typed(inner, _) |
    @ast.PatternKind::With(inner, _) =>
      collect_variant_payload_parts(
        inner, variant, payload_names, component_patterns,
      )
    @ast.PatternKind::Constructor(name, _, subpatterns) => if matches_name(name) {
      if component_patterns.length() == 0 {
        return true
      }
      if subpatterns.length() == 1 &&
        subpatterns[0].kind is @ast.PatternKind::Wildcard &&
        component_patterns.length() > 1 {
        for i in 0..<component_patterns.length() {
          component_patterns[i].push(subpatterns[0])
        }
      } else {
        for i in 0..<component_patterns.length() {
          if i < subpatterns.length() {
            component_patterns[i].push(subpatterns[i])
          } else {
            component_patterns[i].push({
              kind: @ast.PatternKind::Wildcard,
              meta: pattern.meta,
            })
          }
        }
      }
      true
    } else {
      false
    }
    @ast.PatternKind::ConstructorFields(name, _, field_patterns) |
    @ast.PatternKind::ConstructorFieldsOpen(name, _, field_patterns) =>
      if matches_name(name) {
        let assigned : Array[Bool] = []
        for _ in 0..<component_patterns.length() {
          assigned.push(false)
        }
        for field_pattern in field_patterns {
          let mut index = -1
          for i in 0..<payload_names.length() {
            if index < 0 && payload_names[i] == field_pattern.name {
              index = i
            }
          }
          if index < 0 {
            for i in 0..<component_patterns.length() {
              if index < 0 && !assigned[i] {
                index = i
              }
            }
          }
          if index >= 0 && index < component_patterns.length() {
            assigned[index] = true
            match field_pattern.pattern {
              Some(inner) => component_patterns[index].push(inner)
              None => component_patterns[index].push({
                kind: @ast.PatternKind::Wildcard,
                meta: field_pattern.meta,
              })
            }
          }
        }
        for i in 0..<component_patterns.length() {
          if !assigned[i] {
            component_patterns[i].push({
              kind: @ast.PatternKind::Wildcard,
              meta: pattern.meta,
            })
          }
        }
        true
      } else {
        false
      }
    _ => false
  }
}

///|
/// 收集表模式可证明覆盖的长度集合与开放尾部最小长度。
fn array_pattern_coverage(
  pattern : @ast.Pattern,
) -> (Bool, Int, Array[Int]) {
  match pattern.kind {
    @ast.PatternKind::Array(subpatterns, has_rest) =>
      if has_rest {
        (true, subpatterns.length(), [])
      } else if patterns_all_irrefutable(subpatterns) {
        (false, 0, [subpatterns.length()])
      } else {
        (false, 0, [])
      }
    @ast.PatternKind::ArrayRest(before, after, _) =>
      (true, before.length() + after.length(), [])
    @ast.PatternKind::Or(left, right) => {
      let (lo, lm, le) = array_pattern_coverage(left)
      let (ro, rm, re) = array_pattern_coverage(right)
      let merged : Array[Int] = []
      for len in le {
        merged.push(len)
      }
      for len in re {
        if !merged.contains(len) {
          merged.push(len)
        }
      }
      if lo && ro {
        (true, if lm < rm { lm } else { rm }, merged)
      } else if lo {
        (true, lm, merged)
      } else if ro {
        (true, rm, merged)
      } else {
        (false, 0, merged)
      }
    }
    @ast.PatternKind::As(inner, _) | @ast.PatternKind::Typed(inner, _) =>
      array_pattern_coverage(inner)
    _ => (false, 0, [])
  }
}


fn Checker::tuple_coverage_missing(
  self : Checker,
  ty : Type,
  patterns : Array[@ast.Pattern],
) -> Array[String]? {
  let elements = match self.subst.apply(ty) {
    Tuple(elements) => elements
    _ => []
  }
  if elements.length() == 0 {
    return Some(["元组模式需要通配分支"])
  }
  let component_patterns : Array[Array[@ast.Pattern]] = []
  for _ in 0..<elements.length() {
    component_patterns.push([])
  }
  let tuple_patterns : Array[@ast.Pattern] = []
  for raw_pattern in patterns {
    for pattern in flatten_or_patterns(raw_pattern) {
      match cov_tuple_components(pattern, elements.length()) {
        Some(parts) => {
          tuple_patterns.push(pattern)
          for index in 0..<parts.length() {
            component_patterns[index].push(parts[index])
          }
        }
        None => ()
      }
    }
  }
  if tuple_patterns.length() == 0 {
    return Some(["元组模式需要通配分支"])
  }
  let sample_sets : Array[Array[CovSample]] = []
  for index in 0..<elements.length() {
    let samples = self.cov_samples_for_type(
      elements[index], component_patterns[index],
    )
    if samples.length() == 0 {
      return Some(["元组模式缺少覆盖"])
    }
    sample_sets.push(samples)
  }
  let mut current : Array[Array[CovSample]] = [[]]
  for samples in sample_sets {
    let next : Array[Array[CovSample]] = []
    for prefix in current {
      for sample in samples {
        if next.length() < 256 {
          let combined = prefix.copy()
          combined.push(sample)
          next.push(combined)
        }
      }
    }
    current = next
  }
  for items in current {
    let tuple_sample = CovList(items)
    let mut covered = false
    for pattern in tuple_patterns {
      if !covered && cov_sample_matches(pattern, tuple_sample) {
        covered = true
      }
    }
    if !covered {
      return Some(["元组模式缺少覆盖"])
    }
  }
  None
}

///|
/// 计算模式覆盖缺失描述；全覆盖时返回 None。
fn Checker::missing_coverage(
  self : Checker,
  ty : Type,
  patterns : Array[@ast.Pattern],
) -> Array[String]? {
  for pattern in patterns {
    if pattern_irrefutable(pattern) {
      return None
    }
  }
  let resolved = self.subst.apply(ty)
  match resolved {
    Unit => {
      let mut covered = false
      for pattern in patterns {
        if pattern_unit_coverage(pattern) {
          covered = true
        }
      }
      if covered {
        None
      } else {
        Some(["缺少“空”的分支"])
      }
    }
    Bool => {
      let mut has_true = false
      let mut has_false = false
      for pattern in patterns {
        let (covered_true, covered_false) = pattern_bool_coverage(pattern)
        if covered_true {
          has_true = true
        }
        if covered_false {
          has_false = true
        }
      }
      let missing : Array[String] = []
      if !has_true {
        missing.push("缺少“真”分支")
      }
      if !has_false {
        missing.push("缺少“假”分支")
      }
      if missing.length() == 0 {
        None
      } else {
        Some(missing)
      }
    }
    Option(_) => {
      let covered : Array[BuiltinConstructor] = []
      for pattern in patterns {
        for ctor in pattern_prelude_coverage(pattern) {
          covered.push(ctor)
        }
      }
      let missing : Array[String] = []
      if !contains_prelude_ctor(covered, OptionSome) {
        missing.push("缺少“有值”分支")
      }
      if !contains_prelude_ctor(covered, OptionNone) {
        missing.push("缺少“无值”分支")
      }
      if missing.length() == 0 {
        None
      } else {
        Some(missing)
      }
    }
    Result(_, _) => {
      let covered : Array[BuiltinConstructor] = []
      for pattern in patterns {
        for ctor in pattern_prelude_coverage(pattern) {
          covered.push(ctor)
        }
      }
      let missing : Array[String] = []
      if !contains_prelude_ctor(covered, ResultOk) {
        missing.push("缺少“成功”分支")
      }
      if !contains_prelude_ctor(covered, ResultErr) {
        missing.push("缺少“失败”分支")
      }
      if missing.length() == 0 {
        None
      } else {
        Some(missing)
      }
    }
    Enum(id) | NamedError(id) | EnumInst(id, _) | NamedErrorInst(id, _) => {
      let info = match self.enums.get(id.key()) {
        Some(found) => found
        None => abort("内部错误：枚举信息缺失")
      }
      let args = match resolved {
        EnumInst(_, found) | NamedErrorInst(_, found) => found
        _ => []
      }
      let missing_names : Array[String] = []
      for variant in info.variants {
        let payload = self.instantiate_variant_payload(info, variant, args)
        let payload_tys : Array[Type] = []
        let payload_names : Array[String] = []
        match payload {
          UnitPayload => ()
          TuplePayload(types) => for index, ty in types {
            payload_names.push(index.to_string())
            payload_tys.push(ty)
          }
          RecordPayload(fields) => for field in fields {
            payload_names.push(field.name)
            payload_tys.push(field.ty)
          }
        }
        let component_patterns : Array[Array[@ast.Pattern]] = []
        for _ in 0..<payload_tys.length() {
          component_patterns.push([])
        }
        let mut matched = false
        for pattern in patterns {
          if collect_variant_payload_parts(
            pattern, variant, payload_names, component_patterns,
          ) {
            matched = true
          }
        }
        let mut variant_covered = matched
        if variant_covered {
          for i in 0..<payload_tys.length() {
            if self.missing_coverage(
              payload_tys[i], component_patterns[i],
            ) is Some(_) {
              variant_covered = false
            }
          }
        }
        if !variant_covered {
          missing_names.push(variant.display_name)
        }
      }
      if missing_names.length() == 0 {
        None
      } else {
        let mut text = "缺少构造子“"
        let mut first = true
        for name in missing_names {
          if !first {
            text = text + "、"
          }
          text = text + name
          first = false
        }
        text = text + "”分支"
        Some([text])
      }
    }
    ErrorType => {
      let mut covered = false
      for pattern in patterns {
        for ctor in pattern_prelude_coverage(pattern) {
          if ctor == FailureCtor {
            covered = true
          }
        }
      }
      if covered {
        None
      } else {
        Some(["错误值匹配需要“报错”分支或通配分支"])
      }
    }
    Tuple(_) => self.tuple_coverage_missing(resolved, patterns)
    Array(_) | FixedArray(_) | Bytes | Text | StringView | ArrayView(_) |
    ArrayViewMut(_) | BytesView => {
      let mut has_open = false
      let mut min_open = 0
      let exact : Array[Int] = []
      for pattern in patterns {
        let (open_found, open_min, closed_lengths) = array_pattern_coverage(pattern)
        for len in closed_lengths {
          if !exact.contains(len) {
            exact.push(len)
          }
        }
        if open_found {
          if !has_open || open_min < min_open {
            has_open = true
            min_open = open_min
          }
        }
      }
      if has_open {
        let missing : Array[Int] = []
        for len in 0..<min_open {
          if !exact.contains(len) {
            missing.push(len)
          }
        }
        if missing.length() == 0 {
          None
        } else {
          let texts : Array[String] = []
          for len in missing {
            texts.push("长度 " + len.to_string())
          }
          Some(["表模式缺少对" + join_text(texts, "、") + "的覆盖"])
        }
      } else {
        Some(["表模式匹配需要通配分支或开放尾部模式覆盖全部长度"])
      }
    }
    _ => Some(["类型“" + type_text(resolved) + "”的匹配需要通配分支"])
  }
}

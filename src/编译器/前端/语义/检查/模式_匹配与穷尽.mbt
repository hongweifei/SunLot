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
    @ast.PatternKind::ConstructorFields(name, qualifier, field_patterns) => {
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
    @ast.PatternKind::As(inner, _) | @ast.PatternKind::Typed(inner, _) => {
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
/// 收集模式覆盖的指定枚举的构造子名称。
fn Checker::collect_enum_coverage(
  self : Checker,
  pattern : @ast.Pattern,
  enum_key : String,
) -> Array[String] {
  let result : Array[String] = []
  match pattern.kind {
    @ast.PatternKind::Constructor(name, qualifier, subpatterns) => {
      if patterns_all_irrefutable(subpatterns) {
        let mapped = map_constructor_name(name)
        match self.enums.get(enum_key) {
          Some(info) => for variant in info.variants {
            if variant.name == mapped || variant.display_name == name {
              result.push(variant.name)
            }
          }
          None => match self.table.resolve_constructor(self.current_pkg, name, qualifier) {
            Found(ctor) => if ctor.enum_id.key() == enum_key {
              result.push(ctor.name)
            }
            _ => ()
          }
        }
      }
    }
    @ast.PatternKind::ConstructorFields(name, qualifier, field_patterns) => {
      if field_patterns_all_irrefutable(field_patterns) {
        let mapped = map_constructor_name(name)
        match self.enums.get(enum_key) {
          Some(info) => for variant in info.variants {
            if variant.name == mapped || variant.display_name == name {
              result.push(variant.name)
            }
          }
          None => match self.table.resolve_constructor(self.current_pkg, name, qualifier) {
            Found(ctor) => if ctor.enum_id.key() == enum_key {
              result.push(ctor.name)
            }
            _ => ()
          }
        }
      }
    }
    @ast.PatternKind::Or(left, right) => {
      for name in self.collect_enum_coverage(left, enum_key) {
        result.push(name)
      }
      for name in self.collect_enum_coverage(right, enum_key) {
        result.push(name)
      }
    }
    @ast.PatternKind::As(inner, _) | @ast.PatternKind::Typed(inner, _) => {
      for name in self.collect_enum_coverage(inner, enum_key) {
        result.push(name)
      }
    }
    _ => ()
  }
  result
}

///|
/// 判断字符串数组是否包含指定名称。
fn contains_name(items : Array[String], name : String) -> Bool {
  let mut found = false
  for item in items {
    if item == name {
      found = true
    }
  }
  found
}

///|
/// 收集表模式可证明覆盖的长度集合与开放尾部最小长度。
fn array_pattern_coverage(
  pattern : @ast.Pattern,
) -> (Bool, Int, Array[Int]) {
  match pattern.kind {
    @ast.PatternKind::Array(subpatterns, has_rest) =>
      if patterns_all_irrefutable(subpatterns) {
        if has_rest {
          (true, subpatterns.length(), [])
        } else {
          (false, 0, [subpatterns.length()])
        }
      } else {
        (false, 0, [])
      }
    @ast.PatternKind::ArrayRest(before, after, _) =>
      if patterns_all_irrefutable(before) && patterns_all_irrefutable(after) {
        (true, before.length() + after.length(), [])
      } else {
        (false, 0, [])
      }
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

enum CovSample {
  CovUnit
  CovBool(Bool)
  CovInt(Int64)
  CovChar(Char)
  CovList(Array[CovSample])
  CovOther
}

fn cov_contains_int(items : Array[Int64], value : Int64) -> Bool {
  let mut found = false
  for item in items {
    if item == value {
      found = true
    }
  }
  found
}

fn cov_contains_char(items : Array[Char], value : Char) -> Bool {
  let mut found = false
  for item in items {
    if item == value {
      found = true
    }
  }
  found
}

fn cov_contains_len(items : Array[Int], value : Int) -> Bool {
  let mut found = false
  for item in items {
    if item == value {
      found = true
    }
  }
  found
}

fn cov_collect_bound_expr(
  expr : @ast.Expr?,
  ints : Array[Int64],
  chars : Array[Char],
) -> Unit {
  match expr {
    Some(value) => match value.kind {
      @ast.ExprKind::Literal(@ast.Literal::Int(number)) =>
        ints.push(number.to_int64())
      @ast.ExprKind::Literal(@ast.Literal::Char(ch)) => chars.push(ch)
      _ => ()
    }
    None => ()
  }
}

fn cov_collect_pattern_values(
  pattern : @ast.Pattern,
  ints : Array[Int64],
  chars : Array[Char],
  lengths : Array[Int],
  mins : Array[Int],
) -> Unit {
  match pattern.kind {
    @ast.PatternKind::Literal(@ast.Literal::Int(value)) =>
      ints.push(value.to_int64())
    @ast.PatternKind::Literal(@ast.Literal::Int64(value)) =>
      ints.push(value)
    @ast.PatternKind::Literal(@ast.Literal::UInt(value)) =>
      ints.push(value.to_int64())
    @ast.PatternKind::Literal(@ast.Literal::UInt64(value)) =>
      ints.push(value.reinterpret_as_int64())
    @ast.PatternKind::Literal(@ast.Literal::Byte(value)) =>
      ints.push(value.to_int64())
    @ast.PatternKind::Literal(@ast.Literal::Char(ch)) => chars.push(ch)
    @ast.PatternKind::Range(start, finish, _) => {
      cov_collect_bound_expr(start, ints, chars)
      cov_collect_bound_expr(finish, ints, chars)
    }
    @ast.PatternKind::Tuple(subpatterns) =>
      for sub in subpatterns {
        cov_collect_pattern_values(sub, ints, chars, lengths, mins)
      }
    @ast.PatternKind::Array(subpatterns, has_rest) => {
      if has_rest {
        mins.push(subpatterns.length())
      } else {
        lengths.push(subpatterns.length())
      }
      for sub in subpatterns {
        cov_collect_pattern_values(sub, ints, chars, lengths, mins)
      }
    }
    @ast.PatternKind::ArrayRest(before, after, _) => {
      mins.push(before.length() + after.length())
      for sub in before {
        cov_collect_pattern_values(sub, ints, chars, lengths, mins)
      }
      for sub in after {
        cov_collect_pattern_values(sub, ints, chars, lengths, mins)
      }
    }
    @ast.PatternKind::Or(left, right) => {
      cov_collect_pattern_values(left, ints, chars, lengths, mins)
      cov_collect_pattern_values(right, ints, chars, lengths, mins)
    }
    @ast.PatternKind::As(inner, _) | @ast.PatternKind::Typed(inner, _) =>
      cov_collect_pattern_values(inner, ints, chars, lengths, mins)
    _ => ()
  }
}

fn cov_match_list_elements(
  patterns : Array[@ast.Pattern],
  samples : Array[CovSample],
  offset : Int,
) -> Bool {
  if offset + patterns.length() > samples.length() {
    return false
  }
  let mut index = 0
  while index < patterns.length() {
    if !cov_sample_matches(patterns[index], samples[offset + index]) {
      return false
    }
    index = index + 1
  }
  true
}

fn cov_bound_i64(expr : @ast.Expr?) -> Int64? {
  match expr {
    Some(value) => match value.kind {
      @ast.ExprKind::Literal(@ast.Literal::Int(number)) =>
        Some(number.to_int64())
      @ast.ExprKind::Literal(@ast.Literal::Int64(number)) => Some(number)
      @ast.ExprKind::Literal(@ast.Literal::Byte(number)) =>
        Some(number.to_int64())
      _ => None
    }
    None => None
  }
}

fn cov_bound_char(expr : @ast.Expr?) -> Char? {
  match expr {
    Some(value) => match value.kind {
      @ast.ExprKind::Literal(@ast.Literal::Char(ch)) => Some(ch)
      _ => None
    }
    None => None
  }
}

fn cov_sample_matches(
  pattern : @ast.Pattern,
  sample : CovSample,
) -> Bool {
  match pattern.kind {
    @ast.PatternKind::Wildcard | @ast.PatternKind::Var(_) => true
    @ast.PatternKind::As(inner, _) | @ast.PatternKind::Typed(inner, _) =>
      cov_sample_matches(inner, sample)
    @ast.PatternKind::Or(left, right) =>
      cov_sample_matches(left, sample) || cov_sample_matches(right, sample)
    @ast.PatternKind::Literal(lit) => match (lit, sample) {
      (@ast.Literal::Unit, CovUnit) => true
      (@ast.Literal::Bool(left), CovBool(right)) => left == right
      (@ast.Literal::Char(left), CovChar(right)) => left == right
      (@ast.Literal::Int(left), CovInt(right)) => left.to_int64() == right
      (@ast.Literal::Int64(left), CovInt(right)) => left == right
      (@ast.Literal::UInt(left), CovInt(right)) =>
        left.to_int64() == right
      (@ast.Literal::UInt64(left), CovInt(right)) =>
        left.reinterpret_as_int64() == right
      (@ast.Literal::Byte(left), CovInt(right)) => left.to_int64() == right
      _ => false
    }
    @ast.PatternKind::Range(start, finish, _) => match sample {
      CovInt(value) => {
        let mut ok = true
        match cov_bound_i64(start) {
          Some(bound) => if value < bound {
            ok = false
          }
          None => ok = false
        }
        match cov_bound_i64(finish) {
          Some(bound) => if value > bound {
            ok = false
          }
          None => ok = false
        }
        ok
      }
      CovChar(value) => {
        let mut ok = true
        match cov_bound_char(start) {
          Some(bound) => if value < bound {
            ok = false
          }
          None => ok = false
        }
        match cov_bound_char(finish) {
          Some(bound) => if value > bound {
            ok = false
          }
          None => ok = false
        }
        ok
      }
      _ => false
    }
    @ast.PatternKind::Tuple(subpatterns) => match sample {
      CovList(elements) =>
        elements.length() == subpatterns.length() &&
        cov_match_list_elements(subpatterns, elements, 0)
      _ => false
    }
    @ast.PatternKind::Array(subpatterns, has_rest) => match sample {
      CovList(elements) =>
        if has_rest {
          elements.length() >= subpatterns.length() &&
          cov_match_list_elements(subpatterns, elements, 0)
        } else {
          elements.length() == subpatterns.length() &&
          cov_match_list_elements(subpatterns, elements, 0)
        }
      _ => false
    }
    @ast.PatternKind::ArrayRest(before, after, _) => match sample {
      CovList(elements) =>
        elements.length() >= before.length() + after.length() &&
        cov_match_list_elements(before, elements, 0) &&
        cov_match_list_elements(
          after, elements, elements.length() - after.length(),
        )
      _ => false
    }
    _ => false
  }
}

fn cov_tuple_components(
  pattern : @ast.Pattern,
  count : Int,
) -> Array[@ast.Pattern]? {
  match pattern.kind {
    @ast.PatternKind::Tuple(subpatterns) =>
      if subpatterns.length() == count {
        Some(subpatterns)
      } else {
        None
      }
    @ast.PatternKind::As(inner, _) | @ast.PatternKind::Typed(inner, _) =>
      cov_tuple_components(inner, count)
    _ => None
  }
}

fn Checker::cov_samples_for_type(
  self : Checker,
  ty : Type,
  patterns : Array[@ast.Pattern],
) -> Array[CovSample] {
  let resolved = self.subst.apply(ty)
  let ints : Array[Int64] = [0L, 1L, -1L]
  let chars : Array[Char] = ['x']
  let lengths : Array[Int] = [0, 1, 2]
  let mins : Array[Int] = []
  for pattern in patterns {
    cov_collect_pattern_values(pattern, ints, chars, lengths, mins)
  }
  match resolved {
    Unit => [CovUnit]
    Bool => [CovBool(true), CovBool(false)]
    Int(_) | Byte => {
      let result : Array[CovSample] = []
      for value in ints {
        result.push(CovInt(value))
      }
      result
    }
    Char => {
      let candidates : Array[Char] = ['x', 'y', '0', 'a', '_']
      for ch in chars {
        if !cov_contains_char(candidates, ch) {
          candidates.push(ch)
        }
      }
      let result : Array[CovSample] = []
      for ch in candidates {
        result.push(CovChar(ch))
      }
      result
    }
    Text | StringView | Bytes | BytesView | Array(_) | FixedArray(_) |
    ArrayView(_) | ArrayViewMut(_) => {
      let elem_ty : Type = match resolved {
        Text | StringView => Char
        Bytes | BytesView => Byte
        Array(elem) | FixedArray(elem) | ArrayView(elem) |
        ArrayViewMut(elem) => elem
        _ => Char
      }
      let elem_ints : Array[Int64] = [0L, 1L]
      let elem_chars : Array[Char] = ['x', 'y', '0', '_']
      let ignored_lengths : Array[Int] = []
      let ignored_mins : Array[Int] = []
      for pattern in patterns {
        cov_collect_pattern_values(
          pattern, elem_ints, elem_chars, ignored_lengths, ignored_mins,
        )
      }
      let elem_samples : Array[CovSample] = match self.subst.apply(elem_ty) {
        Char => {
          let values : Array[CovSample] = []
          for ch in elem_chars {
            values.push(CovChar(ch))
          }
          values
        }
        Int(_) | Byte => {
          let values : Array[CovSample] = []
          for value in elem_ints {
            values.push(CovInt(value))
          }
          values
        }
        _ => [CovOther]
      }
      let all_lengths : Array[Int] = [0, 1, 2]
      for len in lengths {
        if !cov_contains_len(all_lengths, len) {
          all_lengths.push(len)
        }
      }
      let mut max_min = 0
      for min_len in mins {
        if min_len > max_min {
          max_min = min_len
        }
        if !cov_contains_len(all_lengths, min_len) {
          all_lengths.push(min_len)
        }
      }
      if !cov_contains_len(all_lengths, max_min + 1) {
        all_lengths.push(max_min + 1)
      }
      let result : Array[CovSample] = []
      for len in all_lengths {
        if len == 0 {
          result.push(CovList([]))
        } else {
          for elem_sample in elem_samples {
            let elements : Array[CovSample] = []
            for _ in 0..<len {
              elements.push(elem_sample)
            }
            result.push(CovList(elements))
          }
        }
      }
      result
    }
    Tuple(elements) => {
      let component_patterns : Array[Array[@ast.Pattern]] = []
      for _ in 0..<elements.length() {
        component_patterns.push([])
      }
      for pattern in patterns {
        match cov_tuple_components(pattern, elements.length()) {
          Some(parts) => for index in 0..<parts.length() {
            component_patterns[index].push(parts[index])
          }
          None => ()
        }
      }
      let sample_sets : Array[Array[CovSample]] = []
      for index in 0..<elements.length() {
        let samples = self.cov_samples_for_type(
          elements[index], component_patterns[index],
        )
        if samples.length() == 0 {
          return []
        }
        sample_sets.push(samples)
      }
      let mut current : Array[Array[CovSample]] = [[]]
      for samples in sample_sets {
        let next : Array[Array[CovSample]] = []
        for prefix in current {
          for sample in samples {
            if next.length() < 64 {
              let combined = prefix.copy()
              combined.push(sample)
              next.push(combined)
            }
          }
        }
        current = next
      }
      let result : Array[CovSample] = []
      for items in current {
        result.push(CovList(items))
      }
      result
    }
    _ => []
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
  for pattern in patterns {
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
      let covered : Array[String] = []
      for pattern in patterns {
        for variant_name in self.collect_enum_coverage(pattern, id.key()) {
          if !contains_name(covered, variant_name) {
            covered.push(variant_name)
          }
        }
      }
      let missing_names : Array[String] = []
      for variant in info.variants {
        if !contains_name(covered, variant.name) {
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

///|
/// 校验模式匹配穷尽性。
fn Checker::ensure_exhaustive(
  self : Checker,
  ty : Type,
  patterns : Array[@ast.Pattern],
  meta : @ast.NodeMeta,
) -> Unit raise SemanticError {
  match self.missing_coverage(ty, patterns) {
    None => ()
    Some(missing) => {
      let mut detail = ""
      let mut first = true
      for item in missing {
        if !first {
          detail = detail + "；"
        }
        detail = detail + item
        first = false
      }
      raise SemanticError(
        meta_diagnostic(
          meta, SE_NON_EXHAUSTIVE,
          "模式匹配不穷尽：" + detail,
        ),
      )
    }
  }
}


///|
/// 检查模式匹配表达式。
fn Checker::check_match_expr(
  self : Checker,
  match_expr : @ast.MatchExpr,
  expected : Type?,
  meta : @ast.NodeMeta,
) -> ExprInfo raise SemanticError {
  let scrutinee_info = self.check_expr(match_expr.scrutinee, None)
  let scrutinee_ty = self.subst.apply(scrutinee_info.ty)
  if match_expr.arms.length() == 0 {
    raise SemanticError(
      meta_diagnostic(
        meta, SE_NON_EXHAUSTIVE,
        "模式匹配至少需要一个分支",
      ),
    )
  }
  let mut effects = scrutinee_info.effects
  let patterns : Array[@ast.Pattern] = []
  let arm_resolutions : Array[MatchArmResolution] = []
  let mut arm_index = 0
  let mut unified_ty : Type? = None
  let mut all_bottom = true
  for arm in match_expr.arms {
    let saved_collector = self.pattern_case_collector
    self.pattern_case_collector = Some([])
    let bindings = self.check_pattern(arm.pattern, scrutinee_ty)
    let arm_cases = match self.pattern_case_collector {
      Some(collector) => collector
      None => []
    }
    self.pattern_case_collector = saved_collector
    arm_resolutions.push({ arm_index: arm_index, cases: arm_cases })
    arm_index = arm_index + 1
    self.scopes.push()
    self.define_pattern_bindings(bindings)
    let mut guard_effects : Array[ErrorEffect] = []
    match arm.guard_expr {
      Some(predicate) => {
        let guard_info = self.check_expr(predicate, Some(Bool))
        guard_effects = guard_info.effects
      }
      None => ()
    }
    let body_expected : Type? = match expected {
      Some(exp) => Some(exp)
      None => unified_ty
    }
    let body_info = self.check_expr(arm.body, body_expected)
    self.scopes.pop()
    effects = merge_effects(
      effects, merge_effects(guard_effects, body_info.effects),
    )
    let body_ty = self.subst.apply(body_info.ty)
    match body_ty {
      Bottom => ()
      _ => {
        all_bottom = false
        match unified_ty {
          None => unified_ty = Some(body_ty)
          Some(previous) => {
            let previous_ty = self.subst.apply(previous)
            if !self.subst.unify(previous_ty, body_ty) {
              raise SemanticError(
                type_mismatch_diag(
                  arm.body.meta, previous_ty, body_ty, "模式分支结果",
                ),
              )
            }
            unified_ty = Some(self.subst.apply(previous_ty))
          }
        }
      }
    }
    if arm.guard_expr is None {
      patterns.push(arm.pattern)
    }
  }
  self.ensure_exhaustive(scrutinee_ty, patterns, meta)
  self.record_pattern_match_resolution({
    scrutinee_type: self.subst.apply(scrutinee_ty),
    arms: arm_resolutions,
  })
  let result_ty = match expected {
    Some(exp) => if all_bottom {
      Type::Bottom
    } else {
      self.subst.apply(exp)
    }
    None => if all_bottom {
      Bottom
    } else {
      match unified_ty {
        Some(ty) => self.subst.apply(ty)
        None => Type::Bottom
      }
    }
  }
  { ty: result_ty, effects: effects }
}

///|
/// 检查模式匹配语句。
fn Checker::check_match_stmt(
  self : Checker,
  match_stmt : @ast.MatchStmt,
) -> ExprInfo raise SemanticError {
  let scrutinee_info = self.check_expr(match_stmt.scrutinee, None)
  let scrutinee_ty = self.subst.apply(scrutinee_info.ty)
  if match_stmt.arms.length() == 0 {
    raise SemanticError(
      meta_diagnostic(
        match_stmt.meta, SE_NON_EXHAUSTIVE,
        "模式匹配至少需要一个分支",
      ),
    )
  }
  let mut effects = scrutinee_info.effects
  let patterns : Array[@ast.Pattern] = []
  let arm_resolutions : Array[MatchArmResolution] = []
  let mut arm_index = 0
  let mut all_bottom = true
  for arm in match_stmt.arms {
    let saved_collector = self.pattern_case_collector
    self.pattern_case_collector = Some([])
    let bindings = self.check_pattern(arm.pattern, scrutinee_ty)
    let arm_cases = match self.pattern_case_collector {
      Some(collector) => collector
      None => []
    }
    self.pattern_case_collector = saved_collector
    arm_resolutions.push({ arm_index: arm_index, cases: arm_cases })
    arm_index = arm_index + 1
    self.scopes.push()
    self.define_pattern_bindings(bindings)
    let mut guard_effects : Array[ErrorEffect] = []
    match arm.guard_expr {
      Some(predicate) => {
        let guard_info = self.check_expr(predicate, Some(Bool))
        guard_effects = guard_info.effects
      }
      None => ()
    }
    let body_info = self.check_block(arm.body, Some(Unit))
    self.ensure_unit_result(body_info, arm.body.meta, "模式分支")
    self.scopes.pop()
    effects = merge_effects(
      effects, merge_effects(guard_effects, body_info.effects),
    )
    match self.subst.apply(body_info.ty) {
      Bottom => ()
      _ => all_bottom = false
    }
    if arm.guard_expr is None {
      patterns.push(arm.pattern)
    }
  }
  self.ensure_exhaustive(scrutinee_ty, patterns, match_stmt.meta)
  self.record_pattern_match_resolution({
    scrutinee_type: self.subst.apply(scrutinee_ty),
    arms: arm_resolutions,
  })
  {
    ty: if all_bottom { Bottom } else { Unit },
    effects: effects,
  }
}

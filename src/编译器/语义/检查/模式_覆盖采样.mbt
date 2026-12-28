///|
/// 模式覆盖采样：穷尽性检查使用的有限样本与取值收集。

enum CovSample {
  CovUnit
  CovBool(Bool)
  CovInt(Int64)
  CovChar(Char)
  CovList(Array[CovSample])
  CovCtor(String, Array[String], Array[CovSample])
  CovOther
}

///|
/// 取内置构造子在覆盖采样中的规范名称。
fn cov_builtin_ctor_sample_name(ctor : BuiltinConstructor) -> String {
  match ctor {
    OptionSome => "Some"
    OptionNone => "None"
    ResultOk => "Ok"
    ResultErr => "Err"
    FailureCtor => "报错"
  }
}

///|
/// 取构造子模式在覆盖采样中的规范名称。
fn cov_pattern_ctor_name(name : String) -> String {
  match resolve_builtin_constructor(name) {
    Some(ctor) => cov_builtin_ctor_sample_name(ctor)
    None => map_constructor_name(name)
  }
}

///|
/// 判断模式子列表是否以单个通配模式匹配整个多字段载荷。
fn cov_wildcard_payload_matches(
  patterns : Array[@ast.Pattern],
  payload_length : Int,
) -> Bool {
  patterns.length() == 1 && payload_length > 1 &&
  patterns[0].kind is @ast.PatternKind::Wildcard
}

///|
/// 按字段名列表匹配记录字段模式。
fn cov_field_patterns_match(
  field_patterns : Array[@ast.FieldPattern],
  field_names : Array[String],
  payload : Array[CovSample],
) -> Bool {
  for field_pattern in field_patterns {
    let mut index = -1
    for i in 0..<field_names.length() {
      if field_names[i] == field_pattern.name {
        index = i
      }
    }
    if index < 0 || index >= payload.length() {
      return false
    }
    match field_pattern.pattern {
      Some(inner) => if !cov_sample_matches(inner, payload[index]) {
        return false
      }
      None => ()
    }
  }
  true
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
    @ast.PatternKind::As(inner, _) | @ast.PatternKind::Typed(inner, _) |
    @ast.PatternKind::With(inner, _) =>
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
    @ast.PatternKind::BitString(_, inner) =>
      cov_sample_matches(inner, sample)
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
    @ast.PatternKind::Constructor(name, _, subpatterns) => match sample {
      CovCtor(sample_name, _, payload) =>
        cov_pattern_ctor_name(name) == sample_name &&
        (cov_wildcard_payload_matches(subpatterns, payload.length()) ||
          (subpatterns.length() == payload.length() &&
            cov_match_list_elements(subpatterns, payload, 0)))
      _ => false
    }
    @ast.PatternKind::ConstructorFields(name, _, field_patterns) => match sample {
      CovCtor(sample_name, field_names, payload) =>
        cov_pattern_ctor_name(name) == sample_name &&
        (field_patterns_all_irrefutable(field_patterns) ||
          cov_field_patterns_match(field_patterns, field_names, payload))
      _ => false
    }
    @ast.PatternKind::ConstructorFieldsOpen(name, _, field_patterns) => match sample {
      CovCtor(sample_name, field_names, payload) =>
        cov_pattern_ctor_name(name) == sample_name &&
        cov_field_patterns_match(field_patterns, field_names, payload)
      _ => false
    }
    @ast.PatternKind::Record(field_patterns, _) => match sample {
      CovCtor(_, field_names, payload) =>
        cov_field_patterns_match(field_patterns, field_names, payload)
      _ => false
    }
    @ast.PatternKind::RecordTyped(name, field_patterns) => match sample {
      CovCtor(sample_name, field_names, payload) =>
        cov_pattern_ctor_name(name) == sample_name &&
        cov_field_patterns_match(field_patterns, field_names, payload)
      _ => false
    }
    _ => false
  }
}

///|
/// 展开顶层或模式，便于元组覆盖按分支收集分量模式。
fn flatten_or_patterns(pattern : @ast.Pattern) -> Array[@ast.Pattern] {
  let result : Array[@ast.Pattern] = []
  match pattern.kind {
    @ast.PatternKind::Or(left, right) => {
      for item in flatten_or_patterns(left) {
        result.push(item)
      }
      for item in flatten_or_patterns(right) {
        result.push(item)
      }
    }
    _ => result.push(pattern)
  }
  result
}

///|
/// 展开顶层或模式，便于元组覆盖按分支收集分量模式。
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
    @ast.PatternKind::As(inner, _) | @ast.PatternKind::Typed(inner, _) |
    @ast.PatternKind::With(inner, _) =>
      cov_tuple_components(inner, count)
    _ => None
  }
}

fn Checker::cov_samples_for_type(
  self : Checker,
  ty : Type,
  patterns : Array[@ast.Pattern],
) -> Array[CovSample] {
  self.cov_samples_for_type_depth(ty, patterns, 0)
}

///|
/// 带递归深度上限的类型样本生成；递归泛型类型在达到上限后以未知样本占位。
fn Checker::cov_samples_for_type_depth(
  self : Checker,
  ty : Type,
  patterns : Array[@ast.Pattern],
  depth : Int,
) -> Array[CovSample] {
  let resolved = self.subst.apply(ty)
  match resolved {
    Refined(_, base) => return self.cov_samples_for_type_depth(base, patterns, depth)
    TypeVar(_) | GenericParam(_) => return [CovOther]
    Option(inner) => {
      let result : Array[CovSample] = [CovCtor("None", [], [])]
      let inner_samples = if depth < 4 {
        self.cov_samples_for_type_depth(inner, [], depth + 1)
      } else {
        []
      }
      let chosen : Array[CovSample] = if inner_samples.length() > 0 {
        inner_samples
      } else {
        [CovOther]
      }
      for item in chosen {
        result.push(CovCtor("Some", ["0"], [item]))
      }
      return result
    }
    Result(ok, err) => {
      let result : Array[CovSample] = []
      let ok_samples = if depth < 4 {
        self.cov_samples_for_type_depth(ok, [], depth + 1)
      } else {
        []
      }
      let chosen_ok : Array[CovSample] = if ok_samples.length() > 0 {
        ok_samples
      } else {
        [CovOther]
      }
      for item in chosen_ok {
        result.push(CovCtor("Ok", ["0"], [item]))
      }
      let err_samples = if depth < 4 {
        self.cov_samples_for_type_depth(err, [], depth + 1)
      } else {
        []
      }
      let chosen_err : Array[CovSample] = if err_samples.length() > 0 {
        err_samples
      } else {
        [CovOther]
      }
      for item in chosen_err {
        result.push(CovCtor("Err", ["0"], [item]))
      }
      return result
    }
    Enum(id) | EnumInst(id, _) | NamedError(id) | NamedErrorInst(id, _) => {
      let info = match self.enums.get(id.key()) {
        Some(found) => found
        None => return [CovOther]
      }
      let args = match resolved {
        EnumInst(_, found) | NamedErrorInst(_, found) => found
        _ => []
      }
      let result : Array[CovSample] = []
      for variant in info.variants {
        let payload = self.instantiate_variant_payload(info, variant, args)
        let names : Array[String] = []
        let payload_tys : Array[Type] = []
        match payload {
          TuplePayload(types) => for index, ty in types {
            names.push(index.to_string())
            payload_tys.push(ty)
          }
          RecordPayload(fields) => for field in fields {
            names.push(field.name)
            payload_tys.push(field.ty)
          }
          UnitPayload => ()
        }
        let samples : Array[CovSample] = []
        for payload_ty in payload_tys {
          let nested = if depth < 4 {
            self.cov_samples_for_type_depth(payload_ty, [], depth + 1)
          } else {
            []
          }
          if nested.length() > 0 {
            samples.push(nested[0])
          } else {
            samples.push(CovOther)
          }
        }
        result.push(CovCtor(map_constructor_name(variant.name), names, samples))
      }
      return if result.length() > 0 {
        result
      } else {
        [CovOther]
      }
    }
    Struct(id) | StructInst(id, _) => {
      let info = match self.structs.get(id.key()) {
        Some(found) => found
        None => return [CovOther]
      }
      let args = match resolved {
        StructInst(_, found) => found
        _ => []
      }
      let fields = self.instantiate_struct_fields(info, args)
      let names : Array[String] = []
      let samples : Array[CovSample] = []
      for field in fields {
        names.push(field.name)
        let nested = if depth < 4 {
          self.cov_samples_for_type_depth(field.ty, [], depth + 1)
        } else {
          []
        }
        if nested.length() > 0 {
          samples.push(nested[0])
        } else {
          samples.push(CovOther)
        }
      }
      return [CovCtor(map_constructor_name(info.id.name), names, samples)]
    }
    _ => ()
  }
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
      for raw_pattern in patterns {
        for pattern in flatten_or_patterns(raw_pattern) {
          match cov_tuple_components(pattern, elements.length()) {
            Some(parts) => for index in 0..<parts.length() {
              component_patterns[index].push(parts[index])
            }
            None => ()
          }
        }
      }
      let sample_sets : Array[Array[CovSample]] = []
      for index in 0..<elements.length() {
        let samples = if depth < 4 {
          self.cov_samples_for_type_depth(
            elements[index], component_patterns[index], depth + 1,
          )
        } else {
          []
        }
        if samples.length() == 0 {
          sample_sets.push([CovOther])
        } else {
          sample_sets.push(samples)
        }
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
    _ => [CovOther]
  }
}

///|
/// 模式覆盖采样：穷尽性检查使用的有限样本与取值收集。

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

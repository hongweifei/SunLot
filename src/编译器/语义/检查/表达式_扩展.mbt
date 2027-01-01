// SunLot 语义层 · 职责：列表推导、数组展开、正则匹配与折叠循环表达式的检查。

///|
/// 跳过字符类 `[...]`，返回 `]` 之后的位置；未闭合时返回文本末尾。
fn regex_skip_class(chars : Array[Char], start : Int) -> Int {
  let mut index = start + 1
  if index < chars.length() && chars[index] == '^' {
    index = index + 1
  }
  // 首个 `]` 视为字面字符
  if index < chars.length() && chars[index] == ']' {
    index = index + 1
  }
  while index < chars.length() {
    if chars[index] == '\\' {
      index = index + 2
    } else if chars[index] == ']' {
      return index + 1
    } else {
      index = index + 1
    }
  }
  chars.length()
}

///|
/// 跳过转义序列，返回其后的位置；`\xHH` 与 `\uHHHH` 按整体跳过。
fn regex_skip_escape(chars : Array[Char], start : Int) -> Int {
  let mut index = start + 2
  if index - 1 >= chars.length() {
    return chars.length()
  }
  match chars[start + 1] {
    'x' => {
      let mut count = 0
      while count < 2 && index < chars.length() {
        index = index + 1
        count = count + 1
      }
      index
    }
    'u' => {
      let mut count = 0
      while count < 4 && index < chars.length() {
        index = index + 1
        count = count + 1
      }
      index
    }
    _ => index
  }
}

///|
/// 去掉整体包裹的一层括号（如 `^(.)$` 的内层 `(.）`），非整体包裹时原样返回。
fn regex_strip_outer_group(chars : Array[Char]) -> Array[Char] {
  if chars.length() < 2 || chars[0] != '(' || chars[chars.length() - 1] != ')' {
    return chars
  }
  let mut depth = 0
  let mut index = 0
  while index < chars.length() {
    let current = chars[index]
    if current == '\\' {
      index = index + 2
      continue
    }
    if current == '[' {
      index = regex_skip_class(chars, index)
      continue
    }
    if current == '(' {
      depth = depth + 1
    } else if current == ')' {
      depth = depth - 1
      if depth == 0 && index != chars.length() - 1 {
        return chars
      }
    }
    index = index + 1
  }
  let inner : Array[Char] = []
  let mut cursor = 1
  while cursor < chars.length() - 1 {
    inner.push(chars[cursor])
    cursor = cursor + 1
  }
  inner
}

///|
/// 判断正则子模式是否恰好匹配一个字符：单字面字符、单个字符类 `[...]`、`.`、
/// 单字符转义（`\d`、`\w`、`\s`、`\xHH`、`\uHHHH`），以及整体包裹一层的
/// 同类片段（`(.)`、`^.$`）为真；含量词、交替或多于一个原子的片段为假；
/// 无法判定时也为假。
fn regex_fragment_single_char(pattern : String) -> Bool {
  let chars = pattern.to_array()
  let mut begin = 0
  let mut finish = chars.length()
  // 行首/行尾锚点为零宽断言
  if begin < finish && chars[begin] == '^' {
    begin = begin + 1
  }
  if finish > begin && chars[finish - 1] == '$' {
    finish = finish - 1
  }
  let trimmed : Array[Char] = []
  let mut cursor = begin
  while cursor < finish {
    trimmed.push(chars[cursor])
    cursor = cursor + 1
  }
  let body = regex_strip_outer_group(trimmed)
  let mut index = 0
  let mut atoms = 0
  while index < body.length() {
    let current = body[index]
    if current == '(' || current == ')' || current == '|' {
      return false
    }
    if current == '*' || current == '+' || current == '?' || current == '{' {
      return false
    }
    if current == '^' || current == '$' {
      index = index + 1
      continue
    }
    if current == '[' {
      index = regex_skip_class(body, index)
    } else if current == '\\' {
      index = regex_skip_escape(body, index)
    } else {
      index = index + 1
    }
    atoms = atoms + 1
    if atoms > 1 {
      return false
    }
  }
  atoms == 1
}

fn Checker::iterable_binding_types(
  self : Checker,
  source_ty : Type,
  pattern_count : Int,
  meta : @ast.NodeMeta,
) -> Array[Type] raise SemanticError {
  match source_ty {
    Array(elem) | FixedArray(elem) | ArrayView(elem) | ArrayViewMut(elem) => {
      if pattern_count == 2 {
        [signed_int(Bits32), self.subst.apply(elem)]
      } else {
        [self.subst.apply(elem)]
      }
    }
    Text | StringView => if pattern_count == 2 {
      [signed_int(Bits32), Char]
    } else {
      [Char]
    }
    Bytes | BytesView => if pattern_count == 2 {
      [signed_int(Bits32), Byte]
    } else {
      [Byte]
    }
    Map(key, value) => {
      if pattern_count == 2 {
        [self.subst.apply(key), self.subst.apply(value)]
      } else {
        [self.subst.apply(Tuple([key, value]))]
      }
    }
    Range(inner) => if pattern_count == 2 {
      [signed_int(Bits32), self.subst.apply(inner)]
    } else {
      [self.subst.apply(inner)]
    }
    EnumInst(id, args) if is_core_iter_type(id) =>
      if args.length() > 0 {
        [self.subst.apply(args[0])]
      } else {
        [self.fresh_var()]
      }
    Enum(id) if is_core_iter_type(id) =>
      [self.fresh_var()]
    StructInst(id, args) if id.pkg == "moonbitlang/core/builtin" &&
      (id.name == "Iter2" || id.display_name == "Iter2" ||
        id.name == "Iterator2" || id.display_name == "Iterator2") =>
      if pattern_count == 2 {
        if args.length() >= 2 {
          [self.subst.apply(args[0]), self.subst.apply(args[1])]
        } else {
          [signed_int(Bits32), self.fresh_var()]
        }
      } else {
        [self.subst.apply(Tuple([
          if args.length() > 0 { args[0] } else { signed_int(Bits32) },
          if args.length() > 1 { args[1] } else { self.fresh_var() },
        ]))]
      }
    Struct(id) if id.pkg == "moonbitlang/core/builtin" &&
      (id.name == "Iter2" || id.display_name == "Iter2" ||
        id.name == "Iterator2" || id.display_name == "Iterator2") =>
      if pattern_count == 2 {
        [signed_int(Bits32), self.fresh_var()]
      } else {
        [Tuple([signed_int(Bits32), self.fresh_var()])]
      }
    TypeVar(_) => {
      let elem = self.fresh_var()
      let _ = self.subst.unify(source_ty, Array(elem))
      [elem]
    }
    other => {
      let method_name = if pattern_count == 2 { "iter2" } else { "iter" }
      match self.resolve_iterable_method(other, method_name) {
        Some(result_ty) => match self.subst.apply(result_ty) {
          EnumInst(id, args) if id.pkg == "moonbitlang/core/builtin" &&
            (id.name == "Iter" || id.display_name == "Iter" ||
              id.name == "Iterator" || id.display_name == "Iterator") =>
            if args.length() > 0 {
              [self.subst.apply(args[0])]
            } else {
              [self.fresh_var()]
            }
          StructInst(id, args) if id.pkg == "moonbitlang/core/builtin" &&
            (id.name == "Iter2" || id.display_name == "Iter2" ||
              id.name == "Iterator2" || id.display_name == "Iterator2") =>
            if pattern_count == 2 {
              if args.length() >= 2 {
                [self.subst.apply(args[0]), self.subst.apply(args[1])]
              } else {
                [signed_int(Bits32), self.fresh_var()]
              }
            } else {
              [Tuple([
                if args.length() > 0 { self.subst.apply(args[0]) } else { signed_int(Bits32) },
                if args.length() > 1 { self.subst.apply(args[1]) } else { self.fresh_var() },
              ])]
            }
          Enum(id) if id.pkg == "moonbitlang/core/builtin" &&
            (id.name == "Iter" || id.display_name == "Iter" ||
              id.name == "Iterator" || id.display_name == "Iterator") =>
            [self.fresh_var()]
          Struct(id) if id.pkg == "moonbitlang/core/builtin" &&
            (id.name == "Iter2" || id.display_name == "Iter2" ||
              id.name == "Iterator2" || id.display_name == "Iterator2") =>
            if pattern_count == 2 {
              [signed_int(Bits32), self.fresh_var()]
            } else {
              [Tuple([signed_int(Bits32), self.fresh_var()])]
            }
          _ => raise SemanticError(
            meta_diagnostic(
              meta, SE_TYPE_MISMATCH,
              "遍历协议方法“" + method_name + "”必须返回迭代器类型，实际为“" +
              type_text(self.subst.apply(result_ty)) + "”",
            ),
          )
        }
        None => match self.resolve_next_protocol_element(other) {
          Some(elem) => if pattern_count == 2 {
            [signed_int(Bits32), self.subst.apply(elem)]
          } else {
            [self.subst.apply(elem)]
          }
          None => raise SemanticError(
            meta_diagnostic(
              meta, SE_TYPE_MISMATCH,
              "遍历表达式类型必须为数组、定长数组或映射，实际为“" +
              type_text(other) + "”",
            ),
          )
        }
      }
    }
  }
}

///|
/// 解析自定义 `next` 遍历协议：类型带有返回可选值的 `next` 方法时取载荷类型。
fn Checker::resolve_next_protocol_element(
  self : Checker,
  source_ty : Type,
) -> Type? {
  let key = type_identity_key(source_ty) + "::next"
  let impl_info = match self.impl_methods.get(key) {
    Some(found) => found
    None => return None
  }
  let mut func_type = impl_info.func_type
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
  }
  if func_type.params.length() > 0 {
    let _ = self.subst.unify(func_type.params[0], source_ty)
  }
  match self.subst.apply(func_type.ret) {
    Option(elem) => Some(elem)
    _ => None
  }
}

///|
/// 按类型与方法名查找并实例化 `iter`/`iter2` 遍历协议方法；
/// 接收者类型实参按当前具体类型统一，返回实例化后的结果类型。
fn Checker::resolve_iterable_method(
  self : Checker,
  source_ty : Type,
  method_name : String,
) -> Type? {
  let key = type_identity_key(source_ty) + "::" + method_name
  match self.impl_methods.get(key) {
    Some(impl_info) => {
      let mut func_type = impl_info.func_type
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
      }
      if func_type.params.length() > 0 {
        let _ = self.subst.unify(func_type.params[0], source_ty)
      }
      Some(self.subst.apply(func_type.ret))
    }
    None => None
  }
}

fn Checker::check_list_comprehension(
  self : Checker,
  comp : @ast.ListComprehensionExpr,
  expected : Type?,
) -> ExprInfo raise SemanticError {
  let source_info = self.check_expr(comp.source, None)
  let source_ty = self.subst.apply(source_info.ty)
  let binding_types = self.iterable_binding_types(
    source_ty, comp.patterns.length(), comp.meta,
  )
  self.scopes.push()
  for i in 0..<comp.patterns.length() {
    let ty = if i < binding_types.length() {
      binding_types[i]
    } else if binding_types.length() == 1 {
      binding_types[0]
    } else {
      self.fresh_var()
    }
    let bindings = self.check_pattern(comp.patterns[i], ty)
    self.define_pattern_bindings(bindings)
  }
  let mut effects = source_info.effects
  match comp.filter {
    Some(filter_expr) => {
      let guard_info = self.check_expr(filter_expr, Some(Bool))
      match self.subst.apply(guard_info.ty) {
        Bool | TypeVar(_) => ()
        other => raise SemanticError(
          meta_diagnostic(
            filter_expr.meta, SE_TYPE_MISMATCH,
            "列表推导过滤条件必须为真伪类型，实际为“" +
            type_text(other) + "”",
          ),
        )
      }
      effects = merge_effects(effects, guard_info.effects)
    }
    None => ()
  }
  let expected_elem : Type? = match expected {
    Some(exp) => match self.subst.apply(exp) {
      Array(inner) => Some(inner)
      found if is_json_enum(found) => Some(found)
      TypeVar(_) => {
        let inner = self.fresh_var()
        let _ = self.subst.unify(exp, Array(inner))
        Some(self.subst.apply(inner))
      }
      _ => None
    }
    None => None
  }
  let body_info = self.check_expr(comp.body, expected_elem)
  let body_ty = self.subst.apply(body_info.ty)
  effects = merge_effects(effects, body_info.effects)
  self.scopes.pop()
  let json_result = match expected {
    Some(exp) => is_json_enum(self.subst.apply(exp))
    None => false
  }
  if json_result {
    { ty: self.subst.apply(match expected {
      Some(exp) => exp
      None => Array(body_ty)
    }), effects }
  } else {
    { ty: Array(body_ty), effects }
  }
}

fn Checker::check_array_spread_literal(
  self : Checker,
  lit : @ast.ArraySpreadLiteral,
  expected : Type?,
) -> ExprInfo raise SemanticError {
  // 期望类型为文本或字节串时，`[..a, ..b]` 是文本或字节串拼接，结果取期望类型本身。
  let text_expected : Type? = match expected {
    Some(exp) => match self.subst.apply(exp) {
      Text => Some(Text)
      StringView => Some(StringView)
      Bytes => Some(Bytes)
      BytesView => Some(BytesView)
      _ => None
    }
    None => None
  }
  let mut elem_ty : Type = match expected {
    Some(Array(t)) | Some(FixedArray(t)) => self.subst.apply(t)
    _ => self.fresh_var()
  }
  let mut effects : Array[ErrorEffect] = []
  for element in lit.elements {
    match element {
      @ast.ArraySpreadElem::Item(expr) => {
        let info = self.check_expr(expr, Some(elem_ty))
        effects = merge_effects(effects, info.effects)
        let actual = self.subst.apply(info.ty)
        if !self.subst.unify(elem_ty, actual) {
          raise SemanticError(
            meta_diagnostic(
              expr.meta, SE_TYPE_MISMATCH,
              "数组展开字面量元素类型不一致：“" + type_text(elem_ty) +
              "”与“" + type_text(actual) + "”",
            ),
          )
        }
        elem_ty = self.subst.apply(elem_ty)
      }
      @ast.ArraySpreadElem::Spread(expr) => {
        let info = self.check_expr(expr, None)
        effects = merge_effects(effects, info.effects)
        let spread_ty = self.subst.apply(info.ty)
        let spread_elem = match spread_ty {
          Array(t) | FixedArray(t) | ArrayView(t) => self.subst.apply(t)
          // 文本展开按字符序列参与数组字面量（`[..padding, ..self]` 得到 `String`）。
          Text | StringView => Char
          Bytes | BytesView => Byte
          other => raise SemanticError(
            meta_diagnostic(
              expr.meta, SE_TYPE_MISMATCH,
              "数组展开项必须为数组类型，实际为“" +
              type_text(other) + "”",
            ),
          )
        }
        if !self.subst.unify(elem_ty, spread_elem) {
          raise SemanticError(
            meta_diagnostic(
              expr.meta, SE_TYPE_MISMATCH,
              "数组展开项元素类型不一致：“" + type_text(elem_ty) +
              "”与“" + type_text(spread_elem) + "”",
            ),
          )
        }
        elem_ty = self.subst.apply(elem_ty)
      }
    }
  }
  let result_ty = if lit.is_fixed {
    @sem.Type::FixedArray(elem_ty)
  } else {
    match text_expected {
      Some(found) => found
      None => @sem.Type::Array(elem_ty)
    }
  }
  { ty: result_ty, effects }
}

fn Checker::check_regex_match(
  self : Checker,
  rm : @ast.RegexMatchExpr,
) -> ExprInfo raise SemanticError {
  let info = self.check_expr(rm.expr, Some(Text))
  let subject = self.subst.apply(info.ty)
  match subject {
    Text | StringView | TypeVar(_) => ()
    other => raise SemanticError(
      meta_diagnostic(
        rm.expr.meta, SE_TYPE_MISMATCH,
        "正则匹配对象必须为文本类型，实际为“" + type_text(other) + "”",
      ),
    )
  }
  for binding in rm.bindings {
    match binding.binder {
      Some(name) => {
        let symbol = self.make_pattern_symbol(name, @sem.Type::Text, binding.meta)
        if !self.scopes.define(symbol) {
          raise SemanticError(
            meta_diagnostic(
              binding.meta, SE_DUPLICATE_DEFINITION,
              "正则匹配绑定“" + name + "”重复定义",
            ),
          )
        }
      }
      None => ()
    }
  }
  { ty: Bool, effects: info.effects }
}

fn Checker::check_lex_match(
  self : Checker,
  lm : @ast.LexMatchExpr,
  expected : Type?,
) -> ExprInfo raise SemanticError {
  let subject_info = if lm.streaming {
    self.check_expr(lm.subject, None)
  } else {
    self.check_expr(lm.subject, Some(Text))
  }
  let subject_ty = self.subst.apply(subject_info.ty)
  let binding_ty = if lm.streaming {
    @sem.Type::StringView
  } else {
    match subject_ty {
      Text | StringView | TypeVar(_) => subject_ty
      other => raise SemanticError(
        meta_diagnostic(
          lm.subject.meta, SE_TYPE_MISMATCH,
          "词法扫描对象必须为文本类型，实际为“" + type_text(other) + "”",
        ),
      )
    }
  }
  if lm.cases.length() == 0 {
    raise SemanticError(
      meta_diagnostic(lm.meta, SE_NON_EXHAUSTIVE, "词法扫描至少需要一个分支"),
    )
  }
  let mut effects = subject_info.effects
  let mut unified_ty : Type? = None
  let mut all_bottom = true
  for case in lm.cases {
    self.scopes.push()
    match case.after_name {
      Some(name) => {
        let symbol = self.make_pattern_symbol(name, binding_ty, case.meta)
        if !self.scopes.define(symbol) {
          raise SemanticError(
            meta_diagnostic(
              case.meta, SE_DUPLICATE_DEFINITION,
              "词法扫描绑定“" + name + "”重复定义",
            ),
          )
        }
      }
      None => ()
    }
    for capture in case.captures {
      // 单字符捕获绑定为字符（MoonBit 规则），其余形态按文本/文本视图。
      let capture_ty = if regex_fragment_single_char(capture.pattern) {
        Type::Char
      } else {
        binding_ty
      }
      let symbol = self.make_pattern_symbol(
        capture.name, capture_ty, capture.meta,
      )
      if !self.scopes.define(symbol) {
        raise SemanticError(
          meta_diagnostic(
            capture.meta, SE_DUPLICATE_DEFINITION,
            "词法扫描绑定“" + capture.name + "”重复定义",
          ),
        )
      }
    }
    let body_expected : Type? = match expected {
      Some(exp) => Some(exp)
      None => unified_ty
    }
    let body_info = self.check_expr(case.body, body_expected)
    self.scopes.pop()
    effects = merge_effects(effects, body_info.effects)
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
                  case.body.meta, previous_ty, body_ty, "词法扫描分支结果",
                ),
              )
            }
            unified_ty = Some(self.subst.apply(previous_ty))
          }
        }
      }
    }
  }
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

fn Checker::check_fold_loop(
  self : Checker,
  fold : @ast.FoldLoopExpr,
  expected : Type?,
) -> ExprInfo raise SemanticError {
  let source_info = self.check_expr(fold.source, None)
  let source_ty = self.subst.apply(source_info.ty)
  let pattern_count = if fold.indexed { 2 } else { 1 }
  let binding_types = self.iterable_binding_types(
    source_ty, pattern_count, fold.meta,
  )
  self.scopes.push()
  let mut effects = source_info.effects
  let accumulator_types : Array[Type] = []
  for acc in fold.accumulators {
    let init_info = self.check_expr(acc.init, None)
    effects = merge_effects(effects, init_info.effects)
    let init_ty = self.subst.apply(init_info.ty)
    accumulator_types.push(init_ty)
    let symbol = make_symbol(
      self.current_pkg,
      acc.name,
      acc.name,
      LocalVariable(true),
      @ast.Visibility::Public,
      acc.meta,
      Some(init_ty),
    )
    if !self.scopes.define(symbol) {
      raise SemanticError(
        meta_diagnostic(
          acc.meta, SE_DUPLICATE_DEFINITION,
          "折叠循环累加名称“" + acc.name + "”重复定义",
        ),
      )
    }
  }
  if self.subst.apply(source_ty) is Map(_, _) {
    // Map 键值绑定保留给单模式（元组）或未来双模式扩展。
  }
  let pattern_ty = if binding_types.length() == 1 {
    binding_types[0]
  } else {
    Tuple(binding_types)
  }
  let bindings = self.check_pattern(fold.pattern, pattern_ty)
  self.define_pattern_bindings(bindings)
  let result_target : Type = match expected {
    Some(found) => self.subst.apply(found)
    None => self.fresh_var()
  }
  self.loop_result_types.push(result_target)
  self.break_value_flags.push(false)
  self.active_loop_labels.push(None)
  self.active_loop_result_indices.push(self.loop_result_types.length() - 1)
  self.active_loop_state_types.push(accumulator_types)
  self.loop_depth = self.loop_depth + 1
  let body_info = self.check_block(fold.body, Some(Unit))
  // 步进项：每轮体结束后把累加名称更新为该表达式值；名称须对应已有累加器，
  // 表达式按对应累加器类型检查（作用域同时含元素模式绑定与全部累加名称）。
  for step in fold.steps {
    let mut target_ty : Type? = None
    for i in 0..<fold.accumulators.length() {
      if fold.accumulators[i].name == step.name {
        target_ty = Some(accumulator_types[i])
      }
    }
    match target_ty {
      Some(acc_ty) => {
        let step_info = self.check_expr(step.value, Some(acc_ty))
        effects = merge_effects(effects, step_info.effects)
        let actual = self.subst.apply(step_info.ty)
        let expected = self.subst.apply(acc_ty)
        if !self.subst.unify(actual, expected) {
          raise SemanticError(
            type_mismatch_diag(step.meta, expected, actual, "折叠循环步进"),
          )
        }
      }
      None => raise SemanticError(
        meta_diagnostic(
          step.meta, SE_UNDEFINED_NAME,
          "折叠循环步进名称“" + step.name + "”未对应任何累加名称",
        ),
      )
    }
  }
  self.loop_depth = self.loop_depth - 1
  effects = merge_effects(effects, body_info.effects)
  let mut result_ty = self.subst.apply(result_target)
  let saw_break = match self.break_value_flags.pop() {
    Some(flag) => flag
    None => false
  }
  match fold.else_block {
    Some(block) => {
      let result_info = self.check_block(block, Some(result_target))
      effects = merge_effects(effects, result_info.effects)
      let actual = self.subst.apply(result_info.ty)
      let target = self.subst.apply(result_target)
      if !type_equal(actual, Bottom) && !self.subst.unify(actual, target) {
        raise SemanticError(
          type_mismatch_diag(block.meta, target, actual, "折叠循环无跳出分支"),
        )
      }
      result_ty = self.subst.apply(result_target)
    }
    None => {
      if !saw_break {
        let target = self.subst.apply(result_target)
        if !self.subst.unify(target, Unit) {
          raise SemanticError(
            type_mismatch_diag(fold.meta, target, Unit, "折叠循环结果"),
          )
        }
        result_ty = self.subst.apply(result_target)
      }
    }
  }
  ignore(self.loop_result_types.pop())
  ignore(self.active_loop_labels.pop())
  ignore(self.active_loop_result_indices.pop())
  ignore(self.active_loop_state_types.pop())
  self.scopes.pop()
  { ty: result_ty, effects }
}

fn Checker::check_literal_regex(
  self : Checker,
  pattern : String,
) -> ExprInfo {
  let _ = pattern
  { ty: Regex, effects: [] }
}

fn Checker::check_for_loop(
  self : Checker,
  state_loop : @ast.ForLoopExpr,
  expected : Type?,
) -> ExprInfo raise SemanticError {
  self.scopes.push()
  let mut effects : Array[ErrorEffect] = []
  let state_types : Array[Type] = []
  for binding in state_loop.bindings {
    let init_info = self.check_expr(binding.init, None)
    effects = merge_effects(effects, init_info.effects)
    let init_ty = self.subst.apply(init_info.ty)
    state_types.push(init_ty)
    let symbol = make_symbol(
      self.current_pkg,
      binding.name,
      binding.name,
      LocalVariable(true),
      @ast.Visibility::Public,
      binding.meta,
      Some(init_ty),
    )
    if !self.scopes.define(symbol) {
      raise SemanticError(
        meta_diagnostic(
          binding.meta, SE_DUPLICATE_DEFINITION,
          "循环绑定名称“" + binding.name + "”重复定义",
        ),
      )
    }
  }
  match state_loop.condition {
    Some(condition) => {
      let cond_effects = self.check_condition(condition)
      effects = merge_effects(effects, cond_effects)
    }
    None => ()
  }
  let result_ty = match expected {
    Some(found) => self.subst.apply(found)
    None => self.fresh_var()
  }
  self.loop_result_types.push(result_ty)
  self.break_value_flags.push(false)
  self.active_loop_labels.push(state_loop.label)
  self.active_loop_result_indices.push(self.loop_result_types.length() - 1)
  self.active_loop_state_types.push(state_types)
  self.loop_depth = self.loop_depth + 1
  let body_info = self.check_block(state_loop.body, Some(Unit))
  self.loop_depth = self.loop_depth - 1
  let saw_break = match self.break_value_flags.pop() {
    Some(flag) => flag
    None => false
  }
  ignore(self.loop_result_types.pop())
  let body_ty = self.subst.apply(body_info.ty)
  effects = merge_effects(effects, body_info.effects)
  let mut final_ty = self.subst.apply(result_ty)
  match state_loop.else_block {
    Some(block) => {
      let else_info = self.check_block(block, Some(result_ty))
      effects = merge_effects(effects, else_info.effects)
      let actual = self.subst.apply(else_info.ty)
      let target = self.subst.apply(result_ty)
      if !type_equal(actual, Bottom) && !self.subst.unify(actual, target) {
        raise SemanticError(
          type_mismatch_diag(block.meta, target, actual, "无跳出分支"),
        )
      }
      final_ty = self.subst.apply(result_ty)
    }
    None => if !saw_break {
      if type_equal(body_ty, Bottom) {
        final_ty = Bottom
      } else {
        let target = self.subst.apply(result_ty)
        if !self.subst.unify(target, Unit) {
          raise SemanticError(
            type_mismatch_diag(state_loop.meta, target, Unit, "循环结果"),
          )
        }
        final_ty = self.subst.apply(result_ty)
      }
    }
  }
  ignore(self.active_loop_labels.pop())
  ignore(self.active_loop_result_indices.pop())
  ignore(self.active_loop_state_types.pop())
  self.scopes.pop()
  { ty: final_ty, effects }
}

fn Checker::check_iter_literal(
  self : Checker,
  elements : Array[@ast.Expr],
  expected : Type?,
  meta : @ast.NodeMeta,
) -> ExprInfo raise SemanticError {
  let elem_ty = match expected {
    Some(found) => match self.subst.apply(found) {
      EnumInst(id, args) if is_core_iter_type(id) =>
        if args.length() > 0 { args[0] } else { self.fresh_var() }
      Enum(id) if is_core_iter_type(id) =>
        self.fresh_var()
      _ => self.fresh_var()
    }
    None => self.fresh_var()
  }
  let mut effects : Array[ErrorEffect] = []
  for element in elements {
    let info = self.check_expr(element, Some(elem_ty))
    let actual = self.subst.apply(info.ty)
    if !self.subst.unify(actual, self.subst.apply(elem_ty)) {
      raise SemanticError(
        type_mismatch_diag(element.meta, self.subst.apply(elem_ty), actual, "迭代字面量"),
      )
    }
    effects = merge_effects(effects, info.effects)
  }
  let iter_id = NamedTypeId::{
    pkg: "moonbitlang/core/builtin",
    name: "Iter",
    display_name: "Iter",
  }
  let result_ty = Type::EnumInst(iter_id, [self.subst.apply(elem_ty)])
  let _ = meta
  { ty: result_ty, effects: effects }
}

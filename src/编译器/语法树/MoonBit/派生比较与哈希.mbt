///|
/// 派生比较与哈希：Eq/Compare/Hash 的字段与载荷表达式。


///|
/// 构造字段相等表达式。
fn derive_field_equal(
  field : String,
  type_expr : @ast.TypeExpr,
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  let self_value = derive_member(derive_self(meta), field, meta)
  let other_value = derive_member(derive_other(meta), field, meta)
  derive_payload_equal(self_value, other_value, type_expr, meta)
}

///|
/// 构造字段比较表达式，按升序返回 -1、0 或 1。
fn derive_field_compare(
  field : String,
  type_expr : @ast.TypeExpr,
  rest : @ast.Expr,
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  let self_value = derive_member(derive_self(meta), field, meta)
  let other_value = derive_member(derive_other(meta), field, meta)
  derive_payload_compare(self_value, other_value, type_expr, rest, meta)
}

///|
/// 构造字段哈希表达式。
fn derive_field_hash(
  field : String,
  acc : @ast.Expr,
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  let hashed = derive_field_method(field, "hash", meta)
  let combined = derive_binary(
    @ast.BinaryOp::Add,
    derive_binary(@ast.BinaryOp::Mul, acc, derive_int(31, meta), meta),
    hashed,
    meta,
  )
  combined
}


///|
/// 取枚举构造子的载荷类型列表。
fn derive_variant_payload_types(
  variant : @ast.EnumVariantDecl,
) -> Array[@ast.TypeExpr] {
  match variant.payload {
    @ast.EnumPayload::Unit => []
    @ast.EnumPayload::Tuple(types) => types
    @ast.EnumPayload::Record(fields) => {
      let result : Array[@ast.TypeExpr] = []
      for field in fields {
        result.push(field.type_expr)
      }
      result
    }
  }
}

///|
/// 构造两个载荷值的相等表达式。
fn derive_payload_equal(
  left : @ast.Expr,
  right : @ast.Expr,
  type_expr : @ast.TypeExpr,
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  match type_expr.kind {
    @ast.TypeKind::Tuple(items) => {
      let mut condition = derive_bool(true, meta)
      for i in 0..<items.length() {
        condition = derive_binary(
          @ast.BinaryOp::And,
          condition,
          derive_payload_equal(
            derive_tuple_item(left, i, meta),
            derive_tuple_item(right, i, meta),
            items[i], meta,
          ),
          meta,
        )
      }
      condition
    }
    _ => if derive_scalar_type(derive_type_name(type_expr)) {
      derive_binary(@ast.BinaryOp::Eq, left, right, meta)
    } else {
      derive_method_call(left, "equal", [right], meta)
    }
  }
}

///|
/// 构造两个载荷值的三路比较表达式，并在相等时继续比较后续字段。
fn derive_payload_compare(
  left : @ast.Expr,
  right : @ast.Expr,
  type_expr : @ast.TypeExpr,
  rest : @ast.Expr,
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  match type_expr.kind {
    @ast.TypeKind::Tuple(items) => {
      let mut result = rest
      for k in 0..<items.length() {
        let i = items.length() - 1 - k
        result = derive_payload_compare(
          derive_tuple_item(left, i, meta),
          derive_tuple_item(right, i, meta),
          items[i], result, meta,
        )
      }
      result
    }
    _ => if derive_ordered_scalar(derive_type_name(type_expr)) ||
      derive_type_name(type_expr) == "Bool" {
      // 布尔没有大小关系，先映射为序号再比较；其余标量直接比较。
      let (left_rank, right_rank) = if derive_type_name(type_expr) == "Bool" {
        (derive_bool_rank(left, meta), derive_bool_rank(right, meta))
      } else {
        (left, right)
      }
      let less = derive_binary(@ast.BinaryOp::Lt, left_rank, right_rank, meta)
      let greater = derive_binary(@ast.BinaryOp::Gt, left_rank, right_rank, meta)
      derive_if(
        less, derive_int(-1, meta),
        derive_if(greater, derive_int(1, meta), rest, meta),
        meta,
      )
    } else {
      let compared = derive_method_call(left, "compare", [right], meta)
      derive_if(
        derive_binary(@ast.BinaryOp::Ne, compared, derive_int(0, meta), meta),
        compared,
        rest,
        meta,
      )
    }
  }
}

///|
/// 构造枚举相等表达式：同一构造子逐载荷比较，不同构造子返回假。
fn derive_enum_equal(
  variants : Array[@ast.EnumVariantDecl],
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  let outer_arms : Array[@ast.MatchArm] = []
  for left_index in 0..<variants.length() {
    let left_variant = variants[left_index]
    let (left_pattern, left_bindings) = derive_variant_pattern(
      left_variant, "左", meta,
    )
    let payload_types = derive_variant_payload_types(left_variant)
    let inner_arms : Array[@ast.MatchArm] = []
    for right_index in 0..<variants.length() {
      let right_variant = variants[right_index]
      let (right_pattern, right_bindings) = derive_variant_pattern(
        right_variant, "右", meta,
      )
      let body = if left_index == right_index {
        let mut condition = derive_bool(true, meta)
        for index in 0..<left_bindings.length() {
          condition = derive_binary(
            @ast.BinaryOp::And,
            condition,
            derive_payload_equal(
              left_bindings[index].0,
              right_bindings[index].0,
              payload_types[index],
              meta,
            ),
            meta,
          )
        }
        condition
      } else {
        derive_bool(false, meta)
      }
      inner_arms.push(derive_arm(right_pattern, body, meta))
    }
    outer_arms.push(derive_arm(
      left_pattern,
      derive_match(derive_other(meta), inner_arms, meta),
      meta,
    ))
  }
  derive_match(derive_self(meta), outer_arms, meta)
}

///|
/// 构造枚举比较表达式：先按构造子顺序，再逐载荷比较。
fn derive_enum_compare(
  variants : Array[@ast.EnumVariantDecl],
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  let outer_arms : Array[@ast.MatchArm] = []
  for left_index in 0..<variants.length() {
    let left_variant = variants[left_index]
    let (left_pattern, left_bindings) = derive_variant_pattern(
      left_variant, "左", meta,
    )
    let payload_types = derive_variant_payload_types(left_variant)
    let inner_arms : Array[@ast.MatchArm] = []
    for right_index in 0..<variants.length() {
      let right_variant = variants[right_index]
      let (right_pattern, right_bindings) = derive_variant_pattern(
        right_variant, "右", meta,
      )
      let body = if left_index == right_index {
        let mut rest = derive_int(0, meta)
        for k in 0..<left_bindings.length() {
          let i = left_bindings.length() - 1 - k
          rest = derive_payload_compare(
            left_bindings[i].0,
            right_bindings[i].0,
            payload_types[i],
            rest,
            meta,
          )
        }
        rest
      } else if left_index < right_index {
        derive_int(-1, meta)
      } else {
        derive_int(1, meta)
      }
      inner_arms.push(derive_arm(right_pattern, body, meta))
    }
    outer_arms.push(derive_arm(
      left_pattern,
      derive_match(derive_other(meta), inner_arms, meta),
      meta,
    ))
  }
  derive_match(derive_self(meta), outer_arms, meta)
}

///|
/// 构造枚举载荷字段比较表达式。
fn derive_variant_field_compare(
  left : @ast.Expr,
  right : @ast.Expr,
  type_expr : @ast.TypeExpr,
  rest : @ast.Expr,
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  if derive_ordered_scalar(derive_type_name(type_expr)) ||
    derive_type_name(type_expr) == "Bool" {
    // 布尔没有大小关系，先映射为序号再比较；其余标量直接比较。
    let (left_rank, right_rank) = if derive_type_name(type_expr) == "Bool" {
      (derive_bool_rank(left, meta), derive_bool_rank(right, meta))
    } else {
      (left, right)
    }
    let less = derive_binary(@ast.BinaryOp::Lt, left_rank, right_rank, meta)
    let greater = derive_binary(@ast.BinaryOp::Gt, left_rank, right_rank, meta)
    derive_if(
      less, derive_int(-1, meta),
      derive_if(greater, derive_int(1, meta), rest, meta),
      meta,
    )
  } else {
    let compared = derive_method_call(left, "compare", [right], meta)
    derive_if(
      derive_binary(@ast.BinaryOp::Ne, compared, derive_int(0, meta), meta),
      compared,
      rest,
      meta,
    )
  }
}

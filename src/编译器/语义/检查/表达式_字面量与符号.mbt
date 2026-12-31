// SunLot 语义层 · 职责：字面量类型、值符号与构造子取值检查。

///|
/// 判断类型是否为 core/json 的 Json 枚举；JSON 字面量按该枚举定向。
fn is_json_enum(ty : Type) -> Bool {
  match ty {
    Enum(id) | EnumInst(id, _) =>
      id.pkg == "moonbitlang/core/json" &&
      (id.name == "Json" || id.display_name == "Json")
    _ => false
  }
}

///|
/// 判断类型是否为可承载大整数字面量的命名类型。
fn is_bigint_literal_named_type(ty : Type) -> Bool {
  match ty {
    Struct(id) | StructInst(id, _) | Enum(id) | EnumInst(id, _) =>
      id.name == "BigInt" || id.display_name == "BigInt"
    _ => false
  }
}

///|
/// 解析大整数字面量在当前包可见的 BigInt 类型；未声明时回退到内建大整数类型。
fn Checker::bigint_literal_type(
  self : Checker,
  meta : @ast.NodeMeta,
) -> Type raise SemanticError {
  match self.table.resolve_type(self.current_pkg, "BigInt", None) {
    Found(symbol) =>
      self.type_from_resolution(Found(symbol), "BigInt", meta)
    Invisible(symbol) => raise SemanticError(
      meta_diagnostic(
        meta, SE_MEMBER_ERROR,
        "类型“" + symbol.display_name + "”在当前包不可见",
      ),
    )
    _ => {
      // 外部包常通过 `@bigint` 等别名导入核心大整数包，字面量不带类型标注时
      // 也应定向到该包真实的 BigInt 记录类型，避免退化为无布局的内建占位。
      match self.table.package_scope(self.current_pkg) {
        Some(scope) =>
          for alias, target in scope.imports {
            if target == "moonbitlang/core/bigint" {
              match self.table.resolve_type(
                self.current_pkg, "BigInt", Some(alias),
              ) {
                Found(symbol) =>
                  return self.type_from_resolution(Found(symbol), "BigInt", meta)
                _ => ()
              }
            }
          }
        None => ()
      }
      Type::BigInt
    }
  }
}

///|
/// 判断整数字面量能否按给定整数类型的位型表示。字面量在语法树中保存的是已按
/// 三十二位回绕的位型，因此负数在期望无符号类型时按其补码位型接受。
fn int_literal_fits_bits(int_type : IntType, value : Int64) -> Bool {
  if int_type_contains(int_type, value) {
    true
  } else {
    match (int_type.signedness, int_type.width) {
      (Unsigned, Bits8) => value >= -128L
      (Unsigned, Bits16) => value >= -32768L
      (Unsigned, Bits32) => value >= -2147483648L
      (Unsigned, Bits64) => true
      _ => false
    }
  }
}

///|
/// 检查字面量类型。数字字面量按期望类型重载，默认整数；数值字面量默认数值。
fn Checker::check_literal(
  self : Checker,
  lit : @ast.Literal,
  expected : Type?,
  meta : @ast.NodeMeta,
) -> Type raise SemanticError {
  match lit {
    @ast.Literal::Unit => match expected {
      Some(expected_ty) if is_json_enum(self.subst.apply(expected_ty)) =>
        self.subst.apply(expected_ty)
      _ => Unit
    }
    // 真伪字面量在期望枚举含同名无载荷构造子时定向到该枚举；
    // 例如 core/json 的 `True`/`False` 与 `Json` 返回类型。
    @ast.Literal::Bool(value) => match expected {
      None => Bool
      Some(expected_ty) if is_json_enum(self.subst.apply(expected_ty)) =>
        self.subst.apply(expected_ty)
      Some(expected_ty) => match self.subst.apply(expected_ty) {
        Enum(id) | EnumInst(id, _) => {
          let variant_name = if value { "True" } else { "False" }
          let accepted = match self.enums.get(id.key()) {
            Some(info) => match find_variant(info, variant_name) {
              Some(variant) => match variant.payload {
                UnitPayload => true
                _ => false
              }
              None => false
            }
            None => false
          }
          if accepted {
            self.subst.apply(expected_ty)
          } else {
            Bool
          }
        }
        _ => Bool
      }
    }
    // 字符字面量按期望类型定向：整数上下文取该整数类型（如 Rechar 别名），
    // 否则保持 Char，与 MoonBit 的字面量定向规则一致。
    @ast.Literal::Char(_) => match expected {
      None => Char
      Some(expected_ty) => match self.subst.apply(expected_ty) {
        Int(int_type) => Int(int_type)
        Char => Char
        TypeVar(_) => {
          let _ = self.subst.unify(expected_ty, Char)
          Char
        }
        _ => Char
      }
    }
    @ast.Literal::String(_) => match expected {
      Some(expected_ty) if is_json_enum(self.subst.apply(expected_ty)) =>
        self.subst.apply(expected_ty)
      _ => Text
    }
    @ast.Literal::Bytes(_) => Bytes
    @ast.Literal::BigInt(_) => match expected {
      Some(expected_ty) => match self.subst.apply(expected_ty) {
        found if is_bigint_literal_named_type(found) => found
        TypeVar(_) => {
          let ty = self.bigint_literal_type(meta)
          let _ = self.subst.unify(expected_ty, ty)
          ty
        }
        _ => self.bigint_literal_type(meta)
      }
      None => self.bigint_literal_type(meta)
    }
    @ast.Literal::Float(_) => match expected {
      Some(expected_ty) if is_json_enum(self.subst.apply(expected_ty)) =>
        self.subst.apply(expected_ty)
      None => Type::Float(FloatWidth::Double)
      Some(expected_ty) => match self.subst.apply(expected_ty) {
        Float(width) => Type::Float(width)
        TypeVar(_) => {
          let ty = Type::Float(FloatWidth::Double)
          let _ = self.subst.unify(expected_ty, ty)
          ty
        }
        _ => Type::Float(FloatWidth::Double)
      }
    }
    @ast.Literal::Int(value) => match expected {
      Some(expected_ty) if is_json_enum(self.subst.apply(expected_ty)) =>
        self.subst.apply(expected_ty)
      None => signed_int(Bits32)
      Some(expected_ty) => match self.subst.apply(expected_ty) {
        Int(int_type) => if int_literal_fits_bits(
          int_type, value.to_int64(),
        ) {
          Int(int_type)
        } else {
          raise SemanticError(
            meta_diagnostic(
              meta, SE_LITERAL_RANGE,
              "数字字面量“" + value.to_string() + "”超出类型“" +
              int_type_text(int_type) + "”的取值范围",
            ),
          )
        }
        Byte => if int_type_contains(
          { signedness: Unsigned, width: Bits8 }, value.to_int64(),
        ) {
          Byte
        } else {
          raise SemanticError(
            meta_diagnostic(
              meta, SE_LITERAL_RANGE,
              "数字字面量“" + value.to_string() + "”超出类型“字节”的取值范围",
            ),
          )
        }
        Float(width) => Float(width)
        BigInt => BigInt
        // 整数文字可按期望类型定向到命名 BigInt（如 `ReadOnlyArray[@bigint.BigInt]` 的
        // 字面量列表），与 MoonBit 的字面量定向规则一致。
        found if is_bigint_literal_named_type(found) => found
        TypeVar(_) => {
          let ty = signed_int(Bits32)
          let _ = self.subst.unify(expected_ty, ty)
          ty
        }
        _ => signed_int(Bits32)
      }
    }
    @ast.Literal::UInt(value) => match expected {
      None => unsigned_int(Bits32)
      Some(expected_ty) => match self.subst.apply(expected_ty) {
        Int(int_type) => Int(int_type)
        Byte => Byte
        Float(width) => Float(width)
        TypeVar(_) => {
          let ty = signed_int(Bits32)
          let _ = self.subst.unify(expected_ty, ty)
          ty
        }
        _ => signed_int(Bits32)
      }
    }
    @ast.Literal::Byte(value) => if value >= 0 && value <= 255 {
      Byte
    } else {
      raise SemanticError(
        meta_diagnostic(
          meta, SE_LITERAL_RANGE,
          "字节字面量“" + value.to_string() + "”超出取值范围",
        ),
      )
    }
    @ast.Literal::Int64(value) => match expected {
      None => signed_int(Bits64)
      Some(expected_ty) => match self.subst.apply(expected_ty) {
        // 裸长整数字面量可定向到浮点侧（`Double` 与 `-9223372036854775808` 比较）。
        Float(width) => Float(width)
        Int(int_type) => if int_type_contains(int_type, value) {
          Int(int_type)
        } else {
          raise SemanticError(
            meta_diagnostic(
              meta, SE_LITERAL_RANGE,
              "数字字面量“" + value.to_string() + "”超出类型“" +
              int_type_text(int_type) + "”的取值范围",
            ),
          )
        }
        Byte => if int_type_contains(
          { signedness: Unsigned, width: Bits8 }, value,
        ) {
          Byte
        } else {
          raise SemanticError(
            meta_diagnostic(
              meta, SE_LITERAL_RANGE,
              "数字字面量“" + value.to_string() + "”超出类型“字节”的取值范围",
            ),
          )
        }
        Float(width) => Float(width)
        TypeVar(_) => {
          let ty = signed_int(Bits64)
          let _ = self.subst.unify(expected_ty, ty)
          ty
        }
        _ => signed_int(Bits64)
      }
    }
    @ast.Literal::UInt64(value) => match expected {
      None => unsigned_int(Bits64)
      Some(expected_ty) => match self.subst.apply(expected_ty) {
        // 裸无符号字面量可定向到浮点侧（`Double` 与 `9223372036854775807` 比较）。
        Float(width) => Float(width)
        Int(int_type) => if uint64_literal_contains(int_type, value) {
          Int(int_type)
        } else {
          raise SemanticError(
            meta_diagnostic(
              meta, SE_LITERAL_RANGE,
              "数字字面量“" + value.to_string() + "”超出类型“" +
              int_type_text(int_type) + "”的取值范围",
            ),
          )
        }
        Byte => if value <= 255UL {
          Byte
        } else {
          raise SemanticError(
            meta_diagnostic(
              meta, SE_LITERAL_RANGE,
              "数字字面量“" + value.to_string() + "”超出类型“字节”的取值范围",
            ),
          )
        }
        Float(width) => Float(width)
        TypeVar(_) => {
          let ty = unsigned_int(Bits64)
          let _ = self.subst.unify(expected_ty, ty)
          ty
        }
        _ => unsigned_int(Bits64)
      }
    }
  }
}

///|
/// 解析值符号为表达式类型。
fn Checker::check_value_symbol(
  self : Checker,
  symbol : Symbol,
  meta : @ast.NodeMeta,
) -> ExprInfo raise SemanticError {
  match symbol.kind {
    Function => {
      ty: Func(self.function_type_of_symbol(symbol)),
      effects: [],
    }
    Constant | GlobalVariable(_) => match symbol.ty {
      Some(ty) => { ty: self.subst.apply(ty), effects: [] }
      None => match self.globals.get(full_key(symbol.pkg, symbol.name)) {
        Some(info) => { ty: self.subst.apply(info.ty), effects: [] }
        None => raise SemanticError(
          meta_diagnostic(
            symbol.meta, SE_UNDEFINED_NAME,
            "全局名称“" + symbol.display_name + "”的类型尚未确定",
          ),
        )
      }
    }
    Constructor(enum_id) => {
      let ctor : ConstructorRef = {
        pkg: symbol.pkg,
        enum_id: enum_id,
        name: symbol.name,
        display_name: symbol.display_name,
        visibility: symbol.visibility,
        meta: symbol.meta,
      }
      self.constructor_value_type(ctor, meta)
    }
    _ => raise SemanticError(
      meta_diagnostic(
        meta, SE_TYPE_MISMATCH,
        "名称“" + symbol.display_name + "”不能作为值使用",
      ),
    )
  }
}

///|
/// 取枚举构造子作为值时的类型；有载荷的构造子必须通过调用使用。
fn Checker::constructor_value_type(
  self : Checker,
  ctor : ConstructorRef,
  meta : @ast.NodeMeta,
) -> ExprInfo raise SemanticError {
  self.ensure_ctor_usable(ctor, meta)
  let info = match self.enums.get(ctor.enum_id.key()) {
    Some(found) => found
    None => abort("内部错误：枚举信息缺失")
  }
  let variant = match find_variant(info, ctor.name) {
    Some(found) => found
    None => abort("内部错误：枚举构造子信息缺失")
  }
  let payload_count = match variant.payload {
    UnitPayload => 0
    TuplePayload(types) => types.length()
    RecordPayload(fields) => fields.length()
  }
  if payload_count > 0 {
    raise SemanticError(
      meta_diagnostic(
        meta, SE_TYPE_MISMATCH,
        "构造子“" + ctor.display_name + "”需要 " + payload_count.to_string() +
        " 个参数，不能直接作为值使用",
      ),
    )
  }
  let type_args = self.fresh_type_args(info.type_params.length())
  let value_ty = enum_value_type(info, type_args)
  { ty: self.subst.apply(value_ty), effects: [] }
}

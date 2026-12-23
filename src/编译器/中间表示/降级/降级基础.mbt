/// 语义层到自研中间表示的降级入口。
///
/// 输入为语义分析输出；优先使用类型化语法树与已检查声明集合中的完整函数体、
/// 顶层语句、模块初始化语句和测试声明。输出为通过结构校验的中间表示模块，
/// 失败时返回 SI1xxx 内部诊断列表。

pub(all) struct TargetParams {
  arch : String
  pointer_width : Int
  endian : String
  stack_align : Int
  debug_info : Bool
}

pub fn default_target_params() -> TargetParams {
  { arch: "x86_64", pointer_width: 64, endian: "little", stack_align: 16, debug_info: false }
}

pub(all) struct LowerOptions {
  collect_all_diagnostics : Bool
}

pub fn default_lower_options() -> LowerOptions {
  { collect_all_diagnostics: true }
}

pub(all) struct TestSourcePosition {
  file : String
  line : Int
  column : Int
  end_line : Int
  end_column : Int
}

pub(all) struct TestRunEntry {
  order : Int
  symbol : String
  target : String
  executable : String
  arguments : Array[String]
}

pub(all) struct TestManifestEntry {
  name : String
  package_name : String
  source : TestSourcePosition
  matched : Bool
  ignored : Bool
  expect_fail : Bool
  run_entry : TestRunEntry
  exit_code : Int?
}

pub(all) struct TestManifestSummary {
  total : Int
  matched : Int
  passed : Int
  failed : Int
  ignored : Int
  filtered : Int
  exit_code : Int
}

pub(all) struct TestManifest {
  schema_version : String
  target : String
  package_name : String
  filters : Array[String]
  tests : Array[TestManifestEntry]
  summary : TestManifestSummary
}

struct LowerVar {
  name : String
  slot : Int
  ty : Ty
  mutable : Bool
}

///|
/// 降级层的参数调用布局。
struct LowerParamSpec {
  label : String?
  kind : @ast.ParamKind
  default_value : @ast.Expr?
}

///|
/// 从声明参数列表提取降级布局。
fn lower_param_specs(params : Array[@ast.Param]) -> Array[LowerParamSpec] {
  let result : Array[LowerParamSpec] = []
  for param in params {
    result.push({
      label: @ast.param_label(param),
      kind: param.kind,
      default_value: param.default_value,
    })
  }
  result
}

struct LowerSig {
  name : String
  index : Int
  params : Array[Ty]
  ret : Ty
  fallible : Bool
  errors : Array[Int]
  is_external : Bool
  external_index : Int
  is_syscall : Bool
  param_specs : Array[LowerParamSpec]
}

struct LowerLoop {
  break_block : Int
  continue_block : Int
  cleanup_depth : Int
  result_slot : Int
  result_ty : Ty
  label : String?
}

struct ErrorCapture {
  error_slot : Int
  error_block : Int
}

struct FoldContext {
  acc_slots : Array[Int]
  acc_tys : Array[Ty]
  continue_block : Int
  cleanup_depth : Int
  label : String?
}

///|
/// 链接签名的字面量默认值。
pub(all) enum LinkedDefaultValue {
  Unit
  Bool(Bool)
  Int(Int64)
  Float(Double)
  Text(String)
}

///|
/// 外部源码包值的链接签名。
pub(all) struct LinkedValueSignature {
  ty : @sem.Type
  mutable : Bool
}

///|
/// 外部源码包函数的链接签名：参数与返回类型、是否带错误效应。
pub(all) struct LinkedFunctionSignature {
  params : Array[@sem.Type]
  ret : @sem.Type
  fallible : Bool
  errors : Array[@sem.Type]
  param_labels : Array[String?]
  param_kinds : Array[String]
  param_defaults : Array[LinkedDefaultValue?]
}

struct LowerCtx {
  module : Module
  struct_ids : Map[String, Int]
  enum_ids : Map[String, Int]
  aliases : Map[String, @ast.TypeExpr]
  error_ids : Map[String, Int]
  struct_fields : Map[String, Array[String]]
  struct_field_types : Map[String, Array[Ty]]
  enum_variants : Map[String, Array[String]]
  enum_variant_tags : Map[String, Int]
  enum_variant_owner : Map[String, Int]
  enum_variant_fields : Map[String, Array[String]]
  ctor_owner : Map[String, Int]
  ctor_tag : Map[String, Int]
  ctor_fields : Map[String, Array[String]]
  impl_methods : Map[String, String]
  funcs : Map[String, LowerSig]
  linked_signatures : Map[String, LinkedFunctionSignature]
  linked_stubs : Map[String, LowerSig]
  linked_values : Map[String, LinkedValueSignature]
  linked_value_stubs : Map[String, LowerSig]
  struct_decls : Map[String, @ast.StructDecl]
  enum_decls : Map[String, @ast.EnumDecl]
  specialized_structs : Map[String, Int]
  specialized_enums : Map[String, Int]
  specialized_type_base : Map[Int, String]
  specialized_type_args : Map[Int, Array[Ty]]
  specialized_enum_payload_types : Map[String, Array[Ty]]
  checked_semantic_types : Map[String, @sem.Type]
  checked_function_types : Map[String, @sem.FuncType]
  checked_enum_constructs : Map[String, @sem.EnumConstructResolution]
  checked_struct_constructs : Map[String, @sem.StructConstructResolution]
  generic_sources : Map[String, @ast.TopItem]
  imported_types : Map[String, @ast.TopItem]
  mut type_context_package : String
  mut specialization_types : Map[String, Ty]
  specialized_functions : Map[String, String]
  checked_calls : Map[String, @sem.CallResolution]
  mut current_package_path : String
  mut generic_params : Map[String, Bool]
  globals : Map[String, Ty]
  diagnostics : Array[@pub.Diagnostic]
  source_file : String
  package_aliases : Map[String, String]
  package_member_aliases : Map[String, String]
  checked_types : Map[String, Ty]
  enum_payload_types : Map[String, Array[Ty]]
  mut ignore_checked_metadata : Bool
  mut current_fallible : Bool
  mut current_ret : Ty
  mut current_errors : Array[Int]
  error_captures : Array[ErrorCapture]
  fold_contexts : Array[FoldContext]
  mut boxed_vars : Map[Int, Bool]
  local_call_targets : Array[Map[String, String]]
  trait_names : Map[String, Bool]
  trait_function_decls : Map[String, @ast.FunctionDecl]
  trait_methods : Map[String, @ast.MethodSig]
  trait_specialized : Map[String, String]
  mut string_builder_layout : Int
  mut hasher_layout : Int
  mut current_hidden_env : Int
  mut current_function_name : String
  mut active_loops : Array[LowerLoop]
  mut active_cleanup_depth : Int
  mut temp_id : Int
}

fn refine_decl_type(declared : Ty, actual : Ty) -> Ty {
  match (declared, actual) {
    (@ir.TArray(@ir.TRawPtr), @ir.TArray(elem)) => @ir.TArray(elem)
    (@ir.TFixedArray(@ir.TRawPtr, _), @ir.TFixedArray(elem, len)) => @ir.TFixedArray(elem, len)
    (@ir.TTable(@ir.TRawPtr, @ir.TRawPtr), @ir.TTable(key, value)) => @ir.TTable(key, value)
    (@ir.TMap(@ir.TRawPtr, @ir.TRawPtr), @ir.TMap(key, value)) => @ir.TMap(key, value)
    _ => declared
  }
}

fn lower_diag(file : String, line : Int, column : Int, message : String) -> @pub.Diagnostic {
  {
    file,
    pos: { line, column },
    end_pos: { line, column },
    code: "SI1002",
    message: "中间表示降级：" + message,
    source_line: "",
    severity: @pub.Severity::Error,
    stage: @pub.Stage::Internal,
    notes: [],
  }
}

fn LowerCtx::report(self : LowerCtx, meta : @ast.NodeMeta, message : String) -> Unit {
  let file = if meta.file.length() > 0 { meta.file } else { self.source_file }
  let context = if self.current_function_name.length() > 0 {
    "函数“" + self.current_function_name + "”："
  } else {
    ""
  }
  self.diagnostics.push(lower_diag(
    file, meta.span.start.line, meta.span.start.column, context + message,
  ))
}

fn LowerCtx::fresh(self : LowerCtx, prefix : String) -> String {
  self.temp_id = self.temp_id + 1
  prefix + self.temp_id.to_string()
}

fn lower_ty_equal(a : Ty, b : Ty) -> Bool {
  ty_equal(a, b)
}

fn LowerCtx::imported_type_candidate(
  self : LowerCtx,
  name : String,
  surface_alias : String?,
) -> String? {
  let local_visible = self.type_context_package.length() == 0 ||
    (self.current_package_path.length() > 0 &&
      self.type_context_package == self.current_package_path)
  if local_visible &&
    (self.struct_ids.get(name) is Some(_) ||
      self.enum_ids.get(name) is Some(_) ||
      self.error_ids.get(name) is Some(_) ||
      self.aliases.get(name) is Some(_)) {
    return None
  }
  match surface_alias {
    Some(alias) => match self.package_aliases.get(alias) {
      Some(target) => {
        let candidate = target + "::" + name
        if self.imported_types.get(candidate) is Some(_) {
          Some(candidate)
        } else {
          None
        }
      }
      None => None
    }
    None => if self.type_context_package.length() > 0 {
      let candidate = self.type_context_package + "::" + name
      if self.imported_types.get(candidate) is Some(_) {
        Some(candidate)
      } else {
        None
      }
    } else {
      let mut local = false
      if self.struct_ids.get(name) is Some(_) || self.enum_ids.get(name) is Some(_) ||
        self.error_ids.get(name) is Some(_) || self.aliases.get(name) is Some(_) {
        local = true
      }
      if local {
        None
      } else {
        let mut found : String? = None
        let mut builtin_found : String? = None
        for key in self.imported_types.keys() {
          if @pub.text_ends_with(key, "::" + name) {
            let accepted = match self.imported_types.get(key) {
              Some(item) => match item.kind {
                @ast.TopItemKind::Struct(_) | @ast.TopItemKind::Enum(_) |
                @ast.TopItemKind::ErrorType(_) => true
                _ => false
              }
              None => false
            }
            if accepted {
              if @pub.text_starts_with(key, "moonbitlang/core/builtin::") {
                if builtin_found is None {
                  builtin_found = Some(key)
                }
              } else if found is None {
                found = Some(key)
              }
            }
          }
        }
        match builtin_found {
          Some(key) => Some(key)
          None => found
        }
      }
    }
  }
}

fn LowerCtx::resolve_type(self : LowerCtx, te : @ast.TypeExpr) -> Ty {
  match te.kind {
    @ast.TypeKind::Named(name, surface_alias, args) => {
      if name == "空" || name == "单元" || name == "Unit" {
        return @ir.TUnit
      }
      if name == "布尔" || name == "真伪" || name == "Bool" {
        return @ir.TBool
      }
      if name == "字节" || name == "Byte" {
        return @ir.TInt(@ir.I8, @ir.Unsigned)
      }
      if name == "字符" || name == "Char" {
        return @ir.TChar
      }
      if name == "整数" || name == "整数32" || name == "Int" || name == "Int32" {
        return ty_i32()
      }
      if name == "长整数" || name == "整数64" || name == "Int64" {
        return ty_i64()
      }
      if name == "整数8" || name == "Int8" {
        return @ir.TInt(@ir.I8, @ir.Signed)
      }
      if name == "整数16" || name == "Int16" {
        return @ir.TInt(@ir.I16, @ir.Signed)
      }
      if name == "无符号整数8" || name == "UInt8" {
        return @ir.TInt(@ir.I8, @ir.Unsigned)
      }
      if name == "无符号整数16" || name == "UInt16" {
        return @ir.TInt(@ir.I16, @ir.Unsigned)
      }
      if name == "无符号整数32" || name == "UInt" || name == "UInt32" {
        return ty_u32()
      }
      if name == "无符号整数64" || name == "UInt64" {
        return ty_u64()
      }
      if name == "单精度浮点数" || name == "Float" {
        return @ir.TFloat(@ir.F32)
      }
      if name == "双精度浮点数" || name == "数值" || name == "浮点数" || name == "Double" {
        return ty_f64()
      }
      if name == "文本" || name == "字符串" || name == "String" {
        return @ir.TText
      }
      if name == "字节串" || name == "Bytes" {
        return @ir.TBytes
      }
      if name == "文本视图" || name == "StringView" {
        return @ir.TText
      }
      if name == "字节视图" || name == "BytesView" {
        return @ir.TBytes
      }
      if name == "表视图" || name == "只读表视图" || name == "ArrayView" {
        let elem = if args.length() > 0 { self.resolve_type(args[0]) } else { @ir.TRawPtr }
        return @ir.TArray(elem)
      }
      if name == "地址" || name == "原始指针" || name == "RawPtr" || name == "Address" {
        return @ir.TRawPtr
      }
      if name == "表" || name == "Array" {
        let elem = if args.length() > 0 { self.resolve_type(args[0]) } else { @ir.TRawPtr }
        return @ir.TArray(elem)
      }
      if name == "定长表" || name == "FixedArray" {
        let elem = if args.length() > 0 { self.resolve_type(args[0]) } else { @ir.TRawPtr }
        return @ir.TFixedArray(elem, 0)
      }
      if name == "映射" || name == "Map" {
        let key = if args.length() > 0 { self.resolve_type(args[0]) } else { @ir.TRawPtr }
        let value = if args.length() > 1 { self.resolve_type(args[1]) } else { @ir.TRawPtr }
        return @ir.TMap(key, value)
      }
      if name == "Iter" || name == "Iterator" {
        let elem = if args.length() > 0 { self.resolve_type(args[0]) } else { @ir.TRawPtr }
        return @ir.TFunc([], @ir.TErrorResult(elem, []), [])
      }
      if name == "选项" || name == "Option" {
        let elem = if args.length() > 0 { self.resolve_type(args[0]) } else { @ir.TRawPtr }
        return @ir.TErrorResult(elem, [])
      }
      if name == "结果" || name == "Result" {
        let ok = if args.length() > 0 { self.resolve_type(args[0]) } else { @ir.TRawPtr }
        return @ir.TErrorResult(ok, [])
      }
      if name == "错误" || name == "Error" {
        return @ir.TError(None)
      }
      if name == "引用" || name == "Ref" {
        return @ir.TRef(0)
      }
      if name == "任意" || name == "Any" {
        return @ir.TRawPtr
      }
      match self.specialization_types.get(name) {
        Some(ty) => return ty
        None => ()
      }
      if self.generic_params.get(name) is Some(_) {
        return @ir.TRawPtr
      }
      if args.length() == 0 {
        if name == "StringBuilder" {
          return @ir.TStruct(self.ensure_string_builder_layout())
        }
        if name == "Hasher" {
          return @ir.TStruct(self.ensure_hasher_layout())
        }
        if name == "SourceLoc" {
          return @ir.TText
        }
      }
      match self.imported_type_candidate(name, surface_alias) {
        Some(base) => match self.imported_types.get(base) {
          Some(item) => {
            let resolved_args : Array[Ty] = []
            for arg in args {
              resolved_args.push(self.resolve_type(arg))
            }
            match item.kind {
              @ast.TopItemKind::Struct(_) =>
                return @ir.TStruct(
                  self.ensure_imported_layout(base, resolved_args),
                )
              @ast.TopItemKind::Enum(_) =>
                return @ir.TEnum(
                  self.ensure_imported_layout(base, resolved_args),
                )
              @ast.TopItemKind::ErrorType(_) =>
                return @ir.TError(Some(
                  self.ensure_imported_layout(base, resolved_args),
                ))
              _ => ()
            }
          }
          None => ()
        }
        None => ()
      }
      match @sem.resolve_builtin_scalar_type(name) {
        Some(ty) => return self.semantic_ty_to_ir(ty)
        None => ()
      }
      match @sem.resolve_builtin_generic(name) {
        Some(@sem.BuiltinGeneric::ArrayKind) => {
          let elem = if args.length() > 0 { self.resolve_type(args[0]) } else { @ir.TRawPtr }
          return @ir.TArray(elem)
        }
        Some(@sem.BuiltinGeneric::FixedArrayKind) => {
          let elem = if args.length() > 0 { self.resolve_type(args[0]) } else { @ir.TRawPtr }
          return @ir.TFixedArray(elem, 0)
        }
        Some(@sem.BuiltinGeneric::ArrayViewKind) => {
          let elem = if args.length() > 0 { self.resolve_type(args[0]) } else { @ir.TRawPtr }
          return @ir.TArray(elem)
        }
        Some(@sem.BuiltinGeneric::ArrayViewMutKind) => {
          let elem = if args.length() > 0 { self.resolve_type(args[0]) } else { @ir.TRawPtr }
          return @ir.TArray(elem)
        }
        Some(@sem.BuiltinGeneric::MapKind) => {
          let key = if args.length() > 0 { self.resolve_type(args[0]) } else { @ir.TRawPtr }
          let value = if args.length() > 1 { self.resolve_type(args[1]) } else { @ir.TRawPtr }
          return @ir.TMap(key, value)
        }
        Some(@sem.BuiltinGeneric::OptionKind) => {
          let elem = if args.length() > 0 { self.resolve_type(args[0]) } else { @ir.TRawPtr }
          return @ir.TErrorResult(elem, [])
        }
        Some(@sem.BuiltinGeneric::ResultKind) => {
          let ok = if args.length() > 0 { self.resolve_type(args[0]) } else { @ir.TRawPtr }
          return @ir.TErrorResult(ok, [])
        }
        Some(@sem.BuiltinGeneric::RefKind) => return @ir.TRef(0)
        None => ()
      }
      if name == "ArrayViewMut" || name == "可变数组视图" || name == "可变表视图" {
        return @ir.TArray(@ir.TRawPtr)
      }
      match self.specialization_types.get(name) {
        Some(ty) => return ty
        None => ()
      }
      if self.generic_params.get(name) is Some(_) {
        return @ir.TRawPtr
      }
      let resolved_args_pre : Array[Ty] = []
      for arg in args {
        resolved_args_pre.push(self.resolve_type(arg))
      }
      if args.length() > 0 {
        match self.struct_ids.get(name) {
          Some(_) => {
            let spec_id = self.specialize_struct_type(name, resolved_args_pre)
            return @ir.TStruct(spec_id)
          }
          None => ()
        }
        match self.enum_ids.get(name) {
          Some(_) => {
            let spec_id = self.specialize_enum_type(name, resolved_args_pre)
            return @ir.TEnum(spec_id)
          }
          None => ()
        }
      }
      match self.aliases.get(name) {
        Some(target) => return self.resolve_type(target)
        None => ()
      }
      match self.struct_ids.get(name) {
        Some(id) => return @ir.TStruct(id)
        None => ()
      }
      match self.error_ids.get(name) {
        Some(id) => return @ir.TError(Some(id))
        None => ()
      }
      match self.enum_ids.get(name) {
        Some(id) => return @ir.TEnum(id)
        None => ()
      }
      if name == "StringBuilder" {
        return @ir.TStruct(self.ensure_string_builder_layout())
      }
      if name == "Hasher" {
        return @ir.TStruct(self.ensure_hasher_layout())
      }
      if self.trait_names.get(name) is Some(_) {
        return @ir.TRawPtr
      }
      self.report(te.meta, "无法解析类型“" + name + "”。")
      @ir.TRawPtr
    }
    @ast.TypeKind::Tuple(items) => {
      let tys : Array[Ty] = []
      for item in items {
        tys.push(self.resolve_type(item))
      }
      @ir.TTuple(tys)
    }
    @ast.TypeKind::Function(params, ret) => {
      let ps : Array[Ty] = []
      for p in params {
        ps.push(self.resolve_type(p))
      }
      let r = match ret {
        Some(t) => self.resolve_type(t)
        None => @ir.TUnit
      }
      @ir.TFunc(ps, r, [])
    }
    @ast.TypeKind::Array(elem) => @ir.TArray(self.resolve_type(elem))
    @ast.TypeKind::FixedArray(elem) => @ir.TFixedArray(self.resolve_type(elem), 0)
    @ast.TypeKind::Map(key, value) => @ir.TMap(self.resolve_type(key), self.resolve_type(value))
    @ast.TypeKind::Option(elem) => @ir.TErrorResult(self.resolve_type(elem), [])
    @ast.TypeKind::Result(ok, err) => @ir.TErrorResult(self.resolve_type(ok), [])
    @ast.TypeKind::Ref(elem) => @ir.TRef(0)
    @ast.TypeKind::Unit => @ir.TUnit
    @ast.TypeKind::Infer | @ast.TypeKind::SelfType => @ir.TRawPtr
  }
}

fn LowerCtx::is_error_type_name(self : LowerCtx, name : String) -> Bool {
  match self.error_ids.get(name) {
    Some(_) => true
    None => false
  }
}

fn checked_meta_key(meta : @ast.NodeMeta) -> String {
  meta.file + ":" + meta.span.start.line.to_string() + ":" +
  meta.span.start.column.to_string() + ":" + meta.span.end.line.to_string() + ":" +
  meta.span.end.column.to_string()
}

fn LowerCtx::checked_type_of(self : LowerCtx, meta : @ast.NodeMeta) -> Ty? {
  if self.ignore_checked_metadata {
    None
  } else {
    self.checked_types.get(checked_meta_key(meta))
  }
}

fn LowerCtx::semantic_named_id(
  self : LowerCtx,
  id : @sem.NamedTypeId,
) -> Int {
  match self.struct_ids.get(id.name) {
    Some(found) => return found
    None => ()
  }
  match self.struct_ids.get(id.display_name) {
    Some(found) => return found
    None => ()
  }
  match self.enum_ids.get(id.name) {
    Some(found) => return found
    None => ()
  }
  match self.enum_ids.get(id.display_name) {
    Some(found) => return found
    None => ()
  }
  match self.error_ids.get(id.name) {
    Some(found) => return found
    None => ()
  }
  match self.error_ids.get(id.display_name) {
    Some(found) => return found
    None => ()
  }
  0
}

fn LowerCtx::local_specialized_base(
  self : LowerCtx,
  id : @sem.NamedTypeId,
) -> String {
  if self.struct_ids.get(id.display_name) is Some(_) ||
    self.enum_ids.get(id.display_name) is Some(_) {
    id.display_name
  } else if self.struct_ids.get(id.name) is Some(_) ||
    self.enum_ids.get(id.name) is Some(_) {
    id.name
  } else {
    ""
  }
}

fn LowerCtx::type_args_concrete(self : LowerCtx, args : Array[Ty]) -> Bool {
  let mut concrete = true
  for arg in args {
    if ty_equal(arg, @ir.TRawPtr) {
      concrete = false
    }
  }
  concrete
}

fn is_builtin_iter(id : @sem.NamedTypeId) -> Bool {
  id.pkg == "moonbitlang/core/builtin" &&
    (id.name == "Iter" || id.display_name == "Iter" ||
      id.name == "Iterator" || id.display_name == "Iterator")
}

fn is_builtin_hasher(id : @sem.NamedTypeId) -> Bool {
  id.pkg == "moonbitlang/core/builtin" &&
    (id.name == "Hasher" || id.display_name == "Hasher")
}

fn is_builtin_string_builder(id : @sem.NamedTypeId) -> Bool {
  id.pkg == "moonbitlang/core/builtin" &&
    (id.name == "StringBuilder" || id.display_name == "StringBuilder")
}

fn LowerCtx::ensure_hasher_layout(self : LowerCtx) -> Int {
  if self.hasher_layout >= 0 {
    return self.hasher_layout
  }
  let mut next_id = 0
  for desc in self.module.types {
    if desc.id >= next_id {
      next_id = desc.id + 1
    }
  }
  let id = next_id
  let desc = struct_type_desc(
    id,
    "Hasher",
    [{ name: "状态", ty: @ir.TInt(@ir.I64, @ir.Signed), mutable: true }],
    "",
  )
  ignore(self.module.add_type(desc))
  self.hasher_layout = id
  id
}

fn LowerCtx::ensure_string_builder_layout(self : LowerCtx) -> Int {
  if self.string_builder_layout >= 0 {
    return self.string_builder_layout
  }
  let mut next_id = 0
  for desc in self.module.types {
    if desc.id >= next_id {
      next_id = desc.id + 1
    }
  }
  let id = next_id
  let desc = struct_type_desc(
    id,
    "StringBuilder",
    [{ name: "文本", ty: @ir.TText, mutable: true }],
    "",
  )
  ignore(self.module.add_type(desc))
  self.string_builder_layout = id
  id
}

fn LowerCtx::imported_layout_ty(
  self : LowerCtx,
  base : String,
  args : Array[Ty],
) -> Ty {
  let layout_id = self.ensure_imported_layout(base, args)
  match self.imported_types.get(base) {
    Some(item) => match item.kind {
      @ast.TopItemKind::Struct(_) => @ir.TStruct(layout_id)
      _ => @ir.TEnum(layout_id)
    }
    None => @ir.TEnum(layout_id)
  }
}

fn LowerCtx::semantic_ty_to_ir(self : LowerCtx, ty : @sem.Type) -> Ty {
  match ty {
    @sem.Type::Unit => @ir.TUnit
    @sem.Type::Bool => @ir.TBool
    @sem.Type::Int(int_ty) => {
      let width = match int_ty.width {
        @sem.IntWidth::Bits8 => @ir.I8
        @sem.IntWidth::Bits16 => @ir.I16
        @sem.IntWidth::Bits32 => @ir.I32
        @sem.IntWidth::Bits64 => @ir.I64
      }
      let signedness = match int_ty.signedness {
        @sem.IntSignedness::Signed => @ir.Signed
        @sem.IntSignedness::Unsigned => @ir.Unsigned
      }
      @ir.TInt(width, signedness)
    }
    @sem.Type::Float(width) => match width {
      @sem.FloatWidth::Single => @ir.TFloat(@ir.F32)
      @sem.FloatWidth::Double => @ir.TFloat(@ir.F64)
    }
    @sem.Type::Char => @ir.TChar
    @sem.Type::Text => @ir.TText
    @sem.Type::Byte => @ir.TInt(@ir.I8, @ir.Unsigned)
    @sem.Type::Bytes => @ir.TBytes
    @sem.Type::Address => @ir.TRawPtr
    @sem.Type::ErrorType => @ir.TError(None)
    @sem.Type::NamedError(id) => {
      match self.imported_base_for_semantic(id) {
        Some(base) => @ir.TError(Some(self.ensure_imported_layout(base, [])))
        None => @ir.TError(Some(self.semantic_named_id(id)))
      }
    }
    @sem.Type::NamedErrorInst(id, args) => {
      match self.imported_base_for_semantic(id) {
        Some(base) => {
          let ir_args : Array[Ty] = []
          for arg in args {
            ir_args.push(self.semantic_ty_to_ir(arg))
          }
          @ir.TError(Some(self.ensure_imported_layout(base, ir_args)))
        }
        None => @ir.TError(Some(self.semantic_named_id(id)))
      }
    }
    @sem.Type::Ref(_) => @ir.TRef(0)
    @sem.Type::Array(elem) => @ir.TArray(self.semantic_ty_to_ir(elem))
    @sem.Type::ArrayView(elem) => @ir.TArray(self.semantic_ty_to_ir(elem))
    @sem.Type::ArrayViewMut(elem) => @ir.TArray(self.semantic_ty_to_ir(elem))
    @sem.Type::BytesView => @ir.TBytes
    @sem.Type::StringView => @ir.TText
    @sem.Type::V128 => @ir.TRawPtr
    @sem.Type::BigInt => @ir.TRawPtr
    @sem.Type::FixedArray(elem) => @ir.TFixedArray(self.semantic_ty_to_ir(elem), 0)
    @sem.Type::Map(key, value) =>
      @ir.TMap(self.semantic_ty_to_ir(key), self.semantic_ty_to_ir(value))
    @sem.Type::Option(elem) => @ir.TErrorResult(self.semantic_ty_to_ir(elem), [])
    @sem.Type::Result(ok, _err) => @ir.TErrorResult(self.semantic_ty_to_ir(ok), [])
    @sem.Type::Tuple(items) => {
      let out : Array[Ty] = []
      for item in items {
        out.push(self.semantic_ty_to_ir(item))
      }
      @ir.TTuple(out)
    }
    @sem.Type::Func(func_ty) => {
      let ps : Array[Ty] = []
      for p in func_ty.params {
        ps.push(self.semantic_ty_to_ir(p))
      }
      let errs : Array[Int] = []
      for e in func_ty.errors {
        match e {
          @sem.Type::NamedError(id) | @sem.Type::NamedErrorInst(id, _) =>
            errs.push(self.semantic_named_id(id))
          @sem.Type::ErrorType => errs.push(0)
          _ => ()
        }
      }
      @ir.TFunc(ps, self.semantic_ty_to_ir(func_ty.ret), errs)
    }
    @sem.Type::Struct(id) => {
      match self.imported_base_for_semantic(id) {
        Some(base) => self.imported_layout_ty(base, [])
        None => @ir.TStruct(self.semantic_named_id(id))
      }
    }
    @sem.Type::StructInst(id, args) => {
      let ir_args : Array[Ty] = []
      for arg in args {
        ir_args.push(self.semantic_ty_to_ir(arg))
      }
      match self.imported_base_for_semantic(id) {
        Some(base) => {
          if self.type_args_concrete(ir_args) {
            self.imported_layout_ty(base, ir_args)
          } else {
            self.diagnostics.push(lower_diag(
              "<类型布局>", 1, 1,
              "导入泛型结构体“" + base + "”的实例化实参尚未具体化。",
            ))
            @ir.TStruct(0)
          }
        }
        None => if ir_args.length() > 0 {
          let base = self.local_specialized_base(id)
          if base.length() > 0 && self.type_args_concrete(ir_args) {
            @ir.TStruct(self.specialize_struct_type(base, ir_args))
          } else {
            @ir.TStruct(self.semantic_named_id(id))
          }
        } else {
          @ir.TStruct(self.semantic_named_id(id))
        }
      }
    }
    @sem.Type::Enum(id) => {
      if id.name == "StringBuilder" || id.display_name == "StringBuilder" {
        return @ir.TStruct(self.ensure_string_builder_layout())
      }
      if id.name == "Hasher" || id.display_name == "Hasher" {
        return @ir.TStruct(self.ensure_hasher_layout())
      }
      if id.name == "SourceLoc" || id.display_name == "SourceLoc" {
        return @ir.TText
      }
      if is_builtin_iter(id) {
        return @ir.TFunc([], @ir.TErrorResult(@ir.TRawPtr, []), [])
      }
      if is_builtin_string_builder(id) {
        return @ir.TStruct(self.ensure_string_builder_layout())
      }
      if is_builtin_hasher(id) {
        return @ir.TStruct(self.ensure_hasher_layout())
      }
      match self.imported_base_for_semantic(id) {
        Some(base) => self.imported_layout_ty(base, [])
        None => @ir.TEnum(self.semantic_named_id(id))
      }
    }
    @sem.Type::EnumInst(id, args) => {
      if is_builtin_iter(id) {
        let elem = if args.length() > 0 {
          self.semantic_ty_to_ir(args[0])
        } else {
          @ir.TRawPtr
        }
        return @ir.TFunc([], @ir.TErrorResult(elem, []), [])
      }
      if is_builtin_string_builder(id) {
        return @ir.TStruct(self.ensure_string_builder_layout())
      }
      if is_builtin_hasher(id) {
        return @ir.TStruct(self.ensure_hasher_layout())
      }
      let ir_args : Array[Ty] = []
      for arg in args {
        ir_args.push(self.semantic_ty_to_ir(arg))
      }
      match self.imported_base_for_semantic(id) {
        Some(base) => {
          if self.type_args_concrete(ir_args) {
            self.imported_layout_ty(base, ir_args)
          } else {
            self.diagnostics.push(lower_diag(
              "<类型布局>", 1, 1,
              "导入泛型枚举“" + base + "”的实例化实参尚未具体化。",
            ))
            @ir.TEnum(0)
          }
        }
        None => if ir_args.length() > 0 {
          let base = self.local_specialized_base(id)
          if base.length() > 0 && self.type_args_concrete(ir_args) {
            @ir.TEnum(self.specialize_enum_type(base, ir_args))
          } else {
            @ir.TEnum(self.semantic_named_id(id))
          }
        } else {
          @ir.TEnum(self.semantic_named_id(id))
        }
      }
    }
    @sem.Type::Refined(_, base) => self.semantic_ty_to_ir(base)
    _ => @ir.TRawPtr
  }
}

fn LowerCtx::populate_checked_types(
  self : LowerCtx,
  semantic_output : @sem.SemanticOutput,
) -> Unit {
  for node in semantic_output.checked_declarations.nodes {
    let key = checked_meta_key(node.meta)
    let ty = self.semantic_ty_to_ir(node.ty)
    self.checked_types[key] = ty
    self.checked_semantic_types[key] = node.ty
    match node.semantic {
      Some(metadata) => {
        match metadata.call {
          Some(resolution) => self.checked_calls[key] = resolution
          None => ()
        }
        match metadata.enum_construct {
          Some(resolution) => self.checked_enum_constructs[key] = resolution
          None => ()
        }
        match metadata.struct_construct {
          Some(resolution) => self.checked_struct_constructs[key] = resolution
          None => ()
        }
      }
      None => ()
    }
  }
  for body in semantic_output.checked_declarations.functions {
    self.checked_function_types[checked_meta_key(body.meta)] = body.signature
  }
}

fn LowerCtx::decl_effect_info(
  self : LowerCtx,
  decl : @ast.FunctionDecl,
) -> (Bool, Array[Int]) {
  match decl.effect {
    Some(@ast.EffectSpec::RaiseAny) | Some(@ast.EffectSpec::RaisePolymorphic) =>
      (true, [])
    Some(@ast.EffectSpec::RaiseTypes(types)) => {
      let ids : Array[Int] = []
      for te in types {
        match te.kind {
          @ast.TypeKind::Named(name, _, _) =>
            match self.error_ids.get(name) {
              Some(id) => ids.push(id)
              None => ids.push(0)
            }
          _ => ids.push(0)
        }
      }
      (true, ids)
    }
    _ => (false, [])
  }
}

fn LowerCtx::resolve_decl_type(self : LowerCtx, decl : @ast.FunctionDecl) -> (Ty, Array[Ty]) {
  let semantic = if self.ignore_checked_metadata {
    None
  } else {
    self.checked_function_types.get(checked_meta_key(decl.meta))
  }
  let params : Array[Ty] = []
  for i in 0..<decl.params.length() {
    let p = decl.params[i]
    let ty = match p.type_expr {
      Some(te) => self.resolve_type(te)
      None => match semantic {
        Some(sig) if i < sig.params.length() => self.semantic_ty_to_ir(sig.params[i])
        _ => @ir.TRawPtr
      }
    }
    params.push(ty)
  }
  let ret = match decl.return_type {
    Some(te) => self.resolve_type(te)
    None => match semantic {
      Some(sig) => self.semantic_ty_to_ir(sig.ret)
      None => @ir.TUnit
    }
  }

  (ret, params)
}

fn lower_default_value(ctx : LowerCtx, b : FuncBuilder, ty : Ty, meta : @ast.NodeMeta) -> Int {
  match ty {
    @ir.TUnit => -1
    @ir.TBool => {
      let v = b.new_value(@ir.TBool)
      b.emit(instr_const_bool(v, false))
      v
    }
    @ir.TInt(_, _) => {
      let v = b.new_value(ty)
      b.emit(instr_const_int(v, 0L))
      v
    }
    @ir.TFloat(_) => {
      let v = b.new_value(ty)
      b.emit(instr_const_float(v, 0.0))
      v
    }
    @ir.TChar => {
      let v = b.new_value(@ir.TChar)
      b.emit(instr_const_char(v, 0))
      v
    }
    @ir.TRawPtr => {
      let i = b.new_value(ty_i64())
      b.emit(instr_const_int(i, 0L))
      let p = b.new_value(@ir.TRawPtr)
      b.emit(instr_convert(@ir.IntToPtr, p, i, true))
      p
    }
    _ => {
      if is_managed(ty) {
        let i = b.new_value(ty_i64())
        b.emit(instr_const_int(i, 0L))
        let p = b.new_value(@ir.TRawPtr)
        b.emit(instr_convert(@ir.IntToPtr, p, i, true))
        let r = b.new_value(ty)
        b.emit(instr_convert(@ir.PtrToRef, r, p, true))
        r
      } else {
        ctx.report(meta, "无法为零值类型“" + ty_name(ty) + "”生成默认值。")
        let v = b.new_value(ty)
        b.emit(instr_const_int(v, 0L))
        v
      }
    }
  }
}

fn lower_coerce(
  ctx : LowerCtx,
  b : FuncBuilder,
  value : Int,
  from_ty : Ty,
  to_ty : Ty,
  meta : @ast.NodeMeta,
) -> Int {
  if lower_ty_equal(from_ty, to_ty) {
    return value
  }
  match (from_ty, to_ty) {
    (@ir.TInt(fw, fs), @ir.TInt(tw, ts)) => {
      let op = if int_width_bits(tw) < int_width_bits(fw) {
        @ir.IntTrunc
      } else if int_width_bits(tw) > int_width_bits(fw) {
        if is_signed(fs) {
          @ir.IntExtend
        } else {
          @ir.IntZext
        }
      } else {
        @ir.IntCast
      }
      let v = b.new_value(to_ty)
      b.emit(instr_convert(op, v, value, is_signed(ts)))
      v
    }
    (@ir.TChar, @ir.TInt(_, _)) => {
      let v = b.new_value(to_ty)
      b.emit(instr_convert(@ir.IntCast, v, value, true))
      v
    }
    (@ir.TInt(_, _), @ir.TChar) => {
      let v = b.new_value(to_ty)
      b.emit(instr_convert(@ir.IntCast, v, value, true))
      v
    }
    (@ir.TInt(fw, fs), @ir.TFloat(_)) => {
      let v = b.new_value(to_ty)
      if !is_signed(fs) && int_width_bits(fw) < 64 {
        let wide_ty = @ir.TInt(@ir.I64, @ir.Signed)
        let widened = b.new_value(wide_ty)
        b.emit(instr_convert(@ir.IntZext, widened, value, false))
        b.emit(instr_convert(@ir.IntToFloat, v, widened, true))
      } else {
        b.emit(instr_convert(@ir.IntToFloat, v, value, is_signed(fs)))
      }
      v
    }
    (@ir.TFloat(_), @ir.TInt(_, _)) => {
      let v = b.new_value(to_ty)
      b.emit(instr_convert(@ir.FloatToInt, v, value, true))
      v
    }
    (@ir.TFloat(_), @ir.TFloat(_)) => {
      let v = b.new_value(to_ty)
      b.emit(instr_convert(@ir.FloatCast, v, value, true))
      v
    }
    (@ir.TRawPtr, @ir.TInt(_, _)) => {
      let v = b.new_value(to_ty)
      b.emit(instr_convert(@ir.PtrToInt, v, value, true))
      v
    }
    (@ir.TInt(_, _), @ir.TRawPtr) => {
      let v = b.new_value(@ir.TRawPtr)
      b.emit(instr_convert(@ir.IntToPtr, v, value, true))
      v
    }
    (_, @ir.TRawPtr) => {
      if is_managed(from_ty) {
        let v = b.new_value(@ir.TRawPtr)
        b.emit(instr_convert(@ir.RefToPtr, v, value, true))
        v
      } else {
        ctx.report(meta, "无法把“" + ty_name(from_ty) + "”转换为原始指针。")
        value
      }
    }
    (@ir.TRawPtr, _) => {
      if is_managed(to_ty) {
        let v = b.new_value(to_ty)
        b.emit(instr_convert(@ir.PtrToRef, v, value, true))
        v
      } else {
        ctx.report(meta, "无法把原始指针转换为“" + ty_name(to_ty) + "”。")
        value
      }
    }
    (@ir.TFixedArray(elem, _), @ir.TArray(target)) if lower_ty_equal(elem, target) => {
      let raw = ctx.runtime_call(
        b, "运行库_定长数组转数组", [value], @ir.TRawPtr, meta,
      )
      lower_coerce(ctx, b, raw, @ir.TRawPtr, @ir.TArray(target), meta)
    }
    _ => {
      ctx.report(meta, "无法把“" + ty_name(from_ty) + "”转换为“" + ty_name(to_ty) + "”。")
      value
    }
  }
}

fn LowerCtx::find_sig(self : LowerCtx, name : String) -> LowerSig? {
  self.funcs.get(name)
}

fn LowerCtx::call_named(
  self : LowerCtx,
  b : FuncBuilder,
  name : String,
  args : Array[Int],
  arg_tys : Array[Ty],
  meta : @ast.NodeMeta,
  expected : Ty?,
) -> (Int, Ty) {
  let sig = match self.find_sig(name) {
    Some(s) => s
    None => {
      self.report(meta, "未定义的函数“" + name + "”。")
      let ty = match expected {
        Some(t) => t
        None => @ir.TRawPtr
      }
      return (lower_default_value(self, b, ty, meta), ty)
    }
  }
  if args.length() != sig.params.length() {
    self.report(
      meta,
      "函数“" + name + "”需要 " + sig.params.length().to_string() + " 个实参，实际为 " +
      args.length().to_string() + "。",
    )
  }
  let values : Array[Int] = []
  for i in 0..<args.length() {
    if i < sig.params.length() {
      values.push(lower_coerce(self, b, args[i], arg_tys[i], sig.params[i], meta))
    } else {
      values.push(args[i])
    }
  }
  if sig.is_external {
    if sig.is_syscall && values.length() > 0 {
      let rest : Array[Int] = []
      for i in 1..<values.length() {
        rest.push(values[i])
      }
      let result = if ty_equal(sig.ret, @ir.TUnit) {
        -1
      } else {
        b.new_value(sig.ret)
      }
      b.emit(instr_syscall(values[0], rest, result))
      (result, sig.ret)
    } else {
      let result = if ty_equal(sig.ret, @ir.TUnit) {
        -1
      } else {
        b.new_value(sig.ret)
      }
      b.emit(instr_call_external(sig.external_index, values, result))
      (result, sig.ret)
    }
  } else if sig.fallible {
    let result_ty = @ir.TErrorResult(sig.ret, sig.errors)
    let result = b.new_value(result_ty)
    b.emit(instr_call_fallible(sig.index, values, result))
    (result, result_ty)
  } else {
    let result = if ty_equal(sig.ret, @ir.TUnit) {
      -1
    } else {
      b.new_value(sig.ret)
    }
    b.emit(instr_call(sig.index, values, result))
    (result, sig.ret)
  }
}

fn LowerCtx::runtime_call(
  self : LowerCtx,
  b : FuncBuilder,
  name : String,
  args : Array[Int],
  ret_ty : Ty,
  meta : @ast.NodeMeta,
) -> Int {
  let sig = match self.find_sig(name) {
    Some(s) => s
    None => {
      self.report(meta, "缺少运行库函数“" + name + "”。")
      return lower_default_value(self, b, ret_ty, meta)
    }
  }
  let values : Array[Int] = []
  for i in 0..<args.length() {
    if i < sig.params.length() {
      values.push(lower_coerce(self, b, args[i], b.value_ty(args[i]), sig.params[i], meta))
    } else {
      values.push(args[i])
    }
  }
  let result = if ty_equal(ret_ty, @ir.TUnit) { -1 } else { b.new_value(ret_ty) }
  b.emit(instr_call(sig.index, values, result))
  result
}

fn LowerCtx::to_text(
  self : LowerCtx,
  b : FuncBuilder,
  value : Int,
  ty : Ty,
  meta : @ast.NodeMeta,
) -> Int {
  match ty {
    @ir.TText => value
    @ir.TInt(@ir.I32, @ir.Signed) => self.runtime_call(b, "运行库_整数转文本", [value], @ir.TText, meta)
    @ir.TInt(@ir.I64, @ir.Signed) => self.runtime_call(b, "运行库_长整数转文本", [value], @ir.TText, meta)
    @ir.TInt(_, _) => {
      let i64 = lower_coerce(self, b, value, ty, ty_i64(), meta)
      self.runtime_call(b, "运行库_长整数转文本", [i64], @ir.TText, meta)
    }
    @ir.TBool => self.runtime_call(b, "运行库_布尔转文本", [value], @ir.TText, meta)
    @ir.TChar =>
      self.runtime_call(b, "运行库_字符转文本", [value], @ir.TText, meta)
    @ir.TFloat(@ir.F64) => self.runtime_call(b, "运行库_浮点转文本", [value], @ir.TText, meta)
    @ir.TFloat(@ir.F32) => {
      let f64 = lower_coerce(self, b, value, @ir.TFloat(@ir.F32), ty_f64(), meta)
      self.runtime_call(b, "运行库_浮点转文本", [f64], @ir.TText, meta)
    }
    @ir.TError(_) => self.runtime_call(b, "运行库_错误转文本", [value], @ir.TText, meta)
    @ir.TRawPtr => {
      let i64 = lower_coerce(self, b, value, @ir.TRawPtr, ty_i64(), meta)
      self.runtime_call(b, "运行库_长整数转文本", [i64], @ir.TText, meta)
    }
    @ir.TStruct(id) => if id == self.string_builder_layout {
      let text = b.new_value(@ir.TText)
      b.emit(instr_struct_get(text, value, 0))
      text
    } else {
      let type_key = self.lower_value_type_key(ty)
      let method_key = type_key + "::to_string"
      match self.impl_methods.get(method_key) {
        Some(symbol) => match self.find_sig(symbol) {
          Some(sig) => {
            let result = self.call_named(
              b, sig.name, [value], [ty], meta, Some(@ir.TText),
            )
            result.0
          }
          None => {
            self.report(meta, "输出缺少文本转换函数“" + symbol + "”。")
            let idx = self.module.add_constant(@ir.CText(""))
            let empty = b.new_value(@ir.TText)
            b.emit(instr_const_text(empty, idx))
            empty
          }
        }
        None => {
          self.report(meta, "输出暂不支持类型“" + ty_name(ty) + "”。")
          let idx = self.module.add_constant(@ir.CText(""))
          let empty = b.new_value(@ir.TText)
          b.emit(instr_const_text(empty, idx))
          empty
        }
      }
    }
    _ => {
      let type_key = self.lower_value_type_key(ty)
      let method_key = type_key + "::to_string"
      match self.impl_methods.get(method_key) {
        Some(symbol) => match self.find_sig(symbol) {
          Some(sig) => {
            let result = self.call_named(
              b, sig.name, [value], [ty], meta, Some(@ir.TText),
            )
            result.0
          }
          None => {
            self.report(meta, "输出缺少文本转换函数“" + symbol + "”。")
            let idx = self.module.add_constant(@ir.CText(""))
            let empty = b.new_value(@ir.TText)
            b.emit(instr_const_text(empty, idx))
            empty
          }
        }
        None => {
          self.report(meta, "输出暂不支持类型“" + ty_name(ty) + "”。")
          let idx = self.module.add_constant(@ir.CText(""))
          let empty = b.new_value(@ir.TText)
          b.emit(instr_const_text(empty, idx))
          empty
        }
      }
    }
  }
}

fn LowerCtx::field_index(self : LowerCtx, type_name : String, field : String) -> Int {
  match self.struct_fields.get(type_name) {
    Some(fields) => {
      for i in 0..<fields.length() {
        if fields[i] == field {
          return i
        }
      }
      -1
    }
    None => -1
  }
}

fn LowerCtx::struct_field_ty(self : LowerCtx, id : Int, index : Int) -> Ty {
  for name in self.struct_ids.keys() {
    if self.struct_ids.get(name) is Some(found) && found == id {
      match self.struct_field_types.get(name) {
        Some(tys) => if index >= 0 && index < tys.length() { return tys[index] }
        None => ()
      }
    }
  }
  @ir.TRawPtr
}

fn LowerCtx::struct_name_of(self : LowerCtx, id : Int) -> String {
  for name in self.struct_ids.keys() {
    if self.struct_ids.get(name) is Some(found) && found == id {
      return name
    }
  }
  ""
}

fn LowerCtx::enum_name_of(self : LowerCtx, id : Int) -> String {
  for name in self.enum_ids.keys() {
    if self.enum_ids.get(name) is Some(found) && found == id {
      return name
    }
  }
  ""
}

fn LowerCtx::enum_case_fields(self : LowerCtx, ctor : String) -> Array[String] {
  match self.ctor_fields.get(ctor) {
    Some(fields) => fields
    None => []
  }
}

fn LowerCtx::enum_case_owner(self : LowerCtx, ctor : String) -> Int {
  match self.ctor_owner.get(ctor) {
    Some(id) => id
    None => -1
  }
}

fn LowerCtx::enum_case_tag(self : LowerCtx, ctor : String) -> Int {
  match self.ctor_tag.get(ctor) {
    Some(tag) => tag
    None => -1
  }
}

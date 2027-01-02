///|
/// 降级基础：配置模型、上下文状态与核心诊断/调用辅助。

/// 语义层到自研中间表示的降级入口。
///
/// 输入为语义分析输出；优先使用类型化语法树与已检查声明集合中的完整函数体、
/// 顶层语句、模块初始化语句和测试声明。输出为通过结构校验的中间表示模块，
/// 失败时返回 SI1xxx 内部诊断列表。

pub(all) struct TargetParams {
  arch : String
  pointer_width : Int
  stack_align : Int
  debug_info : Bool
  /// 当前平台可表达的正常退出码上限：宿主平台 255，裸机 127。
  exit_code_limit : Int
}

pub fn default_target_params() -> TargetParams {
  {
    arch: "x86_64",
    pointer_width: 64,
    stack_align: 16,
    debug_info: false,
    exit_code_limit: 255,
  }
}

pub(all) struct LowerOptions {
  collect_all_diagnostics : Bool
  /// 调试与默认配置保留断言求值；发布配置不生成断言求值代码。
  assertions_enabled : Bool
  /// 是否为用户函数插入调用栈进入/离开跟踪；运行库自身编译时关闭，避免诊断函数递归。
  instrument_frames : Bool
  /// 是否按 `#intrinsic` 标注把函数体替换为原语。仅依赖包开启：官方工具链对用户
  /// 代码里的标注不作重定向，保持一致。
  honor_intrinsic : Bool
}

pub fn default_lower_options() -> LowerOptions {
  {
    collect_all_diagnostics: true,
    assertions_enabled: true,
    instrument_frames: true,
    honor_intrinsic: false,
  }
}

/// 按构建配置构造降级选项：发布配置不生成断言求值代码。
pub fn lower_options_for_profile(release : Bool) -> LowerOptions {
  {
    collect_all_diagnostics: true,
    assertions_enabled: !release,
    instrument_frames: true,
    honor_intrinsic: false,
  }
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
  slot : @ir.SlotId
  ty : Ty
  mutable : Bool
}

///|
/// 降级层的参数调用布局。
struct LowerParamSpec {
  name : String
  label : String?
  kind : @sem.ParamKind
  default_value : @sem.Expr?
}

///|
/// 把常量表达式折叠为字面量：字面量、指向顶层固定名称的引用，
/// 以及其上的一元与二元整数运算。无法折叠时返回空。
fn LowerCtx::fold_const_expr(
  self : LowerCtx,
  expr : @sem.Expr,
  depth : Int,
) -> @sem.Expr? {
  if depth > 16 {
    return None
  }
  match expr.kind {
    @sem.ExprKind::Literal(_) => Some(expr)
    @sem.ExprKind::Var(name) => match self.const_inits.get(name) {
      Some(init) => self.fold_const_expr(init, depth + 1)
      None => None
    }
    @sem.ExprKind::Unary(unary) => {
      let folded = match self.fold_const_expr(unary.operand, depth + 1) {
        Some(found) => found
        None => return None
      }
      match (unary.op, folded.kind) {
        (@sem.UnaryOp::Neg, @sem.ExprKind::Literal(@sem.Literal::Int(v))) =>
          Some({ ..folded, kind: @sem.ExprKind::Literal(@sem.Literal::Int(-v)) })
        (@sem.UnaryOp::Neg, @sem.ExprKind::Literal(@sem.Literal::Int64(v))) =>
          Some({ ..folded, kind: @sem.ExprKind::Literal(@sem.Literal::Int64(-v)) })
        (@sem.UnaryOp::Neg, @sem.ExprKind::Literal(@sem.Literal::Float(v))) =>
          Some({ ..folded, kind: @sem.ExprKind::Literal(@sem.Literal::Float(-v)) })
        (@sem.UnaryOp::Pos, _) => Some(folded)
        _ => None
      }
    }
    @sem.ExprKind::Binary(binary) => {
      let left = match self.fold_const_expr(binary.left, depth + 1) {
        Some(found) => found
        None => return None
      }
      let right = match self.fold_const_expr(binary.right, depth + 1) {
        Some(found) => found
        None => return None
      }
      match (binary.op, left.kind, right.kind) {
        (@sem.BinaryOp::Add, @sem.ExprKind::Literal(@sem.Literal::Int(a)),
          @sem.ExprKind::Literal(@sem.Literal::Int(b))) =>
          Some({ ..left, kind: @sem.ExprKind::Literal(@sem.Literal::Int(a + b)) })
        (@sem.BinaryOp::Sub, @sem.ExprKind::Literal(@sem.Literal::Int(a)),
          @sem.ExprKind::Literal(@sem.Literal::Int(b))) =>
          Some({ ..left, kind: @sem.ExprKind::Literal(@sem.Literal::Int(a - b)) })
        (@sem.BinaryOp::Mul, @sem.ExprKind::Literal(@sem.Literal::Int(a)),
          @sem.ExprKind::Literal(@sem.Literal::Int(b))) =>
          Some({ ..left, kind: @sem.ExprKind::Literal(@sem.Literal::Int(a * b)) })
        (@sem.BinaryOp::Div, @sem.ExprKind::Literal(@sem.Literal::Int(a)),
          @sem.ExprKind::Literal(@sem.Literal::Int(b))) => if b == 0 {
          None
        } else {
          Some({ ..left, kind: @sem.ExprKind::Literal(@sem.Literal::Int(a / b)) })
        }
        (@sem.BinaryOp::Mod, @sem.ExprKind::Literal(@sem.Literal::Int(a)),
          @sem.ExprKind::Literal(@sem.Literal::Int(b))) => if b == 0 {
          None
        } else {
          Some({ ..left, kind: @sem.ExprKind::Literal(@sem.Literal::Int(a % b)) })
        }
        (@sem.BinaryOp::Shl, @sem.ExprKind::Literal(@sem.Literal::Int(a)),
          @sem.ExprKind::Literal(@sem.Literal::Int(b))) => if b < 0 || b > 31 {
          None
        } else {
          Some({ ..left, kind: @sem.ExprKind::Literal(@sem.Literal::Int(a << b)) })
        }
        (@sem.BinaryOp::Shr, @sem.ExprKind::Literal(@sem.Literal::Int(a)),
          @sem.ExprKind::Literal(@sem.Literal::Int(b))) => if b < 0 || b > 31 {
          None
        } else {
          Some({ ..left, kind: @sem.ExprKind::Literal(@sem.Literal::Int(a >> b)) })
        }
        (@sem.BinaryOp::BitAnd, @sem.ExprKind::Literal(@sem.Literal::Int(a)),
          @sem.ExprKind::Literal(@sem.Literal::Int(b))) =>
          Some({ ..left, kind: @sem.ExprKind::Literal(@sem.Literal::Int(a & b)) })
        (@sem.BinaryOp::BitOr, @sem.ExprKind::Literal(@sem.Literal::Int(a)),
          @sem.ExprKind::Literal(@sem.Literal::Int(b))) =>
          Some({ ..left, kind: @sem.ExprKind::Literal(@sem.Literal::Int(a | b)) })
        (@sem.BinaryOp::BitXor, @sem.ExprKind::Literal(@sem.Literal::Int(a)),
          @sem.ExprKind::Literal(@sem.Literal::Int(b))) =>
          Some({ ..left, kind: @sem.ExprKind::Literal(@sem.Literal::Int(a ^ b)) })
        _ => None
      }
    }
    _ => None
  }
}

///|
/// 从声明参数列表提取降级布局；默认参数表达式在声明包上下文中折叠为字面量，
/// 使调用点无需解析声明包的私有常量。
fn LowerCtx::lower_param_specs(
  self : LowerCtx,
  params : Array[@sem.Param],
) -> Array[LowerParamSpec] {
  let result : Array[LowerParamSpec] = []
  for param in params {
    let folded = match param.default_value {
      Some(expr) => self.fold_const_expr(expr, 0)
      None => None
    }
    result.push({
      name: param.name,
      label: @sem.param_label(param),
      kind: param.kind,
      default_value: match folded {
        Some(found) => Some(found)
        None => param.default_value
      },
    })
  }
  result
}

struct LowerSig {
  name : String
  index : @ir.FunctionId
  params : Array[Ty]
  ret : Ty
  fallible : Bool
  errors : Array[@ir.TypeId]
  is_external : Bool
  external_index : @ir.ExternalId
  is_syscall : Bool
  param_specs : Array[LowerParamSpec]
}

struct LowerLoop {
  break_block : @ir.BlockId
  continue_block : @ir.BlockId
  cleanup_depth : Int
  result_slot : @ir.SlotId
  result_ty : Ty
  label : String?
}

struct ErrorCapture {
  error_slot : @ir.SlotId
  error_block : @ir.BlockId
}

struct FoldContext {
  acc_slots : Array[@ir.SlotId]
  acc_tys : Array[Ty]
  continue_block : @ir.BlockId
  cleanup_depth : Int
  label : String?
}

struct LowerCtx {
  module : Module
  struct_ids : Map[String, @ir.TypeId]
  enum_ids : Map[String, @ir.TypeId]
  aliases : Map[String, @sem.TypeExpr]
  error_ids : Map[String, @ir.TypeId]
  struct_fields : Map[String, Array[String]]
  struct_field_types : Map[String, Array[Ty]]
  enum_variants : Map[String, Array[String]]
  enum_variant_tags : Map[String, Int]
  enum_variant_owner : Map[String, @ir.TypeId]
  enum_variant_fields : Map[String, Array[String]]
  variant_fields_by_type : Map[String, Array[String]]
  ctor_owner : Map[String, @ir.TypeId]
  ctor_tag : Map[String, Int]
  ctor_fields : Map[String, Array[String]]
  impl_methods : Map[String, String]
  trait_impl_methods : Map[String, String]
  funcs : Map[String, LowerSig]
  const_inits : Map[String, @sem.Expr]
  linked_signatures : Map[String, @sem.LinkedFunctionSignature]
  linked_stubs : Map[String, LowerSig]
  linked_values : Map[String, @sem.LinkedValueSignature]
  linked_value_stubs : Map[String, LowerSig]
  struct_decls : Map[String, @sem.StructDecl]
  enum_decls : Map[String, @sem.EnumDecl]
  specialized_structs : Map[String, @ir.TypeId]
  specialized_enums : Map[String, @ir.TypeId]
  specialized_type_base : Map[@ir.TypeId, String]
  /// 布局创建时所属包（用于泛型实例名归一：本地名与导入名对齐）。
  layout_package : Map[@ir.TypeId, String]
  specialized_type_args : Map[@ir.TypeId, Array[Ty]]
  specialized_enum_payload_types : Map[String, Array[Ty]]
  checked_semantic_types : Map[String, @sem.Type]
  checked_semantic_errors : Map[String, Array[@sem.Type]]
  checked_function_types : Map[String, @sem.FuncType]
  checked_enum_constructs : Map[String, @sem.EnumConstructResolution]
  checked_struct_constructs : Map[String, @sem.StructConstructResolution]
  generic_sources : Map[String, @sem.TopItem]
  imported_types : Map[String, @sem.TopItem]
  type_reexports : Map[String, String]
  /// 值符号的再导出键（`包::名` → 声明包符号键）。
  value_reexports : Map[String, String]
  required_link_symbols : Map[String, Bool]
  mut type_context_package : String
  mut specialization_types : Map[String, Ty]
  specialized_functions : Map[String, String]
  checked_calls : Map[String, @sem.CallResolution]
  mut current_package_path : String
  mut generic_params : Map[String, Bool]
  globals : Map[String, Ty]
  /// 模块级整型固定名称的字面量取值，供常量模式按等值比较使用。
  const_int_values : Map[String, Int64]
  diagnostics : Array[@pub.Diagnostic]
  source_file : String
  package_aliases : Map[String, String]
  /// 各包的导入别名表，单态化切到声明包后按它解析包引用。
  mut all_package_aliases : Map[String, Map[String, String]]
  package_member_aliases : Map[String, String]
  checked_types : Map[String, Ty]
  checked_errors : Map[String, Array[@ir.TypeId]]
  enum_payload_types : Map[String, Array[Ty]]
  /// 按「包路径::枚举名::构造子」登记的载荷类型，避免跨包同名构造子串味。
  enum_payload_types_by_owner : Map[String, Array[Ty]]
  mut ignore_checked_metadata : Bool
  mut current_fallible : Bool
  mut current_ret : Ty
  mut current_errors : Array[@ir.TypeId]
  error_captures : Array[ErrorCapture]
  fold_contexts : Array[FoldContext]
  mut boxed_vars : Map[@ir.SlotId, Bool]
  local_call_targets : Array[Map[String, String]]
  trait_names : Map[String, Bool]
  trait_function_decls : Map[String, @sem.FunctionDecl]
  active_trait_instantiations : Array[(String, Ty)]
  trait_methods : Map[String, @sem.MethodSig]
  trait_specialized : Map[String, String]
  /// 特质缺省方法体：`特质名::方法名` 到单态化仓库键的映射。
  trait_default_sources : Map[String, String]
  /// 单态实例名到类型实参映射，供省略实参的默认表达式解析类型参数。
  specialize_arg_maps : Map[String, Map[String, Ty]]
  mut hasher_layout : @ir.TypeId
  mut untyped_error_layout : @ir.TypeId
  mut current_hidden_env : @ir.ValueId
  mut current_function_name : String
  /// 迭代器结构体类型 id → 元素类型。
  iter_struct_elems : Map[@ir.TypeId, Ty]
  mut active_loops : Array[LowerLoop]
  mut active_cleanup_depth : Int
  mut temp_id : Int
  mut assertions_enabled : Bool
  mut instrument_frames : Bool
  /// 是否按 `#intrinsic` 标注替换函数体；仅依赖包为真。
  mut honor_intrinsic : Bool
  mut exit_code_limit : Int
  runtime_names : Map[String, Bool]
  /// 目标架构名（x86_64 / aarch64），供目标能力相关的内建降级检查使用。
  mut arch : String
  refined_runtime : Map[String, String]
  refined_inner : Map[String, String]
  refined_mode : Map[String, Bool]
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

fn LowerCtx::report(self : LowerCtx, meta : @sem.NodeMeta, message : String) -> Unit {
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

fn LowerCtx::text_constant(
  self : LowerCtx,
  b : FuncBuilder,
  text : String,
) -> @ir.ValueId {
  let index = self.module.add_constant(@ir.CText(text))
  let value = b.new_value(@ir.TText)
  b.emit(instr_const_text(value, index))
  value
}

///|
/// 按包与类型名判断中间表示类型是否指向指定枚举（兼容本包短名与跨包全名）。
fn lower_type_is_package_enum(name : String, pkg : String, short : String) -> Bool {
  if name == pkg + "::" + short || name == short {
    return true
  }
  if @pub.text_ends_with(name, pkg + "::" + short) {
    return true
  }
  if @pub.text_ends_with(name, last_type_name_segment(pkg) + "::" + short) {
    return true
  }
  false
}

fn lower_ty_equal(a : Ty, b : Ty) -> Bool {
  ty_equal(a, b)
}

fn checked_meta_key(meta : @sem.NodeMeta) -> String {
  meta.file + ":" + meta.span.start.line.to_string() + ":" +
  meta.span.start.column.to_string() + ":" + meta.span.end.line.to_string() + ":" +
  meta.span.end.column.to_string()
}

fn LowerCtx::checked_type_of(self : LowerCtx, meta : @sem.NodeMeta) -> Ty? {
  if self.ignore_checked_metadata {
    // 单态化函数体沿用声明节点的语义类型，但须按当前类型实参重新映射，
    // 避免直接采用泛型占位或丢弃已检查类型导致推断回退为原始指针。
    match self.checked_semantic_types.get(checked_meta_key(meta)) {
      Some(semantic_ty) => {
        let mapped = self.semantic_ty_to_ir(semantic_ty)
        if ty_equal(mapped, @ir.TRawPtr) || ty_equal(mapped, @ir.TAny) {
          None
        } else {
          Some(mapped)
        }
      }
      None => None
    }
  } else {
    self.checked_types.get(checked_meta_key(meta))
  }
}


fn LowerCtx::ty_from_i64_bits(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  to_ty : Ty,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  match to_ty {
    @ir.TInt(_, _) => lower_coerce(self, b, value, ty_i64(), to_ty, meta)
    @ir.TFloat(@ir.F64) => {
      let out = b.new_value(to_ty)
      b.emit(instr_convert(@ir.Bitcast, out, value))
      out
    }
    @ir.TFloat(@ir.F32) => {
      let narrow = b.new_value(ty_i32())
      b.emit(instr_convert(@ir.IntTrunc, narrow, value))
      let out = b.new_value(to_ty)
      b.emit(instr_convert(@ir.Bitcast, out, narrow))
      out
    }
    @ir.TChar => lower_coerce(self, b, value, ty_i64(), @ir.TChar, meta)
    @ir.TBool => {
      let out = b.new_value(@ir.TBool)
      let zero = self.int_const(b, ty_i64(), 0L)
      b.emit(instr_int_cmp(@ir.PNotEqual, out, value, zero))
      out
    }
    @ir.TText | @ir.TBytes | @ir.TArray(_) | @ir.TFixedArray(_, _) |
    @ir.TMap(_, _) | @ir.TStruct(_) | @ir.TEnum(_) | @ir.TError(_) |
    @ir.TErrorResult(_, _) | @ir.TOption(_) | @ir.TRefCell(_) |
    @ir.TArrayView(_, _) | @ir.TStringView | @ir.TBytesView |
    @ir.TTuple(_) => {
      let ptr = lower_coerce(self, b, value, ty_i64(), @ir.TRawPtr, meta)
      lower_coerce(self, b, ptr, @ir.TRawPtr, to_ty, meta)
    }
    _ => lower_coerce(self, b, value, ty_i64(), to_ty, meta)
  }
}

fn LowerCtx::find_sig(self : LowerCtx, name : String) -> LowerSig? {
  self.funcs.get(name)
}

fn LowerCtx::call_named(
  self : LowerCtx,
  b : FuncBuilder,
  name : String,
  args : Array[@ir.ValueId],
  arg_tys : Array[Ty],
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty) {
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
  let values : Array[@ir.ValueId] = []
  for i in 0..<args.length() {
    if i < sig.params.length() {
      values.push(lower_coerce(self, b, args[i], arg_tys[i], sig.params[i], meta))
    } else {
      values.push(args[i])
    }
  }
  if name == "运行库_内存复制" && values.length() == 3 &&
    ty_equal(sig.ret, @ir.TUnit) {
    b.emit(instr_mem_copy(values[0], values[1], values[2]))
    return (@ir.ValueId::from_int(-1), sig.ret)
  }
  if sig.is_external {
    if sig.is_syscall && values.length() > 0 {
      let rest : Array[@ir.ValueId] = []
      for i in 1..<values.length() {
        rest.push(values[i])
      }
      let result = if ty_equal(sig.ret, @ir.TUnit) {
        @ir.ValueId::from_int(-1)
      } else {
        b.new_value(sig.ret)
      }
      b.emit(instr_syscall(values[0], rest, result))
      (result, sig.ret)
    } else {
      let result = if ty_equal(sig.ret, @ir.TUnit) {
        @ir.ValueId::from_int(-1)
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
    if self.call_effect_polymorphic_nonfallible(sig.errors, arg_tys, meta) {
      // 效应多态：所有函数实参都无错误效应时调用点不产生错误，直接取正常值。
      let ok = b.new_value(sig.ret)
      b.emit(instr_unwrap_normal(ok, result))
      (ok, sig.ret)
    } else {
      (result, result_ty)
    }
  } else {
    let result = if ty_equal(sig.ret, @ir.TUnit) {
      @ir.ValueId::from_int(-1)
    } else {
      b.new_value(sig.ret)
    }
    b.emit(instr_call(sig.index, values, result))
    (result, sig.ret)
  }
}

///|
/// 查导入别名：先按当前包，未命中时按单态化切换后的声明包。
/// 再导出与跨包泛型单态化会让声明包与当前包的别名表不同。
fn LowerCtx::lookup_package_alias(self : LowerCtx, alias : String) -> String? {
  match self.package_aliases.get(alias) {
    Some(target) => return Some(target)
    None => ()
  }
  match self.all_package_aliases.get(self.type_context_package) {
    Some(aliases) => aliases.get(alias)
    None => None
  }
}

fn LowerCtx::runtime_call(
  self : LowerCtx,
  b : FuncBuilder,
  name : String,
  args : Array[@ir.ValueId],
  ret_ty : Ty,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  let sig = match self.find_sig(name) {
    Some(s) => s
    None => {
      self.report(meta, "缺少运行库函数“" + name + "”。")
      return lower_default_value(self, b, ret_ty, meta)
    }
  }
  let values : Array[@ir.ValueId] = []
  for i in 0..<args.length() {
    if i < sig.params.length() {
      values.push(lower_coerce(self, b, args[i], b.value_ty(args[i]), sig.params[i], meta))
    } else {
      values.push(args[i])
    }
  }
  if name == "运行库_内存复制" && values.length() == 3 &&
    ty_equal(ret_ty, @ir.TUnit) {
    b.emit(instr_mem_copy(values[0], values[1], values[2]))
    return @ir.ValueId::from_int(-1)
  }
  let actual_ret = sig.ret
  let result = if ty_equal(ret_ty, @ir.TUnit) {
    @ir.ValueId::from_int(-1)
  } else if ty_equal(actual_ret, @ir.TUnit) {
    b.new_value(ret_ty)
  } else {
    b.new_value(actual_ret)
  }
  b.emit(instr_call(sig.index, values, result))
  if ty_equal(ret_ty, @ir.TUnit) || ty_equal(actual_ret, @ir.TUnit) ||
    ty_equal(actual_ret, ret_ty) {
    return result
  }
  // 调用结果按运行库函数声明的返回类型建值，再强转到调用点要求的类型。
  lower_coerce(self, b, result, actual_ret, ret_ty, meta)
}

///|
/// 调用运行库可失败函数：参数按签名强制转换，返回结果保存为错误结果类型。
/// 调用方负责放置在尝试执行主体内并展开错误通道。
fn LowerCtx::runtime_call_fallible(
  self : LowerCtx,
  b : FuncBuilder,
  name : String,
  args : Array[@ir.ValueId],
  ret_ty : Ty,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  let sig = match self.find_sig(name) {
    Some(s) => s
    None => {
      self.report(meta, "缺少运行库函数“" + name + "”。")
      return (lower_default_value(self, b, ret_ty, meta), ret_ty)
    }
  }
  let values : Array[@ir.ValueId] = []
  for i in 0..<args.length() {
    if i < sig.params.length() {
      values.push(lower_coerce(self, b, args[i], b.value_ty(args[i]), sig.params[i], meta))
    } else {
      values.push(args[i])
    }
  }
  let result_ty = @ir.TErrorResult(sig.ret, sig.errors)
  let result = b.new_value(result_ty)
  b.emit(instr_call_fallible(sig.index, values, result))
  (result, result_ty)
}

///|
/// 在尝试执行主体内立即展开可失败调用；无捕获上下文时保持错误结果。
fn LowerCtx::unwrap_fallible(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  result_ty : Ty,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  match result_ty {
    @ir.TErrorResult(ok_ty, _) =>
      if self.error_captures.length() > 0 {
        let ok_val = self.implicit_unwrap_error(b, value, ok_ty, meta)
        (ok_val, ok_ty)
      } else {
        (value, result_ty)
      }
    _ => (value, result_ty)
  }
}

///|
/// 解析模块里实际登记的全局名（包路径::名字 优先，兼容短名）。
fn LowerCtx::global_symbol_name(self : LowerCtx, name : String) -> String {
  if self.module.find_global(name) >= 0 {
    return name
  }
  if self.current_package_path.length() > 0 {
    let p = self.current_package_path + "::" + name
    if self.module.find_global(p) >= 0 {
      return p
    }
  }
  if self.type_context_package.length() > 0 {
    let p = self.type_context_package + "::" + name
    if self.module.find_global(p) >= 0 {
      return p
    }
  }
  name
}

///|
/// 效应多态：被调函数可失败且没有具体错误 ID（`raise?`）时，调用点是否确实不产生
/// 错误。语义层已把可失败调用的错误效应实例化到调用点节点上（`raise?` 按函数体
/// 推断出的错误集合），因此节点上有错误效应即调用点可失败；节点无效应且所有函数
/// 类型实参都没有错误效应时，调用结果按普通值处理。
fn LowerCtx::call_effect_polymorphic_nonfallible(
  self : LowerCtx,
  sig_errors : Array[@ir.TypeId],
  arg_tys : Array[Ty],
  meta : @sem.NodeMeta,
) -> Bool {
  if sig_errors.length() > 0 {
    return false
  }
  if self.checked_semantic_errors.get(checked_meta_key(meta)) is Some(_) {
    return false
  }
  for ty in arg_tys {
    match ty {
      @ir.TFunc(_, _, errs) => if errs.length() > 0 {
        return false
      }
      _ => ()
    }
  }
  true
}

// SunLot 生态接口 · 职责：生态包目录解析与 MoonBit 接口摘要（pkg.generated.mbti）装载。

using @proj { type SunPkgImport, strip_manifest_comments, split_top_level, parse_import_item }

///|
/// 生态包接口装载失败。
suberror MbtiFailure {
  MbtiFailure(String)
}

///|
/// 抛出带说明的接口装载失败。
fn mbti_fail(message : String) -> Unit raise MbtiFailure {
  raise MbtiFailure(message)
}

///|
/// 构造接口摘要诊断。
fn mbti_diag(path : String, message : String) -> @pub.Diagnostic {
  @driver.config_error("生态包接口摘要「" + path + "」：" + message)
}

///|
/// 列出目录内的 `.suni` 与 `pkg.generated.mbti` 文件。
fn directory_interface_candidates(directory : String) -> (Array[String], Array[String]) {
  let suni_files : Array[String] = []
  let mbti_files : Array[String] = []
  let entries : Array[String] = try {
    @fs.read_dir(directory).to_owned()
  } catch {
    @fs.IOError(_) => []
  }
  entries.mut_view().stable_sort_by(@pub.lexical_compare_text)
  for name in entries {
    if @pub.text_ends_with(name, ".suni") {
      suni_files.push(@pub.path_join(directory, name))
    } else if name == "pkg.generated.mbti" {
      mbti_files.push(@pub.path_join(directory, name))
    }
  }
  (suni_files, mbti_files)
}

///|
/// 在工程根、本地依赖目录与标准库目录中解析生态包目录。
fn resolve_ecosystem_directory(
  import_path : String,
  project_root : String?,
) -> String? {
  let segments = @pub.text_split_char(import_path, '/')
  if segments.length() == 0 {
    return None
  }
  let candidates : Array[String] = []
  if segments.length() >= 2 {
    let module_dir = segments[0] + "/" + segments[1]
    let mut package_rel = ""
    for index in 2..<segments.length() {
      if package_rel.length() > 0 {
        package_rel = package_rel + "/"
      }
      package_rel = package_rel + segments[index]
    }
    match project_root {
      Some(root) => {
        let base = @pub.path_join(@pub.path_join(root, "third_party"), module_dir)
        if package_rel.length() > 0 {
          candidates.push(@pub.path_join(base, package_rel))
        } else {
          candidates.push(base)
        }
      }
      None => ()
    }
  }
  if @pub.text_starts_with(import_path, "moonbitlang/core/") {
    let chars = import_path.to_array()
    let rel = String::from_array(chars[17:chars.length()])
    match @env.get_env_var("MOON_HOME") {
      Some(moon_home) =>
        candidates.push(@pub.path_join(@pub.path_join(moon_home, "lib/core"), rel))
      None => ()
    }
    let base_dirs : Array[String] = []
    match @env.current_dir() {
      Some(cwd) => base_dirs.push(@pub.normalize_slashes(cwd))
      None => ()
    }
    let args = @env.args()
    if args.length() > 0 {
      let exe_dir = @pub.path_parent(@pub.normalize_slashes(args[0]))
      if exe_dir.length() > 0 {
        base_dirs.push(exe_dir)
      }
    }
    for base in base_dirs {
      candidates.push(@pub.path_join(base, ".tmp/moon/lib/core/" + rel))
      let mut ancestor = base
      let mut steps = 0
      while ancestor.length() > 0 && steps < 10 {
        steps = steps + 1
        candidates.push(@pub.path_join(ancestor, ".tmp/moon/lib/core/" + rel))
        let parent = @pub.path_parent(@pub.normalize_slashes(ancestor))
        if parent.length() == 0 || parent == ancestor {
          break
        }
        ancestor = parent
      }
    }
  }
  if segments.length() == 2 {
    match project_root {
      Some(root) => {
        candidates.push(@pub.path_join(@pub.path_join(root, "third_party"), import_path))
      }
      None => ()
    }
  }
  for candidate in candidates {
    if @fs.path_exists(candidate) {
      let is_dir = try @fs.is_dir(candidate) catch { _ => false }
      if is_dir {
        return Some(candidate)
      }
    }
  }
  None
}

///|
/// 把 MoonBit 可见性映射为统一语法树可见性。
fn mbti_visibility(visibility : @mbti_syntax.Visibility) -> @sem.Visibility {
  match visibility {
    @mbti_syntax.Visibility::Default => @sem.Visibility::Public
    @mbti_syntax.Visibility::Priv(_) => @sem.Visibility::Private
    @mbti_syntax.Visibility::Pub(attr~, ..) =>
      match attr {
        Some("all") => @sem.Visibility::PublicAll
        Some("open") => @sem.Visibility::PublicOpen
        _ => @sem.Visibility::Public
      }
  }
}

///|
/// 生成类型参数名列表。
fn mbti_type_param_names(
  params : @list.List[@mbti_ast.TypeParamNoConstraints],
) -> Array[String] {
  let result : Array[String] = []
  for param in params.to_array() {
    match param {
      @mbti_ast.TypeParamNoConstraints::Name(name) => result.push(name.name)
      @mbti_ast.TypeParamNoConstraints::Underscore(_) => result.push("_")
    }
  }
  result
}

///|
/// 生成带约束类型参数的名称列表。
fn mbti_constraint_param_names(
  params : @list.List[@mbti_ast.TypeParamWithConstraints],
) -> Array[String] {
  let result : Array[String] = []
  for param in params.to_array() {
    result.push(param.name.name)
  }
  result
}

///|
/// 生成类型参数表，供类型解析识别泛型参数。
fn mbti_generic_set(names : Array[String]) -> Map[String, Bool] {
  let result : Map[String, Bool] = Map([])
  for name in names {
    result[name] = true
  }
  result
}

///|
/// 接口摘要转换上下文。
struct MbtiCtx {
  package_path : String
  imports : Map[String, String]
  local_types : Map[String, @sem.NamedTypeId]
  local_kinds : Map[String, String]
  aliases : Map[String, @sem.Type]
  opaque_types : Array[@sem.InterfaceTypeSummary]
  opaque_ids : Map[String, @sem.NamedTypeId]
  opaque_traits : Array[@sem.InterfaceTraitSummary]
  opaque_trait_ids : Map[String, @sem.NamedTypeId]
  skip_types : Map[String, Bool]
  local_arity : Map[String, Int]
  mut opaque_count : Int
}

///|
/// 构造转换上下文。
fn new_mbti_ctx(
  package_path : String,
  imports : Map[String, String],
) -> MbtiCtx {
  {
    package_path,
    imports,
    local_types: Map([]),
    local_kinds: Map([]),
    aliases: Map([]),
    opaque_types: [],
    opaque_ids: Map([]),
    opaque_traits: [],
    opaque_trait_ids: Map([]),
    skip_types: Map([]),
    local_arity: Map([]),
    opaque_count: 0,
  }
}

///|
/// 登记本包声明的类型。
fn MbtiCtx::register_local_type(
  self : MbtiCtx,
  name : String,
  kind : String,
  arity : Int,
) -> Unit {
  self.local_arity[name] = arity
  let keep_core_json = self.package_path == "moonbitlang/core/json" &&
    name == "Json"
  if (@sem.is_builtin_type_name(name) && !keep_core_json) ||
    (self.package_path == "moonbitlang/core/builtin" &&
      (name == "Failure" || name == "Option" || name == "Result")) {
    self.skip_types[name] = true
    return
  }
  if self.local_types.get(name) is None {
    let id : @sem.NamedTypeId = {
      pkg: self.package_path,
      name,
      display_name: name,
    }
    self.local_types[name] = id
    self.local_kinds[name] = kind
  }
  self.local_arity[name] = arity
}

///|
/// 取生态包依赖路径。
fn MbtiCtx::import_path(self : MbtiCtx, alias : String) -> String {
  match self.imports.get(alias) {
    Some(path) => path
    None => alias
  }
}

///|
/// 创建外部不透明类型条目。
fn MbtiCtx::opaque_type(
  self : MbtiCtx,
  full_pkg : String,
  name : String,
  arity : Int,
) -> @sem.NamedTypeId {
  let key = full_pkg + "::" + name + "#" + arity.to_string()
  match self.opaque_ids.get(key) {
    Some(id) => id
    None => {
      let index = self.opaque_count
      self.opaque_count = self.opaque_count + 1
      let local_name = "外部_" + name + "_" + index.to_string()
      let id : @sem.NamedTypeId = {
        pkg: self.package_path,
        name: local_name,
        display_name: local_name,
      }
      let params : Array[String] = []
      for i in 0..<arity {
        params.push("P" + i.to_string())
      }
      self.opaque_ids[key] = id
      self.opaque_types.push({
        name: local_name,
        symbol_name: local_name,
        kind: "不透明类型",
        type_params: params,
        derives: [],
        visibility: @sem.Visibility::Public,
        fields: [],
        variants: [],
        base_type: None,
        alias_target: None,
        signature: "不透明类型 " + local_name + " 来自 " + full_pkg + "::" + name,
      })
      id
    }
  }
}

///|
/// 创建外部不透明特质条目。
fn MbtiCtx::opaque_trait(
  self : MbtiCtx,
  full_pkg : String,
  name : String,
) -> @sem.NamedTypeId {
  let key = full_pkg + "::" + name
  match self.opaque_trait_ids.get(key) {
    Some(id) => id
    None => {
      let index = self.opaque_count
      self.opaque_count = self.opaque_count + 1
      let local_name = "外部特质_" + name + "_" + index.to_string()
      let id : @sem.NamedTypeId = {
        pkg: self.package_path,
        name: local_name,
        display_name: local_name,
      }
      self.opaque_trait_ids[key] = id
      self.opaque_traits.push({
        name: local_name,
        symbol_name: local_name,
        type_params: [],
        methods: [],
        visibility: @sem.Visibility::Public,
        signature: "特质 " + local_name + " 来自 " + full_pkg + "::" + name,
      })
      id
    }
  }
}

///|
/// 取内置容器的首个类型实参。
fn mbti_require_arg(
  name : String,
  args : Array[@sem.Type],
) -> @sem.Type raise MbtiFailure {
  if args.length() == 0 {
    raise MbtiFailure("内置类型“" + name + "”缺少类型实参")
  }
  args[0]
}

///|
/// 解析内置标量类型与容器类型。
fn mbti_builtin_type(
  name : String,
  args : Array[@sem.Type],
) -> @sem.Type? raise MbtiFailure {
  match name {
    "Unit" | "空" => Some(@sem.Type::Unit)
    "Bool" | "真伪" => Some(@sem.Type::Bool)
    "Byte" | "UInt8" => Some(@sem.Type::Byte)
    "Char" => Some(@sem.Type::Char)
    "Int" | "Int32" => Some(@sem.Type::Int(@sem.IntType::{
      signedness: @sem.IntSignedness::Signed,
      width: @sem.IntWidth::Bits32,
    }))
    "Int64" => Some(@sem.Type::Int(@sem.IntType::{
      signedness: @sem.IntSignedness::Signed,
      width: @sem.IntWidth::Bits64,
    }))
    "Int16" => Some(@sem.Type::Int(@sem.IntType::{
      signedness: @sem.IntSignedness::Signed,
      width: @sem.IntWidth::Bits16,
    }))
    "Int8" => Some(@sem.Type::Int(@sem.IntType::{
      signedness: @sem.IntSignedness::Signed,
      width: @sem.IntWidth::Bits8,
    }))
    "UInt" | "UInt32" => Some(@sem.Type::Int(@sem.IntType::{
      signedness: @sem.IntSignedness::Unsigned,
      width: @sem.IntWidth::Bits32,
    }))
    "UInt64" => Some(@sem.Type::Int(@sem.IntType::{
      signedness: @sem.IntSignedness::Unsigned,
      width: @sem.IntWidth::Bits64,
    }))
    "UInt16" => Some(@sem.Type::Int(@sem.IntType::{
      signedness: @sem.IntSignedness::Unsigned,
      width: @sem.IntWidth::Bits16,
    }))
    "Float" => Some(@sem.Type::Float(@sem.FloatWidth::Single))
    "Double" => Some(@sem.Type::Float(@sem.FloatWidth::Double))
    "String" | "文本" => Some(@sem.Type::Text)
    "StringView" => Some(@sem.Type::StringView)
    "Bytes" | "字节串" => Some(@sem.Type::Bytes)
    "BytesView" => Some(@sem.Type::BytesView)
    "Error" | "错误" | "Failure" => Some(@sem.Type::ErrorType)
    "V128" => Some(@sem.Type::V128)
    "BigInt" => Some(@sem.Type::BigInt)
    "Json" => Some(@sem.Type::Json)
    "Regex" => Some(@sem.Type::Regex)
    "Any" | "任意" => Some(@sem.Type::Any)
    "Array" => Some(@sem.Type::Array(mbti_require_arg(name, args)))
    "FixedArray" => Some(@sem.Type::FixedArray(mbti_require_arg(name, args)))
    "ReadOnlyArray" | "ArrayView" => Some(@sem.Type::ArrayView(mbti_require_arg(name, args)))
    "MutArrayView" | "ArrayViewMut" => Some(@sem.Type::ArrayViewMut(mbti_require_arg(name, args)))
    "Ref" => Some(@sem.Type::Ref(mbti_require_arg(name, args)))
    "Map" =>
      if args.length() < 2 {
        raise MbtiFailure("Map 需要两个类型实参")
      } else {
        Some(@sem.Type::Map(args[0], args[1]))
      }
    "Result" =>
      if args.length() < 2 {
        raise MbtiFailure("Result 需要两个类型实参")
      } else {
        Some(@sem.Type::Result(args[0], args[1]))
      }
    "Option" => Some(@sem.Type::Option(mbti_require_arg(name, args)))
    _ => None
  }
}

///|
/// 按类型种类合成命名类型。
fn mbti_named_type(
  id : @sem.NamedTypeId,
  kind : String,
  args : Array[@sem.Type],
) -> @sem.Type {
  match kind {
    "struct" => @sem.make_struct_type(id, args)
    "error" => @sem.make_named_error_type(id, args)
    "trait" => @sem.make_trait_object_type(id, args)
    "alias" => @sem.make_struct_type(id, args)
    _ => @sem.make_enum_type(id, args)
  }
}

///|
/// 把 Self 的类型实参应用到接收者类型。
fn apply_self_type_args(self_type : @sem.Type, args : Array[@sem.Type]) -> @sem.Type {
  if args.length() == 0 {
    return self_type
  }
  match self_type {
    @sem.Type::Array(_) if args.length() == 1 => @sem.Type::Array(args[0])
    @sem.Type::FixedArray(_) if args.length() == 1 => @sem.Type::FixedArray(args[0])
    @sem.Type::ArrayView(_) if args.length() == 1 => @sem.Type::ArrayView(args[0])
    @sem.Type::ArrayViewMut(_) if args.length() == 1 => @sem.Type::ArrayViewMut(args[0])
    @sem.Type::Option(_) if args.length() == 1 => @sem.Type::Option(args[0])
    @sem.Type::Ref(_) if args.length() == 1 => @sem.Type::Ref(args[0])
    @sem.Type::Map(_, _) if args.length() == 2 => @sem.Type::Map(args[0], args[1])
    @sem.Type::Result(_, _) if args.length() == 2 => @sem.Type::Result(args[0], args[1])
    @sem.Type::Struct(id) | @sem.Type::StructInst(id, _) =>
      @sem.make_struct_type(id, args)
    @sem.Type::Enum(id) | @sem.Type::EnumInst(id, _) =>
      @sem.make_enum_type(id, args)
    @sem.Type::NamedError(id) | @sem.Type::NamedErrorInst(id, _) =>
      @sem.Type::NamedErrorInst(id, args)
    @sem.Type::TraitObject(id) | @sem.Type::TraitObjectInst(id, _) =>
      @sem.Type::TraitObjectInst(id, args)
    _ => self_type
  }
}

///|
/// 解析类型名称。
fn MbtiCtx::resolve_named(
  self : MbtiCtx,
  long_ident : @mbti_syntax.LongIdent,
  args : Array[@sem.Type],
  generics : Map[String, Bool],
  self_type : @sem.Type?,
) -> @sem.Type raise MbtiFailure {
  match long_ident {
    @mbti_syntax.LongIdent::Ident(name~) => {
      if name == "Self" {
        match self_type {
          Some(ty) => return apply_self_type_args(ty, args)
          None => raise MbtiFailure("类型 Self 只能出现在方法签名中")
        }
      }
      if generics.get(name) is Some(_) {
        return @sem.Type::GenericParam(name)
      }
      match self.aliases.get(name) {
        Some(target) => return target
        None => ()
      }
      match self.local_types.get(name) {
        Some(id) => {
          let kind = match self.local_kinds.get(name) {
            Some(found) => found
            None => "opaque"
          }
          mbti_named_type(id, kind, args)
        }
        None => match mbti_builtin_type(name, args) {
          Some(ty) => ty
          None => {
            let id = self.opaque_type(self.package_path, name, args.length())
            mbti_named_type(id, "opaque", args)
          }
        }
      }
    }
    @mbti_syntax.LongIdent::Dot(pkg~, id~) => {
      let full_pkg = self.import_path(pkg)
      if full_pkg == self.package_path {
        match self.local_types.get(id) {
          Some(type_id) => {
            let kind = match self.local_kinds.get(id) {
              Some(found) => found
              None => "opaque"
            }
            mbti_named_type(type_id, kind, args)
          }
          None => {
            let type_id = self.opaque_type(full_pkg, id, args.length())
            mbti_named_type(type_id, "opaque", args)
          }
        }
      } else {
        let type_id = self.opaque_type(full_pkg, id, args.length())
        mbti_named_type(type_id, "opaque", args)
      }
    }
  }
}

///|
/// 把错误位置上的命名类型解释为命名错误类型，并标记对应不透明条目。
fn MbtiCtx::as_error_type(
  self : MbtiCtx,
  ty : @sem.Type,
) -> @sem.Type {
  let mark = fn(id : @sem.NamedTypeId) -> Unit {
    for i in 0..<self.opaque_types.length() {
      if self.opaque_types[i].symbol_name == id.name {
        self.opaque_types[i] = {
          ..self.opaque_types[i],
          kind: "不透明错误类型",
        }
      }
    }
  }
  match ty {
    @sem.Type::Enum(id) => {
      mark(id)
      @sem.Type::NamedError(id)
    }
    @sem.Type::EnumInst(id, args) => {
      mark(id)
      @sem.Type::NamedErrorInst(id, args)
    }
    @sem.Type::Struct(id) => {
      mark(id)
      @sem.Type::NamedError(id)
    }
    @sem.Type::StructInst(id, args) => {
      mark(id)
      @sem.Type::NamedErrorInst(id, args)
    }
    _ => ty
  }
}

///|
/// 解析错误效应类型集合。
fn MbtiCtx::resolve_error_type(
  self : MbtiCtx,
  error_type : @mbti_syntax.ErrorType,
  generics : Map[String, Bool],
  self_type : @sem.Type?,
) -> Array[@sem.Type] raise MbtiFailure {
  match error_type {
    @mbti_syntax.ErrorType::NoErrorType => []
    @mbti_syntax.ErrorType::Noraise(_) => []
    @mbti_syntax.ErrorType::ErrorType(ty~) => [
      self.as_error_type(self.resolve_type(ty, generics, self_type)),
    ]
    @mbti_syntax.ErrorType::MaybeError(ty~) => {
      let _ = ty
      [@sem.Type::GenericParam("__raise_polymorphic__")]
    }
    @mbti_syntax.ErrorType::DefaultErrorType(_) => [@sem.Type::ErrorType]
  }
}

///|
/// 解析 MoonBit 类型表达式。
fn MbtiCtx::resolve_type(
  self : MbtiCtx,
  ty : @mbti_syntax.Type,
  generics : Map[String, Bool],
  self_type : @sem.Type?,
) -> @sem.Type raise MbtiFailure {
  match ty {
    @mbti_syntax.Type::Any(_) => @sem.Type::Any
    @mbti_syntax.Type::Name(constr_id~, tys~, ..) => {
      let args : Array[@sem.Type] = []
      for item in tys.to_array() {
        args.push(self.resolve_type(item, generics, self_type))
      }
      self.resolve_named(constr_id.id, args, generics, self_type)
    }
    @mbti_syntax.Type::Option(ty~, ..) =>
      @sem.Type::Option(self.resolve_type(ty, generics, self_type))
    @mbti_syntax.Type::Tuple(tys~, ..) => {
      let items : Array[@sem.Type] = []
      for item in tys.to_array() {
        items.push(self.resolve_type(item, generics, self_type))
      }
      if items.length() == 0 {
        @sem.Type::Unit
      } else {
        @sem.Type::Tuple(items)
      }
    }
    @mbti_syntax.Type::Arrow(args~, res~, err~, is_async~, ..) => {
      if is_async is Some(_) {
        return @sem.Type::Any
      }
      let params : Array[@sem.Type] = []
      for item in args.to_array() {
        params.push(self.resolve_type(item, generics, self_type))
      }
      @sem.Type::Func(@sem.FuncType::{
        params,
        ret: self.resolve_type(res, generics, self_type),
        errors: self.resolve_error_type(err, generics, self_type),
      })
    }
    @mbti_syntax.Type::Object(constr_id) => {
      let id = match constr_id.id {
        @mbti_syntax.LongIdent::Ident(name~) => match self.local_types.get(name) {
          Some(found) => found
          None => self.opaque_trait(self.package_path, name)
        }
        @mbti_syntax.LongIdent::Dot(pkg~, id~) => {
          let full_pkg = self.import_path(pkg)
          if full_pkg == self.package_path {
            match self.local_types.get(id) {
              Some(found) => found
              None => self.opaque_trait(full_pkg, id)
            }
          } else {
            self.opaque_trait(full_pkg, id)
          }
        }
      }
      @sem.Type::TraitObject(id)
    }
  }
}

///|
/// 参数转换结果。
struct MbtiParams {
  types : Array[@sem.Type]
  labels : Array[String?]
  kinds : Array[String]
}

///|
/// 转换参数列表。
fn MbtiCtx::resolve_params(
  self : MbtiCtx,
  params : @list.List[@mbti_syntax.Parameter],
  generics : Map[String, Bool],
  self_type : @sem.Type?,
) -> MbtiParams raise MbtiFailure {
  let types : Array[@sem.Type] = []
  let labels : Array[String?] = []
  let kinds : Array[String] = []
  for param in params.to_array() {
    let (label, kind, ty) = match param {
      @mbti_syntax.Parameter::DiscardPositional(ty~, ..) => {
        let ty = match ty {
          Some(found) => found
          None => raise MbtiFailure("接口摘要参数缺少类型标注")
        }
        (None, "positional", ty)
      }
      @mbti_syntax.Parameter::Positional(binder~, ty~) => {
        let ty = match ty {
          Some(found) => found
          None => raise MbtiFailure("接口摘要参数缺少类型标注：" + binder.name)
        }
        (None, "positional", ty)
      }
      @mbti_syntax.Parameter::Labelled(binder~, ty~) => {
        let ty = match ty {
          Some(found) => found
          None => raise MbtiFailure("接口摘要参数缺少类型标注：" + binder.name)
        }
        (Some(binder.name), "labelled", ty)
      }
      @mbti_syntax.Parameter::Optional(binder~, ty~, ..) => {
        let ty = match ty {
          Some(found) => found
          None => raise MbtiFailure("接口摘要参数缺少类型标注：" + binder.name)
        }
        (Some(binder.name), "default", ty)
      }
      @mbti_syntax.Parameter::QuestionOptional(binder~, ty~) => {
        let ty = match ty {
          Some(found) => found
          None => raise MbtiFailure("接口摘要参数缺少类型标注：" + binder.name)
        }
        (Some(binder.name), "optional", ty)
      }
    }
    let mut resolved = self.resolve_type(ty, generics, self_type)
    if kind == "optional" {
      resolved = @sem.Type::Option(resolved)
    }
    types.push(resolved)
    labels.push(label)
    kinds.push(kind)
  }
  { types, labels, kinds }
}

///|
/// 构造方法摘要。
fn mbti_method_summary(
  ctx : MbtiCtx,
  name : String,
  type_params : Array[String],
  params : MbtiParams,
  ret : @sem.Type,
  errors : Array[@sem.Type],
) -> @sem.InterfaceMethodSummary {
  {
    name,
    type_params,
    param_types: params.types,
    param_labels: params.labels,
    param_kinds: params.kinds,
    return_type: ret,
    error_effects: errors,
    signature: @iface.api_func_signature_text(
      name, type_params, params.types, ret, errors,
    ),
  }
}

///|
/// 构造记录字段摘要。
fn MbtiCtx::resolve_fields(
  self : MbtiCtx,
  fields : @list.List[@mbti_syntax.FieldDecl],
  generics : Map[String, Bool],
) -> Array[@sem.InterfaceFieldSummary] raise MbtiFailure {
  let result : Array[@sem.InterfaceFieldSummary] = []
  for field in fields.to_array() {
    let ty = self.resolve_type(field.ty, generics, None)
    result.push({
      name: field.name.label,
      ty,
      mutable: field.mut_,
      visibility: @sem.Visibility::Public,
      type_text: @sem.type_text(ty),
    })
  }
  result
}

///|
/// 判断构造子载荷是否混合标签与位置参数。
fn mbti_constr_mixed(constructor : @mbti_syntax.ConstrDecl) -> Bool {
  match constructor.args {
    None => false
    Some(args) => {
      let list = args.to_array()
      let mut labelled = 0
      for param in list {
        if param.label is Some(_) {
          labelled = labelled + 1
        }
      }
      labelled > 0 && labelled < list.length()
    }
  }
}

///|
/// 判断构造子列表中是否存在混合载荷。
fn mbti_any_mixed(constructors : @list.List[@mbti_syntax.ConstrDecl]) -> Bool {
  for constructor in constructors.to_array() {
    if mbti_constr_mixed(constructor) {
      return true
    }
  }
  false
}

///|
/// 构造枚举构造子摘要。
fn MbtiCtx::resolve_variants(
  self : MbtiCtx,
  constrs : @list.List[@mbti_syntax.ConstrDecl],
  generics : Map[String, Bool],
) -> Array[@sem.InterfaceVariantSummary] raise MbtiFailure {
  let result : Array[@sem.InterfaceVariantSummary] = []
  for constr in constrs.to_array() {
    let name = constr.name.name
    let payload = match constr.args {
      None => @sem.InterfacePayloadSummary::PayloadUnit
      Some(args) => {
        let list = args.to_array()
        if list.length() == 0 {
          @sem.InterfacePayloadSummary::PayloadUnit
        } else {
          let mut labelled = 0
          for param in list {
            if param.label is Some(_) {
              labelled = labelled + 1
            }
          }
          if labelled == 0 {
            let types : Array[@sem.Type] = []
            for param in list {
              types.push(self.resolve_type(param.ty, generics, None))
            }
            @sem.InterfacePayloadSummary::PayloadTuple(types)
          } else if labelled == list.length() {
            let fields : Array[@sem.InterfaceFieldSummary] = []
            for param in list {
              let label = match param.label {
                Some(found) => found.name
                None => raise MbtiFailure("枚举构造子载荷缺少标签")
              }
              let ty = self.resolve_type(param.ty, generics, None)
              fields.push({
                name: label,
                ty,
                mutable: param.mut_,
                visibility: @sem.Visibility::Public,
                type_text: @sem.type_text(ty),
              })
            }
            @sem.InterfacePayloadSummary::PayloadRecord(fields)
          } else {
            let fields : Array[@sem.InterfaceFieldSummary] = []
            let mut positional_index = 0
            for param in list {
              let name = match param.label {
                Some(found) => found.name
                None => {
                  let name = positional_index.to_string()
                  positional_index = positional_index + 1
                  name
                }
              }
              let ty = self.resolve_type(param.ty, generics, None)
              fields.push({
                name,
                ty,
                mutable: param.mut_,
                visibility: @sem.Visibility::Public,
                type_text: @sem.type_text(ty),
              })
            }
            @sem.InterfacePayloadSummary::PayloadRecord(fields)
          }
        }
      }
    }
    let payload_text = match payload {
      @sem.InterfacePayloadSummary::PayloadUnit => ""
      @sem.InterfacePayloadSummary::PayloadTuple(types) => {
        let texts : Array[String] = []
        for ty in types {
          texts.push(@sem.type_text(ty))
        }
        "(" + join_mbti(texts, ", ") + ")"
      }
      @sem.InterfacePayloadSummary::PayloadRecord(fields) => {
        let texts : Array[String] = []
        for field in fields {
          texts.push(field.name + ": " + field.type_text)
        }
        "{ " + join_mbti(texts, ", ") + " }"
      }
    }
    result.push({
      name,
      symbol_name: name,
      payload,
      signature: name + payload_text,
    })
  }
  result
}

///|
/// 以分隔符连接文本。
fn join_mbti(values : Array[String], sep : String) -> String {
  let builder = StringBuilder()
  for i in 0..<values.length() {
    if i > 0 {
      builder.write_string(sep)
    }
    builder.write_string(values[i])
  }
  builder.to_string()
}

///|
/// 记录方法与实现关系的临时结构。
struct MbtiMethodGroup {
  receiver : @sem.Type
  type_params : Array[String]
  methods : Array[@sem.InterfaceMethodSummary]
}

///|
/// 由 mbti 语法树构造接口摘要。
fn mbti_to_summary(
  package_path : String,
  parsed : @mbti_ast.Mbti,
) -> @sem.InterfaceSummary raise MbtiFailure {
  let imports : Map[String, String] = Map([])
  let dependencies : Array[String] = []
  for item in parsed.imports.to_array() {
    let alias = match item.alias_ {
      Some(value) => value
      None => @pub.path_last_segment(item.name)
    }
    imports[alias] = item.name
    imports[@pub.path_last_segment(item.name)] = item.name
    dependencies.push(item.name)
  }
  let ctx = new_mbti_ctx(package_path, imports)
  // 第一遍：登记本包类型名称与种类。
  for (sig, _) in parsed.sigs {
    match sig {
      @mbti_ast.Sig::Type(ty) => {
        let kind = match ty.components {
          @mbti_ast.TypeDefinition::Record(_) => "struct"
          @mbti_ast.TypeDefinition::Variant(_) => "enum"
          @mbti_ast.TypeDefinition::Error(_) => "error"
          @mbti_ast.TypeDefinition::ExtensibleEnum(_) => "opaque"
          @mbti_ast.TypeDefinition::ExtendEnum(..) => "opaque"
          @mbti_ast.TypeDefinition::Abstract => "opaque"
          @mbti_ast.TypeDefinition::Newtype(_) => "opaque"
          @mbti_ast.TypeDefinition::TupleStruct(_) => "struct"
          @mbti_ast.TypeDefinition::Alias(_) => "alias"
        }
        ctx.register_local_type(ty.name.name, kind, ty.type_params.length())
      }
      @mbti_ast.Sig::Alias(@mbti_ast.AliasSig::TypeAlias(name~, type_params~, ..)) =>
        ctx.register_local_type(name.name, "alias", type_params.length())
      @mbti_ast.Sig::Trait(tr) => ctx.register_local_type(tr.name.name, "trait", 0)
      _ => ()
    }
  }
  // 第二遍：填充非泛型别名目标。
  for (sig, _) in parsed.sigs {
    match sig {
      @mbti_ast.Sig::Type(ty) => match ty.components {
        @mbti_ast.TypeDefinition::Alias(target) =>
          if ty.type_params.length() == 0 {
            ctx.aliases[ty.name.name] = ctx.resolve_type(
              target, Map([]), None,
            )
          }
        _ => ()
      }
      @mbti_ast.Sig::Alias(@mbti_ast.AliasSig::TypeAlias(
        name~, type_params~, type_~, ..
      )) =>
        if type_params.length() == 0 {
          ctx.aliases[name.name] = ctx.resolve_type(type_, Map([]), None)
        }
      _ => ()
    }
  }
  let functions : Array[@sem.InterfaceFunctionSummary] = []
  let values : Array[@sem.InterfaceValueSummary] = []
  let types : Array[@sem.InterfaceTypeSummary] = []
  let error_types : Array[@sem.InterfaceTypeSummary] = []
  let traits : Array[@sem.InterfaceTraitSummary] = []
  let impls : Array[@sem.InterfaceImplSummary] = []
  let method_groups : Map[String, MbtiMethodGroup] = Map([])
  let group_order : Array[String] = []
  for (sig, _) in parsed.sigs {
    match sig {
      @mbti_ast.Sig::Func(func) => {
        let type_params = mbti_constraint_param_names(func.type_params)
        let generics = mbti_generic_set(type_params)
        if func.is_async is Some(_) {
          continue
        }
        match func.type_name {
          None => {
            let params = ctx.resolve_params(func.params, generics, None)
            let (ret, err) = func.return_
            let ret_ty = ctx.resolve_type(ret, generics, None)
            let errors = ctx.resolve_error_type(err, generics, None)
            functions.push({
              name: func.name.name,
              symbol_name: func.name.name,
              type_params,
              param_types: params.types,
              param_labels: params.labels,
              param_kinds: params.kinds,
              return_type: ret_ty,
              error_effects: errors,
              signature: @iface.api_func_signature_text(
                func.name.name, type_params, params.types, ret_ty, errors,
              ),
            })
          }
          Some(self_type_name) => {
            let receiver_name = mbti_long_ident_text(self_type_name.name)
            let last_name = match @pub.text_split_char(receiver_name, '.') {
              segments => if segments.length() > 0 {
                segments[segments.length() - 1]
              } else {
                receiver_name
              }
            }
            let arity = match ctx.local_arity.get(last_name) {
              Some(found) => found
              None => 0
            }
            let receiver_args : Array[@sem.Type] = []
            let receiver_type_params : Array[String] = []
            let method_extra_params : Array[String] = []
            for i in 0..<arity {
              let name = if i < type_params.length() {
                type_params[i]
              } else {
                "I" + i.to_string()
              }
              receiver_type_params.push(name)
              receiver_args.push(@sem.Type::GenericParam(name))
            }
            for i in arity..<type_params.length() {
              method_extra_params.push(type_params[i])
            }
            let receiver = ctx.resolve_named(
              self_type_name.name, receiver_args, Map([]), None,
            )
            let params = ctx.resolve_params(
              func.params, generics, Some(receiver),
            )
            let (ret, err) = func.return_
            let ret_ty = ctx.resolve_type(ret, generics, Some(receiver))
            let errors = ctx.resolve_error_type(
              err, generics, Some(receiver),
            )
            let method = mbti_method_summary(
              ctx, func.name.name, method_extra_params, params, ret_ty, errors,
            )
            let key = @sem.type_text(receiver)
            match method_groups.get(key) {
              Some(group) => group.methods.push(method)
              None => {
                method_groups[key] = {
                  receiver,
                  type_params: receiver_type_params,
                  methods: [method],
                }
                group_order.push(key)
              }
            }
          }
        }
      }
      @mbti_ast.Sig::Type(ty) => {
        if ctx.skip_types.get(ty.name.name) is Some(_) {
          continue
        }
        let type_params = mbti_type_param_names(ty.type_params)
        let generics = mbti_generic_set(type_params)
        let derives : Array[String] = []
        for directive in ty.derives.to_array() {
          derives.push(mbti_long_ident_text(directive.name))
        }
        let mut kind = "不透明类型"
        let field_summaries : Array[@sem.InterfaceFieldSummary] = []
        let variant_summaries : Array[@sem.InterfaceVariantSummary] = []
        let mut alias_target : @sem.Type? = None
        match ty.components {
          @mbti_ast.TypeDefinition::Record(fields~) => {
            kind = "记录"
            let converted = ctx.resolve_fields(fields, generics)
            for item in converted {
              field_summaries.push(item)
            }
          }
          @mbti_ast.TypeDefinition::TupleStruct(types) => {
            kind = "记录"
            let mut index = 0
            for ty in types.to_array() {
              let field_ty = ctx.resolve_type(ty, generics, None)
              field_summaries.push(@sem.InterfaceFieldSummary::{
                name: index.to_string(),
                ty: field_ty,
                mutable: false,
                visibility: @sem.Visibility::Public,
                type_text: @sem.type_text(field_ty),
              })
              index = index + 1
            }
          }
          @mbti_ast.TypeDefinition::Variant(constrs) => {
            kind = "枚举"
            let converted = ctx.resolve_variants(constrs, generics)
            for item in converted {
              variant_summaries.push(item)
            }
          }
          @mbti_ast.TypeDefinition::Error(exception_decl) => {
            kind = "错误类型"
            match exception_decl {
              @mbti_syntax.ExceptionDecl::NoPayload => ()
              @mbti_syntax.ExceptionDecl::EnumPayload(constrs) => {
                let converted = ctx.resolve_variants(constrs, generics)
                for item in converted {
                  variant_summaries.push(item)
                }
              }
            }
          }
          @mbti_ast.TypeDefinition::ExtensibleEnum(constrs) => {
            kind = "枚举"
            let converted = ctx.resolve_variants(constrs, generics)
            for item in converted {
              variant_summaries.push(item)
            }
          }
          @mbti_ast.TypeDefinition::Alias(target) => {
            kind = "类型别名"
            alias_target = Some(ctx.resolve_type(target, generics, None))
          }
          _ => ()
        }
        let field_texts : Array[String] = []
        for field in field_summaries {
          field_texts.push(field.name + ": " + field.type_text)
        }
        let variant_texts : Array[String] = []
        for variant in variant_summaries {
          variant_texts.push(variant.signature)
        }
        let body = match kind {
          "记录" => "{ " + join_mbti(field_texts, ", ") + " }"
          "枚举" | "错误类型" => "{ " + join_mbti(variant_texts, ", ") + " }"
          _ => ""
        }
        let summary : @sem.InterfaceTypeSummary = {
          name: ty.name.name,
          symbol_name: ty.name.name,
          kind,
          type_params,
          derives,
          visibility: mbti_visibility(ty.vis),
          fields: field_summaries,
          variants: variant_summaries,
          base_type: None,
          alias_target,
          signature: kind + " " + ty.name.name + mbti_params_text(type_params) +
            " " + body,
        }
        types.push(summary)
        if kind == "错误类型" {
          error_types.push(summary)
        }
      }
      @mbti_ast.Sig::Alias(@mbti_ast.AliasSig::TypeAlias(
        name~, type_params~, type_~, vis~, ..
      )) => {
        if ctx.skip_types.get(name.name) is Some(_) {
          continue
        }
        let params = mbti_type_param_names(type_params)
        let generics = mbti_generic_set(params)
        let target = ctx.resolve_type(type_, generics, None)
        types.push({
          name: name.name,
          symbol_name: name.name,
          kind: "类型别名",
          type_params: params,
          derives: [],
          visibility: mbti_visibility(vis),
          fields: [],
          variants: [],
          base_type: None,
          alias_target: Some(target),
          signature: "类型别名 " + name.name + " = " + @sem.type_text(target),
        })
      }
      @mbti_ast.Sig::Alias(@mbti_ast.AliasSig::Using(..)) => ()
      @mbti_ast.Sig::Alias(@mbti_ast.AliasSig::FuncAlias(..)) => ()
      @mbti_ast.Sig::Trait(tr) => {
        let methods : Array[@sem.InterfaceMethodSummary] = []
        for method in tr.methods.to_array() {
          let type_params = mbti_constraint_param_names(method.type_params)
          let generics = mbti_generic_set(type_params)
          let self_type = @sem.Type::GenericParam("自身类型")
          let params = ctx.resolve_params(method.params, generics, Some(self_type))
          let (ret, err) = method.return_
          let ret_ty = ctx.resolve_type(ret, generics, Some(self_type))
          let errors = ctx.resolve_error_type(err, generics, Some(self_type))
          methods.push(mbti_method_summary(
            ctx, method.name.name, type_params, params, ret_ty, errors,
          ))
        }
        traits.push({
          name: tr.name.name,
          symbol_name: tr.name.name,
          type_params: [],
          methods,
          visibility: mbti_visibility(tr.vis),
          signature: "特质 " + tr.name.name,
        })
      }
      @mbti_ast.Sig::Impl(implementation) => {
        let type_params = mbti_constraint_param_names(implementation.type_params)
        let generics = mbti_generic_set(type_params)
        let for_type = ctx.resolve_type(
          implementation.type_, generics, None,
        )
        let (trait_package, trait_name) = mbti_trait_reference(
          ctx, implementation.trait_name.name,
        )
        match trait_package {
          Some(pkg) => {
            let mut exists = false
            for dependency in dependencies {
              if dependency == pkg {
                exists = true
              }
            }
            if !exists {
              dependencies.push(pkg)
            }
          }
          None => ()
        }
        impls.push({
          trait_name: Some(trait_name),
          trait_package,
          type_params,
          trait_arguments: [],
          for_type,
          methods: [],
          signature: "实现 " + trait_name + " for " + @sem.type_text(for_type),
        })
      }
      @mbti_ast.Sig::Const(item) => {
        let ty = ctx.resolve_type(item.type_, Map([]), None)
        values.push({
          name: item.name.name,
          symbol_name: item.name.name,
          kind: "常量",
          ty,
          mutable: false,
          visibility: @sem.Visibility::Public,
          signature: "常量 " + item.name.name + ": " + @sem.type_text(ty),
        })
      }
      @mbti_ast.Sig::Value(item) => {
        let ty = ctx.resolve_type(item.type_, Map([]), None)
        values.push({
          name: item.name.name,
          symbol_name: item.name.name,
          kind: "值",
          ty,
          mutable: false,
          visibility: @sem.Visibility::Public,
          signature: "值 " + item.name.name + ": " + @sem.type_text(ty),
        })
      }
    }
  }
  // 方法按接收者类型合并为固有实现。
  for key in group_order {
    match method_groups.get(key) {
      Some(group) => {
        impls.push({
          trait_name: None,
          trait_package: None,
          type_params: group.type_params,
          trait_arguments: [],
          for_type: group.receiver,
          methods: group.methods,
          signature: "固有实现 for " + @sem.type_text(group.receiver),
        })
      }
      None => ()
    }
  }
  for opaque in ctx.opaque_types {
    types.push(opaque)
  }
  for opaque in ctx.opaque_traits {
    traits.push(opaque)
  }
  let (module_name, _) = @driver.split_package_name(package_path)
  let package_name = @pub.path_last_segment(package_path)
  let interface_version = "2"
  let digest = @iface.api_stable_digest(@iface.api_summary_canonical(
    module_name, package_name, package_path, interface_version, dependencies,
    functions, values, types, error_types, traits, impls,
  ))
  {
    module_name,
    package_name,
    package_path,
    interface_version,
    dependencies,
    functions,
    values,
    types,
    error_types,
    traits,
    impls,
    digest,
  }
}

///|
/// 推断核心特质所属包路径。
fn mbti_core_trait_package(name : String) -> String? {
  match name {
    "Debug" => Some("moonbitlang/core/debug")
    "ToJson" | "FromJson" => Some("moonbitlang/core/json")
    "Show" | "Eq" | "Compare" | "Hash" | "Default" | "Add" | "Sub" |
    "Mul" | "Div" | "Mod" | "Neg" | "BitAnd" | "BitOr" | "BitXOr" |
    "Shl" | "Shr" | "Logger" | "ToStringView" | "Error" =>
      Some("moonbitlang/core/builtin")
    _ => None
  }
}

///|
/// 解析实现子句的特质包与名称。
fn mbti_trait_reference(
  ctx : MbtiCtx,
  name : @mbti_syntax.LongIdent,
) -> (String?, String) {
  match name {
    @mbti_syntax.LongIdent::Ident(name~) => {
      match ctx.local_kinds.get(name) {
        Some("trait") => (None, name)
        _ => (mbti_core_trait_package(name), name)
      }
    }
    @mbti_syntax.LongIdent::Dot(pkg~, id~) => (Some(ctx.import_path(pkg)), id)
  }
}

///|
/// 取限定名称的显示文本。
fn mbti_long_ident_text(name : @mbti_syntax.LongIdent) -> String {
  match name {
    @mbti_syntax.LongIdent::Ident(name~) => name
    @mbti_syntax.LongIdent::Dot(pkg~, id~) => pkg + "." + id
  }
}

///|
/// 类型参数列表的显示文本。
fn mbti_params_text(type_params : Array[String]) -> String {
  if type_params.length() == 0 {
    ""
  } else {
    "[" + join_mbti(type_params, ", ") + "]"
  }
}

///|
/// 解析 `pkg.generated.mbti` 为已加载模块绑定。
fn load_mbti_interface(
  import_path : String,
  mbti_path : String,
  text : String,
) -> Result[@iface.LoadedModuleBinding, Array[@pub.Diagnostic]] {
  let (parsed, reports) = @mbti_parser.parse_string(text, name=mbti_path)
  if reports.length() > 0 {
    let report = reports[0]
    return Err([
      mbti_diag(
        mbti_path,
        "第 " + report.loc.start.lnum.to_string() + " 行：" + report.msg,
      ),
    ])
  }
  try {
    let summary = mbti_to_summary(import_path, parsed)
    @iface.load_interface_summary(summary)
  } catch {
    MbtiFailure(message) => Err([mbti_diag(mbti_path, message)])
  }
}

///|
/// 按导入包路径加载生态包接口摘要绑定。
pub fn load_ecosystem_binding(
  import_path : String,
  project_root : String?,
) -> Result[@iface.LoadedModuleBinding, Array[@pub.Diagnostic]] {
  let directory = match resolve_ecosystem_directory(import_path, project_root) {
    Some(value) => value
    None =>
      return Err([
        @driver.config_error(
          "无法解析包导入「" +
          import_path +
          "」：未在工程本地路径依赖或标准库目录中找到对应包目录。",
        ),
      ])
  }
  let (suni_files, mbti_files) = directory_interface_candidates(directory)
  if suni_files.length() > 0 {
    let text = match @driver.read_text_file(
      suni_files[0],
      @driver.SF_READ_INTERFACE,
      "生态包接口摘要",
    ) {
      Ok(value) => value
      Err(diag) => return Err([diag])
    }
    return @iface.load_interface_summary_text(text)
  }
  if mbti_files.length() > 0 {
    let text = match @driver.read_text_file(
      mbti_files[0],
      @driver.SF_READ_CONFIG,
      "生态包接口描述",
    ) {
      Ok(value) => value
      Err(diag) => return Err([diag])
    }
    return load_mbti_interface(import_path, mbti_files[0], text)
  }
  Err([
    @driver.config_error(
      "无法加载包导入「" +
      import_path +
      "」的接口摘要：目录「" +
      directory +
      "」不包含 .suni 或 pkg.generated.mbti。",
    ),
  ])
}

///|
/// 可源码编译的生态包信息。
pub(all) struct EcosystemSourcePackage {
  import_path : String
  directory : String
  files : Array[String]
  dependencies : Array[String]
  imports : Array[SunPkgImport]
}

///|
/// 列出目录内可直接编译的 MoonBit 源文件，排除测试、白盒测试与基准文件。
fn ecosystem_source_files(directory : String) -> Array[String] {
  let files : Array[String] = []
  let entries : Array[String] = try {
    @fs.read_dir(directory).to_owned()
  } catch {
    @fs.IOError(_) => []
  }
  entries.mut_view().stable_sort_by(@pub.lexical_compare_text)
  for name in entries {
    if !@pub.text_ends_with(name, ".mbt") {
      continue
    }
    if @pub.text_ends_with(name, "_test.mbt") ||
      @pub.text_ends_with(name, "_wbtest.mbt") ||
      @pub.text_ends_with(name, "_bench.mbt") {
      continue
    }
    let full = @pub.path_join(directory, name)
    let is_directory = try @fs.is_dir(full) catch { _ => false }
    if !is_directory {
      files.push(full)
    }
  }
  files
}

///|
/// 解析生态包目录与源码清单；依赖取接口摘要声明的导入包并补入 builtin。
fn moonbit_target_file_excluded(pkg_text : String, file_name : String) -> Bool {
  let mut in_targets = false
  for line in @pub.text_split_char(pkg_text, '\n') {
    let trimmed = line.trim().to_string()
    if trimmed.contains("targets:") {
      in_targets = true
      continue
    }
    if !in_targets {
      continue
    }
    if trimmed.starts_with("}") {
      in_targets = false
      continue
    }
    let quote_positions : Array[Int] = []
    let chars = trimmed.to_array()
    for i in 0..<chars.length() {
      if chars[i] == '"' {
        quote_positions.push(i)
      }
    }
    if quote_positions.length() >= 2 {
      let start = quote_positions[0] + 1
      let end = quote_positions[1]
      if start <= end && end <= chars.length() {
        let candidate = String::from_array(chars[start:end])
        if candidate == file_name {
          let mut bracket_start = -1
          let mut bracket_end = -1
          for i in 0..<chars.length() {
            if chars[i] == '[' && bracket_start < 0 {
              bracket_start = i
            }
            if chars[i] == ']' {
              bracket_end = i
            }
          }
          let tokens : Array[String] = []
          if bracket_start >= 0 && bracket_end > bracket_start {
            let inner_chars = chars[(bracket_start + 1):bracket_end]
            let mut token_chars : Array[Char] = []
            let mut inside = false
            for ch in inner_chars {
              if ch == '"' {
                if inside {
                  tokens.push(String::from_array(token_chars))
                  token_chars = []
                }
                inside = !inside
              } else if inside {
                token_chars.push(ch)
              }
            }
          }
          if tokens.length() > 0 {
            if tokens[0] == "not" {
              let mut has_native = false
              for token in tokens {
                if token == "native" {
                  has_native = true
                }
              }
              return has_native
            }
            let mut has_native_or_any = false
            for token in tokens {
              if token == "native" || token == "any" {
                has_native_or_any = true
              }
            }
            return !has_native_or_any
          }
        }
      }
    }
  }
  false
}

pub fn ecosystem_source_package(
  import_path : String,
  project_root : String?,
) -> Result[EcosystemSourcePackage, Array[@pub.Diagnostic]] {
  let directory = match resolve_ecosystem_directory(import_path, project_root) {
    Some(value) => value
    None =>
      return Err([
        @driver.config_error(
          "无法解析包导入「" + import_path + "」的源码目录。",
        ),
      ])
  }
  let pkg_path = @pub.path_join(directory, "moon.pkg")
  let mut pkg_text : String? = None
  if @fs.path_exists(pkg_path) {
    match @driver.read_text_file(pkg_path, @driver.SF_READ_CONFIG, "包清单") {
      Ok(text) => pkg_text = Some(text)
      Err(_) => ()
    }
  }
  let all_files = ecosystem_source_files(directory)
  let files : Array[String] = []
  for file in all_files {
    let base = @pub.path_last_segment(@pub.normalize_slashes(file))
    let excluded = match pkg_text {
      Some(text) => moonbit_target_file_excluded(text, base)
      None => false
    }
    if !excluded {
      files.push(file)
    }
  }
  if files.length() == 0 {
    return Err([
      @driver.config_error(
        "生态包「" + import_path + "」在目录「" + directory + "」中没有可编译的 MoonBit 源文件。",
      ),
    ])
  }
  let dependencies : Array[String] = []
  let mut has_builtin = false
  let add_dependency = fn(dependency : String) -> Unit {
    let mut seen = false
    for existing in dependencies {
      if existing == dependency {
        seen = true
      }
    }
    if !seen {
      dependencies.push(dependency)
    }
    if dependency == "moonbitlang/core/builtin" {
      has_builtin = true
    }
  }
  match load_ecosystem_binding(import_path, project_root) {
    Ok(binding) => {
      for dependency in binding.interface_summary.dependencies {
        add_dependency(dependency)
      }
    }
    Err(_) => ()
  }
  let mut imports : Array[SunPkgImport] = []
  match pkg_text {
    Some(text) => {
      let cleaned = strip_manifest_comments(text)
      let mut collecting = false
      let mut block_parts : Array[String] = []
      let parsed_imports : Array[SunPkgImport] = []
      for line in @pub.text_split_char(cleaned, '\n') {
        let trimmed = line.trim().to_string()
        if !collecting && (trimmed == "import {" || trimmed == "import{") {
          collecting = true
          block_parts = []
          continue
        }
        if collecting {
          let chars = trimmed.to_array()
          let mut close_index = -1
          for i in 0..<chars.length() {
            if chars[i] == '}' && close_index < 0 {
              close_index = i
            }
          }
          let content : String = if close_index >= 0 {
            String::from_array(chars[0:close_index])
          } else {
            trimmed
          }
          if content.trim().length() > 0 {
            block_parts.push(content)
          }
          if close_index >= 0 {
            let trailer = String::from_array(chars[close_index + 1:chars.length()])
            let is_test = trailer.contains("\"test\"") ||
              trailer.contains("\"wbtest\"")
            if !is_test {
              let mut block_text = ""
              for part in block_parts {
                if block_text.length() > 0 {
                  block_text = block_text + "\n"
                }
                block_text = block_text + part
              }
              for item_text in split_top_level(block_text, ',') {
                let item_trimmed = item_text.trim().to_owned()
                if item_trimmed.length() == 0 {
                  continue
                }
                match parse_import_item(item_trimmed, 1) {
                  Ok(item) => parsed_imports.push(item)
                  Err(_) => ()
                }
              }
            }
            collecting = false
          }
        }
      }
      if parsed_imports.length() > 0 {
        dependencies.clear()
        has_builtin = false
        imports = parsed_imports
        for item in imports {
          add_dependency(item.path)
        }
      }
    }
    None => ()
  }
  if !has_builtin {
    add_dependency("moonbitlang/core/builtin")
    if imports.length() > 0 {
      let mut has_import = false
      for item in imports {
        if item.path == "moonbitlang/core/builtin" {
          has_import = true
        }
      }
      if !has_import {
        imports.push({
          path: "moonbitlang/core/builtin",
          package_alias: "builtin",
          members: [],
          line: 1,
        })
      }
    }
  }
  if imports.length() == 0 {
    for dependency in dependencies {
      imports.push({
        path: dependency,
        package_alias: @pub.path_last_segment(dependency),
        members: [],
        line: 1,
      })
    }
  }
  Ok({ import_path, directory, files, dependencies, imports })
}

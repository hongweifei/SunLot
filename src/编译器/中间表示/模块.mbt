/// SunLot 中间表示模块。
///
/// 一个模块对应一个包，包含类型表、全局表、常量池、函数表、外部声明表、
/// 初始化表与导出表。模块维护确定性的名称/内容索引，所有公开的登记与查找
/// API 都使用强类型标识并同步更新索引；直接改写表数组后必须调用
/// `rebuild_symbols`，校验器会拒绝索引与表内容不一致的模块。

/// 全局变量。
pub(all) struct Global {
  name : String
  ty : Ty
  mutable : Bool
  root : Bool
  has_init : Bool
  init_int : Int64
  line : Int
  col : Int
}

/// 外部函数声明。
pub(all) struct ExternDecl {
  name : String
  /// 外部函数所属动态库名；空串表示使用目标格式的默认库。
  library : String
  symbol : String
  params : Array[Ty]
  ret_ty : Ty
  conv : CallConv
  /// 符号名是否为 "__syscall"；调用降级为系统调用指令。
  is_syscall : Bool
}

/// 导出项。
pub(all) struct Export {
  name : String
  func : FunctionId
}

/// 模块符号与常量内容索引。
///
/// 映射值保留首次登记的表下标或实体标识；重复名称由校验器诊断。
pub(all) struct ModuleSymbols {
  function_by_name : Map[String, FunctionId]
  function_by_symbol : Map[String, FunctionId]
  type_by_name : Map[String, TypeId]
  type_by_id : Map[TypeId, Int]
  global_by_name : Map[String, GlobalId]
  external_by_name : Map[String, ExternalId]
  constant_by_content : Map[String, ConstantId]
}

/// 构造空模块符号索引。
pub fn empty_module_symbols() -> ModuleSymbols {
  {
    function_by_name: Map([]),
    function_by_symbol: Map([]),
    type_by_name: Map([]),
    type_by_id: Map([]),
    global_by_name: Map([]),
    external_by_name: Map([]),
    constant_by_content: Map([]),
  }
}

/// 常量池条目的确定性内容键。
pub fn constant_content_key(entry : ConstPoolEntry) -> String {
  match entry {
    CText(text) => "T" + text.length().to_string() + ":" + text
    CBytes(data) => {
      let mut out = "B" + data.length().to_string() + ":"
      for i in 0..<data.length() {
        match data.get(i) {
          Some(byte) =>
            out = out + byte.to_int().to_string() + ","
          None => abort("常量内容索引：字节串读取越界。")
        }
      }
      out
    }
    CTable(rows) => {
      let mut out = "A" + rows.length().to_string() + ":"
      for pair in rows {
        let key = pair.0
        let value = pair.1
        out = out + key.length().to_string() + ":" + key +
          value.length().to_string() + ":" + value
      }
      out
    }
  }
}

fn record_unique_function(
  map : Map[String, FunctionId],
  name : String,
  id : FunctionId,
) -> Unit {
  if map.get(name) is None {
    map[name] = id
  }
}

fn record_unique_global(
  map : Map[String, GlobalId],
  name : String,
  id : GlobalId,
) -> Unit {
  if map.get(name) is None {
    map[name] = id
  }
}

fn record_unique_external(
  map : Map[String, ExternalId],
  name : String,
  id : ExternalId,
) -> Unit {
  if map.get(name) is None {
    map[name] = id
  }
}

fn record_unique_type_name(
  map : Map[String, TypeId],
  name : String,
  id : TypeId,
) -> Unit {
  if map.get(name) is None {
    map[name] = id
  }
}

/// 中间表示模块。
pub struct Module {
  name : String
  source_file : String
  /// 模块采用的目标布局契约。
  layout : TargetLayout
  types : Array[TypeDesc]
  globals : Array[Global]
  constants : Array[ConstPoolEntry]
  functions : Array[Function]
  externals : Array[ExternDecl]
  initializers : Array[FunctionId]
  exports : Array[Export]
  /// 入口函数编号；无效标识表示无入口。
  mut entry_func : FunctionId
  /// 模块名称与常量内容索引；与表内容同步。
  priv mut symbols : ModuleSymbols
}

/// 创建采用默认 64 位布局的空模块。
pub fn new_module(name : String) -> Module {
  new_module_with_layout(name, default_target_layout())
}

/// 创建采用指定目标布局的空模块。
pub fn new_module_with_layout(name : String, layout : TargetLayout) -> Module {
  {
    name,
    source_file: "",
    layout,
    types: [],
    globals: [],
    constants: [],
    functions: [],
    externals: [],
    initializers: [],
    exports: [],
    entry_func: FunctionId::from_int(-1),
    symbols: empty_module_symbols(),
  }
}

fn symbols_from_tables(module : Module) -> ModuleSymbols {
  let symbols = empty_module_symbols()
  for i, desc in module.types {
    if symbols.type_by_id.get(desc.id) is None {
      symbols.type_by_id[desc.id] = i
    }
    record_unique_type_name(symbols.type_by_name, desc.name, desc.id)
  }
  for i, global in module.globals {
    record_unique_global(
      symbols.global_by_name, global.name, GlobalId::from_int(i),
    )
  }
  for i, entry in module.constants {
    let key = constant_content_key(entry)
    if symbols.constant_by_content.get(key) is None {
      symbols.constant_by_content[key] = ConstantId::from_int(i)
    }
  }
  for i, func in module.functions {
    let id = FunctionId::from_int(i)
    record_unique_function(symbols.function_by_name, func.name, id)
    record_unique_function(symbols.function_by_symbol, func.symbol, id)
  }
  for i, decl in module.externals {
    record_unique_external(
      symbols.external_by_name, decl.name, ExternalId::from_int(i),
    )
  }
  symbols
}

/// 根据当前公开表数组重建全部模块索引。
pub fn Module::rebuild_symbols(self : Module) -> Unit {
  self.symbols = symbols_from_tables(self)
}

/// 返回替换模块名称后的模块；名称不参与符号索引。
pub fn Module::with_name(self : Module, name : String) -> Module {
  { ..self, name }
}

/// 返回替换源文件路径后的模块；路径不参与符号索引。
pub fn Module::with_source_file(self : Module, source_file : String) -> Module {
  { ..self, source_file }
}

/// 返回替换目标布局后的模块。
pub fn Module::with_layout(self : Module, layout : TargetLayout) -> Module {
  { ..self, layout }
}

/// 返回设置入口函数后的模块。
pub fn Module::with_entry(self : Module, entry : FunctionId) -> Module {
  { ..self, entry_func: entry }
}

/// 返回替换类型表并重建索引后的模块。
pub fn Module::with_types(self : Module, types : Array[TypeDesc]) -> Module {
  let updated = { ..self, types }
  updated.rebuild_symbols()
  updated
}

/// 返回替换全局表并重建索引后的模块。
pub fn Module::with_globals(self : Module, globals : Array[Global]) -> Module {
  let updated = { ..self, globals }
  updated.rebuild_symbols()
  updated
}

/// 返回替换外部声明表并重建索引后的模块。
pub fn Module::with_externals(self : Module, externals : Array[ExternDecl]) -> Module {
  let updated = { ..self, externals }
  updated.rebuild_symbols()
  updated
}

/// 返回替换函数表并重建索引后的模块。
pub fn Module::with_functions(self : Module, functions : Array[Function]) -> Module {
  let updated = { ..self, functions }
  updated.rebuild_symbols()
  updated
}

/// 返回替换初始化表后的模块；初始化表不参与符号索引。
pub fn Module::with_initializers(
  self : Module,
  initializers : Array[FunctionId],
) -> Module {
  { ..self, initializers }
}

/// 返回替换导出表后的模块；导出项不参与符号索引。
pub fn Module::with_exports(self : Module, exports : Array[Export]) -> Module {
  { ..self, exports }
}

/// 设置入口函数编号；调用方不得写入越界编号。
pub fn Module::set_entry_function(self : Module, entry : FunctionId) -> Unit {
  self.entry_func = entry
}

/// 登记初始化函数编号。
pub fn Module::add_initializer(self : Module, id : FunctionId) -> Unit {
  self.initializers.push(id)
}

/// 登记导出项。
pub fn Module::add_export(self : Module, item : Export) -> Unit {
  self.exports.push(item)
}

/// 原地替换函数表中的函数；名称或符号变化时同步重建符号索引。
/// 函数编号越界属于模块内部不变量破坏，直接终止并报告编号。
pub fn Module::replace_function(self : Module, id : FunctionId, func : Function) -> Unit {
  let raw = id.to_int()
  if raw < 0 || raw >= self.functions.length() {
    abort("模块修改：函数编号 " + id.text() + " 越界。")
  }
  let old = self.functions[raw]
  self.functions[raw] = func
  if old.name != func.name || old.symbol != func.symbol {
    self.rebuild_symbols()
  }
}

/// 原地重命名函数并重建符号索引。
pub fn Module::rename_function(
  self : Module,
  id : FunctionId,
  name : String,
  symbol : String,
) -> Unit {
  let raw = id.to_int()
  if raw < 0 || raw >= self.functions.length() {
    abort("模块重命名：函数编号 " + id.text() + " 越界。")
  }
  self.functions[raw] = { ..self.functions[raw], name, symbol }
  self.rebuild_symbols()
}

/// 返回模块索引与当前表内容不一致的诊断文本；一致时返回空数组。
pub fn Module::symbol_table_issues(self : Module) -> Array[String] {
  let expected = symbols_from_tables(self)
  let issues : Array[String] = []

  let check_function_map = fn(
    label : String,
    actual : Map[String, FunctionId],
    wanted : Map[String, FunctionId],
  ) {
    let mut actual_count = 0
    for _ in actual.keys() { actual_count = actual_count + 1 }
    let mut wanted_count = 0
    for _ in wanted.keys() { wanted_count = wanted_count + 1 }
    if actual_count != wanted_count {
      issues.push(
        label + " 索引数量不一致：实际 " + actual_count.to_string() + "，期望 " +
        wanted_count.to_string() + "。",
      )
    }
    for key in wanted.keys() {
      match (actual.get(key), wanted.get(key)) {
        (Some(a), Some(w)) => if a != w {
          issues.push(
            label + " 索引“" + key + "”指向 " + a.text() + "，期望 " +
            w.text() + "。",
          )
        }
        (None, Some(_)) => issues.push(label + " 缺少索引“" + key + "”。")
        _ => ()
      }
    }
  }
  let check_global_map = fn(
    label : String,
    actual : Map[String, GlobalId],
    wanted : Map[String, GlobalId],
  ) {
    let mut actual_count = 0
    for _ in actual.keys() { actual_count = actual_count + 1 }
    let mut wanted_count = 0
    for _ in wanted.keys() { wanted_count = wanted_count + 1 }
    if actual_count != wanted_count {
      issues.push(
        label + " 索引数量不一致：实际 " + actual_count.to_string() + "，期望 " +
        wanted_count.to_string() + "。",
      )
    }
    for key in wanted.keys() {
      match (actual.get(key), wanted.get(key)) {
        (Some(a), Some(w)) => if a != w {
          issues.push(
            label + " 索引“" + key + "”指向 " + a.text() + "，期望 " +
            w.text() + "。",
          )
        }
        (None, Some(_)) => issues.push(label + " 缺少索引“" + key + "”。")
        _ => ()
      }
    }
  }
  let check_constant_map = fn(
    label : String,
    actual : Map[String, ConstantId],
    wanted : Map[String, ConstantId],
  ) {
    let mut actual_count = 0
    for _ in actual.keys() { actual_count = actual_count + 1 }
    let mut wanted_count = 0
    for _ in wanted.keys() { wanted_count = wanted_count + 1 }
    if actual_count != wanted_count {
      issues.push(
        label + " 索引数量不一致：实际 " + actual_count.to_string() + "，期望 " +
        wanted_count.to_string() + "。",
      )
    }
    for key in wanted.keys() {
      match (actual.get(key), wanted.get(key)) {
        (Some(a), Some(w)) => if a != w {
          issues.push(
            label + " 索引“" + key + "”指向 " + a.text() + "，期望 " +
            w.text() + "。",
          )
        }
        (None, Some(_)) => issues.push(label + " 缺少索引“" + key + "”。")
        _ => ()
      }
    }
  }
  let check_external_map = fn(
    label : String,
    actual : Map[String, ExternalId],
    wanted : Map[String, ExternalId],
  ) {
    let mut actual_count = 0
    for _ in actual.keys() { actual_count = actual_count + 1 }
    let mut wanted_count = 0
    for _ in wanted.keys() { wanted_count = wanted_count + 1 }
    if actual_count != wanted_count {
      issues.push(
        label + " 索引数量不一致：实际 " + actual_count.to_string() + "，期望 " +
        wanted_count.to_string() + "。",
      )
    }
    for key in wanted.keys() {
      match (actual.get(key), wanted.get(key)) {
        (Some(a), Some(w)) => if a != w {
          issues.push(
            label + " 索引“" + key + "”指向 " + a.text() + "，期望 " +
            w.text() + "。",
          )
        }
        (None, Some(_)) => issues.push(label + " 缺少索引“" + key + "”。")
        _ => ()
      }
    }
  }

  check_function_map(
    "函数名", self.symbols.function_by_name, expected.function_by_name,
  )
  check_function_map(
    "函数符号", self.symbols.function_by_symbol, expected.function_by_symbol,
  )
  check_global_map("全局名", self.symbols.global_by_name, expected.global_by_name)
  check_external_map(
    "外部名", self.symbols.external_by_name, expected.external_by_name,
  )
  check_constant_map(
    "常量内容", self.symbols.constant_by_content,
    expected.constant_by_content,
  )

  let mut type_name_actual = 0
  for _ in self.symbols.type_by_name.keys() { type_name_actual = type_name_actual + 1 }
  let mut type_name_wanted = 0
  for _ in expected.type_by_name.keys() { type_name_wanted = type_name_wanted + 1 }
  if type_name_actual != type_name_wanted {
    issues.push(
      "类型名 索引数量不一致：实际 " + type_name_actual.to_string() + "，期望 " +
      type_name_wanted.to_string() + "。",
    )
  }
  for name in expected.type_by_name.keys() {
    match (
      self.symbols.type_by_name.get(name),
      expected.type_by_name.get(name),
    ) {
      (Some(actual), Some(wanted)) =>
        if actual != wanted {
          issues.push(
            "类型名 索引“" + name + "”指向类型#" + actual.text() +
            "，期望类型#" + wanted.text() + "。",
          )
        }
      (None, Some(_)) => issues.push("类型名 缺少索引“" + name + "”。")
      _ => ()
    }
  }
  let mut id_actual = 0
  for _ in self.symbols.type_by_id.keys() { id_actual = id_actual + 1 }
  let mut id_wanted = 0
  for _ in expected.type_by_id.keys() { id_wanted = id_wanted + 1 }
  if id_actual != id_wanted {
    issues.push(
      "类型编号 索引数量不一致：实际 " + id_actual.to_string() + "，期望 " +
      id_wanted.to_string() + "。",
    )
  }
  for id in expected.type_by_id.keys() {
    match (
      self.symbols.type_by_id.get(id),
      expected.type_by_id.get(id),
    ) {
      (Some(actual), Some(wanted)) =>
        if actual != wanted {
          issues.push(
            "类型编号 索引“" + id.text() + "”指向表项 " +
            actual.to_string() + "，期望表项 " + wanted.to_string() + "。",
          )
        }
      (None, Some(_)) => issues.push("类型编号 缺少索引“" + id.text() + "”。")
      _ => ()
    }
  }
  issues
}

/// 按函数编号读取函数。
pub fn Module::function_at(self : Module, id : FunctionId) -> Function {
  let raw = id.to_int()
  if raw < 0 || raw >= self.functions.length() {
    abort("模块访问：函数编号 " + id.text() + " 越界。")
  }
  self.functions[raw]
}

/// 按类型编号读取类型描述。
pub fn Module::type_at(self : Module, id : TypeId) -> TypeDesc {
  match self.symbols.type_by_id.get(id) {
    Some(index) if index >= 0 && index < self.types.length() =>
      self.types[index]
    _ => abort("模块访问：类型编号 " + id.text() + " 未登记。")
  }
}

/// 按全局编号读取全局变量。
pub fn Module::global_at(self : Module, id : GlobalId) -> Global {
  let raw = id.to_int()
  if raw < 0 || raw >= self.globals.length() {
    abort("模块访问：全局编号 " + id.text() + " 越界。")
  }
  self.globals[raw]
}

/// 按常量编号读取常量池条目。
pub fn Module::constant_at(self : Module, id : ConstantId) -> ConstPoolEntry {
  let raw = id.to_int()
  if raw < 0 || raw >= self.constants.length() {
    abort("模块访问：常量编号 " + id.text() + " 越界。")
  }
  self.constants[raw]
}

/// 按外部声明编号读取外部声明。
pub fn Module::external_at(self : Module, id : ExternalId) -> ExternDecl {
  let raw = id.to_int()
  if raw < 0 || raw >= self.externals.length() {
    abort("模块访问：外部声明编号 " + id.text() + " 越界。")
  }
  self.externals[raw]
}

/// 登记常量池条目；文本、字节串与只读表内容相同者复用同一下标。
pub fn Module::add_constant(self : Module, entry : ConstPoolEntry) -> ConstantId {
  let key = constant_content_key(entry)
  match self.symbols.constant_by_content.get(key) {
    Some(index) =>
      if index.is_valid() && index.to_int() < self.constants.length() &&
        constant_content_key(self.constants[index.to_int()]) == key {
        return index
      }
    None => ()
  }
  let id = ConstantId::from_int(self.constants.length())
  self.constants.push(entry)
  self.symbols.constant_by_content[key] = id
  id
}

/// 按内容查找常量池编号；未登记返回无效标识。
pub fn Module::find_constant(self : Module, entry : ConstPoolEntry) -> ConstantId {
  let key = constant_content_key(entry)
  match self.symbols.constant_by_content.get(key) {
    Some(index) =>
      if index.is_valid() && index.to_int() < self.constants.length() &&
        constant_content_key(self.constants[index.to_int()]) == key {
        index
      } else {
        ConstantId::from_int(-1)
      }
    None => ConstantId::from_int(-1)
  }
}

/// 登记函数；返回函数编号。
pub fn Module::add_function(self : Module, func : Function) -> FunctionId {
  let id = FunctionId::from_int(self.functions.length())
  self.functions.push(func)
  record_unique_function(self.symbols.function_by_name, func.name, id)
  record_unique_function(self.symbols.function_by_symbol, func.symbol, id)
  id
}

/// 按函数名查找函数编号；查找失败返回无效标识。
pub fn Module::find_function(self : Module, name : String) -> FunctionId {
  match self.symbols.function_by_name.get(name) {
    Some(id) =>
      if id.is_valid() && id.to_int() < self.functions.length() &&
        self.functions[id.to_int()].name == name {
        id
      } else {
        FunctionId::from_int(-1)
      }
    None => FunctionId::from_int(-1)
  }
}

/// 按函数符号查找函数编号；查找失败返回无效标识。
pub fn Module::find_function_by_symbol(self : Module, symbol : String) -> FunctionId {
  match self.symbols.function_by_symbol.get(symbol) {
    Some(id) =>
      if id.is_valid() && id.to_int() < self.functions.length() &&
        self.functions[id.to_int()].symbol == symbol {
        id
      } else {
        FunctionId::from_int(-1)
      }
    None => FunctionId::from_int(-1)
  }
}

/// 登记外部声明；返回外部声明编号。
pub fn Module::add_external(self : Module, decl : ExternDecl) -> ExternalId {
  let id = ExternalId::from_int(self.externals.length())
  self.externals.push(decl)
  record_unique_external(self.symbols.external_by_name, decl.name, id)
  id
}

/// 按声明名查找外部声明编号；查找失败返回无效标识。
pub fn Module::find_external(self : Module, name : String) -> ExternalId {
  match self.symbols.external_by_name.get(name) {
    Some(id) =>
      if id.is_valid() && id.to_int() < self.externals.length() &&
        self.externals[id.to_int()].name == name {
        id
      } else {
        ExternalId::from_int(-1)
      }
    None => ExternalId::from_int(-1)
  }
}

/// 登记全局变量；返回全局编号。
pub fn Module::add_global(self : Module, global : Global) -> GlobalId {
  let id = GlobalId::from_int(self.globals.length())
  self.globals.push(global)
  record_unique_global(self.symbols.global_by_name, global.name, id)
  id
}

/// 按全局名称查找全局编号；查找失败返回无效标识。
pub fn Module::find_global(self : Module, name : String) -> GlobalId {
  match self.symbols.global_by_name.get(name) {
    Some(id) =>
      if id.is_valid() && id.to_int() < self.globals.length() &&
        self.globals[id.to_int()].name == name {
        id
      } else {
        GlobalId::from_int(-1)
      }
    None => GlobalId::from_int(-1)
  }
}

/// 按类型编号查找类型描述。
pub fn Module::find_type(self : Module, id : TypeId) -> TypeDesc? {
  match self.symbols.type_by_id.get(id) {
    Some(index) =>
      if index >= 0 && index < self.types.length() &&
        self.types[index].id == id {
        Some(self.types[index])
      } else {
        None
      }
    None => None
  }
}

/// 按类型名称查找类型编号；未找到返回无效标识。
pub fn Module::find_type_by_name(self : Module, name : String) -> TypeId {
  match self.symbols.type_by_name.get(name) {
    Some(id) => id
    None => TypeId::from_int(-1)
  }
}

/// 登记类型描述；返回类型编号。
pub fn Module::add_type(self : Module, desc : TypeDesc) -> TypeId {
  let id = desc.id
  let index = self.types.length()
  self.types.push(desc)
  if self.symbols.type_by_id.get(id) is None {
    self.symbols.type_by_id[id] = index
  }
  record_unique_type_name(self.symbols.type_by_name, desc.name, id)
  id
}

/// 原地替换已登记类型描述；类型编号必须与描述一致且已存在于类型表。
/// 替换后重建类型名与类型编号索引，保证模块索引与表内容一致。
pub fn Module::replace_type(
  self : Module,
  id : TypeId,
  desc : TypeDesc,
) -> Unit {
  if desc.id != id {
    abort(
      "模块修改：替换类型描述编号 " + desc.id.text() +
      " 与目标类型编号 " + id.text() + " 不一致。",
    )
  }
  let mut found = -1
  for i in 0..<self.types.length() {
    if self.types[i].id == id {
      found = i
      break
    }
  }
  if found < 0 {
    abort("模块修改：类型编号 " + id.text() + " 未登记。")
  }
  self.types[found] = desc
  self.rebuild_symbols()
}

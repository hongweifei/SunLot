/// SunLot 中间表示模块。
///
/// 一个模块对应一个包，包含类型表、全局表、常量池、函数表、外部声明表、
/// 初始化表与导出表。模块维护确定性的名称/内容索引，所有公开的登记与查找
/// API 都同步更新索引；直接改写表数组后必须调用 `rebuild_symbols`，校验器
/// 会拒绝索引与表内容不一致的模块。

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
  func : Int
}

/// 模块符号与常量内容索引。
///
/// 映射值保留首次登记的表下标；重复名称由校验器诊断，查找始终取首次项。
pub(all) struct ModuleSymbols {
  function_by_name : Map[String, Int]
  function_by_symbol : Map[String, Int]
  type_by_name : Map[String, TypeId]
  type_by_id : Map[TypeId, Int]
  global_by_name : Map[String, Int]
  external_by_name : Map[String, Int]
  constant_by_content : Map[String, Int]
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

fn map_key_count(map : Map[String, Int]) -> Int {
  let mut count = 0
  for _ in map.keys() {
    count = count + 1
  }
  count
}

fn map_type_key_count(map : Map[String, TypeId]) -> Int {
  let mut count = 0
  for _ in map.keys() {
    count = count + 1
  }
  count
}

fn map_type_id_key_count(map : Map[TypeId, Int]) -> Int {
  let mut count = 0
  for _ in map.keys() {
    count = count + 1
  }
  count
}

/// 中间表示模块。
pub(all) struct Module {
  name : String
  source_file : String
  /// 模块采用的目标布局契约。
  layout : TargetLayout
  types : Array[TypeDesc]
  globals : Array[Global]
  constants : Array[ConstPoolEntry]
  functions : Array[Function]
  externals : Array[ExternDecl]
  initializers : Array[Int]
  exports : Array[Export]
  /// 入口函数编号；缺省值为 -1。
  entry_func : Int
  /// 模块名称与常量内容索引；与表内容同步。
  mut symbols : ModuleSymbols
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
    entry_func: -1,
    symbols: empty_module_symbols(),
  }
}

fn record_unique_name(
  map : Map[String, Int],
  name : String,
  index : Int,
) -> Unit {
  if map.get(name) is None {
    map[name] = index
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

fn symbols_from_tables(module : Module) -> ModuleSymbols {
  let symbols = empty_module_symbols()
  for i, desc in module.types {
    if symbols.type_by_id.get(desc.id) is None {
      symbols.type_by_id[desc.id] = i
    }
    record_unique_type_name(symbols.type_by_name, desc.name, desc.id)
  }
  for i, global in module.globals {
    record_unique_name(symbols.global_by_name, global.name, i)
  }
  for i, entry in module.constants {
    let key = constant_content_key(entry)
    if symbols.constant_by_content.get(key) is None {
      symbols.constant_by_content[key] = i
    }
  }
  for i, func in module.functions {
    record_unique_name(symbols.function_by_name, func.name, i)
    record_unique_name(symbols.function_by_symbol, func.symbol, i)
  }
  for i, decl in module.externals {
    record_unique_name(symbols.external_by_name, decl.name, i)
  }
  symbols
}

/// 根据当前公开表数组重建全部模块索引。
///
/// 供直接改写表数组的流水线阶段或测试在完成后显式维护不变量使用。
pub fn Module::rebuild_symbols(self : Module) -> Unit {
  self.symbols = symbols_from_tables(self)
}

/// 返回模块索引与当前表内容不一致的诊断文本；一致时返回空数组。
pub fn Module::symbol_table_issues(self : Module) -> Array[String] {
  let expected = symbols_from_tables(self)
  let issues : Array[String] = []
  let compare_string_map = fn(
    label : String,
    actual : Map[String, Int],
    wanted : Map[String, Int],
  ) {
    if map_key_count(actual) != map_key_count(wanted) {
      issues.push(
        label + " 索引数量不一致：实际 " + map_key_count(actual).to_string() +
        "，期望 " + map_key_count(wanted).to_string() + "。",
      )
    }
    for key in wanted.keys() {
      match (actual.get(key), wanted.get(key)) {
        (Some(a), Some(w)) => if a != w {
          issues.push(
            label + " 索引“" + key + "”指向 " + a.to_string() + "，期望 " +
            w.to_string() + "。",
          )
        }
        (None, Some(_)) =>
          issues.push(label + " 缺少索引“" + key + "”。")
        _ => ()
      }
    }
  }
  compare_string_map(
    "函数名", self.symbols.function_by_name, expected.function_by_name,
  )
  compare_string_map(
    "函数符号", self.symbols.function_by_symbol, expected.function_by_symbol,
  )
  compare_string_map(
    "全局名", self.symbols.global_by_name, expected.global_by_name,
  )
  compare_string_map(
    "外部名", self.symbols.external_by_name, expected.external_by_name,
  )
  compare_string_map(
    "常量内容", self.symbols.constant_by_content, expected.constant_by_content,
  )
  if map_type_key_count(self.symbols.type_by_name) !=
    map_type_key_count(expected.type_by_name) {
    issues.push(
      "类型名 索引数量不一致：实际 " +
      map_type_key_count(self.symbols.type_by_name).to_string() + "，期望 " +
      map_type_key_count(expected.type_by_name).to_string() + "。",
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
      (None, Some(_)) =>
        issues.push("类型名 缺少索引“" + name + "”。")
      _ => ()
    }
  }
  if map_type_id_key_count(self.symbols.type_by_id) !=
    map_type_id_key_count(expected.type_by_id) {
    issues.push(
      "类型编号 索引数量不一致：实际 " +
      map_type_id_key_count(self.symbols.type_by_id).to_string() + "，期望 " +
      map_type_id_key_count(expected.type_by_id).to_string() + "。",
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
      (None, Some(_)) =>
        issues.push("类型编号 缺少索引“" + id.text() + "”。")
      _ => ()
    }
  }
  issues
}

/// 登记常量池条目；文本、字节串与只读表内容相同者复用同一下标。
pub fn Module::add_constant(self : Module, entry : ConstPoolEntry) -> Int {
  let key = constant_content_key(entry)
  match self.symbols.constant_by_content.get(key) {
    Some(index) =>
      if index >= 0 && index < self.constants.length() &&
        constant_content_key(self.constants[index]) == key {
        return index
      }
    None => ()
  }
  let index = self.constants.length()
  self.constants.push(entry)
  self.symbols.constant_by_content[key] = index
  index
}

/// 按内容查找常量池下标；未登记返回 -1。
pub fn Module::find_constant(self : Module, entry : ConstPoolEntry) -> Int {
  let key = constant_content_key(entry)
  match self.symbols.constant_by_content.get(key) {
    Some(index) =>
      if index >= 0 && index < self.constants.length() &&
        constant_content_key(self.constants[index]) == key {
        index
      } else {
        -1
      }
    None => -1
  }
}

/// 登记函数；返回函数编号。
pub fn Module::add_function(self : Module, func : Function) -> Int {
  let index = self.functions.length()
  self.functions.push(func)
  record_unique_name(self.symbols.function_by_name, func.name, index)
  record_unique_name(self.symbols.function_by_symbol, func.symbol, index)
  index
}

/// 按函数名查找函数编号；查找失败返回 -1。
pub fn Module::find_function(self : Module, name : String) -> Int {
  match self.symbols.function_by_name.get(name) {
    Some(index) =>
      if index >= 0 && index < self.functions.length() &&
        self.functions[index].name == name {
        index
      } else {
        -1
      }
    None => -1
  }
}

/// 按函数符号查找函数编号；查找失败返回 -1。
pub fn Module::find_function_by_symbol(self : Module, symbol : String) -> Int {
  match self.symbols.function_by_symbol.get(symbol) {
    Some(index) =>
      if index >= 0 && index < self.functions.length() &&
        self.functions[index].symbol == symbol {
        index
      } else {
        -1
      }
    None => -1
  }
}

/// 登记外部声明；返回外部声明编号。
pub fn Module::add_external(self : Module, decl : ExternDecl) -> Int {
  let index = self.externals.length()
  self.externals.push(decl)
  record_unique_name(self.symbols.external_by_name, decl.name, index)
  index
}

/// 按声明名查找外部声明编号；查找失败返回 -1。
pub fn Module::find_external(self : Module, name : String) -> Int {
  match self.symbols.external_by_name.get(name) {
    Some(index) =>
      if index >= 0 && index < self.externals.length() &&
        self.externals[index].name == name {
        index
      } else {
        -1
      }
    None => -1
  }
}

/// 登记全局变量；返回全局编号。
pub fn Module::add_global(self : Module, global : Global) -> Int {
  let index = self.globals.length()
  self.globals.push(global)
  record_unique_name(self.symbols.global_by_name, global.name, index)
  index
}

/// 按全局名称查找全局编号；查找失败返回 -1。
pub fn Module::find_global(self : Module, name : String) -> Int {
  match self.symbols.global_by_name.get(name) {
    Some(index) =>
      if index >= 0 && index < self.globals.length() &&
        self.globals[index].name == name {
        index
      } else {
        -1
      }
    None => -1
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

/// 按类型名称查找类型编号；未找到返回 -1。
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

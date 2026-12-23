/// SunLot 中间表示模块。
///
/// 一个模块对应一个包，包含类型表、全局表、常量池、函数表、外部声明表、
/// 初始化表与导出表。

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
  }
}

/// 登记常量池条目；文本与字节串内容相同者复用同一下标。
pub fn Module::add_constant(self : Module, entry : ConstPoolEntry) -> Int {
  match entry {
    CText(text) => {
      for i, existing in self.constants {
        match existing {
          CText(other) =>
            if other == text {
              return i
            }
          _ => ()
        }
      }
    }
    CBytes(data) => {
      for i, existing in self.constants {
        match existing {
          CBytes(other) =>
            if other == data {
              return i
            }
          _ => ()
        }
      }
    }
    CTable(rows) => {
      for i, existing in self.constants {
        match existing {
          CTable(other) =>
            if other == rows {
              return i
            }
          _ => ()
        }
      }
    }
  }
  let index = self.constants.length()
  self.constants.push(entry)
  index
}

/// 登记函数；返回函数编号。
pub fn Module::add_function(self : Module, func : Function) -> Int {
  let index = self.functions.length()
  self.functions.push(func)
  index
}

/// 按函数名查找函数编号；查找失败返回 -1。
pub fn Module::find_function(self : Module, name : String) -> Int {
  for i, func in self.functions {
    if func.name == name {
      return i
    }
  }
  -1
}

/// 登记外部声明；返回外部声明编号。
pub fn Module::add_external(self : Module, decl : ExternDecl) -> Int {
  let index = self.externals.length()
  self.externals.push(decl)
  index
}

/// 按声明名查找外部声明编号；查找失败返回 -1。
pub fn Module::find_external(self : Module, name : String) -> Int {
  for i, decl in self.externals {
    if decl.name == name {
      return i
    }
  }
  -1
}

/// 登记全局变量；返回全局编号。
pub fn Module::add_global(self : Module, global : Global) -> Int {
  let index = self.globals.length()
  self.globals.push(global)
  index
}

/// 按全局名称查找全局编号；查找失败返回 -1。
pub fn Module::find_global(self : Module, name : String) -> Int {
  for i, global in self.globals {
    if global.name == name {
      return i
    }
  }
  -1
}

/// 按类型编号查找类型描述。
pub fn Module::find_type(self : Module, id : TypeId) -> TypeDesc? {
  for desc in self.types {
    if desc.id == id {
      return Some(desc)
    }
  }
  None
}

/// 登记类型描述；返回类型编号。
pub fn Module::add_type(self : Module, desc : TypeDesc) -> TypeId {
  let id = desc.id
  self.types.push(desc)
  id
}

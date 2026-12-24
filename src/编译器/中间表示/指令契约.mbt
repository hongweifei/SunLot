/// 指令契约：平台原语标识与安全点种类。
///
/// 平台原语使用强类型标识配合模块内函数编号绑定，不保存任意名称字符串；
/// 安全点使用有限枚举描述真实触发类别，供校验、转储与后端栈映射共用。

/// 平台适配层契约原语；名称与运行库平台接口中的函数名一致。
#derive(Eq)
pub(all) enum PlatformPrimitive {
  Initialize
  WriteOut
  Exit
  AllocatePages
  FreePages
  MonotonicNanoseconds
  SetCommandLineArgs
  CommandLineArgCount
  CommandLineArg
  CommandLineArgEncoding
  OpenFile
  ReadFile
  WriteFile
  CloseFile
  ReadConsole
  FileSize
  CreatePort
  BindPort
  ConnectPort
  SendPort
  ReceivePort
  ClosePort
  MemoryBarrier
  CompareExchange
}

/// 返回平台原语对应的规范平台接口函数名。
pub fn platform_primitive_name(primitive : PlatformPrimitive) -> String {
  match primitive {
    Initialize => "平台_初始化"
    WriteOut => "平台_写出"
    Exit => "平台_退出"
    AllocatePages => "平台_申请页"
    FreePages => "平台_释放页"
    MonotonicNanoseconds => "平台_单调纳秒"
    SetCommandLineArgs => "平台_设置命令行参数"
    CommandLineArgCount => "平台_命令行参数个数"
    CommandLineArg => "平台_命令行参数"
    CommandLineArgEncoding => "平台_命令行参数编码"
    OpenFile => "平台_打开文件"
    ReadFile => "平台_读取文件"
    WriteFile => "平台_写入文件"
    CloseFile => "平台_关闭文件"
    ReadConsole => "平台_读取控制台"
    FileSize => "平台_文件大小"
    CreatePort => "平台_创建端口"
    BindPort => "平台_绑定端口"
    ConnectPort => "平台_连接端口"
    SendPort => "平台_发送端口"
    ReceivePort => "平台_接收端口"
    ClosePort => "平台_关闭端口"
    MemoryBarrier => "平台_内存屏障"
    CompareExchange => "平台_原子比较交换"
  }
}

/// 安全点种类；描述该安全点的触发类别。
#derive(Eq)
pub(all) enum SafepointKind {
  /// 函数调用、间接调用、外部调用、系统调用或平台原语。
  Call
  /// 堆对象分配或初始化。
  Allocation
  /// 显式检查或引用写屏障。
  Check
  /// 显式边界安全点。
  Boundary
}

/// 返回安全点种类的规范名称。
pub fn safepoint_kind_name(kind : SafepointKind) -> String {
  match kind {
    Call => "调用"
    Allocation => "分配"
    Check => "检查"
    Boundary => "边界"
  }
}

/// 判断指令本身是否需要记录栈映射。
pub fn Instr::is_safepoint(self : Instr) -> Bool {
  match self.kind {
    Call(..) | CallIndirect(..) | CallFallible(..) | CallExternal(..)
    | Syscall(..) | PlatformPrim(..) | Safepoint(..) | Alloc(..)
    | StructNew(..) | TupleNew(..) | ArrayNew(..) | FixedArrayNew(..)
    | StringNew(..) | TextConcat(..) | TextSlice(..) | BytesNew(..)
    | MapNew(..) | MapIter(..) | TableNew(..) | EnumNew(..) | ErrorNew(..)
    | ClosureNew(..) | RefReplace(..) | RefCellNew(..) => true
    _ => false
  }
}

/// 返回安全点指令对应的安全点种类；非安全点指令按显式检查处理。
pub fn Instr::safepoint_kind(self : Instr) -> SafepointKind {
  match self.kind {
    Safepoint(kind~, ..) => kind
    Call(..) | CallIndirect(..) | CallFallible(..) | CallExternal(..)
    | Syscall(..) | PlatformPrim(..) => Call
    RefReplace(..) => Check
    _ => Allocation
  }
}

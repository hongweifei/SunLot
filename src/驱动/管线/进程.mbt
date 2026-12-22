///|
/// 宿主进程启动：通过系统命令解释器执行已构建产物并返回退出码。

///|
/// 把文本编码为 UTF-8 并以零字节结尾的字节数组。
fn utf8_null_terminated(text : String) -> Bytes {
  let encoded = @utf8.encode(text)
  let out : Array[Byte] = []
  for byte in encoded.to_array() {
    out.push(byte)
  }
  out.push(b'\x00')
  Bytes::from_array(out)
}

///|
/// 把文本编码为 UTF-16LE 并以零字结尾的字节数组，供 Windows 宽字符系统调用使用。
fn utf16le_null_terminated(text : String) -> Bytes {
  let units = text.length()
  let out : Array[Byte] = []
  for index in 0..<units {
    let code = text.at(index).to_int()
    out.push((code & 0xFF).to_byte())
    out.push(((code >> 8) & 0xFF).to_byte())
  }
  out.push(b'\x00')
  out.push(b'\x00')
  Bytes::from_array(out)
}

///|
/// 判断字符是否需要 Windows 命令行引号保护。
fn windows_needs_quotes(text : String) -> Bool {
  for ch in text.to_array() {
    if ch == ' ' || ch == '\t' || ch == '"' || ch == '&' || ch == '|' ||
      ch == '<' || ch == '>' || ch == '^' || ch == '(' || ch == ')' {
      return true
    }
  }
  false
}

///|
/// 为 Windows 命令行参数添加引号并转义内部引号。
fn quote_windows_argument(text : String) -> String {
  if !windows_needs_quotes(text) {
    return text
  }
  let builder = StringBuilder()
  builder.write_char('"')
  for ch in text.to_array() {
    if ch == '"' {
      builder.write_string("\\\"")
    } else {
      builder.write_char(ch)
    }
  }
  builder.write_char('"')
  builder.to_string()
}

///|
/// 为 POSIX shell 参数添加单引号。
fn quote_posix_argument(text : String) -> String {
  let builder = StringBuilder()
  builder.write_char('\'')
  for ch in text.to_array() {
    if ch == '\'' {
      builder.write_string("'\\''")
    } else {
      builder.write_char(ch)
    }
  }
  builder.write_char('\'')
  builder.to_string()
}

///|
/// 按当前宿主平台构造命令行文本。
fn build_host_command(
  executable : String,
  args : Array[String],
) -> String {
  let builder = StringBuilder()
  let is_windows = match @env.get_env_var("OS") {
    Some(os) => os.contains("Windows")
    None => false
  }
  if is_windows {
    builder.write_string(quote_windows_argument(executable))
    for arg in args {
      builder.write_char(' ')
      builder.write_string(quote_windows_argument(arg))
    }
  } else {
    builder.write_string(quote_posix_argument(executable))
    for arg in args {
      builder.write_char(' ')
      builder.write_string(quote_posix_argument(arg))
    }
  }
  builder.to_string()
}

///|
/// Windows 宿主进程执行声明。
#cfg(platform="windows")
#borrow(command)
extern "C" fn host_system(command : Bytes) -> Int32 = "_wsystem"

///|
/// 非 Windows 宿主进程执行声明。
#cfg(not(platform="windows"))
#borrow(command)
extern "C" fn host_system(command : Bytes) -> Int32 = "system"

///|
/// 执行宿主系统命令并返回退出码：Windows 直接返回进程退出码，POSIX 解码进程终止状态。
pub fn run_host_command(command : String, is_windows : Bool) -> Int {
  let result = if is_windows {
    let bytes = utf16le_null_terminated(command)
    host_system(bytes)
  } else {
    let bytes = utf8_null_terminated(command)
    host_system(bytes)
  }
  if is_windows {
    result.to_int()
  } else if result < 0 {
    127
  } else {
    let wait = result.to_int()
    if (wait & 0x7F) != 0 {
      128 + (wait & 0x7F)
    } else {
      (wait >> 8) & 0xFF
    }
  }
}

///|
/// 执行目标产物并透传程序参数、标准流与退出码。
pub fn run_host_process(
  executable : String,
  args : Array[String],
) -> Int {
  let command = build_host_command(executable, args)
  let is_windows = match @env.get_env_var("OS") {
    Some(os) => os.contains("Windows")
    None => false
  }
  run_host_command(command, is_windows)
}

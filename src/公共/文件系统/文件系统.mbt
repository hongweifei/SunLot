///|
/// 公共文件系统入口：集中处理路径规范化、Windows 扩展长度前缀与错误类型，
/// 让清单、依赖缓存、注册表元数据和产物写出共享同一套路径语义。

///|
/// 文件系统错误；消息文本来自系统调用。
#derive(@debug.Debug)
pub(all) suberror IOError {
  IOError(String)
}

///|
/// 将路径转换为操作系统文件 API 可直接使用的形式。Windows 上超过 `MAX_PATH`
/// 的绝对盘符或 UNC 路径先规范化 `.`/`..` 再添加扩展长度前缀 `\\?\`，
/// 避免文件操作因长度限制失败；短路径与相对路径保持原样以保留系统原有解析语义。
#cfg(platform="windows")
pub fn filesystem_path(path : String) -> String {
  let normalized = normalize_slashes(path)
  if text_starts_with(normalized, "//?/") {
    return path
  }
  let chars = normalized.to_array()
  let is_drive = chars.length() >= 2 && chars[1] == ':'
  let is_unc = text_starts_with(normalized, "//") &&
    !text_starts_with(normalized, "///")
  if !is_drive && !is_unc {
    return path
  }
  let canonical = canonical_windows_absolute(normalized, is_drive, is_unc)
  // 常规长度路径保持原样，避免改变 Windows 对短路径的符号链接与相对段解析语义。
  if canonical.length() < 240 {
    return path
  }
  let canonical_chars = canonical.to_array()
  if is_unc {
    let rest = String::from_array(canonical_chars[2:canonical_chars.length()])
    return "\\\\?\\UNC\\" + rest.replace_all(old="/", new="\\")
  }
  "\\\\?\\" + canonical.replace_all(old="/", new="\\")
}

///|
/// 非 Windows 平台路径无需扩展长度前缀，直接按原路径交给文件系统接口。
#cfg(not(platform="windows"))
pub fn filesystem_path(path : String) -> String {
  path
}

///|
/// 规范化 Windows 绝对路径中的 `.` 与 `..` 段，返回使用正斜杠的规范路径。
#cfg(platform="windows")
fn canonical_windows_absolute(
  normalized : String,
  is_drive : Bool,
  is_unc : Bool,
) -> String {
  let chars = normalized.to_array()
  let drive = if is_drive {
    String::from_array(chars[0:2])
  } else {
    ""
  }
  let rest = String::from_array(chars[2:chars.length()])
  let protected_count = if is_unc { 2 } else { 0 }
  let stack : Array[String] = []
  let rest_chars = rest.to_array()
  let mut start = 0
  while start <= rest_chars.length() {
    let mut end = start
    while end < rest_chars.length() && rest_chars[end] != '/' {
      end = end + 1
    }
    let segment = String::from_array(rest_chars[start:end])
    if segment.length() > 0 && segment != "." {
      if segment == ".." {
        if stack.length() > protected_count {
          let _ = stack.pop()
        }
      } else {
        stack.push(segment)
      }
    }
    start = end + 1
  }
  let builder = StringBuilder()
  if is_unc {
    builder.write_string("//")
  } else {
    builder.write_string(drive)
    builder.write_string("/")
  }
  for index, segment in stack {
    if index > 0 {
      builder.write_string("/")
    }
    builder.write_string(segment)
  }
  builder.to_string()
}

///|
/// 将文本中的反斜杠规范化为斜杠，便于跨平台比较路径。
#cfg(platform="windows")
fn normalize_slashes(path : String) -> String {
  let builder = StringBuilder()
  for ch in path.to_array() {
    builder.write_char(if ch == '\\' { '/' } else { ch })
  }
  builder.to_string()
}

///|
/// 判断文本前缀。
#cfg(platform="windows")
fn text_starts_with(text : String, prefix : String) -> Bool {
  let chars = text.to_array()
  let prefix_chars = prefix.to_array()
  if prefix_chars.length() > chars.length() {
    return false
  }
  for index, ch in prefix_chars {
    if chars[index] != ch {
      return false
    }
  }
  true
}

///|
/// 判断路径是否存在。
pub fn path_exists(path : String) -> Bool {
  let holder : @ref.Ref[Bool] = @ref.Ref(false)
  @async.run_async_main(async fn() {
    holder.val = @afs.exists(filesystem_path(path))
  })
  holder.val
}

///|
/// 判断路径是否为目录。
pub fn is_dir(path : String) -> Bool raise IOError {
  let holder : @ref.Ref[Result[Bool, IOError]] = @ref.Ref(
    Err(IOError("未执行目录判断")),
  )
  @async.run_async_main(async fn() {
    try {
      holder.val = Ok(@afs.kind(filesystem_path(path)) is @afs.FileKind::Directory)
    } catch {
      error => holder.val = Err(IOError(error.to_string()))
    }
  })
  match holder.val {
    Ok(value) => value
    Err(err) => raise err
  }
}

///|
/// 判断路径是否为普通文件。
pub fn is_file(path : String) -> Bool raise IOError {
  let holder : @ref.Ref[Result[Bool, IOError]] = @ref.Ref(
    Err(IOError("未执行文件判断")),
  )
  @async.run_async_main(async fn() {
    try {
      holder.val = Ok(@afs.kind(filesystem_path(path)) is @afs.FileKind::Regular)
    } catch {
      error => holder.val = Err(IOError(error.to_string()))
    }
  })
  match holder.val {
    Ok(value) => value
    Err(err) => raise err
  }
}

///|
/// 读取目录项。
pub fn read_dir(path : String) -> ArrayView[String] raise IOError {
  let holder : @ref.Ref[Result[Array[String], IOError]] = @ref.Ref(
    Err(IOError("未执行读取目录")),
  )
  @async.run_async_main(async fn() {
    try {
      holder.val = Ok(@afs.readdir(filesystem_path(path)))
    } catch {
      error => holder.val = Err(IOError(error.to_string()))
    }
  })
  match holder.val {
    Ok(value) => value
    Err(err) => raise err
  }
}

///|
/// 创建目录。
pub fn create_dir(path : String) -> Unit raise IOError {
  let holder : @ref.Ref[Result[Unit, IOError]] = @ref.Ref(
    Err(IOError("未执行创建目录")),
  )
  @async.run_async_main(async fn() {
    try {
      @afs.mkdir(filesystem_path(path))
      holder.val = Ok(())
    } catch {
      error => holder.val = Err(IOError(error.to_string()))
    }
  })
  match holder.val {
    Ok(_) => ()
    Err(err) => raise err
  }
}

///|
/// 删除空目录。
pub fn remove_dir(path : String) -> Unit raise IOError {
  let holder : @ref.Ref[Result[Unit, IOError]] = @ref.Ref(
    Err(IOError("未执行删除目录")),
  )
  @async.run_async_main(async fn() {
    try {
      @afs.remove(filesystem_path(path))
      holder.val = Ok(())
    } catch {
      error => holder.val = Err(IOError(error.to_string()))
    }
  })
  match holder.val {
    Ok(_) => ()
    Err(err) => raise err
  }
}

///|
/// 删除文件。
pub fn remove_file(path : String) -> Unit raise IOError {
  let holder : @ref.Ref[Result[Unit, IOError]] = @ref.Ref(
    Err(IOError("未执行删除文件")),
  )
  @async.run_async_main(async fn() {
    try {
      @afs.remove(filesystem_path(path))
      holder.val = Ok(())
    } catch {
      error => holder.val = Err(IOError(error.to_string()))
    }
  })
  match holder.val {
    Ok(_) => ()
    Err(err) => raise err
  }
}

///|
/// 读取文件字节。
pub fn read_file_to_bytes(path : String) -> Bytes raise IOError {
  let holder : @ref.Ref[Result[Bytes, IOError]] = @ref.Ref(
    Err(IOError("未执行读取文件")),
  )
  @async.run_async_main(async fn() {
    try {
      holder.val = Ok(@afs.read_binary(filesystem_path(path)))
    } catch {
      error => holder.val = Err(IOError(error.to_string()))
    }
  })
  match holder.val {
    Ok(value) => value
    Err(err) => raise err
  }
}

///|
/// 读取文本文件。
pub fn read_file_to_string(path : String) -> String raise IOError {
  let holder : @ref.Ref[Result[String, IOError]] = @ref.Ref(
    Err(IOError("未执行读取文本")),
  )
  @async.run_async_main(async fn() {
    try {
      holder.val = Ok(@afs.read_text(filesystem_path(path)))
    } catch {
      error => holder.val = Err(IOError(error.to_string()))
    }
  })
  match holder.val {
    Ok(value) => value
    Err(err) => raise err
  }
}

///|
/// 写出字节文件。
pub fn write_bytes_to_file(path : String, content : Bytes) -> Unit raise IOError {
  let holder : @ref.Ref[Result[Unit, IOError]] = @ref.Ref(
    Err(IOError("未执行写出文件")),
  )
  @async.run_async_main(async fn() {
    try {
      @afs.write_binary(filesystem_path(path), content.exact_view())
      holder.val = Ok(())
    } catch {
      error => holder.val = Err(IOError(error.to_string()))
    }
  })
  match holder.val {
    Ok(_) => ()
    Err(err) => raise err
  }
}

///|
/// 写出文本文件。
pub fn write_string_to_file(path : String, content : String) -> Unit raise IOError {
  let holder : @ref.Ref[Result[Unit, IOError]] = @ref.Ref(
    Err(IOError("未执行写出文本")),
  )
  @async.run_async_main(async fn() {
    try {
      @afs.write_text(filesystem_path(path), content)
      holder.val = Ok(())
    } catch {
      error => holder.val = Err(IOError(error.to_string()))
    }
  })
  match holder.val {
    Ok(_) => ()
    Err(err) => raise err
  }
}

///|
/// 异步递归创建目录：与同步接口共用同一路径规范化。
pub async fn create_dir_recursive(path : String) -> Unit raise IOError {
  try {
    @afs.mkdir(filesystem_path(path), recursive=true, allow_existing=true)
  } catch {
    error => raise IOError(error.to_string())
  }
}

///|
/// 异步原子重命名文件或目录：与同步接口共用同一路径规范化。
pub async fn rename_path(
  source : String,
  target : String,
  replace : Bool,
) -> Unit raise IOError {
  try {
    @afs.rename(filesystem_path(source), filesystem_path(target), replace~)
  } catch {
    error => raise IOError(error.to_string())
  }
}

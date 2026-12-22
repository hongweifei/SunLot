///|
/// 将文本中的 Windows 路径分隔符统一为斜杠，便于前缀与段比较。
pub fn normalize_slashes(path : String) -> String {
  let chars = path.to_array()
  let out : Array[Char] = []
  for ch in chars {
    if ch == '\\' {
      out.push('/')
    } else {
      out.push(ch)
    }
  }
  String::from_array(out)
}

///|
/// 返回路径最后一个非空段。
pub fn path_last_segment(path : String) -> String {
  let normalized = normalize_slashes(path)
  let parts = text_split_char(normalized, '/')
  let mut index = parts.length() - 1
  while index >= 0 {
    if parts[index].length() > 0 {
      return parts[index]
    }
    index = index - 1
  }
  ""
}

///|
/// 返回路径的父目录；没有父目录时返回空文本。
pub fn path_parent(path : String) -> String {
  let normalized = normalize_slashes(path)
  let chars = normalized.to_array()
  let mut index = chars.length() - 1
  while index >= 0 && chars[index] == '/' {
    index = index - 1
  }
  while index >= 0 && chars[index] != '/' {
    index = index - 1
  }
  if index < 0 {
    return ""
  }
  while index > 0 && chars[index] == '/' {
    index = index - 1
  }
  if index < 0 {
    return ""
  }
  String::from_array(chars[0:index + 1])
}

///|
/// 拼接目录与文件名，并统一分隔符。
pub fn path_join(directory : String, name : String) -> String {
  if directory.length() == 0 {
    return name
  }
  if text_ends_with(directory, "/") || text_ends_with(directory, "\\") {
    return directory + name
  }
  directory + "/" + name
}

///|
/// 替换路径扩展名；没有扩展名时追加新扩展名。
pub fn replace_extension(path : String, extension : String) -> String {
  let chars = path.to_array()
  let mut last_sep = -1
  let mut last_dot = -1
  for index, ch in chars {
    if ch == '/' || ch == '\\' {
      last_sep = index
      last_dot = -1
    } else if ch == '.' && index > last_sep + 1 {
      last_dot = index
    }
  }
  if last_dot > last_sep {
    String::from_array(chars[0:last_dot]) + extension
  } else {
    path + extension
  }
}

///|
/// 计算路径相对于基准目录的相对路径（统一斜杠）；路径不在基准目录下时返回规范路径。
pub fn relative_path(base : String, path : String) -> String {
  let base_norm = normalize_slashes(base)
  let path_norm = normalize_slashes(path)
  if base_norm == path_norm {
    return ""
  }
  let prefix = if text_ends_with(base_norm, "/") {
    base_norm
  } else {
    base_norm + "/"
  }
  if text_starts_with(path_norm, prefix) {
    let chars = path_norm.to_array()
    String::from_array(chars[prefix.length():chars.length()])
  } else {
    path_norm
  }
}

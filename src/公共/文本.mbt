///|
/// 将 CRLF 与 CR 统一为 LF。
pub fn normalize_newlines(source : String) -> String {
  let chars = source.to_array()
  let builder = StringBuilder()
  let mut index = 0
  while index < chars.length() {
    let ch = chars[index]
    if ch == '\r' {
      builder.write_char('\n')
      if index + 1 < chars.length() && chars[index + 1] == '\n' {
        index = index + 1
      }
    } else {
      builder.write_char(ch)
    }
    index = index + 1
  }
  builder.to_string()
}

///|
/// 判断文本是否以指定前缀开头。
pub fn text_starts_with(text : String, prefix : String) -> Bool {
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
/// 判断文本是否以指定后缀结尾。
pub fn text_ends_with(text : String, suffix : String) -> Bool {
  let chars = text.to_array()
  let suffix_chars = suffix.to_array()
  if suffix_chars.length() > chars.length() {
    return false
  }
  let offset = chars.length() - suffix_chars.length()
  for index, ch in suffix_chars {
    if chars[offset + index] != ch {
      return false
    }
  }
  true
}

///|
/// 返回指定字符在文本中首次出现的下标；缺省时返回 -1。
pub fn text_index_of_char(text : String, needle : Char) -> Int {
  let chars = text.to_array()
  for index, ch in chars {
    if ch == needle {
      return index
    }
  }
  -1
}

///|
/// 按指定字符切分文本，保留空段。
pub fn text_split_char(text : String, separator : Char) -> Array[String] {
  let chars = text.to_array()
  let parts : Array[String] = []
  let mut start = 0
  for index, ch in chars {
    if ch == separator {
      parts.push(String::from_array(chars[start:index]))
      start = index + 1
    }
  }
  parts.push(String::from_array(chars[start:chars.length()]))
  parts
}

///|
/// 去掉文本首字符；空文本返回空文本。
pub fn text_drop_first(text : String) -> String {
  let chars = text.to_array()
  if chars.length() <= 1 {
    ""
  } else {
    String::from_array(chars[1:chars.length()])
  }
}

///|
/// 将文本重复指定次数。
pub fn text_repeat(text : String, count : Int) -> String {
  let builder = StringBuilder()
  for _ in 0..<count {
    builder.write_string(text)
  }
  builder.to_string()
}

///|
/// 转义为 JSON 字符串内容；两侧双引号由调用方添加。
pub fn json_escape_text(text : String) -> String {
  let builder = StringBuilder()
  for ch in text.to_array() {
    if ch == '"' {
      builder.write_string("\\\"")
    } else if ch == '\\' {
      builder.write_string("\\\\")
    } else if ch == '\n' {
      builder.write_string("\\n")
    } else if ch == '\r' {
      builder.write_string("\\r")
    } else if ch == '\t' {
      builder.write_string("\\t")
    } else {
      builder.write_char(ch)
    }
  }
  builder.to_string()
}

///|
/// 将文本转义后加上 JSON 双引号。
pub fn json_quote(text : String) -> String {
  "\"" + json_escape_text(text) + "\""
}

///|
/// 比较两个文件路径与位置所需的稳定字典序；返回负数、零或正数。
pub fn lexical_compare_text(left : String, right : String) -> Int {
  left.lexical_compare(right).to_int()
}

///|
pub fn Scanner::register_name(self : Scanner, name : String) -> Unit {
  if name.length() == 0 {
    return
  }
  let mut exists = false
  for existing in self.registered {
    if existing == name {
      exists = true
    }
  }
  if !exists {
    // 使用原地追加，使最长名称匹配覆盖新登记名称。
    self.registered.push(name)
  }
}

///|
pub fn Scanner::register_function_name(self : Scanner, name : String) -> Unit {
  if name.length() == 0 {
    return
  }
  self.register_name(name)
  let mut exists = false
  for existing in self.function_names {
    if existing == name {
      exists = true
    }
  }
  if !exists {
    self.function_names.push(name)
  }
}

///|
pub fn Scanner::set_direction_stop(self : Scanner, enabled : Bool) -> Unit {
  self.stop_direction = enabled
}

///|
pub fn Scanner::set_function_name_stop(self : Scanner, enabled : Bool) -> Unit {
  self.stop_at_function_name = enabled
}

///|
pub fn Scanner::position(self : Scanner) -> @pub.SourcePos {
  { line: self.line, column: self.column }
}

///|
pub fn Scanner::mark(self : Scanner) -> ScannerState {
  { index: self.index, line: self.line, column: self.column }
}

///|
pub fn Scanner::restore(self : Scanner, state : ScannerState) -> Unit {
  self.index = state.index
  self.line = state.line
  self.column = state.column
}

///|
pub fn Scanner::at_end(self : Scanner) -> Bool {
  self.index >= self.chars.length()
}

///|
pub fn Scanner::peek_raw(self : Scanner) -> Char? {
  if self.index >= self.chars.length() {
    None
  } else {
    Some(self.chars[self.index])
  }
}

///|
pub fn Scanner::offset(self : Scanner) -> Int {
  self.index
}

///|
pub fn Scanner::char_count(self : Scanner) -> Int {
  self.chars.length()
}

///|
pub fn Scanner::char_at(self : Scanner, pos : Int) -> Char? {
  if pos < 0 || pos >= self.chars.length() {
    None
  } else {
    Some(self.chars[pos])
  }
}

///|
pub fn Scanner::substring(self : Scanner, start : Int, end : Int) -> String {
  String::from_array(self.chars[start:end])
}

///|
pub fn Scanner::advance_raw(self : Scanner) -> Char? {
  if self.index >= self.chars.length() {
    return None
  }
  let ch = self.chars[self.index]
  if ch == '\r' {
    self.index = self.index + 1
    if self.index < self.chars.length() && self.chars[self.index] == '\n' {
      self.index = self.index + 1
    }
    self.line = self.line + 1
    self.column = 1
    Some('\n')
  } else if ch == '\n' {
    self.index = self.index + 1
    self.line = self.line + 1
    self.column = 1
    Some('\n')
  } else {
    self.index = self.index + 1
    self.column = self.column + 1
    Some(ch)
  }
}

///|
pub fn Scanner::advance_count(self : Scanner, count : Int) -> Unit {
  let mut offset = 0
  while offset < count {
    ignore(self.advance_raw())
    offset = offset + 1
  }
}

///|
pub fn Scanner::starts_text_raw(self : Scanner, text : String) -> Bool {
  let target = text.to_array()
  if self.index + target.length() > self.chars.length() {
    return false
  }
  let mut offset = 0
  while offset < target.length() {
    if self.chars[self.index + offset] != target[offset] {
      return false
    }
    offset = offset + 1
  }
  true
}

///|
pub fn Scanner::starts_text_at(self : Scanner, at : Int, text : String) -> Bool {
  let target = text.to_array()
  if at + target.length() > self.chars.length() {
    return false
  }
  let mut offset = 0
  while offset < target.length() {
    if self.chars[at + offset] != target[offset] {
      return false
    }
    offset = offset + 1
  }
  true
}

///|
/// 跳过空白、换行与不属于类型标注的圆括号附注。
pub fn Scanner::skip_space(self : Scanner) -> Unit {
  while self.index < self.chars.length() &&
    is_inline_space(self.chars[self.index]) {
    ignore(self.advance_raw())
  }
}

///|
/// 跳过空白、换行与圆括号附注（附注可嵌套，不跨行）。
pub fn Scanner::skip_trivia(self : Scanner) -> Unit {
  let mut running = true
  while running {
    self.skip_space()
    if self.index < self.chars.length() && self.chars[self.index] == '#' {
      while self.index < self.chars.length() &&
        self.chars[self.index] != '\n' && self.chars[self.index] != '\r' {
        ignore(self.advance_raw())
      }
      continue
    }
    if self.index + 1 < self.chars.length() && self.chars[self.index] == '/' &&
      self.chars[self.index + 1] == '/' {
      while self.index < self.chars.length() &&
        self.chars[self.index] != '\n' && self.chars[self.index] != '\r' {
        ignore(self.advance_raw())
      }
      continue
    }
    if self.index < self.chars.length() && self.chars[self.index] == '（' {
      // 圆括号附注，跳过并保持嵌套平衡。
      let mut depth = 0
      let mut scanning = true
      while scanning && self.index < self.chars.length() {
        let ch = self.chars[self.index]
        if ch == '（' {
          depth = depth + 1
        } else if ch == '）' {
          depth = depth - 1
        } else if ch == '\n' || ch == '\r' {
          running = false
          scanning = false
          continue
        }
        ignore(self.advance_raw())
        if depth == 0 {
          scanning = false
        }
      }
    } else {
      running = false
    }
  }
}

///|
pub fn Scanner::at_end_trivia(self : Scanner) -> Bool {
  self.skip_trivia()
  self.index >= self.chars.length()
}

///|
pub fn Scanner::at_text(self : Scanner, text : String) -> Bool {
  self.skip_trivia()
  self.starts_text_raw(text)
}

///|
pub fn Scanner::at_text_no_trivia(self : Scanner, text : String) -> Bool {
  self.starts_text_raw(text)
}

///|
pub fn Scanner::at_char(self : Scanner, ch : Char) -> Bool {
  self.skip_trivia()
  self.index < self.chars.length() && self.chars[self.index] == ch
}

///|
pub fn Scanner::at_char_raw(self : Scanner, ch : Char) -> Bool {
  self.index < self.chars.length() && self.chars[self.index] == ch
}

///|
pub fn Scanner::consume_text(self : Scanner, text : String) -> Bool {
  self.skip_trivia()
  if self.starts_text_raw(text) {
    self.advance_count(text.to_array().length())
    true
  } else {
    false
  }
}

///|
pub fn Scanner::consume_char_if(self : Scanner, ch : Char) -> Bool {
  self.skip_trivia()
  if self.index < self.chars.length() && self.chars[self.index] == ch {
    ignore(self.advance_raw())
    true
  } else {
    false
  }
}

///|
pub fn Scanner::consume_char_raw(self : Scanner, ch : Char) -> Bool {
  if self.index < self.chars.length() && self.chars[self.index] == ch {
    ignore(self.advance_raw())
    true
  } else {
    false
  }
}

///|
pub fn Scanner::expect_text(
  self : Scanner,
  text : String,
  code : String,
  message : String,
) -> Unit raise @pub.CompileError {
  self.skip_trivia()
  if !self.consume_text(text) {
    @pub.raise_error_in_source(
      self.file,
      self.source,
      self.position(),
      code,
      message,
    )
  }
}

///|
/// 取指定行（从 1 起）的行首空格缩进数。
pub fn Scanner::line_indent(self : Scanner, line_no : Int) -> Int {
  let chars = self.chars
  let mut line = 1
  let mut index = 0
  while index < chars.length() && line < line_no {
    if chars[index] == '\n' {
      line = line + 1
      index = index + 1
      continue
    }
    if chars[index] == '\r' {
      if index + 1 < chars.length() && chars[index + 1] == '\n' {
        index = index + 1
      }
      line = line + 1
    }
    index = index + 1
  }
  let mut indent = 0
  let mut cursor = index
  while cursor < chars.length() && chars[cursor] == ' ' {
    indent = indent + 1
    cursor = cursor + 1
  }
  indent
}

///|
/// 从当前索引向前跳过空白与空行，返回下一个非空行的缩进数；若未遇到换行则返回 None。
/// 不消费扫描器位置。
pub fn Scanner::next_line_indent(self : Scanner) -> (Bool, Int) {
  let chars = self.chars
  let mut cursor = self.index
  while cursor < chars.length() && (chars[cursor] == ' ' || chars[cursor] == '\t') {
    cursor = cursor + 1
  }
  if cursor >= chars.length() || (chars[cursor] != '\n' && chars[cursor] != '\r') {
    return (false, 0)
  }
  let mut saw_line = false
  while cursor < chars.length() {
    if chars[cursor] == '\n' {
      cursor = cursor + 1
    } else if chars[cursor] == '\r' {
      cursor = cursor + 1
      if cursor < chars.length() && chars[cursor] == '\n' {
        cursor = cursor + 1
      }
    } else {
      break
    }
    let mut indent = 0
    while cursor < chars.length() && chars[cursor] == ' ' {
      indent = indent + 1
      cursor = cursor + 1
    }
    if cursor < chars.length() && chars[cursor] != '\n' && chars[cursor] != '\r' {
      saw_line = true
      return (true, indent)
    }
  }
  let _ = saw_line
  (false, 0)
}

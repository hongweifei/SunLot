///|
pub fn is_han(ch : Char) -> Bool {
  let code = ch.to_int()
  (code >= 0x4E00 && code <= 0x9FFF) || (code >= 0x3400 && code <= 0x4DBF)
}

///|
pub fn is_ascii_digit(ch : Char) -> Bool {
  let code = ch.to_int()
  code >= 0x30 && code <= 0x39
}

///|
pub fn is_ascii_letter(ch : Char) -> Bool {
  let code = ch.to_int()
  (code >= 0x41 && code <= 0x5A) || (code >= 0x61 && code <= 0x7A)
}

///|
pub fn is_ascii_ident_continue(ch : Char) -> Bool {
  is_ascii_letter(ch) || is_ascii_digit(ch) || ch == '_'
}

///|
pub fn is_inline_space(ch : Char) -> Bool {
  ch == ' ' || ch == '\t' || ch == '\r' || ch == '\n' || ch == '　'
}

///|
pub fn is_chinese_numeral_char(ch : Char) -> Bool {
  ch == '零' || ch == '〇' || ch == '一' || ch == '二' || ch == '两' ||
  ch == '三' || ch == '四' || ch == '五' || ch == '六' || ch == '七' ||
  ch == '八' || ch == '九' || ch == '十' || ch == '百' || ch == '千' ||
  ch == '万' || ch == '亿' || ch == '点'
}

///|
fn push_declared_name(names : Array[String], name : String) -> Unit {
  if name.length() == 0 || name == "无名" || name == "的" || name == "特质" {
    return
  }
  for existing in names {
    if existing == name {
      return
    }
  }
  names.push(name)
}

///|
/// 从源文本预登记声明位置上的名称：函数名（`名函数`、`名由外部提供`）与
/// 变量名（`名（类型）为…`，含 `固定名（类型）为…`）。跨同包全部文件汇总后
/// 作为最长名称匹配的种子，使调用位置优先整体消费已登记名称；本函数只收集
/// 名称，不参与任何切分判定。
pub fn collect_declared_names(source : String) -> Array[String] {
  let names = collect_registered_function_names(source)
  let chars = source.to_array()
  let marker = "）为".to_array()
  let fixed = "固定".to_array()
  let mut index = 0
  while index + marker.length() <= chars.length() {
    let mut matched = true
    let mut offset = 0
    while offset < marker.length() {
      if chars[index + offset] != marker[offset] {
        matched = false
      }
      offset = offset + 1
    }
    if matched {
      let mut open = index
      while open > 0 && chars[open] != '（' {
        open = open - 1
      }
      if chars[open] == '（' {
        let mut start = open
        while start > 0 &&
          (is_han(chars[start - 1]) || is_ascii_digit(chars[start - 1]) ||
          chars[start - 1] == '_') {
          start = start - 1
        }
        if start < open {
          let run = chars[start:open]
          push_declared_name(names, String::from_array(run))
          // 「固定名（类型）为」里 `固定` 是关键字，名称从其后开始。
          if run.length() > fixed.length() {
            let mut is_fixed = true
            let mut offset2 = 0
            while offset2 < fixed.length() {
              if run[offset2] != fixed[offset2] {
                is_fixed = false
              }
              offset2 = offset2 + 1
            }
            if is_fixed {
              push_declared_name(names, String::from_array(run[fixed.length():]))
            }
          }
        }
      }
    }
    index = index + 1
  }
  names
}

///|
/// 从源文本预登记函数名，使名称中包含关键字用字的函数名按最长已登记名称切分。
pub fn collect_registered_function_names(source : String) -> Array[String] {
  let chars = source.to_array()
  let names : Array[String] = []
  let keyword = "函数".to_array()
  let external = "由外部提供".to_array()
  let mut index = 0
  while index < chars.length() {
    let mut matched_len = 0
    if index + keyword.length() <= chars.length() {
      let mut offset = 0
      let mut matched = true
      while offset < keyword.length() {
        if chars[index + offset] != keyword[offset] {
          matched = false
        }
        offset = offset + 1
      }
      if matched {
        matched_len = keyword.length()
      }
    }
    if matched_len == 0 && index + external.length() <= chars.length() {
      let mut offset = 0
      let mut matched = true
      while offset < external.length() {
        if chars[index + offset] != external[offset] {
          matched = false
        }
        offset = offset + 1
      }
      if matched {
        matched_len = external.length()
      }
    }
    if matched_len > 0 {
      let mut start = index
      while start > 0 &&
        (is_han(chars[start - 1]) || is_ascii_digit(chars[start - 1]) ||
        chars[start - 1] == '_') {
        start = start - 1
      }
      if start < index {
        let name = String::from_array(chars[start:index])
        if name != "无名" && name != "的" && name != "特质" {
          let mut exists = false
          for existing in names {
            if existing == name {
              exists = true
            }
          }
          if !exists {
            names.push(name)
          }
        }
      }
    }
    index = index + 1
  }
  names
}

///|
/// 默认名称终止词表：结构关键字、中文运算符与助词。按最长匹配检查。
pub fn default_name_stops() -> Array[String] {
  [
    "由外部提供", "具有类型参数", "可能失败", "的函数值", "分类如下", "尝试执行",
    "如果出错", "将错误记作", "模块初始化", "离开时", "由外部提供",
    "没有字段", "分为", "特质", "基于", "由", "项",
    "大于等于", "小于等于", "不小于", "不低于", "不大于", "不高于", "不等于",
    "按位取反", "按位与", "按位或", "按位异或", "位与", "位或", "位异或",
    "不成立", "每一个", "每个", "中的", "的时候", "由外部提供", "外部名",
    "变为", "固定", "增加", "加上", "追加", "末尾", "记作", "如果", "否则", "当", "重复",
    "执行", "循环", "对于", "从", "到", "每次", "每轮", "跳出", "继续",
    "函数", "接受", "返回", "如下", "外部名", "属于", "要求", "调用", "输出",
    "本模块", "公开", "引入", "报出", "报错", "抛出", "取反", "相反数", "除以",
    "乘以", "减去", "余数", "次方", "左移", "右移", "大于", "小于", "等于",
    "可以", "并且", "而且", "或者", "要么", "不但", "不", "且", "或", "是", "不是",
    "和", "的", "于", "时", "为", "则", "将", "按", "求", "以", "用", "取",
    "加", "减", "乘", "除", "负",
  ]
}

///|
/// 判断从当前位置是否命中终止词。
fn Scanner::hits_stop(self : Scanner, stops : Array[String], extra : Array[String]) -> Bool {
  for word in extra {
    if self.starts_text_raw(word) {
      return true
    }
  }
  for word in stops {
    if self.starts_text_raw(word) {
      return true
    }
  }
  false
}

///|
/// 扫描中文名称：由连续汉字、阿拉伯数字与下划线组成，首字符为汉字，
/// 优先匹配最长已登记名称，其次在终止词、标点、空白处结束。
pub fn Scanner::parse_identifier(
  self : Scanner,
  extra_stops : Array[String],
) -> String {
  self.skip_space()
  let start = self.index
  let stops = default_name_stops()
  // 最长已登记名称优先；紧随其后的字符仍构成标识符且该位置位于终止词边界之外时，
  // 把整个连续汉字串当作新的名称，避免把「数列」误切成已登记的「数」与「列」。
  let mut best_len = 0
  for name in self.registered {
    if name.length() > 0 && self.starts_text_raw(name) {
      if name.to_array().length() > best_len {
        best_len = name.to_array().length()
      }
    }
  }
  if best_len > 0 {
    let mark = self.mark()
    self.advance_count(best_len)
    let at_end = self.index >= self.chars.length()
    let next_continue = if at_end {
      false
    } else {
      let ch = self.chars[self.index]
      is_han(ch) || is_ascii_digit(ch) || ch == '_' || is_ascii_letter(ch)
    }
    let next_is_stop = self.hits_stop(stops, extra_stops)
    let mut next_is_function = false
    for other in self.function_names {
      if other.length() > 0 && self.starts_text_raw(other) {
        next_is_function = true
      }
    }
    self.restore(mark)
    if at_end || !next_continue || next_is_stop || next_is_function {
      self.advance_count(best_len)
      return String::from_array(self.chars[start:self.index])
    }
  }
  let mut running = true
  while running && self.index < self.chars.length() {
    let ch = self.chars[self.index]
    if self.index == start {
      if !is_han(ch) {
        running = false
      }
    } else if !(is_han(ch) || is_ascii_digit(ch) || ch == '_') {
      running = false
    }
    if running && self.index > start && !self.stop_at_function_name {
      // 已登记的最长名称优先整体消费：关键字子串（取/字/长/表/求/当 等）只在没有
      // 更长已登记名称匹配时才作为终止词。工具句实参扫描（stop_at_function_name）
      // 保留原有「函数名即边界」行为，避免把实参与被调函数名粘在一起。
      let mut absorb = 0
      for name in self.registered {
        if name.length() > 0 {
          let length = name.to_array().length()
          if length > absorb && self.starts_text_at(self.index, name) {
            absorb = length
          }
        }
      }
      if absorb > 0 {
        ignore(self.advance_count(absorb))
        continue
      }
    }
    if running && self.index > start {
      if self.stop_at_function_name {
        for name in self.function_names {
          if name.length() > 0 && self.starts_text_raw(name) {
            running = false
          }
        }
      }
      if running && self.hits_stop(stops, extra_stops) {
        running = false
      }
      if running && self.stop_direction && (ch == '小' || ch == '大') {
        let next_index = self.index + 1
        let mut boundary = true
        if next_index < self.chars.length() {
          let next_ch = self.chars[next_index]
          if is_han(next_ch) || is_ascii_digit(next_ch) || next_ch == '_' ||
            is_ascii_letter(next_ch) {
            boundary = false
            for stop in stops {
              if self.starts_text_at(next_index, stop) {
                boundary = true
              }
            }
            for stop in extra_stops {
              if self.starts_text_at(next_index, stop) {
                boundary = true
              }
            }
          }
        }
        if boundary {
          running = false
        }
      }
    }
    if running {
      ignore(self.advance_raw())
    }
  }
  String::from_array(self.chars[start:self.index])
}

///|
/// 返回当前位置起始的最长已登记名称，保持扫描位置不变。
pub fn Scanner::registered_prefix(self : Scanner) -> String? {
  let mut best = ""
  let mut best_len = 0
  for name in self.registered {
    if name.length() > 0 && self.starts_text_raw(name) {
      let length = name.to_array().length()
      if length > best_len {
        best = name
        best_len = length
      }
    }
  }
  if best_len > 0 {
    Some(best)
  } else {
    None
  }
}

///|
/// 按声明上下文扫描完整中文名称：忽略关键字终止词，只在实际分隔词与标点处停止。
/// 读取参数名、字段名、枚举案例名等由标点或结构直接定界的名称。
pub fn Scanner::parse_long_name(
  self : Scanner,
  extra_stops : Array[String],
) -> String {
  self.skip_space()
  let start = self.index
  let mut running = true
  while running && self.index < self.chars.length() {
    let ch = self.chars[self.index]
    if self.index == start {
      if !(is_han(ch) || ch == '_' || is_ascii_letter(ch)) {
        running = false
      }
    } else if !(is_han(ch) || is_ascii_digit(ch) || ch == '_' || is_ascii_letter(ch)) {
      running = false
    }
    if running && self.index > start {
      if ch == '的' || self.hits_stop(extra_stops, []) {
        running = false
      }
    }
    if running {
      ignore(self.advance_raw())
    }
  }
  String::from_array(self.chars[start:self.index])
}

///|
pub fn Scanner::parse_ascii_identifier(self : Scanner) -> String {
  self.skip_space()
  let start = self.index
  let mut running = true
  while running && self.index < self.chars.length() {
    let ch = self.chars[self.index]
    if self.index == start {
      if !(is_ascii_letter(ch) || ch == '_') {
        running = false
      }
    } else if !is_ascii_ident_continue(ch) {
      running = false
    }
    if running {
      ignore(self.advance_raw())
    }
  }
  String::from_array(self.chars[start:self.index])
}

///|
/// 扫描模块限定名与成员名的中文名称或 ASCII 名称。
pub fn Scanner::parse_any_name(
  self : Scanner,
  extra_stops : Array[String],
) -> String {
  self.skip_space()
  if self.index < self.chars.length() {
    let ch = self.chars[self.index]
    if is_ascii_letter(ch) || ch == '_' {
      return self.parse_ascii_identifier()
    }
  }
  self.parse_identifier(extra_stops)
}

///|
fn signature_name_char(ch : Char) -> Bool {
  is_han(ch) || is_ascii_digit(ch) || ch == '_' || is_ascii_letter(ch)
}

///|
fn signature_word_at(chars : Array[Char], index : Int, word : String) -> Bool {
  let word_chars = word.to_array()
  if index + word_chars.length() > chars.length() {
    return false
  }
  let mut offset = 0
  while offset < word_chars.length() {
    if chars[index + offset] != word_chars[offset] {
      return false
    }
    offset = offset + 1
  }
  true
}

///|
fn signature_skip_space(chars : Array[Char], start : Int) -> Int {
  let mut index = start
  while index < chars.length() &&
    (chars[index] == ' ' || chars[index] == '\t' || chars[index] == '\r' ||
    chars[index] == '\n' || chars[index] == '　') {
    index = index + 1
  }
  index
}

///|
fn signature_skip_quote(chars : Array[Char], start : Int) -> Int {
  let quote = chars[start]
  let closing = if quote == '“' {
    '”'
  } else {
    '’'
  }
  let mut index = start + 1
  while index < chars.length() {
    if chars[index] == '\\' {
      index = index + 2
      continue
    }
    if chars[index] == closing {
      return index + 1
    }
    index = index + 1
  }
  index
}

///|
fn signature_skip_line(chars : Array[Char], start : Int) -> Int {
  let mut index = start
  while index < chars.length() && chars[index] != '\n' && chars[index] != '\r' {
    index = index + 1
  }
  index
}

///|
fn signature_starts_terminator(chars : Array[Char], index : Int) -> Bool {
  signature_word_at(chars, index, "如下") ||
  signature_word_at(chars, index, "返回") ||
  signature_word_at(chars, index, "可能失败")
}

///|
fn signature_count_params(chars : Array[Char], start : Int) -> Int {
  let mut cursor = signature_skip_space(chars, start)
  if cursor >= chars.length() {
    return 0
  }
  if chars[cursor] == '，' || chars[cursor] == '：' || chars[cursor] == '。' ||
    signature_starts_terminator(chars, cursor) {
    return 0
  }
  let mut count = 1
  let mut depth = 0
  while cursor < chars.length() {
    let ch = chars[cursor]
    if ch == '“' || ch == '‘' {
      cursor = signature_skip_quote(chars, cursor)
      continue
    }
    if ch == '#' || (ch == '/' && cursor + 1 < chars.length() &&
      chars[cursor + 1] == '/') {
      cursor = signature_skip_line(chars, cursor)
      continue
    }
    if ch == '（' || ch == '［' {
      depth = depth + 1
      cursor = cursor + 1
      continue
    }
    if ch == '）' || ch == '］' {
      if depth > 0 {
        depth = depth - 1
      }
      cursor = cursor + 1
      continue
    }
    if depth == 0 {
      if ch == '，' || ch == '：' || ch == '。' ||
        signature_starts_terminator(chars, cursor) {
        return count
      }
      if ch == '、' || ch == '和' {
        count = count + 1
      }
    }
    cursor = cursor + 1
  }
  count
}

///|
fn signature_arity_after(chars : Array[Char], start : Int) -> Int {
  let mut cursor = signature_skip_space(chars, start)
  while cursor < chars.length() {
    if signature_word_at(chars, cursor, "接受") {
      return signature_count_params(chars, cursor + 2)
    }
    if signature_word_at(chars, cursor, "如下") ||
      signature_word_at(chars, cursor, "返回") ||
      signature_word_at(chars, cursor, "可能失败") ||
      chars[cursor] == '：' || chars[cursor] == '。' {
      return 0
    }
    if chars[cursor] == '“' || chars[cursor] == '‘' {
      cursor = signature_skip_quote(chars, cursor)
      continue
    }
    cursor = cursor + 1
  }
  0
}

///|
fn signature_record(
  result : Array[(String, Int)],
  name : String,
  arity : Int,
) -> Unit {
  for index, entry in result {
    let (existing, _) = entry
    if existing == name {
      result[index] = (name, arity)
      return
    }
  }
  result.push((name, arity))
}

///|
/// 从源文本预登记函数名与声明参数个数。预扫描识别函数声明头部，
/// 跳过字符串、注释和类型括号，供输出顿号与省略「求」的工具句消歧。
pub fn collect_function_arities(source : String) -> Array[(String, Int)] {
  let chars = source.to_array()
  let result : Array[(String, Int)] = []
  let mut index = 0
  while index < chars.length() {
    let ch = chars[index]
    if ch == '“' || ch == '‘' {
      index = signature_skip_quote(chars, index)
      continue
    }
    if ch == '#' || (ch == '/' && index + 1 < chars.length() &&
      chars[index + 1] == '/') {
      index = signature_skip_line(chars, index)
      continue
    }
    let keyword = if signature_word_at(chars, index, "函数") {
      "函数"
    } else if signature_word_at(chars, index, "由外部提供") {
      "由外部提供"
    } else {
      ""
    }
    if keyword.length() > 0 {
      let keyword_length = keyword.to_array().length()
      let mut start = index
      while start > 0 && signature_name_char(chars[start - 1]) {
        start = start - 1
      }
      if start < index {
        let name = String::from_array(chars[start:index])
        if name != "无名" && name != "的" && name != "特质" {
          let arity = signature_arity_after(chars, index + keyword_length)
          signature_record(result, name, arity)
        }
      }
      index = index + keyword_length
      continue
    }
    index = index + 1
  }
  result
}

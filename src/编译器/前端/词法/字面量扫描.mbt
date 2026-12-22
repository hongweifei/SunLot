///|
fn chinese_digit_value(ch : Char) -> Int {
  match ch {
    '零' | '〇' => 0
    '一' => 1
    '二' | '两' => 2
    '三' => 3
    '四' => 4
    '五' => 5
    '六' => 6
    '七' => 7
    '八' => 8
    '九' => 9
    _ => -1
  }
}

///|
fn chinese_unit_value(ch : Char) -> Int64 {
  match ch {
    '十' => 10L
    '百' => 100L
    '千' => 1000L
    '万' => 10000L
    '亿' => 100000000L
    _ => 0L
  }
}

///|
/// 解析中文数字为整数（不含小数部分）。非法书写返回 None。
pub fn parse_chinese_integer(text : String) -> Int64? {
  let chars = text.to_array()
  if chars.length() == 0 {
    return None
  }
  let mut has_unit = false
  for ch in chars {
    if chinese_unit_value(ch) != 0L {
      has_unit = true
    }
  }
  if !has_unit {
    let mut value : Int64 = 0
    for ch in chars {
      let digit = chinese_digit_value(ch)
      if digit < 0 {
        return None
      }
      value = value * 10L + digit.to_int64()
    }
    return Some(value)
  }
  let mut total : Int64 = 0
  let mut section : Int64 = 0
  let mut number : Int64 = 0
  let mut has_number = false
  let mut last_unit : Int64 = 1000000000L
  for ch in chars {
    let digit = chinese_digit_value(ch)
    if digit >= 0 {
      if digit == 0 {
        if has_number {
          return None
        }
        // 零只补足数位，当前段的数值保持不变；单独一个零在无单位分支解析。
        if section == 0L && total == 0L && chars.length() == 1 {
          return Some(0L)
        }
        continue
      }
      if has_number {
        return None
      }
      number = digit.to_int64()
      has_number = true
    } else {
      let unit = chinese_unit_value(ch)
      if unit == 0L {
        return None
      }
      if unit == 100000000L {
        let base = total + section + number
        if base == 0L {
          return None
        }
        total = base * 100000000L
        section = 0
        number = 0
        has_number = false
        last_unit = unit
      } else if unit == 10000L {
        let base = section + number
        if base == 0L {
          return None
        }
        total = total + base * 10000L
        section = 0
        number = 0
        has_number = false
        last_unit = unit
      } else {
        if unit >= last_unit {
          return None
        }
        if !has_number {
          if unit == 10L && section == 0L && total == 0L {
            number = 1
          } else {
            return None
          }
        }
        section = section + number * unit
        number = 0
        has_number = false
        last_unit = unit
      }
    }
  }
  Some(total + section + number)
}

///|
/// 解析中文数字文本（可含 `点` 小数部分）为浮点数或整数。
pub fn parse_chinese_number_literal(
  file : String,
  source : String,
  pos : @pub.SourcePos,
  text : String,
) -> NumberLiteral raise @pub.CompileError {
  let chars = text.to_array()
  let mut dot_index = -1
  let mut index = 0
  while index < chars.length() {
    if chars[index] == '点' {
      if dot_index >= 0 {
        @pub.raise_error_in_source(
          file,
          source,
          pos,
          @pub.SL_INVALID_NUMBER,
          "中文数字只能包含一个小数点「点」。",
        )
      }
      dot_index = index
    }
    index = index + 1
  }
  if dot_index < 0 {
    match parse_chinese_integer(text) {
      Some(value) => {
        if value >= -2147483648L && value <= 2147483647L {
          NumberLiteral::Int(value.to_int())
        } else if value >= -9223372036854775808L && value <= 9223372036854775807L {
          NumberLiteral::Int64(value)
        } else {
          NumberLiteral::UInt64(value.to_uint64())
        }
      }
      None =>
        @pub.raise_error_in_source(
          file,
          source,
          pos,
          @pub.SL_INVALID_NUMBER,
          "中文数字书写不规范：「\{text}」。",
        )
    }
  } else {
    let int_part = String::from_array(chars[0:dot_index])
    let frac_part = String::from_array(chars[dot_index + 1:chars.length()])
    if frac_part.to_array().length() == 0 {
      @pub.raise_error_in_source(
        file,
        source,
        pos,
        @pub.SL_INVALID_NUMBER,
        "中文小数缺少小数部分。",
      )
    }
    let int_value = match parse_chinese_integer(int_part) {
      Some(value) => value
      None =>
        @pub.raise_error_in_source(
          file,
          source,
          pos,
          @pub.SL_INVALID_NUMBER,
          "中文小数整数部分书写不规范：「\{text}」。",
        )
    }
    let mut result = int_value.to_double()
    let mut scale = 0.1
    for ch in frac_part.to_array() {
      let digit = chinese_digit_value(ch)
      if digit < 0 {
        @pub.raise_error_in_source(
          file,
          source,
          pos,
          @pub.SL_INVALID_NUMBER,
          "中文小数小数部分书写不规范：「\{text}」。",
        )
      }
      result = result + digit.to_double() * scale
      scale = scale / 10.0
    }
    NumberLiteral::Float(result)
  }
}

///|
/// 尝试扫描数字字面量（阿拉伯数字、0x 十六进制、中文数字、小数）。
/// 扫描位置匹配数字起始字符时继续解析，否则返回 None。
pub fn Scanner::try_parse_number(self : Scanner) -> NumberLiteral? raise @pub.CompileError {
  self.skip_trivia()
  if self.index >= self.chars.length() {
    return None
  }
  let start_pos = self.position()
  let start = self.index
  let first = self.chars[self.index]
  if is_ascii_digit(first) {
    // 0x 十六进制
    if first == '0' && self.index + 1 < self.chars.length() &&
      (self.chars[self.index + 1] == 'x' || self.chars[self.index + 1] == 'X') {
      ignore(self.advance_raw())
      ignore(self.advance_raw())
      let digits_start = self.index
      let mut value : UInt64 = 0UL
      let mut digits = 0
      while self.index < self.chars.length() {
        let ch = self.chars[self.index]
        let code = ch.to_int()
        let digit = if code >= 0x30 && code <= 0x39 {
          code - 0x30
        } else if code >= 0x41 && code <= 0x46 {
          code - 0x41 + 10
        } else if code >= 0x61 && code <= 0x66 {
          code - 0x61 + 10
        } else {
          -1
        }
        if digit < 0 {
          break
        }
        if value > 1844674407370955161UL {
          @pub.raise_error_in_source(
            self.file,
            self.source,
            start_pos,
            @pub.SL_INVALID_NUMBER,
            "十六进制字面量超出六十四位范围。",
          )
        }
        value = value * 16UL + digit.to_uint64()
        digits = digits + 1
        ignore(self.advance_raw())
      }
      if self.index == digits_start || digits == 0 {
        @pub.raise_error_in_source(
          self.file,
          self.source,
          start_pos,
          @pub.SL_INVALID_NUMBER,
          "十六进制字面量缺少十六进制位。",
        )
      }
      let _ = start
      return if value <= 2147483647UL {
        Some(NumberLiteral::Int(value.to_int()))
      } else {
        Some(NumberLiteral::UInt64(value))
      }
    }
    // 十进制整数或小数
    let mut is_float = false
    let int_text : Array[Char] = []
    while self.index < self.chars.length() &&
      (is_ascii_digit(self.chars[self.index]) || self.chars[self.index] == '_') {
      if self.chars[self.index] != '_' {
        int_text.push(self.chars[self.index])
      }
      ignore(self.advance_raw())
    }
    let frac_text : Array[Char] = []
    if self.index + 1 < self.chars.length() && self.chars[self.index] == '.' &&
      is_ascii_digit(self.chars[self.index + 1]) {
      is_float = true
      ignore(self.advance_raw())
      while self.index < self.chars.length() &&
        (is_ascii_digit(self.chars[self.index]) || self.chars[self.index] == '_') {
        if self.chars[self.index] != '_' {
          frac_text.push(self.chars[self.index])
        }
        ignore(self.advance_raw())
      }
    }
    if self.index < self.chars.length() &&
      (self.chars[self.index] == 'e' || self.chars[self.index] == 'E') {
      let mark = self.mark()
      ignore(self.advance_raw())
      let mut negative = false
      if self.index < self.chars.length() &&
        (self.chars[self.index] == '+' || self.chars[self.index] == '-') {
        negative = self.chars[self.index] == '-'
        ignore(self.advance_raw())
      }
      let exp_start = self.index
      while self.index < self.chars.length() &&
        is_ascii_digit(self.chars[self.index]) {
        ignore(self.advance_raw())
      }
      if self.index > exp_start {
        is_float = true
        let exp_text = String::from_array(self.chars[exp_start:self.index])
        let mut exponent = 0
        for ch in exp_text.to_array() {
          exponent = exponent * 10 + (ch.to_int() - 0x30)
        }
        let mut result = 0.0
        for ch in int_text {
          result = result * 10.0 + (ch.to_int() - 0x30).to_double()
        }
        let mut scale = 0.1
        for ch in frac_text {
          result = result + (ch.to_int() - 0x30).to_double() * scale
          scale = scale / 10.0
        }
        let magnitude = if negative {
          -exponent
        } else {
          exponent
        }
        let mut step = 0
        while step < magnitude {
          if negative {
            result = result / 10.0
          } else {
            result = result * 10.0
          }
          step = step + 1
        }
        return Some(NumberLiteral::Float(result))
      }
      self.restore(mark)
    }
    if is_float {
      let mut result = 0.0
      for ch in int_text {
        result = result * 10.0 + (ch.to_int() - 0x30).to_double()
      }
      let mut scale = 0.1
      for ch in frac_text {
        result = result + (ch.to_int() - 0x30).to_double() * scale
        scale = scale / 10.0
      }
      // 整数部分异常大时仍按浮点表示。
      return Some(NumberLiteral::Float(result))
    }
    let text = String::from_array(int_text[:])
    if text.length() == 0 {
      @pub.raise_error_in_source(
        self.file,
        self.source,
        start_pos,
        @pub.SL_INVALID_NUMBER,
        "数字字面量缺少数字。",
      )
    }
    let value = parse_decimal_u64(self, start_pos, text)
    return if value <= 2147483647UL {
      Some(NumberLiteral::Int(value.to_int()))
    } else if value <= 9223372036854775807UL {
      Some(NumberLiteral::Int64(value.to_int64()))
    } else {
      Some(NumberLiteral::UInt64(value))
    }
  }
  if is_pure_chinese_number_char(first) {
    // 扫描中文数字片段并判断是纯数字还是名称前缀
    let mut cursor = self.index
    while cursor < self.chars.length() && is_chinese_numeral_char(self.chars[cursor]) {
      cursor = cursor + 1
    }
    if cursor < self.chars.length() && is_han(self.chars[cursor]) {
      // 形如 `零址` 按名称读取；紧随其后的文本构成语法终止词时（如 `一到十`、`十的平方`）仍按数字读取。
      let mut is_stop_word = false
      let stops = default_name_stops()
      for word in stops {
        if self.starts_text_at(cursor, word) {
          is_stop_word = true
        }
      }
      for name in self.registered {
        if name.length() > 0 && self.starts_text_at(cursor, name) {
          is_stop_word = true
        }
      }
      if self.stop_direction && (self.chars[cursor] == '小' || self.chars[cursor] == '大') {
        is_stop_word = true
      }
      if !is_stop_word {
        return None
      }
    }
    let text = String::from_array(self.chars[self.index:cursor])
    self.advance_count(cursor - self.index)
    return Some(parse_chinese_number_literal(self.file, self.source, start_pos, text))
  }
  None
}

///|
fn parse_decimal_u64(
  scanner : Scanner,
  pos : @pub.SourcePos,
  text : String,
) -> UInt64 raise @pub.CompileError {
  let chars = text.to_array()
  let mut value : UInt64 = 0UL
  for ch in chars {
    let code = ch.to_int()
    if code < 0x30 || code > 0x39 {
      @pub.raise_error_in_source(
        scanner.file,
        scanner.source,
        pos,
        @pub.SL_INVALID_NUMBER,
        "数字字面量包含非法数字。",
      )
    }
    let digit = (code - 0x30).to_uint64()
    if value > 1844674407370955161UL ||
      (value == 1844674407370955161UL && digit > 5UL) {
      @pub.raise_error_in_source(
        scanner.file,
        scanner.source,
        pos,
        @pub.SL_INVALID_NUMBER,
        "十进制整数字面量超出六十四位范围。",
      )
    }
    value = value * 10UL + digit
  }
  value
}

///|
fn is_pure_chinese_number_char(ch : Char) -> Bool {
  is_chinese_numeral_char(ch)
}

///|
/// 解析转义序列，调用时反斜线已消费。
pub fn Scanner::parse_escape(self : Scanner) -> Char raise @pub.CompileError {
  let escape_pos = self.position()
  match self.advance_raw() {
    None =>
      @pub.raise_error_in_source(
        self.file,
        self.source,
        escape_pos,
        @pub.SL_INVALID_ESCAPE,
        "转义序列不完整。",
      )
    Some('\\') => '\\'
    Some('n') => '\n'
    Some('r') => '\r'
    Some('t') => '\t'
    Some('“') => '“'
    Some('”') => '”'
    Some('‘') => '‘'
    Some('’') => '’'
    Some('［') => '［'
    Some('］') => '］'
    Some(other) =>
      @pub.raise_error_in_source(
        self.file,
        self.source,
        escape_pos,
        @pub.SL_INVALID_ESCAPE,
        "无法识别的转义序列「\\\{other}」。",
      )
  }
}

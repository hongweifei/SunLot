///|
fn mb_constant_literal(
  file : String,
  source : String,
  constant : @mb_ast.Constant,
  loc : @mb_basic.Location,
) -> @ast.Literal raise @pub.CompileError {
  match constant {
    @mb_ast.Constant::Bool(value) => @ast.Literal::Bool(value)
    @mb_ast.Constant::Int(text) => {
      let chars = text.to_array()
      if chars.length() >= 2 && chars[0] == '0' &&
        (chars[1] == 'x' || chars[1] == 'X' ||
          chars[1] == 'o' || chars[1] == 'O' ||
          chars[1] == 'b' || chars[1] == 'B') {
        let value = parse_unsigned_base_u64(file, source, loc, text)
        if value <= 2147483647UL {
          @ast.Literal::Int(value.to_int())
        } else if value <= 4294967295UL {
          @ast.Literal::UInt(value.to_int())
        } else {
          unsupported_node(file, source, loc, "超出 32 位范围的整数字面量")
        }
      } else {
        @ast.Literal::Int(parse_int_text(file, source, loc, text))
      }
    }
    @mb_ast.Constant::Int64(text) =>
      @ast.Literal::Int64(parse_int64_text(file, source, loc, text))
    @mb_ast.Constant::UInt(text) => {
      let value = parse_unsigned_base_u64(file, source, loc, text)
      if value <= 4294967295UL {
        @ast.Literal::UInt(value.to_int())
      } else {
        unsupported_node(file, source, loc, "超出 32 位范围的无符号整数字面量")
      }
    }
    @mb_ast.Constant::UInt64(text) =>
      @ast.Literal::UInt64(parse_uint64_text(file, source, loc, text))
    @mb_ast.Constant::Float(text) =>
      @ast.Literal::Float(parse_double_text(file, source, loc, text))
    @mb_ast.Constant::Double(text) =>
      @ast.Literal::Float(parse_double_text(file, source, loc, text))
    @mb_ast.Constant::Char(text) => {
      let decoded = decode_string_escapes(file, source, loc, text)
      let chars = decoded.to_array()
      if chars.length() == 1 {
        @ast.Literal::Char(chars[0])
      } else {
        unsupported_node(file, source, loc, "多字符或空字符字面量")
      }
    }
    @mb_ast.Constant::String(text) => {
      let decoded = decode_string_escapes(file, source, loc, text)
      @ast.Literal::String(decoded)
    }
    @mb_ast.Constant::Byte(text) => {
      let decoded = decode_string_escapes(file, source, loc, text)
      let chars = decoded.to_array()
      if chars.length() == 1 {
        @ast.Literal::Byte(chars[0].to_int() & 0xFF)
      } else {
        unsupported_node(file, source, loc, "多字节或空字节字面量")
      }
    }
    @mb_ast.Constant::Bytes(text) =>
      @ast.Literal::Bytes(decode_string_escapes(file, source, loc, text))
    @mb_ast.Constant::Regex(_) |
    @mb_ast.Constant::BytesRegex(_) |
    @mb_ast.Constant::BigInt(_) => unsupported_node(file, source, loc, "正则或大整数字面量")
  }
}

///|
fn parse_int_text(
  file : String,
  source : String,
  loc : @mb_basic.Location,
  text : String,
) -> Int raise @pub.CompileError {
  let chars = text.to_array()
  if chars.length() >= 2 && chars[0] == '0' &&
    (chars[1] == 'x' || chars[1] == 'X' ||
      chars[1] == 'o' || chars[1] == 'O' ||
      chars[1] == 'b' || chars[1] == 'B') {
    let value = parse_unsigned_base_u64(file, source, loc, text)
    if value <= 4294967295UL {
      return value.to_int()
    }
    unsupported_node(file, source, loc, "超出 32 位范围的整数字面量")
  }
  let value = parse_int64_text(file, source, loc, text)
  if value < -2147483648L || value > 2147483647L {
    unsupported_node(file, source, loc, "超出 32 位范围的整数字面量")
  }
  value.to_int()
}

///|
fn parse_int64_text(
  file : String,
  source : String,
  loc : @mb_basic.Location,
  text : String,
) -> Int64 raise @pub.CompileError {
  let chars = text.to_array()
  let mut negative = false
  let mut index = 0
  if chars.length() > 0 && chars[0] == '-' {
    negative = true
    index = 1
  } else if chars.length() > 0 && chars[0] == '+' {
    index = 1
  }
  let mut radix = 10
  if index + 1 < chars.length() && chars[index] == '0' {
    let second = chars[index + 1]
    if second == 'x' || second == 'X' {
      radix = 16
      index = index + 2
    } else if second == 'o' || second == 'O' {
      radix = 8
      index = index + 2
    } else if second == 'b' || second == 'B' {
      radix = 2
      index = index + 2
    }
  }
  let mut value : Int64 = 0
  let mut digits = 0
  while index < chars.length() {
    let ch = chars[index]
    if ch == '_' {
      index = index + 1
      continue
    }
    let digit = char_radix_value(ch)
    if digit < 0 || digit >= radix {
      unsupported_node(file, source, loc, "无法解析的长整数字面量")
    }
    value = value * radix.to_int64() + digit.to_int64()
    digits = digits + 1
    index = index + 1
  }
  if digits == 0 {
    unsupported_node(file, source, loc, "长整数字面量逐位为空")
  }
  if negative {
    -value
  } else {
    value
  }
}

///|
fn parse_uint64_text(
  file : String,
  source : String,
  loc : @mb_basic.Location,
  text : String,
) -> UInt64 raise @pub.CompileError {
  let base_value = parse_unsigned_base_u64(file, source, loc, text)
  base_value
}

///|
fn parse_unsigned_base_u64(
  file : String,
  source : String,
  loc : @mb_basic.Location,
  text : String,
) -> UInt64 raise @pub.CompileError {
  let chars = text.to_array()
  let mut radix = 10
  let mut index = 0
  if chars.length() >= 2 && chars[0] == '0' {
    let second = chars[1]
    if second == 'x' || second == 'X' {
      radix = 16
      index = 2
    } else if second == 'o' || second == 'O' {
      radix = 8
      index = 2
    } else if second == 'b' || second == 'B' {
      radix = 2
      index = 2
    }
  }
  let mut value : UInt64 = 0UL
  let mut digits = 0
  while index < chars.length() {
    let ch = chars[index]
    if ch == '_' {
      index = index + 1
      continue
    }
    let digit = char_radix_value(ch)
    if digit < 0 || digit >= radix {
      unsupported_node(file, source, loc, "无法解析的无符号整数字面量")
    }
    value = value * radix.to_uint64() + digit.to_uint64()
    digits = digits + 1
    index = index + 1
  }
  if digits == 0 {
    unsupported_node(file, source, loc, "无符号整数字面量逐位为空")
  }
  value
}

///|
fn parse_unsigned_base_text(
  file : String,
  source : String,
  loc : @mb_basic.Location,
  text : String,
) -> UInt64 raise @pub.CompileError {
  parse_unsigned_base_u64(file, source, loc, text)
}

///|
fn char_digit_value(ch : Char) -> Int {
  let code = ch.to_int()
  if code >= 0x30 && code <= 0x39 {
    code - 0x30
  } else {
    -1
  }
}

///|
fn char_radix_value(ch : Char) -> Int {
  let code = ch.to_int()
  if code >= 0x30 && code <= 0x39 {
    code - 0x30
  } else if code >= 0x41 && code <= 0x46 {
    code - 0x41 + 10
  } else if code >= 0x61 && code <= 0x66 {
    code - 0x61 + 10
  } else {
    -1
  }
}

///|
fn parse_double_text(
  file : String,
  source : String,
  loc : @mb_basic.Location,
  text : String,
) -> Double raise @pub.CompileError {
  let chars = text.to_array()
  let mut index = 0
  let mut negative = false
  if chars.length() > 0 && chars[0] == '-' {
    negative = true
    index = 1
  } else if chars.length() > 0 && chars[0] == '+' {
    index = 1
  }
  let mut value = 0.0
  while index < chars.length() {
    let ch = chars[index]
    if ch == '_' {
      index = index + 1
      continue
    }
    if ch == '.' {
      break
    }
    let digit = char_digit_value(ch)
    if digit < 0 {
      unsupported_node(file, source, loc, "无法解析的浮点字面量")
    }
    value = value * 10.0 + digit.to_double()
    index = index + 1
  }
  if index < chars.length() && chars[index] == '.' {
    index = index + 1
    let mut scale = 0.1
    while index < chars.length() {
      let ch = chars[index]
      if ch == '_' {
        index = index + 1
        continue
      }
      let digit = char_digit_value(ch)
      if digit < 0 {
        break
      }
      value = value + digit.to_double() * scale
      scale = scale / 10.0
      index = index + 1
    }
  }
  if index < chars.length() && (chars[index] == 'e' || chars[index] == 'E') {
    index = index + 1
    let mut negative = false
    if index < chars.length() && (chars[index] == '+' || chars[index] == '-') {
      negative = chars[index] == '-'
      index = index + 1
    }
    let mut exponent = 0
    while index < chars.length() {
      let digit = char_digit_value(chars[index])
      if digit < 0 {
        break
      }
      exponent = exponent * 10 + digit
      index = index + 1
    }
    if negative {
      exponent = -exponent
    }
    while exponent > 0 {
      value = value * 10.0
      exponent = exponent - 1
    }
    while exponent < 0 {
      value = value / 10.0
      exponent = exponent + 1
    }
  }
  if negative {
    -value
  } else {
    value
  }
}

///|
fn decode_string_escapes(
  file : String,
  source : String,
  loc : @mb_basic.Location,
  raw : String,
) -> String raise @pub.CompileError {
  let chars = raw.to_array()
  let buffer : Array[Char] = []
  let mut index = 0
  while index < chars.length() {
    let ch = chars[index]
    if ch == '\\' {
      if index + 1 >= chars.length() {
        unsupported_node(file, source, loc, "不完整的字符串转义序列")
      }
      let next = chars[index + 1]
      match next {
        'n' => buffer.push('\n')
        'r' => buffer.push('\r')
        't' => buffer.push('\t')
        'b' => buffer.push(Char::from_int(8))
        'f' => buffer.push(Char::from_int(12))
        '\\' => buffer.push('\\')
        '"' => buffer.push('"')
        '\'' => buffer.push('\'')
        '`' => buffer.push('`')
        '/' => buffer.push('/')
        'x' => {
          if index + 3 >= chars.length() {
            unsupported_node(file, source, loc, "不完整的十六进制字符串转义")
          }
          let high = char_radix_value(chars[index + 2])
          let low = char_radix_value(chars[index + 3])
          if high < 0 || low < 0 {
            unsupported_node(file, source, loc, "无效的十六进制字符串转义")
          }
          buffer.push(Char::from_int(high * 16 + low))
          index = index + 2
        }
        'u' => {
          if index + 2 < chars.length() && chars[index + 2] == '{' {
            let mut cursor = index + 3
            let mut value = 0
            let mut count = 0
            while cursor < chars.length() && chars[cursor] != '}' {
              let digit = char_radix_value(chars[cursor])
              if digit < 0 {
                unsupported_node(file, source, loc, "无效的 Unicode 转义")
              }
              value = value * 16 + digit
              count = count + 1
              cursor = cursor + 1
            }
            if count == 0 || cursor >= chars.length() {
              unsupported_node(file, source, loc, "不完整的 Unicode 转义")
            }
            buffer.push(Char::from_int(value))
            index = cursor
          } else {
            if index + 5 >= chars.length() {
              unsupported_node(file, source, loc, "不完整的 Unicode 转义")
            }
            let mut value = 0
            let mut cursor = index + 2
            let mut count = 0
            while count < 4 {
              let digit = char_radix_value(chars[cursor])
              if digit < 0 {
                unsupported_node(file, source, loc, "无效的 Unicode 转义")
              }
              value = value * 16 + digit
              cursor = cursor + 1
              count = count + 1
            }
            buffer.push(Char::from_int(value))
            index = cursor - 1
          }
        }
        other => {
          buffer.push('\\')
          buffer.push(other)
        }
      }
      index = index + 2
    } else {
      buffer.push(ch)
      index = index + 1
    }
  }
  String::from_array(buffer[:])
}

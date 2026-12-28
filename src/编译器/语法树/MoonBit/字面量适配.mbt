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
      let (negative, magnitude, _) = parse_integer_magnitude_u64(
        file, source, loc, text,
      )
      if negative {
        if magnitude <= 2147483648UL {
          if magnitude == 2147483648UL {
            @ast.Literal::Int(-2147483647 - 1)
          } else {
            @ast.Literal::Int(-(magnitude.to_int()))
          }
        } else if magnitude <= 9223372036854775808UL {
          let value = if magnitude == 9223372036854775808UL {
            magnitude.reinterpret_as_int64()
          } else {
            -magnitude.reinterpret_as_int64()
          }
          @ast.Literal::Int64(value)
        } else {
          unsupported_node(file, source, loc, "整数字面量超出六十四位范围")
        }
      } else if magnitude <= 2147483647UL {
        @ast.Literal::Int(magnitude.to_int())
      } else if magnitude <= 4294967295UL {
        @ast.Literal::UInt(magnitude.to_int())
      } else {
        @ast.Literal::UInt64(magnitude)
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
    @mb_ast.Constant::BigInt(text) =>
      @ast.Literal::BigInt(text)
    @mb_ast.Constant::Regex(_) |
    @mb_ast.Constant::BytesRegex(_) =>
      unsupported_node(file, source, loc, "正则字面量")
  }
}

///|
fn parse_integer_magnitude_u64(
  file : String,
  source : String,
  loc : @mb_basic.Location,
  text : String,
) -> (Bool, UInt64, Int) raise @pub.CompileError {
  let chars = text.to_array()
  let mut end = chars.length()
  if end > 0 && chars[end - 1] == 'L' {
    end = end - 1
    if end > 0 && chars[end - 1] == 'U' {
      end = end - 1
    }
  } else if end > 0 && chars[end - 1] == 'U' {
    end = end - 1
  }
  let mut negative = false
  let mut index = 0
  if end > 0 && chars[0] == '-' {
    negative = true
    index = 1
  } else if end > 0 && chars[0] == '+' {
    index = 1
  }
  let mut radix = 10
  if index + 1 < end && chars[index] == '0' {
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
  let radix_u = radix.to_uint64()
  let mut value : UInt64 = 0UL
  let mut digits = 0
  while index < end {
    let ch = chars[index]
    if ch == '_' {
      index = index + 1
      continue
    }
    let digit = char_radix_value(ch)
    if digit < 0 || digit >= radix {
      unsupported_node(file, source, loc, "无法解析的整数字面量")
    }
    let digit_u = digit.to_uint64()
    if value > (18446744073709551615UL - digit_u) / radix_u {
      unsupported_node(file, source, loc, "整数字面量超出六十四位范围")
    }
    value = value * radix_u + digit_u
    digits = digits + 1
    index = index + 1
  }
  if digits == 0 {
    unsupported_node(file, source, loc, "整数字面量逐位为空")
  }
  (negative, value, radix)
}

///|
fn parse_int64_text(
  file : String,
  source : String,
  loc : @mb_basic.Location,
  text : String,
) -> Int64 raise @pub.CompileError {
  let (negative, magnitude, radix) = parse_integer_magnitude_u64(
    file, source, loc, text,
  )
  if radix != 10 {
    if negative {
      (0UL - magnitude).reinterpret_as_int64()
    } else {
      magnitude.reinterpret_as_int64()
    }
  } else if negative {
    if magnitude > 9223372036854775808UL {
      unsupported_node(file, source, loc, "长整数字面量超出六十四位范围")
    }
    if magnitude == 9223372036854775808UL {
      magnitude.reinterpret_as_int64()
    } else {
      -(magnitude.to_int64())
    }
  } else {
    if magnitude > 9223372036854775807UL {
      unsupported_node(file, source, loc, "长整数字面量超出六十四位范围")
    }
    magnitude.reinterpret_as_int64()
  }
}

///|
fn parse_uint64_text(
  file : String,
  source : String,
  loc : @mb_basic.Location,
  text : String,
) -> UInt64 raise @pub.CompileError {
  parse_unsigned_base_u64(file, source, loc, text)
}

///|
fn parse_unsigned_base_u64(
  file : String,
  source : String,
  loc : @mb_basic.Location,
  text : String,
) -> UInt64 raise @pub.CompileError {
  let (negative, magnitude, _) = parse_integer_magnitude_u64(
    file, source, loc, text,
  )
  if negative {
    unsupported_node(file, source, loc, "无符号整数字面量不能为负")
  }
  magnitude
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
  if index + 1 < chars.length() && chars[index] == '0' &&
    (chars[index + 1] == 'x' || chars[index + 1] == 'X') {
    return parse_hex_float_text(file, source, loc, chars, index + 2, negative)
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
/// 解析十六进制浮点字面量：`0x` 后的十六进制尾数、可选小数点、可选 `p`/`P` 十进制指数。
/// 保留高位有效半字节，按二进制幂缩放合成双精度值。
fn parse_hex_float_text(
  file : String,
  source : String,
  loc : @mb_basic.Location,
  chars : Array[Char],
  start : Int,
  negative : Bool,
) -> Double raise @pub.CompileError {
  let mut index = start
  let mut mantissa : UInt64 = 0UL
  let mut digits = 0
  let mut frac_nibbles = 0
  let mut dropped_integer_nibbles = 0
  let mut seen_dot = false
  let mut seen_digit = false
  while index < chars.length() {
    let ch = chars[index]
    if ch == '_' {
      index = index + 1
      continue
    }
    if ch == '.' {
      if seen_dot {
        unsupported_node(file, source, loc, "无法解析的浮点字面量")
      }
      seen_dot = true
      index = index + 1
      continue
    }
    let digit = char_radix_value(ch)
    if digit < 0 || digit >= 16 {
      break
    }
    seen_digit = true
    if digits < 16 {
      mantissa = (mantissa << 4) | digit.to_uint64()
      digits = digits + 1
      if seen_dot {
        frac_nibbles = frac_nibbles + 1
      }
    } else if !seen_dot {
      dropped_integer_nibbles = dropped_integer_nibbles + 1
    }
    index = index + 1
  }
  if !seen_digit {
    unsupported_node(file, source, loc, "无法解析的浮点字面量")
  }
  let mut exponent = 0
  if index < chars.length() && (chars[index] == 'p' || chars[index] == 'P') {
    index = index + 1
    let mut exp_negative = false
    if index < chars.length() && (chars[index] == '+' || chars[index] == '-') {
      exp_negative = chars[index] == '-'
      index = index + 1
    }
    let exp_start = index
    let mut exp_value = 0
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
      if exp_value <= 100000 {
        exp_value = exp_value * 10 + digit
        if exp_value > 100000 {
          exp_value = 100001
        }
      }
      index = index + 1
    }
    if index == exp_start {
      unsupported_node(file, source, loc, "无法解析的浮点字面量")
    }
    exponent = if exp_negative { -exp_value } else { exp_value }
  }
  if index != chars.length() {
    unsupported_node(file, source, loc, "无法解析的浮点字面量")
  }
  if mantissa == 0UL {
    return 0.0
  }
  let leading = mantissa.clz().to_int()
  let normalized = mantissa << leading
  let binary_shift = 64 - leading + exponent +
    dropped_integer_nibbles * 4 - frac_nibbles * 4
  let mut value = normalized.to_double() / 18446744073709551616.0
  let mut remaining = binary_shift
  while remaining > 0 {
    let step = if remaining > 1000 { 1000 } else { remaining }
    value = value * pow2_double(step)
    remaining = remaining - step
  }
  while remaining < 0 {
    let step = if remaining < -1000 { 1000 } else { -remaining }
    value = value / pow2_double(step)
    remaining = remaining + step
  }
  if negative {
    -value
  } else {
    value
  }
}

///|
fn pow2_double(exponent : Int) -> Double {
  let mut result = 1.0
  let mut step = 0
  while step < exponent {
    result = result * 2.0
    step = step + 1
  }
  result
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

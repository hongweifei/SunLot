// SunLot 语义层 · 职责：正则片段宽度判定（单字符捕获识别）。
//
// 放在语义层而非语法树：降级侧需要同一判定（用于词法捕获槽的 IR 类型），
// 而包边界规定降级不得依赖语法树，但允许依赖语义模型。

///|
/// 跳过字符类 `[...]`，返回 `]` 之后的位置；未闭合时返回文本末尾。
fn regex_skip_class(chars : Array[Char], start : Int) -> Int {
  let mut index = start + 1
  if index < chars.length() && chars[index] == '^' {
    index = index + 1
  }
  // 首个 `]` 视为字面字符
  if index < chars.length() && chars[index] == ']' {
    index = index + 1
  }
  while index < chars.length() {
    if chars[index] == '\\' {
      index = index + 2
    } else if chars[index] == ']' {
      return index + 1
    } else {
      index = index + 1
    }
  }
  chars.length()
}

///|
/// 跳过转义序列，返回其后的位置；`\xHH` 与 `\uHHHH` 按整体跳过。
fn regex_skip_escape(chars : Array[Char], start : Int) -> Int {
  let mut index = start + 2
  if index - 1 >= chars.length() {
    return chars.length()
  }
  match chars[start + 1] {
    'x' => {
      let mut count = 0
      while count < 2 && index < chars.length() {
        index = index + 1
        count = count + 1
      }
      index
    }
    'u' => {
      let mut count = 0
      while count < 4 && index < chars.length() {
        index = index + 1
        count = count + 1
      }
      index
    }
    _ => index
  }
}

///|
/// 去掉整体包裹的一层括号（如 `^(.)$` 的内层 `(.）`），非整体包裹时原样返回。
fn regex_strip_outer_group(chars : Array[Char]) -> Array[Char] {
  if chars.length() < 2 || chars[0] != '(' || chars[chars.length() - 1] != ')' {
    return chars
  }
  let mut depth = 0
  let mut index = 0
  while index < chars.length() {
    let current = chars[index]
    if current == '\\' {
      index = index + 2
      continue
    }
    if current == '[' {
      index = regex_skip_class(chars, index)
      continue
    }
    if current == '(' {
      depth = depth + 1
    } else if current == ')' {
      depth = depth - 1
      if depth == 0 && index != chars.length() - 1 {
        return chars
      }
    }
    index = index + 1
  }
  let inner : Array[Char] = []
  let mut cursor = 1
  while cursor < chars.length() - 1 {
    inner.push(chars[cursor])
    cursor = cursor + 1
  }
  inner
}

///|
/// 判断正则子模式是否恰好匹配一个字符：单字面字符、单个字符类 `[...]`、`.`、
/// 单字符转义（`\d`、`\w`、`\s`、`\xHH`、`\uHHHH`），以及整体包裹一层的
/// 同类片段（`(.)`、`^.$`）为真；含量词、交替或多于一个原子的片段为假；
/// 无法判定时也为假。
pub fn regex_fragment_single_char(pattern : String) -> Bool {
  let chars = pattern.to_array()
  let mut begin = 0
  let mut finish = chars.length()
  // 行首/行尾锚点为零宽断言
  if begin < finish && chars[begin] == '^' {
    begin = begin + 1
  }
  if finish > begin && chars[finish - 1] == '$' {
    finish = finish - 1
  }
  let trimmed : Array[Char] = []
  let mut cursor = begin
  while cursor < finish {
    trimmed.push(chars[cursor])
    cursor = cursor + 1
  }
  let body = regex_strip_outer_group(trimmed)
  let mut index = 0
  let mut atoms = 0
  while index < body.length() {
    let current = body[index]
    if current == '(' || current == ')' || current == '|' {
      return false
    }
    if current == '*' || current == '+' || current == '?' || current == '{' {
      return false
    }
    if current == '^' || current == '$' {
      index = index + 1
      continue
    }
    if current == '[' {
      index = regex_skip_class(body, index)
    } else if current == '\\' {
      index = regex_skip_escape(body, index)
    } else {
      index = index + 1
    }
    atoms = atoms + 1
    if atoms > 1 {
      return false
    }
  }
  atoms == 1
}

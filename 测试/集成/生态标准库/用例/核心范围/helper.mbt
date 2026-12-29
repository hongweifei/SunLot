fn 可选值(value : Int32?) -> Int32 {
  match value {
    Some(number) => number
    None => -1
  }
}

pub fn 顺序遍历() -> Int32 {
  for i in @range.iter(start=0, end=3) {
    println(i)
  }
  0
}

pub fn 升长度() -> Int32 {
  @range.iter(start=0, end=10, step=3).to_array().length()
}

pub fn 升首值() -> Int32 {
  @range.iter(start=0, end=10, step=3).to_array()[0]
}

pub fn 升末值() -> Int32 {
  let 升 = @range.iter(start=0, end=10, step=3).to_array()
  升[升.length() - 1]
}

pub fn 降长度() -> Int32 {
  @range.iter(start=10, end=0, step=-3).to_array().length()
}

pub fn 降首值() -> Int32 {
  @range.iter(start=10, end=0, step=-3).to_array()[0]
}

pub fn 降末值() -> Int32 {
  let 降 = @range.iter(start=10, end=0, step=-3).to_array()
  降[降.length() - 1]
}

pub fn 含尾长度() -> Int32 {
  @range.iter(start=0, end=5, inclusive=true).to_array().length()
}

pub fn 含尾末值() -> Int32 {
  let 含尾 = @range.iter(start=0, end=5, inclusive=true).to_array()
  含尾[含尾.length() - 1]
}

pub fn 空长度() -> Int32 {
  @range.iter(start=0, end=0).to_array().length()
}

pub fn 迭代首值() -> Int32 {
  可选值(@range.iter(start=7, end=9).next())
}

pub fn 迭代次值() -> Int32 {
  let 迭代 = @range.iter(start=7, end=9)
  ignore(迭代.next())
  可选值(迭代.next())
}

pub fn 迭代末值() -> Int32 {
  let 迭代 = @range.iter(start=7, end=9)
  ignore(迭代.next())
  ignore(迭代.next())
  可选值(迭代.next())
}

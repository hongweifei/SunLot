let 测试列表 : @list.List[Int32] = @list.List([1, 2, 3])

fn 可选值(value : Int32?) -> Int32 {
  match value {
    Some(number) => number
    None => -1
  }
}

fn 标志(value : Bool) -> Int32 {
  if value {
    1
  } else {
    0
  }
}

pub fn 列表长度() -> Int32 {
  测试列表.length()
}

pub fn 列表映射长度() -> Int32 {
  let mapped = 测试列表.map(x => x * 2)
  mapped.length()
}

pub fn 列表前置长度(value : Int32) -> Int32 {
  let mapped = 测试列表.map(x => x * 2)
  mapped.prepend(value).length()
}

pub fn 列表连接长度() -> Int32 {
  let mapped = 测试列表.map(x => x * 2)
  测试列表.concat(mapped).length()
}

pub fn 列表首值() -> Int32 {
  let mapped = 测试列表.map(x => x * 2)
  let joined = 测试列表.concat(mapped)
  可选值(joined.head())
}

pub fn 列表第四值() -> Int32 {
  let mapped = 测试列表.map(x => x * 2)
  let joined = 测试列表.concat(mapped)
  可选值(joined.nth(3))
}

pub fn 列表筛选长度() -> Int32 {
  let mapped = 测试列表.map(x => x * 2)
  let joined = 测试列表.concat(mapped)
  let filtered = joined.filter(x => x > 2)
  filtered.length()
}

pub fn 列表合计() -> Int32 {
  let mapped = 测试列表.map(x => x * 2)
  let joined = 测试列表.concat(mapped)
  joined.fold(init=0, (acc, x) => acc + x)
}

pub fn 列表含四() -> Int32 {
  let mapped = 测试列表.map(x => x * 2)
  let joined = 测试列表.concat(mapped)
  标志(joined.contains(4))
}

pub fn 列表逆序首值() -> Int32 {
  let mapped = 测试列表.map(x => x * 2)
  let reversed = mapped.rev()
  可选值(reversed.head())
}

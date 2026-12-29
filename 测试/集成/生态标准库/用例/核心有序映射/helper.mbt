let 测试有序映射 : @sorted_map.SortedMap[Int32, Int32] = @sorted_map.from_array([(3, 4), (1, 2)])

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

pub fn 有序长度() -> Int32 {
  测试有序映射.length()
}

pub fn 有序查值(key : Int32) -> Int32 {
  可选值(测试有序映射.get(key))
}

pub fn 有序设值(key : Int32, value : Int32) -> Unit {
  测试有序映射.set(key, value)
}

pub fn 有序有键(key : Int32) -> Int32 {
  标志(测试有序映射.contains(key))
}

pub fn 有序删键(key : Int32) -> Int32 {
  测试有序映射.remove(key)
  测试有序映射.length()
}

let 测试映射 : @hashmap.HashMap[Int32, Int32] = @hashmap.from_array([(1, 2), (3, 4)])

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

pub fn 散列长度() -> Int32 {
  测试映射.length()
}

pub fn 散列查值(key : Int32) -> Int32 {
  可选值(测试映射.get(key))
}

pub fn 散列设值(key : Int32, value : Int32) -> Unit {
  测试映射.set(key, value)
}

pub fn 散列有键(key : Int32) -> Int32 {
  标志(测试映射.contains(key))
}

pub fn 散列删键(key : Int32) -> Unit {
  测试映射.remove(key)
}

let 测试双端队列 : @deque.Deque[Int32] = @deque.from_array([2, 3])

fn 可选值(value : Int32?) -> Int32 {
  match value {
    Some(number) => number
    None => -1
  }
}

pub fn 双端队前插(number : Int32) -> Unit {
  测试双端队列.push_front(number)
}

pub fn 双端队后插(number : Int32) -> Unit {
  测试双端队列.push_back(number)
}

pub fn 双端队长度() -> Int32 {
  测试双端队列.length()
}

pub fn 双端队取值(index : Int32) -> Int32 {
  测试双端队列.at(index)
}

pub fn 双端队设值(index : Int32, value : Int32) -> Unit {
  测试双端队列.set(index, value)
}

pub fn 双端队首值() -> Int32 {
  可选值(测试双端队列.front())
}

pub fn 双端队末值() -> Int32 {
  可选值(测试双端队列.back())
}

pub fn 双端队前弹() -> Int32 {
  可选值(测试双端队列.pop_front())
}

pub fn 双端队后弹() -> Int32 {
  可选值(测试双端队列.pop_back())
}

pub fn 双端队空标志() -> Int32 {
  if 测试双端队列.is_empty() {
    1
  } else {
    0
  }
}

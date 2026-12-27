let 测试队列 : @queue.Queue[Int32] = @queue.from_array([1, 2, 3])

fn 可选值(value : Int32?) -> Int32 {
  match value {
    Some(number) => number
    None => -1
  }
}

pub fn 队列长度() -> Int32 {
  测试队列.length()
}

pub fn 队列队首() -> Int32 {
  可选值(测试队列.peek())
}

pub fn 队列弹出() -> Int32 {
  可选值(测试队列.pop())
}

pub fn 队列加入(number : Int32) -> Unit {
  测试队列.push(number)
}

pub fn 队列空标志() -> Int32 {
  if 测试队列.is_empty() {
    1
  } else {
    0
  }
}

fn opt_val(value : Int32?) -> Int32 {
  match value {
    Some(number) => number
    None => -1
  }
}

fn flag(value : Bool) -> Int32 {
  if value {
    1
  } else {
    0
  }
}

fn main {
  let deque : @deque.Deque[Int32] = @deque.from_array([2, 3])
  deque.push_front(1)
  deque.push_back(4)
  println(deque.length())
  println(deque.at(0))
  println(deque.at(3))
  println(opt_val(deque.front()))
  println(opt_val(deque.back()))
  deque.set(2, 9)
  println(deque.at(1))
  println(deque.at(2))
  println(opt_val(deque.pop_front()))
  println(opt_val(deque.pop_back()))
  println(deque.length())
  println(opt_val(deque.pop_front()))
  println(opt_val(deque.pop_front()))
  println(flag(deque.is_empty()))
}

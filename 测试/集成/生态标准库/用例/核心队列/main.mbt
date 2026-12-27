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
  let queue : @queue.Queue[Int32] = @queue.from_array([1, 2, 3])
  println(queue.length())
  println(opt_val(queue.peek()))
  println(opt_val(queue.pop()))
  queue.push(6)
  println(queue.length())
  println(opt_val(queue.pop()))
  println(flag(queue.is_empty()))
  println(opt_val(queue.pop()))
  println(opt_val(queue.pop()))
  println(flag(queue.is_empty()))
}

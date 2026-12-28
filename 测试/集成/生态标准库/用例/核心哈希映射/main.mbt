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
  let map : @hashmap.HashMap[Int32, Int32] = @hashmap.from_array([(1, 2), (3, 4)])
  println(map.length())
  println(opt_val(map.get(1)))
  map.set(5, 6)
  println(map.length())
  println(opt_val(map.get(5)))
  println(flag(map.contains(3)))
  println(flag(map.contains(7)))
  map.remove(3)
  println(map.length())
  println(opt_val(map.get(3)))
}

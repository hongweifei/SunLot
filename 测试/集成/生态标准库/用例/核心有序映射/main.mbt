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
  let map : @sorted_map.SortedMap[Int32, Int32] = @sorted_map.from_array([(3, 4), (1, 2)])
  println(map.length())
  println(opt_val(map.get(3)))
  println(flag(map.contains(1)))
  println(flag(map.contains(9)))
  map.set(5, 6)
  println(map.length())
  println(opt_val(map.get(5)))
  map.remove(1)
  println(map.length())
  println(opt_val(map.get(1)))
}

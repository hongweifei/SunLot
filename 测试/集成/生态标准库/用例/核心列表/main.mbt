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
  let xs : @list.List[Int32] = @list.List([1, 2, 3])
  println(xs.length())
  let ys = xs.map(x => x * 2)
  println(ys.length())
  let zs = ys.prepend(0)
  println(zs.length())
  let joined = xs.concat(ys)
  println(joined.length())
  println(opt_val(joined.head()))
  println(opt_val(joined.nth(3)))
  let filtered = joined.filter(x => x > 2)
  println(filtered.length())
  println(joined.fold(init=0, (acc, x) => acc + x))
  println(flag(joined.contains(4)))
  let reversed = ys.rev()
  println(opt_val(reversed.head()))
}

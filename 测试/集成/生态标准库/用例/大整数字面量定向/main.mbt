fn bump(_x : @bigint.BigInt) -> Int32 {
  1
}

fn main {
  let xs : Array[@bigint.BigInt] = [2, 3, 5]
  println(xs.length())
  println(bump(xs[0]))
}

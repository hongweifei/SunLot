fn main {
  println(@int.MAX_VALUE)
  println(@cmp.maximum(3, 5))
  ignore(@unit.default())
  let r : Result[Int32, Int32] = @result.ok(9)
  match r {
    Ok(value) => println(value)
    Err(_) => println(0)
  }
}

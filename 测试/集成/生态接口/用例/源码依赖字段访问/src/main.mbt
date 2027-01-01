fn main {
  let a : Int32 = @field.origin.0
  let b : Int32 = @field.origin.1
  let c : Int32 = @field.point.x
  let d : Int32 = @field.point.y
  let e : Int32 = @field.secret_x(@field.make_secret(9))
  println(a + b + c + d + e)
}

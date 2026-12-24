pub(all) suberror Err {
  Bad(Int32)
  Pair(Int32, Int32)
  Rec(x~ : Int32, y~ : Int32)
  Nested((Int32, Int32))
  Mixed(Int32, tag~ : String)
  Empty
}
pub fn checked(x : Int32) -> Int32 raise Err {
  if x > 0 { x } else { raise Bad(x) }
}
pub fn make_rec(x : Int32, y : Int32) -> Err {
  Rec(x=x, y=y)
}

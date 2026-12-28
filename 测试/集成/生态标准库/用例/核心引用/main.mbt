fn main {
  let cell : @ref.Ref[Int32] = @ref.new(42)
  println(cell.val)
  cell.val = 7
  println(cell.val)
  let other : @ref.Ref[Int32] = @ref.Ref::Ref(9)
  @ref.Ref::swap(cell, other)
  println(cell.val)
  println(other.val)
}

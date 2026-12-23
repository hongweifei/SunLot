trait Label {
  fn label(Self) -> String
}
struct Box[T](T)
impl[T : Label] Label for Box[T] with fn label(self) {
  "Box(" + Label::label(self.0) + ")"
}
impl Label for Int32 with fn label(self) -> String {
  self.to_string()
}
fn main {
  let b = Box(7)
  println(Label::label(b))
  println(Label::label(7))
}

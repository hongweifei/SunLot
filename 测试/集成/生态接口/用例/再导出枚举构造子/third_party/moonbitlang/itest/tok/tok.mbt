pub(all) enum Color {
  Red
  Green
  Blue
}

pub fn color_code(self : Color) -> Int32 {
  match self {
    Red => 1
    Green => 2
    Blue => 3
  }
}

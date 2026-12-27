#doc(hidden)
pub fn hidden_value() -> Int {
  42
}

pub fn visible() -> Int {
  hidden_value()
}

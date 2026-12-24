let base : Int32 = 5

pub struct Box(Int32)

pub impl Box with fn get(self : Box) -> Int32 {
  self.0
}

pub fn sum(x : Int32, y~ : Int32 = base + 1, z? : Int32) -> Int32 {
  let extra = match z {
    Some(value) => value
    None => 0
  }
  x + y + extra
}

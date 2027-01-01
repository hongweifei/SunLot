pub struct Named {
  x : Int32
  y : Int32
}

pub struct P(Int32, Int32)

pub struct Secret {
  priv x : Int32
}

pub let origin : P = P(1, 2)

pub let point : Named = { x: 3, y: 4 }

pub fn make_secret(v : Int32) -> Secret {
  { x: v }
}

pub fn secret_x(self : Secret) -> Int32 {
  self.x
}

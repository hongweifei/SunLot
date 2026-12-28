struct Box(Int32)

pub impl Add for Box with fn add(self, other) {
  Box(self.0 + other.0)
}

pub impl Sub for Box with fn sub(self, other) {
  Box(self.0 - other.0)
}

pub impl Mul for Box with fn mul(self, other) {
  Box(self.0 * other.0)
}

pub impl Div for Box with fn div(self, other) {
  Box(self.0 / other.0)
}

pub impl Mod for Box with fn mod(self, other) {
  Box(self.0 % other.0)
}

pub impl Neg for Box with fn neg(self) {
  Box(-self.0)
}

pub impl BitAnd for Box with fn land(self, other) {
  Box(self.0 & other.0)
}

pub impl BitOr for Box with fn lor(self, other) {
  Box(self.0 | other.0)
}

pub impl BitXOr for Box with fn lxor(self, other) {
  Box(self.0 ^ other.0)
}

pub impl Shl for Box with fn shl(self, n) {
  Box(self.0 << n)
}

pub impl Shr for Box with fn shr(self, n) {
  Box(self.0 >> n)
}

pub fn Box::make(x : Int32) -> Box {
  Box(x)
}

pub fn Box::value(self : Box) -> Int32 {
  self.0
}

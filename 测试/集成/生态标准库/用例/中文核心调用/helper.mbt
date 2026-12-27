pub fn 双精度转整数(x : Double) -> Int32 {
  @double.round(x).to_int()
}

pub fn 双精度上整(x : Double) -> Int32 {
  @double.ceil(x).to_int()
}

pub fn 十六位加法(a : Int32, b : Int32) -> Int32 {
  @int16.Int16::from_int(a).add(@int16.Int16::from_int(b)).to_int()
}

pub fn 十六位上界() -> Int32 {
  let value : Int16 = @int16.MAX_VALUE
  value.to_int()
}

pub fn 选项值(x : Int32) -> Int32 {
  match @option.some(x) {
    Some(value) => value
    None => -1
  }
}

pub fn 字节上界() -> Int32 {
  let value : Byte = @byte.MAX_VALUE
  value.to_int()
}

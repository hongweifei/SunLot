let 惰性单元 : @lazy.Lazy[Int32] = @lazy.Lazy(fn() { 42 })
let 已备单元 : @lazy.Lazy[Int32] = @lazy.Lazy::ready(7)
let 待求单元 : @lazy.Lazy[Int32] = @lazy.Lazy(fn() { 9 })

fn 可选值(value : Int32?) -> Int32 {
  match value {
    Some(number) => number
    None => -1
  }
}

pub fn 惰性强制初值() -> Int32 {
  惰性单元.force()
}

pub fn 惰性强制再值() -> Int32 {
  惰性单元.force()
}

pub fn 惰性已备值() -> Int32 {
  已备单元.force()
}

pub fn 惰性窥视值() -> Int32 {
  可选值(惰性单元.peek())
}

pub fn 惰性待窥值() -> Int32 {
  可选值(待求单元.peek())
}

pub fn 惰性待算值() -> Int32 {
  待求单元.force()
}

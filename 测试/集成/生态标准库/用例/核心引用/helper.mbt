let 绑定一 : @ref.Ref[Int32] = @ref.new(42)
let 绑定二 : @ref.Ref[Int32] = @ref.Ref::Ref(9)

pub fn 绑定初值() -> Int32 {
  绑定一.val
}

pub fn 绑定设值(value : Int32) -> Unit {
  绑定一.val = value
}

pub fn 绑定现值() -> Int32 {
  绑定一.val
}

pub fn 对照现值() -> Int32 {
  绑定二.val
}

pub fn 互换值(dummy : Int32) -> Unit {
  ignore(dummy)
  @ref.Ref::swap(绑定一, 绑定二)
}

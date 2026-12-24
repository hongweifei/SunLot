pub fn 求和(甲 : Int32, 乙 : Int32) -> Int32 { return 甲 + 乙 }

pub fn 计算(甲 : Int32, 乙 : Int32) -> Int32 {
  return 求差(甲, 乙) + 求和(甲, 乙)
}

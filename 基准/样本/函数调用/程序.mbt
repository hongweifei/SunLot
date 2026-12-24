fn 斐波那契(甲 : Int) -> Int { if 甲 < 2 { return 甲 }; let 甲一 = 斐波那契(甲 - 1); let 甲二 = 斐波那契(甲 - 2); return 甲一 + 甲二 }
fn main { let mut 结果 = 0; let mut 轮次 = 0; while 轮次 < 2000 { 结果 = 结果 + 斐波那契(20); 轮次 = 轮次 + 1 }; println(结果) }

enum T形状 { V圆形(Int32); V矩形(Int32, Int32) }
fn main { let mut 形状值 : T形状 = V圆形(3); match 形状值 { V圆形(半径) => { println("圆形"); println(半径) }; V矩形(宽, 高) => { } } }

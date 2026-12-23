fn classify(n : Int) -> String {
  match n {
    x if x > 0 => "positive"
    0 => "zero"
    _ => "negative"
  }
}

fn main {
  let pair = (7, 9)
  println(pair.0 + pair.1)
  println(classify('5' - '0'))
  let mut reverse_sum = 0
  for i in 4>..0 {
    reverse_sum = reverse_sum + i
  }
  println(reverse_sum)
  let arr = [10, 20, 30]
  let mut weighted = 0
  for i, x in arr {
    weighted = weighted + i * x
  }
  println(weighted)
  let found = for i, x in arr {
    if i == 1 {
      break x
    }
  } nobreak {
    0
  }
  println(found)
  let text : StringView = "0x1A"
  let parsed = lexmatch text with longest {
    (re"^0[xX]", after=rest) => if rest == "1A" { 16 } else { -1 }
    _ => 0
  }
  println(parsed)
  println(UInt16('A').to_int())
}

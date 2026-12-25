fn main {
  let text : StringView = "zzz"
  let parsed = lexmatch text with longest {
    (re"^0[xX]", after=rest) => if rest == "1A" { 16 } else { -1 }
  }
  println(parsed)
}

fn main {
  let left = [1, 2, 3]
  let right = [4, 5, 6]
  let sums = @array.zip_with(left, right, (a, b) => a + b)
  println(sums.length())
  println(sums[0])
  println(sums[1])
  println(sums[2])
  let words = ["a", "b"]
  let lens = @array.zip_with(words, [3, 4], (w, n) => w.length() + n)
  println(lens[0])
  println(lens[1])
  let uneven = @array.zip_with([1, 2, 3], [9], (a, b) => a * b)
  println(uneven.length())
  let texts = @array.zip_with(["ab", "cd"], ["ef", "gh"], (a, b) => a + b)
  println(texts[0].length())
  println(texts[1].length())
  println(texts[1].compare("cdef"))
  let flags = [1, 2, 3].map(n => n * 2)
  println(flags.length())
  println(flags[2])
}

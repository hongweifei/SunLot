///|
test "SHA-256 摘要覆盖空输入与 UTF-8 文本" {
  assert_eq(
    sha256_text(""),
    "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
  )
  assert_eq(
    sha256_text("abc"),
    "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
  )
  assert_eq(
    sha256_text("锁文件"),
    "fa8c56b1d0efbd0a1f0d38bb641a03de3fb7ae98c4153e1c20390ffcc4f88f8e",
  )
}

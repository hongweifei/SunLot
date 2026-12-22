///|
/// SHA-256 摘要，用于锁文件源文件校验。

///|
fn sha256_rotr(value : UInt64, count : Int) -> UInt64 {
  ((value >> count) | (value << (32 - count))) & 0xFFFFFFFFUL
}

///|
fn sha256_word_hex(value : UInt64) -> String {
  let full = @pub.digest_to_hex(value & 0xFFFFFFFFUL)
  String::from_array(full.to_array()[8:16])
}

///|
/// 计算字节序列的 SHA-256 十六进制摘要。
pub fn sha256_bytes(input : Bytes) -> String {
  let bytes = input.to_array()
  let padded : Array[Byte] = []
  for byte in bytes {
    padded.push(byte)
  }
  padded.push(b'\x80')
  while padded.length() % 64 != 56 {
    padded.push(b'\x00')
  }
  let bit_length = (bytes.length().to_uint64()) * 8UL
  for index in 0..<8 {
    let shift = (7 - index) * 8
    padded.push(((bit_length >> shift) & 0xFFUL).to_int().to_byte())
  }
  let mut h0 = 0x6a09e667UL
  let mut h1 = 0xbb67ae85UL
  let mut h2 = 0x3c6ef372UL
  let mut h3 = 0xa54ff53aUL
  let mut h4 = 0x510e527fUL
  let mut h5 = 0x9b05688cUL
  let mut h6 = 0x1f83d9abUL
  let mut h7 = 0x5be0cd19UL
  let constants : Array[UInt64] = [
    0x428a2f98UL, 0x71374491UL, 0xb5c0fbcfUL, 0xe9b5dba5UL,
    0x3956c25bUL, 0x59f111f1UL, 0x923f82a4UL, 0xab1c5ed5UL,
    0xd807aa98UL, 0x12835b01UL, 0x243185beUL, 0x550c7dc3UL,
    0x72be5d74UL, 0x80deb1feUL, 0x9bdc06a7UL, 0xc19bf174UL,
    0xe49b69c1UL, 0xefbe4786UL, 0x0fc19dc6UL, 0x240ca1ccUL,
    0x2de92c6fUL, 0x4a7484aaUL, 0x5cb0a9dcUL, 0x76f988daUL,
    0x983e5152UL, 0xa831c66dUL, 0xb00327c8UL, 0xbf597fc7UL,
    0xc6e00bf3UL, 0xd5a79147UL, 0x06ca6351UL, 0x14292967UL,
    0x27b70a85UL, 0x2e1b2138UL, 0x4d2c6dfcUL, 0x53380d13UL,
    0x650a7354UL, 0x766a0abbUL, 0x81c2c92eUL, 0x92722c85UL,
    0xa2bfe8a1UL, 0xa81a664bUL, 0xc24b8b70UL, 0xc76c51a3UL,
    0xd192e819UL, 0xd6990624UL, 0xf40e3585UL, 0x106aa070UL,
    0x19a4c116UL, 0x1e376c08UL, 0x2748774cUL, 0x34b0bcb5UL,
    0x391c0cb3UL, 0x4ed8aa4aUL, 0x5b9cca4fUL, 0x682e6ff3UL,
    0x748f82eeUL, 0x78a5636fUL, 0x84c87814UL, 0x8cc70208UL,
    0x90befffaUL, 0xa4506cebUL, 0xbef9a3f7UL, 0xc67178f2UL,
  ]
  let chunk_count = padded.length() / 64
  for chunk in 0..<chunk_count {
    let w : Array[UInt64] = Array::make(64, 0UL)
    let base = chunk * 64
    for index in 0..<16 {
      let offset = base + index * 4
      w[index] = (padded[offset].to_int().to_uint64() << 24) |
        (padded[offset + 1].to_int().to_uint64() << 16) |
        (padded[offset + 2].to_int().to_uint64() << 8) |
        padded[offset + 3].to_int().to_uint64()
    }
    for index in 16..<64 {
      let s0 = sha256_rotr(w[index - 15], 7) ^
        sha256_rotr(w[index - 15], 18) ^ (w[index - 15] >> 3)
      let s1 = sha256_rotr(w[index - 2], 17) ^
        sha256_rotr(w[index - 2], 19) ^ (w[index - 2] >> 10)
      w[index] = (w[index - 16] + s0 + w[index - 7] + s1) & 0xFFFFFFFFUL
    }
    let mut a = h0
    let mut b = h1
    let mut c = h2
    let mut d = h3
    let mut e = h4
    let mut f = h5
    let mut g = h6
    let mut h = h7
    for index in 0..<64 {
      let s1 = sha256_rotr(e, 6) ^ sha256_rotr(e, 11) ^ sha256_rotr(e, 25)
      let ch = (e & f) ^ ((e.lnot() & 0xFFFFFFFFUL) & g)
      let temp1 = (h + s1 + ch + constants[index] + w[index]) & 0xFFFFFFFFUL
      let s0 = sha256_rotr(a, 2) ^ sha256_rotr(a, 13) ^ sha256_rotr(a, 22)
      let maj = (a & b) ^ (a & c) ^ (b & c)
      let temp2 = (s0 + maj) & 0xFFFFFFFFUL
      h = g
      g = f
      f = e
      e = (d + temp1) & 0xFFFFFFFFUL
      d = c
      c = b
      b = a
      a = (temp1 + temp2) & 0xFFFFFFFFUL
    }
    h0 = (h0 + a) & 0xFFFFFFFFUL
    h1 = (h1 + b) & 0xFFFFFFFFUL
    h2 = (h2 + c) & 0xFFFFFFFFUL
    h3 = (h3 + d) & 0xFFFFFFFFUL
    h4 = (h4 + e) & 0xFFFFFFFFUL
    h5 = (h5 + f) & 0xFFFFFFFFUL
    h6 = (h6 + g) & 0xFFFFFFFFUL
    h7 = (h7 + h) & 0xFFFFFFFFUL
  }
  sha256_word_hex(h0) + sha256_word_hex(h1) + sha256_word_hex(h2) +
  sha256_word_hex(h3) + sha256_word_hex(h4) + sha256_word_hex(h5) +
  sha256_word_hex(h6) + sha256_word_hex(h7)
}

///|
/// 计算 UTF-8 文本的 SHA-256 十六进制摘要。
pub fn sha256_text(text : String) -> String {
  sha256_bytes(@utf8.encode(text))
}

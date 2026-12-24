fn mo_rotr32(x : UInt, n : Int) -> UInt {
  (x >> n) | (x << (32 - n))
}

pub fn mo_sha256(data : Array[Byte], length : Int) -> Array[Byte] {
  let k : Array[UInt] = [
    0x428A2F98U, 0x71374491U, 0xB5C0FBCFU, 0xE9B5DBA5U, 0x3956C25BU, 0x59F111F1U,
    0x923F82A4U, 0xAB1C5ED5U, 0xD807AA98U, 0x12835B01U, 0x243185BEU, 0x550C7DC3U,
    0x72BE5D74U, 0x80DEB1FEU, 0x9BDC06A7U, 0xC19BF174U, 0xE49B69C1U, 0xEFBE4786U,
    0x0FC19DC6U, 0x240CA1CCU, 0x2DE92C6FU, 0x4A7484AAU, 0x5CB0A9DCU, 0x76F988DAU,
    0x983E5152U, 0xA831C66DU, 0xB00327C8U, 0xBF597FC7U, 0xC6E00BF3U, 0xD5A79147U,
    0x06CA6351U, 0x14292967U, 0x27B70A85U, 0x2E1B2138U, 0x4D2C6DFCU, 0x53380D13U,
    0x650A7354U, 0x766A0ABBU, 0x81C2C92EU, 0x92722C85U, 0xA2BFE8A1U, 0xA81A664BU,
    0xC24B8B70U, 0xC76C51A3U, 0xD192E819U, 0xD6990624U, 0xF40E3585U, 0x106AA070U,
    0x19A4C116U, 0x1E376C08U, 0x2748774CU, 0x34B0BCB5U, 0x391C0CB3U, 0x4ED8AA4AU,
    0x5B9CCA4FU, 0x682E6FF3U, 0x748F82EEU, 0x78A5636FU, 0x84C87814U, 0x8CC70208U,
    0x90BEFFFAU, 0xA4506CEBU, 0xBEF9A3F7U, 0xC67178F2U,
  ]
  let total = align_up(length + 9, 64)
  let padded = Array::make(total, (0).to_byte())
  for i in 0..<length {
    padded[i] = data[i]
  }
  padded[length] = (0x80).to_byte()
  let bit_len = length.to_int64() * 8L
  for i in 0..<8 {
    padded[total - 8 + i] = ((bit_len >> (56 - 8 * i)) & 0xFFL).to_int().to_byte()
  }
  let mut h0 : UInt = 0x6A09E667U
  let mut h1 : UInt = 0xBB67AE85U
  let mut h2 : UInt = 0x3C6EF372U
  let mut h3 : UInt = 0xA54FF53AU
  let mut h4 : UInt = 0x510E527FU
  let mut h5 : UInt = 0x9B05688CU
  let mut h6 : UInt = 0x1F83D9ABU
  let mut h7 : UInt = 0x5BE0CD19U
  let blocks = total / 64
  for block in 0..<blocks {
    let base = block * 64
    let w : Array[UInt] = Array::make(64, 0U)
    for i in 0..<16 {
      let p = base + i * 4
      w[i] = (padded[p].to_int().to_uint() << 24) |
        (padded[p + 1].to_int().to_uint() << 16) |
        (padded[p + 2].to_int().to_uint() << 8) | padded[p + 3].to_int().to_uint()
    }
    for i in 16..<64 {
      let s0 = mo_rotr32(w[i - 15], 7) ^ mo_rotr32(w[i - 15], 18) ^ (w[i - 15] >> 3)
      let s1 = mo_rotr32(w[i - 2], 17) ^ mo_rotr32(w[i - 2], 19) ^ (w[i - 2] >> 10)
      w[i] = w[i - 16] + s0 + w[i - 7] + s1
    }
    let mut a = h0
    let mut b = h1
    let mut c = h2
    let mut d = h3
    let mut e = h4
    let mut f = h5
    let mut g = h6
    let mut h = h7
    for i in 0..<64 {
      let s1 = mo_rotr32(e, 6) ^ mo_rotr32(e, 11) ^ mo_rotr32(e, 25)
      let ch = (e & f) ^ (e.lnot() & g)
      let temp1 = h + s1 + ch + k[i] + w[i]
      let s0 = mo_rotr32(a, 2) ^ mo_rotr32(a, 13) ^ mo_rotr32(a, 22)
      let maj = (a & b) ^ (a & c) ^ (b & c)
      let temp2 = s0 + maj
      h = g
      g = f
      f = e
      e = d + temp1
      d = c
      c = b
      b = a
      a = temp1 + temp2
    }
    h0 = h0 + a
    h1 = h1 + b
    h2 = h2 + c
    h3 = h3 + d
    h4 = h4 + e
    h5 = h5 + f
    h6 = h6 + g
    h7 = h7 + h
  }
  let out : Array[Byte] = Array::make(32, (0).to_byte())
  let hs : Array[UInt] = [h0, h1, h2, h3, h4, h5, h6, h7]
  for i in 0..<8 {
    let v = hs[i]
    out[i * 4] = ((v >> 24) & 0xFFU).to_int().to_byte()
    out[i * 4 + 1] = ((v >> 16) & 0xFFU).to_int().to_byte()
    out[i * 4 + 2] = ((v >> 8) & 0xFFU).to_int().to_byte()
    out[i * 4 + 3] = (v & 0xFFU).to_int().to_byte()
  }
  out
}

fn mo_sha256_page(prefix : Array[Byte], start : Int, end : Int) -> Array[Byte] {
  let page = Array::make(4096, (0).to_byte())
  let count = if end - start > 4096 { 4096 } else { end - start }
  for i in 0..<count {
    page[i] = prefix[start + i]
  }
  mo_sha256(page, 4096)
}

fn mo_uleb128(value : Int) -> Array[Byte] {
  let out : Array[Byte] = []
  let mut v = value
  while true {
    let byte = v & 0x7F
    v = v >> 7
    if v != 0 {
      out.push((byte | 0x80).to_byte())
    } else {
      out.push(byte.to_byte())
      break
    }
  }
  out
}

fn mo_build_bind_stream(
  imports : Array[@backend.ImportSymbol],
  libraries : Array[String],
  iat_offset : Int,
) -> Array[Byte] {
  let out : Array[Byte] = []
  for i in 0..<imports.length() {
    let entry = imports[i]
    if entry.symbol.length() == 0 {
      abort("Mach-O 写出器：导入符号名不能为空。")
    }
    let library = if entry.library.length() > 0 {
      entry.library
    } else {
      "/usr/lib/libSystem.B.dylib"
    }
    let mut ordinal = 1
    for j in 0..<libraries.length() {
      if libraries[j] == library {
        ordinal = j + 1
      }
    }
    // SET_DYLIB_ORDINAL_IMM：库序号对应 LC_LOAD_DYLIB 顺序。
    out.push((0x10 | (ordinal & 0x0F)).to_byte())
    let symbol = if entry.symbol.length() > 0 && entry.symbol.at(0) != '_' {
      "_" + entry.symbol
    } else {
      entry.symbol
    }
    if ordinal > 15 {
      // SET_DYLIB_ORDINAL_ULEB
      out.push((0x20).to_byte())
      for b in mo_uleb128(ordinal) {
        out.push(b)
      }
    }
    // SET_SYMBOL_TRAILING_FLAGS_IMM (flags 0) + Mach-O C 符号下划线 + 0
    out.push((0x40).to_byte())
    append_string(out, symbol)
    out.push((0).to_byte())
    // SET_TYPE_IMM (pointer = 1)
    out.push((0x50 | 1).to_byte())
    // SET_SEGMENT_AND_OFFSET_ULEB (segment 2 = __DATA)
    out.push((0x70 | 2).to_byte())
    for b in mo_uleb128(iat_offset + i * 8) {
      out.push(b)
    }
    // DO_BIND
    out.push((0x90).to_byte())
  }
  // DONE
  out.push((0).to_byte())
  out
}

fn mo_build_code_signature(prefix : Array[Byte], code_limit : Int) -> Array[Byte] {
  let ident = "sunlot"
  let ident_len = ident.length() + 1
  let header_size = 48
  let ident_offset = header_size
  let hash_offset = align_up(header_size + ident_len, 4)
  let code_slots = (code_limit + 4095) / 4096
  let cd_len = hash_offset + code_slots * 32
  let cd = Array::make(cd_len, (0).to_byte())
  mo_put_u32_be(cd, 0, 0xFADE0C02)
  mo_put_u32_be(cd, 4, cd_len)
  mo_put_u32_be(cd, 8, 0x20100)
  mo_put_u32_be(cd, 12, 0x2) // CS_ADHOC
  mo_put_u32_be(cd, 16, hash_offset)
  mo_put_u32_be(cd, 20, ident_offset)
  mo_put_u32_be(cd, 24, 0) // nSpecialSlots
  mo_put_u32_be(cd, 28, code_slots)
  mo_put_u32_be(cd, 32, code_limit)
  cd[36] = (32).to_byte() // hashSize
  cd[37] = (2).to_byte() // hashType SHA-256
  cd[38] = (0).to_byte() // platform
  cd[39] = (12).to_byte() // pageSize = 4096
  mo_put_u32_be(cd, 40, 0) // spare2
  mo_put_u32_be(cd, 44, 0) // scatterOffset
  write_string(cd, ident_offset, ident)
  for i in 0..<code_slots {
    let start = i * 4096
    let end = if start + 4096 < code_limit { start + 4096 } else { code_limit }
    let digest = mo_sha256_page(prefix, start, end)
    for j in 0..<32 {
      cd[hash_offset + i * 32 + j] = digest[j]
    }
  }
  let blob = Array::make(20 + cd_len, (0).to_byte())
  mo_put_u32_be(blob, 0, 0xFADE0CC0)
  mo_put_u32_be(blob, 4, 20 + cd_len)
  mo_put_u32_be(blob, 8, 1)
  mo_put_u32_be(blob, 12, 0) // CSSLOT_CODEDIRECTORY
  mo_put_u32_be(blob, 16, 20)
  for i in 0..<cd_len {
    blob[20 + i] = cd[i]
  }
  blob
}

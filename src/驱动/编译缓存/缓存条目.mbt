// 编译缓存 · 职责：缓存键、条目封装与跨工程共享缓存目录读写。

///|
/// 条目负载标记：成功时为语义产物，失败时为诊断。
pub(all) enum CacheEntry {
  Semantic(Bytes)
  Failure(Array[@pub.Diagnostic])
}

///|
/// 缓存键：只由拼接后的内容材料决定，不读取时间戳。
pub fn cache_key(material : String) -> String {
  @pub.stable_digest_hex(material)
}

///|
/// 共享缓存根目录：`<源码树>/_build/共享缓存/<目标>/<配置档>/obj/缓存`。
///
/// 缓存键只由内容材料决定，因此同一编译器的多个工程可以复用同一份语义产物；
/// 找不到源码树时退回工程内 `_build/<目标>/<配置档>/obj/缓存`，行为与共享前一致。
pub fn cache_root(project_root : String, target_text : String, profile : String) -> String {
  let base = match find_compiler_source_root(project_root) {
    Some(root) => @pub.path_join(@pub.path_join(root, "_build"), "共享缓存")
    None => @pub.path_join(project_root, "_build")
  }
  @pub.path_join(
    @pub.path_join(@pub.path_join(base, target_text), profile),
    "obj/缓存",
  )
}

///|
/// 条目文件路径。
pub fn entry_path(root : String, key : String) -> String {
  @pub.path_join(root, key + ".cache")
}

///|
/// 逐级创建目录：公共文件系统只提供单层同步创建接口。
fn ensure_directory(path : String) -> Unit {
  if path.length() == 0 || @fs.path_exists(path) {
    return
  }
  let pending : Array[String] = []
  let mut current = path
  let mut depth = 0
  while current.length() > 0 && !@fs.path_exists(current) && depth < 64 {
    pending.push(current)
    let parent = @pub.path_parent(current)
    if parent == current {
      break
    }
    current = parent
    depth = depth + 1
  }
  let mut index = pending.length() - 1
  while index >= 0 {
    try {
      @fs.create_dir(pending[index])
    } catch {
      @fs.IOError(_) => ()
    }
    index = index - 1
  }
}

///|
/// 写入条目：先创建缓存目录再整体写出；读取端按摘要校验，损坏条目视为未命中。
///
/// 键是内容寻址的，已发布条目不再重写：多进程同时编译同一包时只有一个写入者，
/// 其余进程看到条目已存在即放弃，不会把已校验的负载换成半文件。条目格式自带
/// 魔数、格式版本、负载摘要与长度校验，读取端只接受完整条目。
pub fn write_entry(root : String, key : String, entry : CacheEntry) -> Unit {
  let path = entry_path(root, key)
  if @fs.path_exists(path) {
    return
  }
  let bytes = encode_entry(entry)
  ensure_directory(root)
  try {
    @fs.write_bytes_to_file(path, bytes)
  } catch {
    @fs.IOError(_) => ()
  }
}

///|
/// 读取条目；文件缺失、损坏或版本不符时返回空。
pub fn read_entry(root : String, key : String) -> CacheEntry? {
  let path = entry_path(root, key)
  if !@fs.path_exists(path) {
    return None
  }
  let bytes = try {
    @fs.read_file_to_bytes(path)
  } catch {
    @fs.IOError(_) => return None
  }
  match decode_entry(bytes) {
    Ok(entry) => Some(entry)
    Err(_) => {
      // 损坏的条目直接删除，避免每次构建重复报错。
      try {
        @fs.remove_file(path)
      } catch {
        @fs.IOError(_) => ()
      }
      None
    }
  }
}

///|
/// 删除条目文件。
pub fn remove_entry(root : String, key : String) -> Unit {
  let path = entry_path(root, key)
  if @fs.path_exists(path) {
    try {
      @fs.remove_file(path)
    } catch {
      @fs.IOError(_) => ()
    }
  }
}

///|
/// 条目魔数：格式变化时同步调整。
fn magic_bytes() -> Array[Byte] {
  let values : Array[Byte] = []
  values.push((83).to_byte())
  values.push((76).to_byte())
  values.push((67).to_byte())
  values.push((49).to_byte())
  values
}

///|
/// 封装条目：魔数、格式版本、负载摘要、标记与负载。
pub fn encode_entry(entry : CacheEntry) -> Bytes {
  let encoder = Encoder::new()
  encoder.bytes(magic_bytes())
  encoder.string(CACHE_FORMAT_VERSION)
  let payload = match entry {
    Semantic(bytes) => bytes.to_array()
    Failure(diagnostics) => {
      let failure_encoder = Encoder::new()
      failure_encoder.array(diagnostics, encode_diagnostic)
      failure_encoder.finish().to_array()
    }
  }
  let tag = match entry {
    Semantic(_) => 1
    Failure(_) => 0
  }
  encoder.string(digest_bytes(payload))
  encoder.byte(tag)
  encoder.bytes(payload)
  encoder.finish()
}

///|
/// 负载字节的稳定摘要：直接对字节做 FNV-1a，避免构造中间文本。
fn digest_bytes(payload : Array[Byte]) -> String {
  let mut hash = 0xcbf29ce484222325UL
  for item in payload {
    hash = hash ^ (item.to_uint64() & 0xFFUL)
    hash = hash * 0x100000001b3UL
  }
  @pub.digest_to_hex(hash)
}

///|
/// 解封装条目。
pub fn decode_entry(bytes : Bytes) -> Result[CacheEntry, String] {
  let decoder = Decoder::new(bytes.to_array())
  let magic = decoder.bytes()
  if magic.length() != magic_bytes().length() {
    return Err("编译缓存条目魔数长度不符。")
  }
  let mut index = 0
  while index < magic.length() {
    if magic[index].to_uint().to_int() != magic_bytes()[index].to_uint().to_int() {
      return Err("编译缓存条目魔数不符。")
    }
    index = index + 1
  }
  let version = decoder.string()
  if version != CACHE_FORMAT_VERSION {
    return Err("编译缓存条目格式版本不符。")
  }
  let expected_digest = decoder.string()
  let tag = decoder.byte()
  let payload = decoder.bytes()
  if decoder.corrupt {
    return Err("编译缓存条目不完整。")
  }
  if digest_bytes(payload) != expected_digest {
    return Err("编译缓存条目负载摘要不符。")
  }
  if decoder.at_end() == false {
    return Err("编译缓存条目存在多余内容。")
  }
  if tag == 1 {
    Ok(Semantic(Bytes::from_array(payload)))
  } else {
    let failure_decoder = Decoder::new(payload)
    let diagnostics = failure_decoder.array(decode_diagnostic)
    if failure_decoder.corrupt {
      return Err("编译缓存条目负载不完整。")
    }
    Ok(Failure(diagnostics))
  }
}

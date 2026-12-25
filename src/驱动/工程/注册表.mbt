///|
/// MoonBit 注册表与工具链访问层：安装目录布局、索引记录、缓存归档校验、
/// 原生 HTTP 元数据/归档下载与 `.mooncakes` 安装。
///
/// 布局与官方 MoonBit 工具链一致：
///   - `MOON_HOME/registry/index/user/<所有者>/<模块>.index`：JSONL 发布记录
///   - `MOON_HOME/registry/cache/<所有者>/<模块>/<版本>.zip`：已校验归档
///   - `MOON_HOME/lib/core`：标准库源码根
///   - `MOON_HOME/config.json`：可选注册表端点配置（`api`/`index`/`download`）
/// 元数据读取优先 `config.json` 与 HTTP 接口；网络传输由本进程内的
/// `moonbitlang/core/async/http` 完成，不调用外部 `moon` 或系统下载工具。

///|
/// 注册表索引中的一条发布记录。
pub(all) struct RegistryRelease {
  module_name : String
  version : String
  checksum : String
  dependencies : Array[(String, String)]
  yanked : Bool
}

///|
/// 缓存归档校验结果。
#derive(Eq, @debug.Debug)
pub(all) enum ArchiveCheck {
  /// 缓存缺失。
  Missing
  /// 缓存存在且校验和与索引一致。
  Verified(String)
  /// 缓存存在但校验和与索引不一致。
  Mismatch(String, String)
  /// 索引缺少该版本的校验和，无法校验。
  Unverifiable
}

///|
/// 规范化非空目录路径：统一斜杠、转为绝对路径并移除尾部多余斜杠。
fn normalize_moon_root(text : String) -> String? {
  let trimmed = text.trim().to_owned()
  if trimmed.length() == 0 {
    return None
  }
  let normalized = @pub.normalize_slashes(trimmed)
  let absolute = absolute_path(normalized)
  let chars = absolute.to_array()
  let mut end = chars.length()
  while end > 1 && chars[end - 1] == '/' {
    // 保留盘符根（如 `C:/`）与 POSIX 根 `/`。
    if end == 3 && chars[1] == ':' {
      break
    }
    end = end - 1
  }
  Some(String::from_array(chars[0:end]))
}

///|
/// 由用户主目录推导默认 MoonBit 安装目录：优先 `HOME`，其次 `USERPROFILE`。
fn moon_default_home() -> String? {
  let candidates : Array[String?] = [
    @env.get_env_var("HOME"),
    @env.get_env_var("USERPROFILE"),
  ]
  for candidate in candidates {
    match candidate {
      Some(value) =>
        match normalize_moon_root(value) {
          Some(home) => return Some(@pub.path_join(home, ".moon"))
          None => ()
        }
      None => ()
    }
  }
  None
}

///|
/// 读取 `MOON_HOME`；未设置、空白或未配置主目录时回退到用户目录下的 `.moon`。
pub fn moon_home_root() -> String? {
  // `MOON_HOME` 是显式覆盖；空白值与非绝对路径值统一规范化，缺省回退用户主目录。
  match @env.get_env_var("MOON_HOME") {
    Some(value) =>
      match normalize_moon_root(value) {
        Some(root) => Some(root)
        None => moon_default_home()
      }
    None => moon_default_home()
  }
}

///|
/// 解析 MoonBit 工具链根目录：显式 `MOON_TOOLCHAIN_ROOT` 优先，否则使用安装目录。
pub fn moon_toolchain_root() -> String? {
  match @env.get_env_var("MOON_TOOLCHAIN_ROOT") {
    Some(value) =>
      match normalize_moon_root(value) {
        Some(root) => Some(root)
        None => moon_home_root()
      }
    None => moon_home_root()
  }
}

///|
/// 按优先级列出核心库目录候选：`MOON_CORE_OVERRIDE`、工具链 `lib/core`
/// 与安装目录 `lib/core`。去重后保持固定顺序。
pub fn moon_core_root_candidates() -> Array[String] {
  let candidates : Array[String] = []
  let push_candidate = fn(path : String) {
    for existing in candidates {
      if existing == path {
        return
      }
    }
    candidates.push(path)
  }
  match @env.get_env_var("MOON_CORE_OVERRIDE") {
    Some(value) =>
      match normalize_moon_root(value) {
        Some(path) => push_candidate(path)
        None => ()
      }
    None => ()
  }
  match moon_toolchain_root() {
    Some(root) => push_candidate(@pub.path_join(@pub.path_join(root, "lib"), "core"))
    None => ()
  }
  match moon_home_root() {
    Some(root) => push_candidate(@pub.path_join(@pub.path_join(root, "lib"), "core"))
    None => ()
  }
  candidates
}

///|
/// 判断目录存在且为目录。
fn moon_root_directory_exists(path : String) -> Bool {
  @fs.path_exists(path) && (try @fs.is_dir(path) catch { _ => false })
}

///|
/// 定位当前 MoonBit 工具链的核心库源码根目录。
/// 显式 `MOON_CORE_OVERRIDE` 优先，其次 `MOON_TOOLCHAIN_ROOT/lib/core` 与
/// `MOON_HOME/lib/core`（默认主目录 `~/.moon/lib/core`）。
pub fn resolve_moon_core_root() -> String? {
  for candidate in moon_core_root_candidates() {
    if moon_root_directory_exists(candidate) {
      return Some(candidate)
    }
  }
  None
}

///|
/// 生成核心库缺失时的精确诊断文本，列出实际检查过的候选路径。
pub fn moon_core_root_diagnostic_text() -> String {
  let builder = StringBuilder()
  builder.write_string("未定位到 MoonBit 核心库目录 lib/core；已检查路径：")
  let candidates = moon_core_root_candidates()
  if candidates.length() == 0 {
    builder.write_string("（无法确定用户主目录，请设置 MOON_HOME 或 HOME/USERPROFILE）")
  } else {
    for index, candidate in candidates {
      if index > 0 {
        builder.write_string("、")
      }
      builder.write_string(candidate)
    }
  }
  builder.write_string(
    "。请安装 MoonBit 工具链，或设置 MOON_HOME 指向包含 lib/core 的安装目录。",
  )
  builder.to_string()
}

///|
/// 注册表索引的 `user` 目录。
pub fn registry_index_user_root() -> String? {
  match moon_home_root() {
    Some(home) => Some(@pub.path_join(@pub.path_join(home, "registry/index"), "user"))
    None => None
  }
}

///|
/// 注册表归档缓存根目录。
pub fn registry_cache_root() -> String? {
  match moon_home_root() {
    Some(home) => Some(@pub.path_join(@pub.path_join(home, "registry"), "cache"))
    None => None
  }
}

///|
/// 由模块名推导注册表索引文件路径：`index/user/<所有者>/<模块…>.index`。
pub fn registry_index_file(module_name : String) -> String? {
  let base = match registry_index_user_root() {
    Some(value) => value
    None => return None
  }
  let segments = @pub.text_split_char(module_name, '/')
  if segments.length() < 2 {
    return None
  }
  let owner = segments[0]
  let mut module_path = segments[1]
  for index in 2..<segments.length() {
    module_path = module_path + "/" + segments[index]
  }
  Some(@pub.path_join(@pub.path_join(base, owner), module_path + ".index"))
}

///|
/// 由模块名与版本推导注册表归档缓存路径。
pub fn registry_archive_path(
  module_name : String,
  version : String,
) -> String? {
  let base = match registry_cache_root() {
    Some(value) => value
    None => return None
  }
  let segments = @pub.text_split_char(module_name, '/')
  if segments.length() < 2 {
    return None
  }
  let owner = segments[0]
  let mut module_path = segments[1]
  for index in 2..<segments.length() {
    module_path = module_path + "/" + segments[index]
  }
  Some(
    @pub.path_join(
      @pub.path_join(@pub.path_join(base, owner), module_path),
      version + ".zip",
    ),
  )
}

///|
/// 读取 JSON 对象中的字符串字段；缺失或类型不符返回 None。
fn registry_field_string(
  object : Map[String, @json.Json],
  key : String,
) -> String? {
  match object.get(key) {
    Some(@json.Json::String(value)) => Some(value)
    _ => None
  }
}

///|
/// 读取 JSON 对象中的布尔字段；缺失或类型不符按假处理。
fn registry_field_bool(
  object : Map[String, @json.Json],
  key : String,
) -> Bool {
  match object.get(key) {
    Some(@json.Json::True) => true
    _ => false
  }
}

///|
/// 读取发布记录的 `deps` 表：`{ "owner/module": "版本" }`。
fn registry_field_dependencies(
  object : Map[String, @json.Json],
) -> Result[Array[(String, String)], @pub.Diagnostic] {
  let fields = match object.get("deps") {
    Some(@json.Json::Object(fields)) => fields
    Some(@json.Json::Null) => return Ok([])
    None => return Ok([])
    Some(other) =>
      return Err(
        @driver.config_error(
          "注册表索引的 deps 字段应为对象，实际为 " +
          @json.Json::stringify(other) + "。",
        ),
      )
  }
  let result : Array[(String, String)] = []
  for key, item in fields {
    match item {
      @json.Json::String(version) => result.push((key, version))
      _ =>
        return Err(
          @driver.config_error(
            "注册表索引 deps 字段「" + key + "」的版本应为字符串。",
          ),
        )
    }
  }
  result.mut_view().stable_sort_by(fn(left, right) {
    @pub.lexical_compare_text(left.0, right.0)
  })
  Ok(result)
}

///|
/// 解析注册表索引中的一行发布记录；格式非法时给出精确诊断，
/// 不做跳过坏行的宽松处理。
fn parse_registry_release_line(
  module_name : String,
  path : String,
  line_number : Int,
  line : String,
) -> Result[RegistryRelease, @pub.Diagnostic] {
  let parsed = try {
    @json.parse(line)
  } catch {
    _ =>
      return Err(
        @driver.manifest_diagnostic(
          path, line_number, 1, @driver.SJ_MANIFEST_SYNTAX,
          "注册表索引第 " + line_number.to_string() + " 行不是合法 JSON。",
        ),
      )
  }
  let object = match parsed {
    @json.Json::Object(fields) => fields
    _ =>
      return Err(
        @driver.manifest_diagnostic(
          path, line_number, 1, @driver.SJ_MANIFEST_SYNTAX,
          "注册表索引第 " + line_number.to_string() + " 行应为 JSON 对象。",
        ),
      )
  }
  let version = match registry_field_string(object, "version") {
    Some(value) => value
    None =>
      return Err(
        @driver.manifest_diagnostic(
          path, line_number, 1, @driver.SJ_MANIFEST_FIELD,
          "注册表索引第 " + line_number.to_string() + " 行缺少 version 字段。",
        ),
      )
  }
  let checksum = match registry_field_string(object, "checksum") {
    Some(value) => value
    None =>
      return Err(
        @driver.manifest_diagnostic(
          path, line_number, 1, @driver.SJ_MANIFEST_FIELD,
          "注册表发布「" + module_name + "@" + version + "」缺少 checksum 字段。",
        ),
      )
  }
  let dependencies = match registry_field_dependencies(object) {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  Ok({
    module_name,
    version,
    checksum,
    dependencies,
    yanked: registry_field_bool(object, "yanked"),
  })
}

///|
/// 读取注册表索引中某模块的全部发布记录；索引缺失时返回空表。
pub fn read_registry_releases(
  module_name : String,
) -> Result[Array[RegistryRelease], @pub.Diagnostic] {
  let path = match registry_index_file(module_name) {
    Some(value) => value
    None =>
      return Err(
        @driver.config_error(
          "注册表索引路径无法确定：模块名「" + module_name + "」不是 owner/module 形式。",
        ),
      )
  }
  if !@fs.path_exists(path) {
    return Ok([])
  }
  let text = match @driver.read_text_file(path, @driver.SF_READ_CONFIG, "注册表索引") {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  let releases : Array[RegistryRelease] = []
  let mut line_number = 0
  for line in @pub.text_split_char(@pub.normalize_newlines(text), '\n') {
    line_number = line_number + 1
    let trimmed = line.trim().to_owned()
    if trimmed.length() == 0 {
      continue
    }
    let release = match parse_registry_release_line(
      module_name, path, line_number, trimmed,
    ) {
      Ok(value) => value
      Err(diag) => return Err(diag)
    }
    releases.push(release)
  }
  Ok(releases)
}

///|
/// 在发布记录中查找指定版本。
pub fn find_registry_release(
  releases : Array[RegistryRelease],
  version : String,
) -> RegistryRelease? {
  for release in releases {
    if release.version == version {
      return Some(release)
    }
  }
  None
}

///|
/// 注册表端点配置。
pub(all) struct RegistryConfig {
  api : String
  index : String
  download : String
  legacy_asset_urls : Bool
}

///|
/// 读取 `MOON_HOME/config.json`、`MOONCAKES_REGISTRY` 与默认端点，得到注册表配置。
/// `config.json` 存在时优先于环境变量，与官方工具链配置加载顺序一致。
pub fn registry_config() -> Result[RegistryConfig, @pub.Diagnostic] {
  let config_path = match moon_home_root() {
    Some(home) => @pub.path_join(home, "config.json")
    None => ""
  }
  if config_path.length() > 0 && @fs.path_exists(config_path) {
    return registry_config_from_file(config_path)
  }
  match @env.get_env_var("MOONCAKES_REGISTRY") {
    Some(value) =>
      match normalize_url_base(value) {
        Some(base) =>
          return Ok({
            api: base,
            index: base + "/git/index",
            download: base,
            legacy_asset_urls: true,
          })
        None =>
          return Err(
            @driver.config_error(
              "环境变量 MOONCAKES_REGISTRY 不是合法的 HTTP(S) 端点地址。",
            ),
          )
      }
    None => ()
  }
  Ok(registry_default_config())
}

///|
/// 从 `MOON_HOME/config.json` 读取注册表配置。
fn registry_config_from_file(config_path : String) -> Result[RegistryConfig, @pub.Diagnostic] {
  let text = match @driver.read_text_file(config_path, @driver.SF_READ_CONFIG, "注册表配置") {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  let parsed = try {
    @json.parse(text)
  } catch {
    _ =>
      return Err(
        @driver.manifest_diagnostic(
          config_path, 1, 1, @driver.SJ_MANIFEST_SYNTAX,
          "注册表配置「" + config_path + "」不是合法 JSON。",
        ),
      )
  }
  let object = match parsed {
    @json.Json::Object(fields) => fields
    _ =>
      return Err(
        @driver.manifest_diagnostic(
          config_path, 1, 1, @driver.SJ_MANIFEST_FIELD,
          "注册表配置「" + config_path + "」应为 JSON 对象。",
        ),
      )
  }
  let api_text = match registry_field_string(object, "api") {
    Some(value) => Some(value)
    None =>
      match registry_field_string(object, "registry") {
        Some(value) => Some(value)
        None => None
      }
  }
  let download_text = registry_field_string(object, "download")
  let index_text = registry_field_string(object, "index")
  match (api_text, download_text, index_text) {
    (None, None, None) => Ok(registry_default_config())
    (Some(api_value), download_value, index_value) =>
      match normalize_url_base(api_value) {
        Some(api) => {
          let download = match download_value {
            Some(value) =>
              match normalize_url_base(value) {
                Some(base) => base
                None =>
                  return Err(
                    @driver.manifest_diagnostic(
                      config_path, 1, 1, @driver.SJ_MANIFEST_FIELD,
                      "注册表配置的 download 字段不是合法的 HTTP(S) 地址。",
                    ),
                  )
              }
            None => if api == "https://mooncakes.io" {
              "https://download.mooncakes.io"
            } else {
              api
            }
          }
          let legacy = download_value is None
          let index = match index_value {
            Some(value) =>
              match normalize_url_base(value) {
                Some(base) => base
                None =>
                  return Err(
                    @driver.manifest_diagnostic(
                      config_path, 1, 1, @driver.SJ_MANIFEST_FIELD,
                      "注册表配置的 index 字段不是合法的 HTTP(S) 地址。",
                    ),
                  )
              }
            None => api + "/git/index"
          }
          Ok({ api, index, download, legacy_asset_urls: legacy })
        }
        None =>
          Err(
            @driver.manifest_diagnostic(
              config_path, 1, 1, @driver.SJ_MANIFEST_FIELD,
              "注册表配置的 api 字段不是合法的 HTTP(S) 地址。",
            ),
          )
      }
    _ =>
      Err(
        @driver.manifest_diagnostic(
          config_path, 1, 1, @driver.SJ_MANIFEST_FIELD,
          "注册表配置必须同时提供 api（或 registry）、index 与 download 字段。",
        ),
      )
  }
}

///|
/// 默认官方注册表端点。
fn registry_default_config() -> RegistryConfig {
  {
    api: "https://mooncakes.io",
    index: "https://mooncakes.io/git/index",
    download: "https://download.mooncakes.io",
    legacy_asset_urls: false,
  }
}

///|
/// 规范化 HTTP(S) 端点基地址：去掉尾部斜杠并拒绝非法协议或查询串。
fn normalize_url_base(text : String) -> String? {
  let trimmed = text.trim().to_owned()
  if trimmed.length() == 0 {
    return None
  }
  if !@pub.text_starts_with(trimmed, "http://") &&
    !@pub.text_starts_with(trimmed, "https://") {
    return None
  }
  let scheme_end = if @pub.text_starts_with(trimmed, "https://") { 8 } else { 7 }
  let chars = trimmed.to_array()
  if chars.length() <= scheme_end {
    return None
  }
  let rest = String::from_array(chars[scheme_end:chars.length()])
  for ch in rest.to_array() {
    if ch == '?' || ch == '#' {
      return None
    }
  }
  let initial_chars = rest.to_array()
  let mut rest_end = initial_chars.length()
  while rest_end > 0 && initial_chars[rest_end - 1] == '/' {
    rest_end = rest_end - 1
  }
  let body = String::from_array(initial_chars[0:rest_end])
  if body.length() == 0 {
    return None
  }
  let scheme = String::from_array(chars[0:scheme_end])
  Some(scheme + body)
}

///|
/// 对 URL 路径段进行 RFC 3986 百分号编码。
fn percent_encode_segment(text : String) -> String {
  let builder = StringBuilder()
  for ch in text.to_array() {
    let code = ch.to_int()
    let unreserved = (code >= 65 && code <= 90) ||
      (code >= 97 && code <= 122) ||
      (code >= 48 && code <= 57) || ch == '-' || ch == '.' || ch == '_' ||
      ch == '~'
    if unreserved {
      builder.write_char(ch)
    } else {
      let high = (code >> 4) & 0xF
      let low = code & 0xF
      builder.write_char('%')
      builder.write_char(hex_digit(high))
      builder.write_char(hex_digit(low))
    }
  }
  builder.to_string()
}

///|
fn hex_digit(value : Int) -> Char {
  if value < 10 {
    Char::from_int(('0'.to_int() + value).to_int() + 0)
  } else {
    Char::from_int('A'.to_int() + (value - 10))
  }
}

///|
/// 由模块名分段构造注册表元数据 URL。
fn registry_metadata_url(
  config : RegistryConfig,
  module_name : String,
  version : String?,
) -> String? {
  let segments = @pub.text_split_char(module_name, '/')
  if segments.length() < 2 {
    return None
  }
  let builder = StringBuilder()
  builder.write_string(config.api + "/api/v0/registry/modules/")
  for index, segment in segments {
    if index > 0 {
      builder.write_string("/")
    }
    builder.write_string(percent_encode_segment(segment))
  }
  match version {
    Some(value) => builder.write_string("?version=" + percent_encode_segment(value))
    None => ()
  }
  Some(builder.to_string())
}

///|
/// 构造模块归档下载 URL。
fn registry_archive_url(
  config : RegistryConfig,
  module_name : String,
  version : String,
) -> String? {
  let segments = @pub.text_split_char(module_name, '/')
  if segments.length() < 2 {
    return None
  }
  let owner = segments[0]
  let mut unqual = segments[1]
  for index in 2..<segments.length() {
    unqual = unqual + "/" + segments[index]
  }
  if config.legacy_asset_urls {
    let joined = percent_encode_segment(owner + "/" + unqual + "/" + version)
    return Some(config.download + "/user/" + joined + ".zip")
  }
  Some(
    config.download + "/user/" + percent_encode_segment(owner) + "/" +
    percent_encode_segment(unqual) + "/" + percent_encode_segment(version) +
    ".zip",
  )
}

///|
/// 注册表 HTTP 响应。
priv struct RegistryHttpResponse {
  status : Int32
  location : String
  body : Bytes
}

///|
/// 执行单次 HTTP GET，HTTP 错误按结果返回，网络异常转为文本失败。
fn registry_http_get_once(
  url : String,
) -> Result[RegistryHttpResponse, String] {
  let holder : @ref.Ref[Result[RegistryHttpResponse, String]] = @ref.Ref(
    Err("未执行 HTTP 请求"),
  )
  @async.run_async_main(async fn() {
    try {
      let (response, body) = @http.get(url)
      let mut location = ""
      for key, value in response.headers {
        if key.to_string().to_lower() == "location" {
          location = value
        }
      }
      holder.val = Ok({
        status: response.code,
        location,
        body: body.binary(),
      })
    } catch {
      error => holder.val = Err(error.to_string())
    }
  })
  holder.val
}

///|
/// 发送 GET 请求并跟随最多 5 次 301/302/303/307/308 重定向。
fn registry_http_get(
  url : String,
) -> Result[RegistryHttpResponse, String] {
  let mut current = url
  for _ in 0..<6 {
    let response = match registry_http_get_once(current) {
      Ok(value) => value
      Err(message) => return Err(message)
    }
    let redirect = match response.status {
      301 | 302 | 303 | 307 | 308 => true
      _ => false
    }
    if redirect {
      let next = resolve_redirect_url(current, response.location)
      match next {
        Some(target) => {
          current = target
          continue
        }
        None => return Err("HTTP 重定向缺少可用的 Location 头")
      }
    }
    return Ok(response)
  }
  Err("HTTP 重定向次数超过上限")
}

///|
/// 将 Location 解析为绝对地址；支持站点绝对地址与同源相对地址。
fn resolve_redirect_url(
  base : String,
  location : String,
) -> String? {
  let trimmed = location.trim().to_owned()
  if trimmed.length() == 0 {
    return None
  }
  if @pub.text_starts_with(trimmed, "http://") ||
    @pub.text_starts_with(trimmed, "https://") {
    return Some(trimmed)
  }
  if @pub.text_starts_with(trimmed, "//") {
    let scheme_end = if @pub.text_starts_with(base, "https://") { 8 } else { 7 }
    return Some(String::from_array(base.to_array()[0:scheme_end - 1]) + trimmed)
  }
  let scheme_end = if @pub.text_starts_with(base, "https://") { 8 } else { 7 }
  if trimmed.to_array()[0] == '/' {
    let authority_end = match @pub.text_index_of_char(
      String::from_array(base.to_array()[scheme_end:base.length()]),
      '/',
    ) {
      index if index >= 0 => scheme_end + index
      _ => base.length()
    }
    return Some(
      String::from_array(base.to_array()[0:authority_end]) + trimmed,
    )
  }
  // 相对路径：相对于当前 URL 所在目录。
  let slash = match @pub.text_index_of_char(
    String::from_array(base.to_array()[scheme_end:base.length()]),
    '/',
  ) {
    index if index >= 0 => scheme_end + index
    _ => return Some(base + "/" + trimmed)
  }
  Some(String::from_array(base.to_array()[0:slash + 1]) + trimmed)
}

///|
/// 校验指定期望校验和下的缓存归档。
pub fn check_registry_archive_with_checksum(
  module_name : String,
  version : String,
  expected : String,
) -> Result[ArchiveCheck, @pub.Diagnostic] {
  let path = match registry_archive_path(module_name, version) {
    Some(value) => value
    None =>
      return Err(
        @driver.config_error(
          "注册表缓存路径无法确定：模块名「" + module_name + "」不是 owner/module 形式。",
        ),
      )
  }
  if !@fs.path_exists(path) {
    return Ok(ArchiveCheck::Missing)
  }
  if expected.length() == 0 {
    return Ok(ArchiveCheck::Unverifiable)
  }
  let bytes = try {
    @fs.read_file_to_bytes(path)
  } catch {
    @fs.IOError(message) =>
      return Err(
        @driver.input_error(
          path, @driver.SF_READ_CONFIG, "无法读取缓存归档「" + path + "」：" + message,
        ),
      )
  }
  let actual = @driver.sha256_bytes(bytes)
  if actual == expected.to_lower() {
    Ok(ArchiveCheck::Verified(actual))
  } else {
    Ok(ArchiveCheck::Mismatch(expected, actual))
  }
}

///|
/// 校验注册表缓存归档：优先使用本地元数据缓存，其次本地索引记录比对 SHA-256。
pub fn check_registry_archive(
  module_name : String,
  version : String,
) -> Result[ArchiveCheck, @pub.Diagnostic] {
  let path = match registry_archive_path(module_name, version) {
    Some(value) => value
    None =>
      return Err(
        @driver.config_error(
          "注册表缓存路径无法确定：模块名「" + module_name + "」不是 owner/module 形式。",
        ),
      )
  }
  if !@fs.path_exists(path) {
    return Ok(ArchiveCheck::Missing)
  }
  let expected = match local_registry_release_record(module_name, version) {
    Err(diag) => return Err(diag)
    Ok(Some(release)) =>
      if release.checksum.length() == 0 {
        return Ok(ArchiveCheck::Unverifiable)
      } else {
        release.checksum
      }
    Ok(None) => return Ok(ArchiveCheck::Unverifiable)
  }
  check_registry_archive_with_checksum(module_name, version, expected)
}

///|
/// 读取本地可用的发布记录：先读元数据缓存，再读本地索引。
pub fn local_registry_release_record(
  module_name : String,
  version : String,
) -> Result[RegistryRelease?, @pub.Diagnostic] {
  let cached = match read_cached_registry_release(module_name, version) {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  match cached {
    Some(release) => Ok(Some(release))
    None => {
      let releases = match read_registry_releases(module_name) {
        Ok(value) => value
        Err(diag) => return Err(diag)
      }
      Ok(find_registry_release(releases, version))
    }
  }
}

///|
/// 从 HTTP 元数据读取结果构造发布记录。
pub fn registry_release_from_metadata(
  module_name : String,
  version : String,
  metadata : @json.Json,
  source : String,
) -> Result[RegistryRelease, @pub.Diagnostic] {
  let object = match metadata {
    @json.Json::Object(fields) => fields
    _ =>
      return Err(
        @driver.manifest_diagnostic(
          source, 1, 1, @driver.SJ_MANIFEST_FIELD,
          "注册表元数据响应应为 JSON 对象。",
        ),
      )
  }
  let returned_module = match registry_field_string(object, "module") {
    Some(value) => value
    None =>
      return Err(
        @driver.manifest_diagnostic(
          source, 1, 1, @driver.SJ_MANIFEST_FIELD,
          "注册表元数据缺少 module 字段。",
        ),
      )
  }
  if returned_module != module_name {
    return Err(
      @driver.manifest_diagnostic(
        source, 1, 1, @driver.SJ_MANIFEST_FIELD,
        "注册表返回的模块名「" + returned_module + "」与请求「" + module_name + "」不一致。",
      ),
    )
  }
  let returned_version = match registry_field_string(object, "version") {
    Some(value) => value
    None =>
      return Err(
        @driver.manifest_diagnostic(
          source, 1, 1, @driver.SJ_MANIFEST_FIELD,
          "注册表元数据缺少 version 字段。",
        ),
      )
  }
  if returned_version != version {
    return Err(
      @driver.manifest_diagnostic(
        source, 1, 1, @driver.SJ_MANIFEST_FIELD,
        "注册表返回的版本「" + returned_version + "」与请求「" + version + "」不一致。",
      ),
    )
  }
  let checksum = match registry_field_string(object, "checksum") {
    Some(value) =>
      if value.length() != 64 || !is_hex_text(value) {
        return Err(
          @driver.manifest_diagnostic(
            source, 1, 1, @driver.SJ_MANIFEST_FIELD,
            "注册表元数据为「" + module_name + "@" + version + "」提供了非法 SHA-256 校验和。",
          ),
        )
      } else {
        value.to_lower()
      }
    None =>
      return Err(
        @driver.manifest_diagnostic(
          source, 1, 1, @driver.SJ_MANIFEST_FIELD,
          "注册表元数据缺少 checksum 字段。",
        ),
      )
  }
  let visibility = match registry_field_string(object, "visibility") {
    Some(value) => value
    None => "PUBLIC"
  }
  if visibility == "PRIVATE" {
    return Err(
      @driver.config_error(
        "模块「" + module_name + "@" + version + "」为私有模块，当前环境没有可用的注册表凭据，无法匿名下载。",
      ),
    )
  }
  let dependencies = match registry_field_dependencies(object) {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  Ok({
    module_name,
    version,
    checksum,
    dependencies,
    yanked: registry_field_bool(object, "yanked"),
  })
}

///|
fn is_hex_text(text : String) -> Bool {
  for ch in text.to_array() {
    let lower = if ch >= 'A' && ch <= 'F' {
      ch.to_int() + 32
    } else {
      ch.to_int()
    }
    let digit = (lower >= 48 && lower <= 57) || (lower >= 97 && lower <= 102)
    if !digit {
      return false
    }
  }
  true
}

///|
/// 读取注册表元数据缓存文件路径：`registry/cache/metadata/v1/<api哈希>/<模块哈希>/releases/<版本哈希>.json`。
pub fn registry_metadata_cache_path(
  module_name : String,
  version : String,
) -> Result[String, @pub.Diagnostic] {
  let config = match registry_config() {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  let root = match moon_home_root() {
    Some(home) => @pub.path_join(
      @pub.path_join(@pub.path_join(home, "cache"), "registry"),
      "metadata",
    )
    None =>
      return Err(
        @driver.config_error(
          "无法确定 MoonBit 安装目录，无法定位注册表元数据缓存。",
        ),
      )
  }
  let api_hash = @driver.sha256_text(config.api)
  let module_hash = @driver.sha256_text(module_name)
  let version_hash = @driver.sha256_text(version)
  Ok(
    root + "/v1/" + api_hash + "/" + module_hash + "/releases/" + version_hash +
    ".json",
  )
}

///|
/// 从本地元数据缓存读取发布记录；缓存缺失时返回 None。
fn read_cached_registry_release(
  module_name : String,
  version : String,
) -> Result[RegistryRelease?, @pub.Diagnostic] {
  let path = match registry_metadata_cache_path(module_name, version) {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  if !@fs.path_exists(path) {
    return Ok(None)
  }
  let text = match @driver.read_text_file(path, @driver.SF_READ_CONFIG, "注册表元数据缓存") {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  let parsed = try {
    @json.parse(text)
  } catch {
    _ =>
      return Err(
        @driver.manifest_diagnostic(
          path, 1, 1, @driver.SJ_MANIFEST_SYNTAX,
          "注册表元数据缓存「" + path + "」不是合法 JSON。",
        ),
      )
  }
  match registry_release_from_metadata(module_name, version, parsed, path) {
    Ok(release) => Ok(Some(release))
    Err(diag) => Err(diag)
  }
}

///|
/// 保存注册表元数据缓存：已存在缓存的模块、版本、依赖与校验和必须一致，
/// 仅允许更新撤回状态；写入使用同目录临时文件原子替换。
fn write_cached_registry_release(
  module_name : String,
  version : String,
  metadata : @json.Json,
  release : RegistryRelease,
) -> Result[Unit, @pub.Diagnostic] {
  let path = match registry_metadata_cache_path(module_name, version) {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  let existing = match read_cached_registry_release(module_name, version) {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  match existing {
    Some(cached) => {
      if cached.checksum.to_lower() != release.checksum.to_lower() ||
        cached.dependencies != release.dependencies {
        return Err(
          @driver.config_error(
            "注册表元数据缓存「" + path + "」与远端返回的模块身份不一致：" +
            "已缓存校验和 " + cached.checksum + "，远端 " + release.checksum +
            "；已保留本地缓存并拒绝静默覆盖。",
          ),
        )
      }
    }
    None => ()
  }
  let staging = path + ".tmp-" + @random.uint64().to_string()
  match @driver.write_text_file(staging, @json.Json::stringify(metadata, indent=2) + "\n") {
    Err(diag) => return Err(diag)
    Ok(_) => ()
  }
  match rename_file_replace(staging, path) {
    Err(diag) => {
      let _ = @fs.remove_file(staging) catch { @fs.IOError(_) => () }
      Err(diag)
    }
    Ok(_) => Ok(())
  }
}

///|
/// 元数据模块缓存目录：`cache/registry/metadata/v1/<api哈希>/<模块哈希>`。
fn registry_metadata_module_directory(
  module_name : String,
) -> Result[String, @pub.Diagnostic] {
  let config = match registry_config() {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  let root = match moon_home_root() {
    Some(home) => @pub.path_join(
      @pub.path_join(@pub.path_join(home, "cache"), "registry"),
      "metadata",
    )
    None =>
      return Err(
        @driver.config_error(
          "无法确定 MoonBit 安装目录，无法定位注册表元数据缓存。",
        ),
      )
  }
  let api_hash = @driver.sha256_text(config.api)
  let module_hash = @driver.sha256_text(module_name)
  Ok(root + "/v1/" + api_hash + "/" + module_hash)
}

///|
/// 最新版本缓存路径：`latest.json`，内容为 JSON 版本字符串。
fn registry_latest_cache_path(
  module_name : String,
) -> Result[String, @pub.Diagnostic] {
  let directory = match registry_metadata_module_directory(module_name) {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  Ok(@pub.path_join(directory, "latest.json"))
}

///|
/// 获取指定版本的发布记录：先读元数据缓存；离线或冻结模式再读本地索引，
/// 仍缺失则失败；在线模式访问注册表并刷新缓存，HTTP 失败不回退陈旧索引。
pub fn fetch_registry_release(
  module_name : String,
  version : String,
  offline : Bool,
) -> Result[RegistryRelease, @pub.Diagnostic] {
  fetch_registry_release_internal(module_name, version, offline, false)
}

///|
/// 强制刷新指定版本的发布记录：跳过已有缓存直接访问注册表，
/// 仅允许在线模式调用。
pub fn refresh_registry_release(
  module_name : String,
  version : String,
) -> Result[RegistryRelease, @pub.Diagnostic] {
  fetch_registry_release_internal(module_name, version, false, true)
}

///|
fn fetch_registry_release_internal(
  module_name : String,
  version : String,
  offline : Bool,
  force_refresh : Bool,
) -> Result[RegistryRelease, @pub.Diagnostic] {
  if offline && force_refresh {
    return Err(@driver.config_error("离线或冻结模式禁止刷新注册表元数据。"))
  }
  if !force_refresh {
    let cached = match read_cached_registry_release(module_name, version) {
      Ok(value) => value
      Err(diag) => return Err(diag)
    }
    match cached {
      Some(release) => return Ok(release)
      None => ()
    }
  }
  if offline {
    let releases = match read_registry_releases(module_name) {
      Ok(value) => value
      Err(diag) => return Err(diag)
    }
    match find_registry_release(releases, version) {
      Some(release) => return Ok(release)
      None => ()
    }
    return Err(
      @driver.manifest_diagnostic(
        "<注册表>", 1, 1, @driver.SJ_DEPENDENCY,
        "本地缺少模块「" + module_name + "@" + version +
        "」的注册表元数据缓存与本地索引记录；离线或冻结模式不能访问注册表。已检查：" +
        registry_metadata_cache_path(module_name, version).unwrap_or("<缓存路径不可用>") +
        "、" + registry_index_file(module_name).unwrap_or("<索引路径不可用>") +
        "。请先在线运行 `sun fetch` 或 `sun update`。",
      ),
    )
  }
  let config = match registry_config() {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  let url = match registry_metadata_url(config, module_name, Some(version)) {
    Some(value) => value
    None =>
      return Err(
        @driver.manifest_diagnostic(
          "<注册表>", 1, 1, @driver.SJ_DEPENDENCY,
          "注册表元数据地址无法构造：模块名「" + module_name + "」不是 owner/module 形式。",
        ),
      )
  }
  let response = match registry_http_get(url) {
    Ok(value) => value
    Err(message) =>
      return Err(
        @driver.manifest_diagnostic(
          "<注册表>", 1, 1, @driver.SJ_DEPENDENCY,
          "无法访问注册表元数据「" + url + "」：" + message,
        ),
      )
  }
  if response.status == 404 || response.status == 401 || response.status == 403 {
    return Err(
      @driver.manifest_diagnostic(
        "<注册表>", 1, 1, @driver.SJ_DEPENDENCY,
        "注册表中不存在模块「" + module_name + "@" + version + "」，或无权限访问。",
      ),
    )
  }
  if response.status != 200 {
    return Err(
      @driver.manifest_diagnostic(
        "<注册表>", 1, 1, @driver.SJ_DEPENDENCY,
        "注册表元数据请求返回 HTTP " + response.status.to_string() + "：" + url,
      ),
    )
  }
  let text = try {
    @utf8.decode(response.body)
  } catch {
    _ =>
      return Err(
        @driver.manifest_diagnostic(
          "<注册表>", 1, 1, @driver.SJ_MANIFEST_SYNTAX,
          "注册表元数据响应不是合法 UTF-8 文本。",
        ),
      )
  }
  let parsed = try {
    @json.parse(text)
  } catch {
    _ =>
      return Err(
        @driver.manifest_diagnostic(
          "<注册表>", 1, 1, @driver.SJ_MANIFEST_SYNTAX,
          "注册表元数据响应不是合法 JSON。",
        ),
      )
  }
  let release = match registry_release_from_metadata(module_name, version, parsed, "<注册表>") {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  match write_cached_registry_release(module_name, version, parsed, release) {
    Err(diag) => return Err(diag)
    Ok(_) => ()
  }
  Ok(release)
}

///|
/// 查询模块的最新发布版本：离线时只读取本地索引与元数据缓存。
pub fn query_latest_registry_release(
  module_name : String,
  offline : Bool,
) -> Result[RegistryRelease, @pub.Diagnostic] {
  if offline {
    match read_cached_latest_release(module_name) {
      Err(diag) => return Err(diag)
      Ok(Some(release)) => return Ok(release)
      Ok(None) => ()
    }
    let releases = match read_registry_releases(module_name) {
      Ok(value) => value
      Err(diag) => return Err(diag)
    }
    let latest = latest_release_of(releases)
    return match latest {
      Some(release) => Ok(release)
      None =>
        Err(
          @driver.manifest_diagnostic(
            "<注册表>", 1, 1, @driver.SJ_DEPENDENCY,
            "本地没有模块「" + module_name + "」的最新版本缓存或索引记录；离线模式不能查询注册表。请先在线运行 `sun update`。",
          ),
        )
    }
  }
  let config = match registry_config() {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  let url = match registry_metadata_url(config, module_name, None) {
    Some(value) => value
    None =>
      return Err(
        @driver.manifest_diagnostic(
          "<注册表>", 1, 1, @driver.SJ_DEPENDENCY,
          "注册表元数据地址无法构造：模块名「" + module_name + "」不是 owner/module 形式。",
        ),
      )
  }
  let response = match registry_http_get(url) {
    Ok(value) => value
    Err(message) =>
      return Err(
        @driver.manifest_diagnostic(
          "<注册表>", 1, 1, @driver.SJ_DEPENDENCY,
          "无法访问注册表元数据「" + url + "」：" + message,
        ),
      )
  }
  if response.status == 404 || response.status == 401 || response.status == 403 {
    return Err(
      @driver.manifest_diagnostic(
        "<注册表>", 1, 1, @driver.SJ_DEPENDENCY,
        "注册表中不存在模块「" + module_name + "」，或无权限访问。",
      ),
    )
  }
  if response.status != 200 {
    return Err(
      @driver.manifest_diagnostic(
        "<注册表>", 1, 1, @driver.SJ_DEPENDENCY,
        "注册表元数据请求返回 HTTP " + response.status.to_string() + "：" + url,
      ),
    )
  }
  let text = try {
    @utf8.decode(response.body)
  } catch {
    _ =>
      return Err(
        @driver.manifest_diagnostic(
          "<注册表>", 1, 1, @driver.SJ_MANIFEST_SYNTAX,
          "注册表元数据响应不是合法 UTF-8 文本。",
        ),
      )
  }
  let parsed = try {
    @json.parse(text)
  } catch {
    _ =>
      return Err(
        @driver.manifest_diagnostic(
          "<注册表>", 1, 1, @driver.SJ_MANIFEST_SYNTAX,
          "注册表元数据响应不是合法 JSON。",
        ),
      )
  }
  let object = match parsed {
    @json.Json::Object(fields) => fields
    _ =>
      return Err(
        @driver.manifest_diagnostic(
          "<注册表>", 1, 1, @driver.SJ_MANIFEST_FIELD,
          "注册表元数据响应应为 JSON 对象。",
        ),
      )
  }
  let latest_version = match registry_field_string(object, "version") {
    Some(value) => value
    None =>
      return Err(
        @driver.manifest_diagnostic(
          "<注册表>", 1, 1, @driver.SJ_MANIFEST_FIELD,
          "注册表元数据缺少 version 字段。",
        ),
      )
  }
  let release = match registry_release_from_metadata(
    module_name, latest_version, parsed, "<注册表>",
  ) {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  match write_cached_registry_release(module_name, latest_version, parsed, release) {
    Err(diag) => return Err(diag)
    Ok(_) => ()
  }
  match write_cached_latest_version(module_name, latest_version) {
    Err(diag) => return Err(diag)
    Ok(_) => ()
  }
  Ok(release)
}

///|
/// 读取缓存的模块最新版本对应发布记录。
fn read_cached_latest_release(
  module_name : String,
) -> Result[RegistryRelease?, @pub.Diagnostic] {
  let path = match registry_latest_cache_path(module_name) {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  if !@fs.path_exists(path) {
    return Ok(None)
  }
  let text = match @driver.read_text_file(path, @driver.SF_READ_CONFIG, "最新版本缓存") {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  let parsed = try {
    @json.parse(text)
  } catch {
    _ =>
      return Err(
        @driver.manifest_diagnostic(
          path, 1, 1, @driver.SJ_MANIFEST_SYNTAX,
          "最新版本缓存「" + path + "」不是合法 JSON。",
        ),
      )
  }
  let version = match parsed {
    @json.Json::String(value) => value
    _ =>
      return Err(
        @driver.manifest_diagnostic(
          path, 1, 1, @driver.SJ_MANIFEST_FIELD,
          "最新版本缓存「" + path + "」应为版本字符串。",
        ),
      )
  }
  match read_cached_registry_release(module_name, version) {
    Ok(Some(release)) => Ok(Some(release))
    Ok(None) =>
      match local_registry_release_record(module_name, version) {
        Ok(value) => Ok(value)
        Err(diag) => Err(diag)
      }
    Err(diag) => Err(diag)
  }
}

///|
/// 保存最新版本缓存。
fn write_cached_latest_version(
  module_name : String,
  version : String,
) -> Result[Unit, @pub.Diagnostic] {
  let path = match registry_latest_cache_path(module_name) {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  let staging = path + ".tmp-" + @random.uint64().to_string()
  match @driver.write_text_file(staging, "\"" + @pub.json_escape_text(version) + "\"") {
    Err(diag) => return Err(diag)
    Ok(_) => ()
  }
  match rename_file_replace(staging, path) {
    Err(diag) => {
      let _ = @fs.remove_file(staging) catch { @fs.IOError(_) => () }
      Err(diag)
    }
    Ok(_) => Ok(())
  }
}

///|
fn latest_release_of(releases : Array[RegistryRelease]) -> RegistryRelease? {
  let mut best : RegistryRelease? = None
  for release in releases {
    if release.yanked {
      continue
    }
    best = match best {
      None => Some(release)
      Some(current) =>
        if compare_version_text(release.version, current.version) > 0 {
          Some(release)
        } else {
          Some(current)
        }
    }
  }
  best
}

///|
/// 比较语义化版本：数字段按数值，带预发布后缀的版本低于对应正式版本。
pub fn compare_version_text(left : String, right : String) -> Int {
  let left_parts = version_numeric_parts(left)
  let right_parts = version_numeric_parts(right)
  for index in 0..<3 {
    let a = if index < left_parts.length() { left_parts[index] } else { 0 }
    let b = if index < right_parts.length() { right_parts[index] } else { 0 }
    if a != b {
      return if a < b { -1 } else { 1 }
    }
  }
  let left_suffix = version_suffix(left)
  let right_suffix = version_suffix(right)
  match (left_suffix, right_suffix) {
    (None, None) => 0
    (Some(_), None) => -1
    (None, Some(_)) => 1
    (Some(a), Some(b)) => @pub.lexical_compare_text(a, b)
  }
}

///|
fn version_numeric_parts(version : String) -> Array[Int] {
  let chars = version.to_array()
  let mut end = chars.length()
  for index in 0..<chars.length() {
    if chars[index] == '-' || chars[index] == '+' {
      end = index
      break
    }
  }
  let body = String::from_array(chars[0:end])
  let parts : Array[Int] = []
  for segment in @pub.text_split_char(body, '.') {
    let mut value = 0
    for ch in segment.to_array() {
      if ch >= '0' && ch <= '9' {
        value = value * 10 + (ch.to_int() - '0'.to_int())
      }
    }
    parts.push(value)
  }
  parts
}

///|
fn version_suffix(version : String) -> String? {
  let chars = version.to_array()
  for index, ch in chars {
    if ch == '-' {
      return Some(String::from_array(chars[index + 1:chars.length()]))
    }
  }
  None
}

///|
/// 下载或复用已校验的注册表归档，并返回归档路径。
/// 已有缓存必须通过校验和核验；下载先写入同目录临时文件，校验通过后原子替换。
pub fn ensure_registry_archive(
  module_name : String,
  version : String,
  expected_checksum : String,
  offline : Bool,
) -> Result[String, @pub.Diagnostic] {
  let cache_path = match registry_archive_path(module_name, version) {
    Some(value) => value
    None =>
      return Err(
        @driver.config_error(
          "注册表缓存路径无法确定：模块名「" + module_name + "」不是 owner/module 形式。",
        ),
      )
  }
  match check_registry_archive_with_checksum(module_name, version, expected_checksum) {
    Err(diag) => return Err(diag)
    Ok(ArchiveCheck::Verified(_)) => return Ok(cache_path)
    Ok(ArchiveCheck::Mismatch(expected, actual)) =>
      return Err(archive_mismatch_diagnostic(module_name, version, expected, actual))
    Ok(ArchiveCheck::Unverifiable) =>
      return Err(
        @driver.manifest_diagnostic(
          "<注册表>", 1, 1, @driver.SJ_DEPENDENCY,
          "注册表缓存归档「" + module_name + "@" + version + "」缺少可用校验和，无法验证。",
        ),
      )
    Ok(ArchiveCheck::Missing) => ()
  }
  if offline {
    return Err(
      @driver.manifest_diagnostic(
        "<注册表>", 1, 1, @driver.SJ_DEPENDENCY,
        "本地缺少模块「" + module_name + "@" + version +
        "」的缓存归档「" + cache_path + "」，当前为离线或冻结模式，不能下载。",
      ),
    )
  }
  let config = match registry_config() {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  let url = match registry_archive_url(config, module_name, version) {
    Some(value) => value
    None =>
      return Err(
        @driver.manifest_diagnostic(
          "<注册表>", 1, 1, @driver.SJ_DEPENDENCY,
          "注册表归档地址无法构造：模块名「" + module_name + "」不是 owner/module 形式。",
        ),
      )
  }
  let response = match registry_http_get(url) {
    Ok(value) => value
    Err(message) =>
      return Err(
        @driver.manifest_diagnostic(
          "<注册表>", 1, 1, @driver.SJ_DEPENDENCY,
          "无法下载注册表归档「" + url + "」：" + message,
        ),
      )
  }
  if response.status == 404 {
    return Err(
      @driver.manifest_diagnostic(
        "<注册表>", 1, 1, @driver.SJ_DEPENDENCY,
        "注册表归档不存在：模块「" + module_name + "@" + version + "」，地址 " + url,
      ),
    )
  }
  if response.status != 200 {
    return Err(
      @driver.manifest_diagnostic(
        "<注册表>", 1, 1, @driver.SJ_DEPENDENCY,
        "注册表归档下载返回 HTTP " + response.status.to_string() + "：" + url,
      ),
    )
  }
  let actual = @driver.sha256_bytes(response.body)
  if actual != expected_checksum.to_lower() {
    return Err(archive_mismatch_diagnostic(module_name, version, expected_checksum, actual))
  }
  let staging = cache_path + ".download-" + @random.uint64().to_string()
  match @driver.write_binary_file(staging, response.body) {
    Err(diag) => return Err(diag)
    Ok(_) => ()
  }
  match rename_file_replace(staging, cache_path) {
    Err(diag) => {
      let _ = @fs.remove_file(staging) catch { @fs.IOError(_) => () }
      return Err(diag)
    }
    Ok(_) => ()
  }
  Ok(cache_path)
}

///|
/// 原子替换文件：先尝试删除目标（若存在），再重命名暂存文件。
fn rename_file_replace(source : String, target : String) -> Result[Unit, @pub.Diagnostic] {
  let holder : @ref.Ref[Result[Unit, @pub.Diagnostic]] = @ref.Ref(
    Err(@driver.input_error(target, @driver.SF_WRITE_OUTPUT, "未执行文件替换")),
  )
  @async.run_async_main(async fn() {
    try {
      @afs.mkdir(@pub.path_parent(target), recursive=true, allow_existing=true)
      @afs.rename(source, target, replace=true)
      holder.val = Ok(())
    } catch {
      error =>
        holder.val = Err(
          @driver.input_error(
            target, @driver.SF_WRITE_OUTPUT,
            "无法把暂存文件发布到「" + target + "」：" + error.to_string(),
          ),
        )
    }
  })
  holder.val
}

///|
/// 原子替换目录：先删除目标，再把暂存目录重命名到目标。
fn rename_directory_replace(source : String, target : String) -> Result[Unit, @pub.Diagnostic] {
  let holder : @ref.Ref[Result[Unit, @pub.Diagnostic]] = @ref.Ref(
    Err(@driver.input_error(target, @driver.SF_WRITE_OUTPUT, "未执行目录替换")),
  )
  @async.run_async_main(async fn() {
    try {
      @afs.rename(source, target, replace=true)
      holder.val = Ok(())
    } catch {
      error =>
        holder.val = Err(
          @driver.input_error(
            target, @driver.SF_WRITE_OUTPUT,
            "无法发布目录「" + target + "」：" + error.to_string(),
          ),
        )
    }
  })
  holder.val
}

///|
/// 从校验通过的 ZIP 归档读取条目并返回（相对路径，内容）。
fn read_archive_entries(archive_path : String) -> Result[Array[(String, Bytes)], @pub.Diagnostic] {
  let bytes = try {
    @fs.read_file_to_bytes(archive_path)
  } catch {
    @fs.IOError(message) =>
      return Err(
        @driver.input_error(
          archive_path, @driver.SF_READ_CONFIG,
          "无法读取归档「" + archive_path + "」：" + message,
        ),
      )
  }
  let archive = try {
    @zip.read_all(bytes, limits=@zip.ReadLimits(max_package_bytes=64 * 1024 * 1024))
  } catch {
    error =>
      return Err(
        @driver.input_error(
          archive_path, @driver.SF_READ_CONFIG,
          "无法解析归档「" + archive_path + "」：" + error.to_string(),
        ),
      )
  }
  let entries : Array[(String, Bytes)] = []
  for entry in archive.entries() {
    let name = entry.name()
    if @pub.text_ends_with(name, "/") {
      continue
    }
    let data = entry.data().to_owned()
    entries.push((name, data))
  }
  Ok(entries)
}

///|
/// 校验 ZIP 条目的相对路径安全性（禁止绝对路径与 `..` 段）。
fn validate_archive_entry_name(name : String) -> Result[String, @pub.Diagnostic] {
  let normalized = @pub.normalize_slashes(name)
  if normalized.length() == 0 || @pub.text_starts_with(normalized, "/") {
    return Err(
      @driver.config_error("归档条目「" + name + "」使用了非法路径或绝对路径。"),
    )
  }
  let chars = normalized.to_array()
  if chars.length() >= 2 && chars[1] == ':' {
    return Err(
      @driver.config_error("归档条目「" + name + "」不能包含 Windows 盘符。"),
    )
  }
  let segments = @pub.text_split_char(normalized, '/')
  for segment in segments {
    if segment == ".." || segment == "." || segment.length() == 0 {
      return Err(
        @driver.config_error("归档条目「" + name + "」包含非法路径段。"),
      )
    }
    if segment.contains(":") {
      return Err(
        @driver.config_error("归档条目「" + name + "」包含非法盘符字符。"),
      )
    }
  }
  Ok(normalized)
}

///|
/// 解压归档到指定目录（调用方保证目录不存在或为空）。
fn extract_archive_to_directory(
  archive_path : String,
  destination : String,
) -> Result[Unit, @pub.Diagnostic] {
  let entries = match read_archive_entries(archive_path) {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  match @driver.ensure_directory(destination) {
    Err(diag) => return Err(diag)
    Ok(_) => ()
  }
  for entry in entries {
    let (raw_name, data) = entry
    let name = match validate_archive_entry_name(raw_name) {
      Ok(value) => value
      Err(diag) => return Err(diag)
    }
    let file_path = @pub.path_join(destination, name)
    match @driver.write_binary_file(file_path, data) {
      Err(diag) => return Err(diag)
      Ok(_) => ()
    }
  }
  Ok(())
}

///|
/// 把已校验归档原子安装到 `.mooncakes/<所有者>/<模块>`。
/// 现有安装目录在替换时保留备份，失败则回滚到备份。
pub fn install_registry_module(
  project_root : String,
  module_name : String,
  version : String,
  archive_path : String,
) -> Result[String, @pub.Diagnostic] {
  let segments = @pub.text_split_char(module_name, '/')
  if segments.length() < 2 {
    return Err(
      @driver.config_error(
        "安装目录无法确定：模块名「" + module_name + "」不是 owner/module 形式。",
      ),
    )
  }
  let cakes_root = @pub.path_join(project_root, ".mooncakes")
  let owner = segments[0]
  let mut unqual = segments[1]
  for index in 2..<segments.length() {
    unqual = unqual + "/" + segments[index]
  }
  let owner_dir = @pub.path_join(cakes_root, owner)
  let target = @pub.path_join(owner_dir, unqual)
  match @driver.ensure_directory(owner_dir) {
    Err(diag) => return Err(diag)
    Ok(_) => ()
  }
  // 安装暂存目录与目标位于同一父目录，确保重命名原子生效。
  let parent = @pub.path_parent(target)
  match @driver.ensure_directory(parent) {
    Err(diag) => return Err(diag)
    Ok(_) => ()
  }
  let staging = target + ".staging-" + @random.uint64().to_string()
  match @driver.remove_directory_tree(staging) {
    Err(diag) => return Err(diag)
    Ok(_) => ()
  }
  match extract_archive_to_directory(archive_path, staging) {
    Err(diag) => {
      let _ = @driver.remove_directory_tree(staging)
      return Err(diag)
    }
    Ok(_) => ()
  }
  let manifest_path = @pub.path_join(staging, "moon.mod")
  if !@fs.path_exists(manifest_path) {
    let _ = @driver.remove_directory_tree(staging)
    return Err(
      @driver.config_error(
        "归档「" + archive_path + "」解压后缺少 moon.mod，无法作为模块安装，已回滚。",
      ),
    )
  }
  let manifest = match load_moon_module_manifest(manifest_path) {
    Ok(value) => value
    Err(diag) => {
      let _ = @driver.remove_directory_tree(staging)
      return Err(diag)
    }
  }
  if manifest.name != module_name {
    let _ = @driver.remove_directory_tree(staging)
    return Err(
      @driver.manifest_diagnostic(
        manifest_path, 1, 1, @driver.SJ_DEPENDENCY,
        "归档模块名为「" + manifest.name + "」，与请求「" + module_name +
        "」不一致，已回滚。",
      ),
    )
  }
  if manifest.version.length() > 0 && manifest.version != version {
    let _ = @driver.remove_directory_tree(staging)
    return Err(
      @driver.manifest_diagnostic(
        manifest_path, 1, 1, @driver.SJ_DEPENDENCY,
        "归档模块版本为「" + manifest.version + "」，与请求「" + version +
        "」不一致，已回滚。",
      ),
    )
  }
  let backup : String? = if @fs.path_exists(target) {
    let backup_path = target + ".backup-" + @random.uint64().to_string()
    match @driver.remove_directory_tree(backup_path) {
      Err(diag) => {
        let _ = @driver.remove_directory_tree(staging)
        return Err(diag)
      }
      Ok(_) => ()
    }
    let holder : @ref.Ref[Result[Unit, String]] = @ref.Ref(Err("未执行备份"))
    @async.run_async_main(async fn() {
      try {
        @afs.rename(target, backup_path, replace=true)
        holder.val = Ok(())
      } catch {
        error => holder.val = Err(error.to_string())
      }
    })
    match holder.val {
      Err(message) => {
        let _ = @driver.remove_directory_tree(staging)
        return Err(
          @driver.input_error(
            target, @driver.SF_WRITE_OUTPUT,
            "无法备份已有安装目录「" + target + "」：" + message,
          ),
        )
      }
      Ok(_) => Some(backup_path)
    }
  } else {
    None
  }
  let publish = rename_directory_replace(staging, target)
  match publish {
    Ok(_) => {
      match backup {
        Some(backup_path) => {
          let _ = @driver.remove_directory_tree(backup_path)
        }
        None => ()
      }
      Ok(target)
    }
    Err(diag) => {
      let _ = @driver.remove_directory_tree(staging)
      match backup {
        Some(backup_path) => {
          let restore = rename_directory_replace(backup_path, target)
          let _ = restore
        }
        None => ()
      }
      Err(diag)
    }
  }
}

///|
/// 清理已安装的注册表模块目录。
pub fn remove_installed_module(
  project_root : String,
  module_name : String,
) -> Result[Unit, @pub.Diagnostic] {
  let segments = @pub.text_split_char(module_name, '/')
  if segments.length() < 2 {
    return Err(
      @driver.config_error(
        "移除路径无法确定：模块名「" + module_name + "」不是 owner/module 形式。",
      ),
    )
  }
  let owner = segments[0]
  let mut unqual = segments[1]
  for index in 2..<segments.length() {
    unqual = unqual + "/" + segments[index]
  }
  let target = @pub.path_join(
    @pub.path_join(@pub.path_join(project_root, ".mooncakes"), owner),
    unqual,
  )
  if @fs.path_exists(target) {
    return @driver.remove_directory_tree(target)
  }
  Ok(())
}

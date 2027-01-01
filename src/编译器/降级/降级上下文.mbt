///|
/// 降级上下文：检查器状态构造与错误类型命名辅助。

fn new_lower_ctx(
  module : Module,
  source_file : String,
  package_aliases : Map[String, String],
  package_member_aliases : Map[String, String],
) -> LowerCtx {
  {
    module,
    struct_ids: Map([]),
    enum_ids: Map([]),
    aliases: Map([]),
    error_ids: Map([]),
    struct_fields: Map([]),
    struct_field_types: Map([]),
    enum_variants: Map([]),
    enum_variant_tags: Map([]),
    enum_variant_owner: Map([]),
    enum_variant_fields: Map([]),
    variant_fields_by_type: Map([]),
    ctor_owner: Map([]),
    ctor_tag: Map([]),
    ctor_fields: Map([]),
    impl_methods: Map([]),
    trait_impl_methods: Map([]),
    funcs: Map([]),
    linked_signatures: Map([]),
    linked_stubs: Map([]),
    linked_values: Map([]),
    linked_value_stubs: Map([]),
    struct_decls: Map([]),
    enum_decls: Map([]),
    specialized_structs: Map([]),
    specialized_enums: Map([]),
    specialized_type_base: Map([]),
    layout_package: Map([]),
    specialized_type_args: Map([]),
    specialized_enum_payload_types: Map([]),
    checked_semantic_types: Map([]),
    checked_semantic_errors: Map([]),
    checked_function_types: Map([]),
    checked_enum_constructs: Map([]),
    checked_struct_constructs: Map([]),
    generic_sources: Map([]),
    imported_types: Map([]),
    type_reexports: Map([]),
    value_reexports: Map([]),
    required_link_symbols: Map([]),
    type_context_package: "",
    specialization_types: Map([]),
    specialized_functions: Map([]),
    checked_calls: Map([]),
    current_package_path: "",
    generic_params: Map([]),
    globals: Map([]),
    const_int_values: Map([]),
    const_inits: Map([]),
    diagnostics: [],
    source_file,
    package_aliases,
    all_package_aliases: Map([]),
    package_member_aliases,
    checked_types: Map([]),
    checked_errors: Map([]),
    enum_payload_types: Map([]),
    enum_payload_types_by_owner: Map([]),
    ignore_checked_metadata: false,
    current_fallible: false,
    current_ret: @ir.TUnit,
    current_errors: [],
    error_captures: [],
    fold_contexts: [],
    boxed_vars: Map([]),
    local_call_targets: [],
    trait_names: Map([]),
    trait_function_decls: Map([]),
    active_trait_instantiations: [],
    trait_methods: Map([]),
    trait_specialized: Map([]),
    trait_default_sources: Map([]),
    specialize_arg_maps: Map([]),
    hasher_layout: @ir.TypeId::from_int(-1),
    untyped_error_layout: @ir.TypeId::from_int(-1),
    current_hidden_env: @ir.ValueId::from_int(-1),
    current_function_name: "",
    iter_struct_elems: {},
    active_loops: [],
    active_cleanup_depth: 0,
    temp_id: 0,
    assertions_enabled: true,
    instrument_frames: true,
    honor_intrinsic: false,
    exit_code_limit: 255,
    runtime_names: Map([]),
    arch: "x86_64",
    refined_runtime: Map([]),
    refined_inner: Map([]),
    refined_mode: Map([]),
  }
}

fn LowerCtx::is_error_owner(self : LowerCtx, id : @ir.TypeId) -> Bool {
  for name in self.error_ids.keys() {
    if self.error_ids.get(name) is Some(found) && found == id {
      return true
    }
  }
  false
}

fn stable_error_name_hash(name : String) -> Int {
  let chars = name.to_array()
  let mut hash = 5381
  for i in 0..<chars.length() {
    let code = chars[i].to_int()
    hash = ((hash * 33) % 999983 + (code % 251) + 1) % 999983
  }
  if hash < 0 {
    hash = 0 - hash
  }
  if hash == 0 {
    1
  } else {
    hash
  }
}

fn LowerCtx::error_owner_name(self : LowerCtx, id : @ir.TypeId) -> String {
  let mut short = ""
  let mut canonical = ""
  for name in self.error_ids.keys() {
    if self.error_ids.get(name) is Some(found) && found == id {
      if name.contains("::") {
        canonical = name
      } else {
        short = name
      }
    }
  }
  if canonical.length() > 0 {
    return canonical
  }
  if short.length() > 0 {
    if self.current_package_path.length() > 0 {
      return self.current_package_path + "::" + short
    }
    return short
  }
  ""
}

fn LowerCtx::error_variant_code(self : LowerCtx, owner : @ir.TypeId, tag : Int) -> Int {
  let name = self.error_owner_name(owner)
  let base = stable_error_name_hash(name)
  base * 64 + tag
}

/// 后端接口单元测试：使用直接构造的中间表示模块，覆盖后端接口。

fn backend_test_module() -> @ir.Module {
  let builder = @ir.new_func_builder("入口", "sunlot_入口", @ir.CInternal)
  builder.set_return_type(@ir.ty_i32())
  let value = builder.new_value(@ir.ty_i32())
  builder.emit(@ir.instr_const_int(value, 0L))
  builder.emit(@ir.instr_return(value))
  let module = @ir.new_module("后端接口测试")
  ignore(module.add_function(builder.finish()))
  { ..module, entry_func: 0 }
}

test "后端接口：按公共目标枚举生成 ELF64" {
  let module = backend_test_module()
  match 编译到目标(module, @pub.Target::LinuxX86_64) {
    Ok(bytes) => {
      assert_true(bytes.length() > 64)
      assert_true(bytes[0].to_int() == 0x7F)
      assert_true(bytes[18].to_int() == 62)
    }
    Err(diagnostics) => abort(diagnostics[0].message)
  }
}

test "后端接口：未注册的 Wasm 目标在生成前拒绝" {
  match 编译到目标(backend_test_module(), @pub.Target::Wasm32) {
    Ok(_) => assert_true(false)
    Err(diagnostics) => {
      assert_true(diagnostics.length() == 1)
      assert_true(diagnostics[0].code == "SB1001")
    }
  }
}

test "后端接口：显式校验入口拒绝非法模块" {
  match 校验并编译到目标(@ir.new_module(""), @pub.Target::LinuxX86_64) {
    Ok(_) => assert_true(false)
    Err(diagnostics) => {
      assert_true(diagnostics.length() == 1)
      assert_true(diagnostics[0].code == "SI1001")
    }
  }
}

test "后端注册表：原生后端、能力矩阵与产物摘要" {
  assert_true(可用后端枚举() == [@pub.canonical_backend_name()])
  let backend = match 查找后端(@pub.canonical_backend_name()) {
    Ok(value) => value
    Err(_) => abort("原生后端未注册")
  }
  assert_true(backend.后端能力.能力版本 == "1.0")
  let listed = 列出后端()
  assert_true(listed.length() >= 1)
  assert_true(listed[0].后端标识 == @pub.canonical_backend_name())
  match 查找后端("不存在") {
    Ok(_) => assert_true(false)
    Err(diag) => assert_true(diag.code == "SF1001")
  }
  let input : BackendInput = {
    模块: backend_test_module(),
    目标: @pub.Target::LinuxX86_64,
    配置: { 优化级别: 0, 调试信息: false, 栈映射: false, 源位置元数据: false },
  }
  match 生成产物(backend, input) {
    Ok(artifact) => {
      assert_true(artifact.目标格式 == "ELF64")
      assert_true(artifact.架构 == "x86_64")
      assert_true(artifact.产物摘要.length() == 64)
      assert_true(artifact.产物字节流.length() > 64)
    }
    Err(diagnostics) => abort(diagnostics[0].message)
  }
}

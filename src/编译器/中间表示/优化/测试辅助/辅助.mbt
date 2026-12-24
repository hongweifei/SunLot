/// 优化包测试共享辅助：模块构造、校验、计数与块查找。

pub fn 优化测试校验通过(m : @ir.Module) -> Unit raise {
  let result = @verify.校验(m)
  if !result.通过 {
    let message = if result.诊断列表.length() > 0 {
      result.诊断列表[0].message
    } else {
      "校验失败"
    }
    fail(message)
  }
}

pub fn 优化测试单函数模块(func : @ir.Function) -> @ir.Module {
  let m = @ir.new_module("阶段二")
  ignore(m.add_function(func))
  m.with_entry(0)
}

pub fn 优化测试计数(func : @ir.Function, kind_name : String) -> Int {
  let mut count = 0
  for block in func.blocks {
    for instr in block.instrs {
      if @ir.kind_name(instr.kind) == kind_name {
        count = count + 1
      }
    }
  }
  count
}

pub fn 优化测试查找块(func : @ir.Function, label : String) -> Int {
  for i, block in func.blocks {
    if block.label == label {
      return i
    }
  }
  -1
}

pub fn 优化测试空函数(name : String, symbol : String) -> @ir.Function {
  let b = @ir.new_func_builder(name, symbol, @ir.CInternal)
  b.set_return_type(@ir.TUnit)
  b.emit(@ir.instr_return_unit())
  b.finish()
}

///|
/// 驱动层中间表示转储：阶段区段头、函数过滤、校验门禁与文件写出。

///|
/// 返回阶段标识的规范名称。
fn ir_dump_stage_name(stage : @driver.IrDumpStage) -> String {
  match stage {
    @driver.IrDumpStage::Lowered => "lowered"
    @driver.IrDumpStage::Merged => "merged"
    @driver.IrDumpStage::Linked => "linked"
    @driver.IrDumpStage::Optimized => "optimized"
    @driver.IrDumpStage::Final => "final"
    @driver.IrDumpStage::All => "all"
  }
}

///|
/// 判断当前选项是否选择给定阶段。
fn ir_dump_stage_selected(
  options : @driver.Options,
  stage : @driver.IrDumpStage,
) -> Bool {
  match options.dump_ir {
    None => false
    Some(@driver.IrDumpStage::All) => true
    Some(value) => value == stage
  }
}

///|
/// 判断模块是否存在名称或符号匹配过滤条件的函数。
fn module_has_dump_function(md : @ir.Module, target : String) -> Bool {
  for func in md.functions {
    if func.name == target || func.symbol == target {
      return true
    }
  }
  false
}

///|
/// 校验并追加指定阶段的模块转储；未命中过滤条件时不输出区段。
fn append_ir_stage_dump(
  sections : Array[String],
  options : @driver.Options,
  stage : @driver.IrDumpStage,
  owner_label : String,
  md : @ir.Module,
) -> Result[Unit, Array[@pub.Diagnostic]] {
  if !ir_dump_stage_selected(options, stage) {
    return Ok(())
  }
  let verification = @verify.校验(md)
  if !verification.通过 {
    return Err(verification.诊断列表)
  }
  match options.dump_ir_function {
    Some(target) =>
      if !module_has_dump_function(md, target) {
        return Ok(())
      }
    None => ()
  }
  let body = @ir.dump_module_filtered(md, options.dump_ir_function)
  let header = "==== IR 阶段：" + ir_dump_stage_name(stage) + "：" + owner_label +
    " ====\n"
  sections.push(header + body)
  Ok(())
}

///|
/// 为选中的工程模块添加外层标题并追加其阶段区段。
fn append_module_dump_sections(
  all_sections : Array[String],
  module_name : String,
  module_sections : Array[String],
) -> Unit {
  if module_sections.length() == 0 {
    return
  }
  all_sections.push("######## 模块 " + module_name + " ########\n")
  for section in module_sections {
    all_sections.push(section)
  }
}

///|
/// 拼接全部阶段区段文本。
fn ir_dump_sections_text(sections : Array[String]) -> String {
  let builder = StringBuilder()
  for section in sections {
    builder.write_string(section)
  }
  builder.to_string()
}

///|
/// 按 `--ir-out` 写出或从标准输出返回 IR 转储文本。
fn finish_ir_dump_outcome(
  options : @driver.Options,
  sections : Array[String],
) -> CommandOutcome {
  let text = ir_dump_sections_text(sections)
  match options.ir_out {
    Some(path) =>
      match @driver.write_text_file(path, text) {
        Ok(_) => success_outcome("")
        Err(diag) => finalize_outcome(failure_outcome(diag), Map([]))
      }
    None => success_outcome(text)
  }
}

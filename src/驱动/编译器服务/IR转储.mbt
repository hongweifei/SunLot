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
/// 返回具体阶段在固定输出顺序中的下标；`all` 不直接对应单个区段。
fn ir_dump_stage_index(stage : @driver.IrDumpStage) -> Int {
  match stage {
    @driver.IrDumpStage::Lowered => 0
    @driver.IrDumpStage::Merged => 1
    @driver.IrDumpStage::Linked => 2
    @driver.IrDumpStage::Optimized => 3
    @driver.IrDumpStage::Final => 4
    @driver.IrDumpStage::All => -1
  }
}

fn ir_dump_stage_by_index(index : Int) -> @driver.IrDumpStage {
  match index {
    0 => @driver.IrDumpStage::Lowered
    1 => @driver.IrDumpStage::Merged
    2 => @driver.IrDumpStage::Linked
    3 => @driver.IrDumpStage::Optimized
    _ => @driver.IrDumpStage::Final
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
/// 单个模块的阶段转储收集器：按阶段下标暂存已命中区段与单条未找到提示，
/// 待整个模块流水线结束后按固定阶段顺序统一输出，避免多包降级时重复区段头。
priv struct IrDumpCollector {
  matched : Array[Array[String]]
  fallback : Array[String?]
}

///|
/// 创建空阶段转储收集器。
fn new_ir_dump_collector() -> IrDumpCollector {
  let matched : Array[Array[String]] = []
  let fallback : Array[String?] = []
  for _ in 0..<5 {
    matched.push([])
    fallback.push(None)
  }
  { matched, fallback }
}

///|
/// 校验并记录指定阶段的模块转储；过滤未命中时先记录确定性提示，若同阶段
/// 其他模块命中则丢弃提示，若整个阶段均未命中则输出一条区段头与提示。
fn append_ir_stage_dump(
  collector : IrDumpCollector,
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
  let header = "==== IR 阶段：" + ir_dump_stage_name(stage) + "：" + owner_label +
    " ====\n"
  let stage_index = ir_dump_stage_index(stage)
  match options.dump_ir_function {
    Some(target) =>
      if module_has_dump_function(md, target) {
        let body = @ir.dump_module_filtered(md, Some(target))
        if stage_index >= 0 && stage_index < collector.matched.length() {
          collector.matched[stage_index].push(header + body)
        }
      } else if stage_index >= 0 && stage_index < collector.fallback.length() &&
        collector.fallback[stage_index] is None {
        collector.fallback[stage_index] = Some(
          header + "（未找到函数：" + target + "）\n",
        )
      }
    None => {
      let body = @ir.dump_module_filtered(md, None)
      if stage_index >= 0 && stage_index < collector.matched.length() {
        collector.matched[stage_index].push(header + body)
      }
    }
  }
  Ok(())
}

///|
/// 按固定阶段顺序把收集到的区段写入模块区段列表；选中但全程无命中的阶段
/// 输出单条区段头与“未找到函数”提示。
fn flush_ir_dump_collector(
  collector : IrDumpCollector,
  options : @driver.Options,
  sections : Array[String],
) -> Unit {
  for index in 0..<5 {
    let stage = ir_dump_stage_by_index(index)
    if !ir_dump_stage_selected(options, stage) {
      continue
    }
    if collector.matched[index].length() > 0 {
      for section in collector.matched[index] {
        sections.push(section)
      }
    } else {
      match collector.fallback[index] {
        Some(notice) => sections.push(notice)
        None => ()
      }
    }
  }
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
/// 按 `--ir-out` 写出或返回 IR 转储文本。
fn finish_ir_dump(
  options : @driver.Options,
  sections : Array[String],
) -> Result[String, @pub.Diagnostic] {
  let text = ir_dump_sections_text(sections)
  match options.ir_out {
    Some(path) => match @driver.write_text_file(path, text) {
      Ok(_) => Ok("")
      Err(diag) => Err(diag)
    }
    None => Ok(text)
  }
}

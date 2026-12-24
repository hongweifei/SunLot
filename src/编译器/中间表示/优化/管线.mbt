/// 优化管线与遍管理器。
///
/// 管线顺序固定，按配置执行若干轮直至无变化或达到安全迭代上界；
/// 每轮前后执行校验门禁，每遍后按效应声明失效分析缓存。

/// 执行单个优化遍；不负责结果校验与缓存失效。
pub fn execute_optimization_pass(
  module : Module,
  kind : PassKind,
  cache : AnalysisCache,
) -> Bool {
  match kind {
    ConstantFolding => fold_module(module)
    ValueSimplification => simplify_values_module(module)
    GlobalValueNumbering => eliminate_gvn_module(module)
    LoopInvariantCodeMotion => hoist_loop_invariants_module(module, cache)
    LoopUnswitching => unswitch_loops_module(module)
    SlotPromotion => promote_slots_module(module)
    LoopUnrolling => unroll_loops_module(module)
    InductionStrengthReduction => strength_reduce_loops_module(module)
    AggregateScalarization => scalarize_aggregates_module(module)
    FieldMemoryOptimization => optimize_field_memory_module(module)
    DeadStoreElimination => eliminate_dead_stores_module(module)
    DeadCodeElimination => eliminate_dead_module(module)
    CfgSimplification => simplify_cfg_module(module)
    ReferenceOptimization => eliminate_references_module(module)
    Inlining => {
      let graph = cache.call_graph(module)
      inline_module_with_graph(module, graph)
    }
    DeadFunctionElimination => eliminate_dead_functions_module(module)
    DeadGlobalElimination => eliminate_dead_globals_module(module)
  }
}

fn verification_error_text(module : Module, stage : String) -> String? {
  let _ = stage
  let result = @verify.校验(module)
  if result.通过 {
    None
  } else if result.诊断列表.length() > 0 {
    Some(result.诊断列表[0].message)
  } else {
    Some("中间表示校验失败（" + stage + "）。")
  }
}

/// 运行完整优化管线并返回确定性报告；任何校验门禁失败返回错误文本。
pub fn run_optimization_pipeline(
  module : Module,
  config : OptimizationConfig,
) -> Result[OptimizationReport, String] {
  match verification_error_text(module, "优化前") {
    Some(message) => return Err(message)
    None => ()
  }
  let descriptors = pipeline_descriptors(config)
  let cache = new_analysis_cache(module)
  let passes : Array[PassReport] = []
  let trace : Array[String] = []
  if descriptors.length() == 0 {
    match verification_error_text(module, "优化后") {
      Some(message) => return Err(message)
      None => ()
    }
    return Ok({
      changed: false,
      rounds: 0,
      converged: true,
      verification_passed: true,
      passes,
      trace,
    })
  }
  let max_iterations = if config.max_iterations < 1 {
    1
  } else {
    config.max_iterations
  }
  let mut round = 0
  let mut changed_any = false
  let mut converged = false
  while round < max_iterations {
    round = round + 1
    let mut round_changed = false
    for descriptor in descriptors {
      let changed = execute_optimization_pass(module, descriptor.kind, cache)
      passes.push({
        kind: descriptor.kind,
        name: descriptor.name,
        round,
        changed,
      })
      if config.trace {
        trace.push(
          "第" + round.to_string() + "轮 " + descriptor.name +
          (if changed { "：变化" } else { "：无变化" }),
        )
      }
      if changed {
        round_changed = true
        changed_any = true
        cache.invalidate(descriptor.effects)
        if config.verify_each_pass {
          match verification_error_text(
            module,
            "第" + round.to_string() + "轮 " + descriptor.name,
          ) {
            Some(message) => return Err(message)
            None => ()
          }
        }
      }
    }
    if !round_changed {
      converged = true
      break
    }
  }
  if !converged && config.trace {
    trace.push("达到最大迭代次数 " + max_iterations.to_string() + "。")
  }
  match verification_error_text(module, "优化后") {
    Some(message) => return Err(message)
    None => ()
  }
  Ok({
    changed: changed_any,
    rounds: round,
    converged,
    verification_passed: true,
    passes,
    trace,
  })
}

/// 以指定配置优化模块；失败返回带阶段的错误文本。
pub fn optimize_module_with_config(
  module : Module,
  config : OptimizationConfig,
) -> Result[OptimizationReport, String] {
  run_optimization_pipeline(module, config)
}

/// 以默认配置优化模块；校验或内部错误时中止进程。
pub fn optimize_module(module : Module) -> Unit {
  match run_optimization_pipeline(module, default_optimization_config()) {
    Ok(_) => ()
    Err(message) => abort(message)
  }
}

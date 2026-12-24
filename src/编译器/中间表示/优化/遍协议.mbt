/// 优化遍协议：遍标识、效应声明、配置与运行报告。
///
/// 遍顺序固定为常量折叠、值化简、全局值编号、循环不变外提、循环不变分支外提、
/// 槽位提升、有界循环展开、归纳变量强度削减、聚合标量替换、字段内存转发、
/// 死存储消除、死代码删除、控制流化简、引用优化、可选内联、死内部函数消除与
/// 死全局变量消除；每遍完成后按效应声明失效分析缓存。

/// 优化遍标识。
#derive(Eq)
pub(all) enum PassKind {
  ConstantFolding
  ValueSimplification
  GlobalValueNumbering
  LoopInvariantCodeMotion
  LoopUnswitching
  SlotPromotion
  LoopUnrolling
  InductionStrengthReduction
  AggregateScalarization
  FieldMemoryOptimization
  DeadStoreElimination
  DeadCodeElimination
  CfgSimplification
  ReferenceOptimization
  Inlining
  DeadFunctionElimination
  DeadGlobalElimination
}

/// 遍的中文名称，用于确定性追踪。
pub fn pass_kind_name(kind : PassKind) -> String {
  match kind {
    ConstantFolding => "常量折叠与传播"
    ValueSimplification => "复制传播与值化简"
    GlobalValueNumbering => "全局公共子表达式"
    LoopInvariantCodeMotion => "循环不变代码外提"
    LoopUnswitching => "循环不变分支外提"
    SlotPromotion => "槽位提升"
    LoopUnrolling => "有界循环展开"
    InductionStrengthReduction => "归纳变量强度削减"
    AggregateScalarization => "聚合标量替换"
    FieldMemoryOptimization => "字段内存转发与死存储消除"
    DeadStoreElimination => "死存储消除"
    DeadCodeElimination => "死代码删除"
    CfgSimplification => "控制流化简"
    ReferenceOptimization => "引用计数、根与槽位写入优化"
    Inlining => "小函数内联"
    DeadFunctionElimination => "死内部函数消除"
    DeadGlobalElimination => "死全局变量消除"
  }
}

/// 遍描述符：名称与效应声明。
pub(all) struct PassDescriptor {
  kind : PassKind
  name : String
  effects : PassEffects
}

/// 返回遍的效应声明。
pub fn pass_effects_for(kind : PassKind) -> PassEffects {
  match kind {
    ConstantFolding => pass_effects(instructions=true)
    ValueSimplification => pass_effects(instructions=true)
    GlobalValueNumbering => pass_effects(instructions=true)
    LoopInvariantCodeMotion => pass_effects(cfg=true, instructions=true)
    LoopUnswitching => pass_effects(cfg=true, instructions=true)
    SlotPromotion => pass_effects(cfg=true, instructions=true, slots=true)
    LoopUnrolling => pass_effects(cfg=true, instructions=true)
    InductionStrengthReduction => pass_effects(cfg=true, instructions=true)
    AggregateScalarization => pass_effects(
      cfg=true, instructions=true, slots=true,
    )
    FieldMemoryOptimization => pass_effects(instructions=true)
    DeadStoreElimination => pass_effects(instructions=true, slots=true)
    DeadCodeElimination => pass_effects(
      cfg=true, instructions=true, calls=true,
    )
    CfgSimplification => pass_effects(
      cfg=true, instructions=true, calls=true,
    )
    ReferenceOptimization => pass_effects(instructions=true, slots=true)
    Inlining => pass_effects(
      cfg=true, instructions=true, slots=true, calls=true,
    )
    DeadFunctionElimination => pass_effects(
      instructions=true, calls=true, module=true,
    )
    DeadGlobalElimination => pass_effects(
      instructions=true, module=true,
    )
  }
}

/// 构造遍描述符。
pub fn pass_descriptor(kind : PassKind) -> PassDescriptor {
  {
    kind,
    name: pass_kind_name(kind),
    effects: pass_effects_for(kind),
  }
}

/// 优化配置。
pub(all) struct OptimizationConfig {
  opt_level : Int
  max_iterations : Int
  verify_each_pass : Bool
  enable_inlining : Bool
  enable_cse : Bool
  trace : Bool
}

/// 默认优化配置（等价于发布级别二）。
pub fn default_optimization_config() -> OptimizationConfig {
  {
    opt_level: 2,
    max_iterations: 8,
    verify_each_pass: false,
    enable_inlining: true,
    enable_cse: true,
    trace: true,
  }
}

/// 按优化级别构造配置；级别零不运行任何遍，级别一运行基础标量、死存储与
/// CFG 遍，级别二及以上额外启用全局值编号、循环外提、循环不变分支外提、
/// 槽位提升、聚合标量替换、字段内存转发、小函数内联与死内部函数消除。
pub fn optimization_config_for_level(opt_level : Int) -> OptimizationConfig {
  {
    opt_level,
    max_iterations: 8,
    verify_each_pass: false,
    enable_inlining: opt_level >= 2,
    enable_cse: opt_level >= 2,
    trace: true,
  }
}

/// 单个遍的执行报告。
pub(all) struct PassReport {
  kind : PassKind
  name : String
  round : Int
  changed : Bool
}

/// 优化管线执行报告。
pub(all) struct OptimizationReport {
  changed : Bool
  rounds : Int
  converged : Bool
  verification_passed : Bool
  passes : Array[PassReport]
  trace : Array[String]
}

/// 根据配置返回固定顺序的遍列表。
pub fn pipeline_descriptors(config : OptimizationConfig) -> Array[PassDescriptor] {
  let out : Array[PassDescriptor] = []
  if config.opt_level <= 0 {
    return out
  }
  out.push(pass_descriptor(ConstantFolding))
  out.push(pass_descriptor(ValueSimplification))
  if config.opt_level >= 2 && config.enable_cse {
    out.push(pass_descriptor(GlobalValueNumbering))
  }
  if config.opt_level >= 2 {
    out.push(pass_descriptor(LoopInvariantCodeMotion))
    out.push(pass_descriptor(LoopUnswitching))
    out.push(pass_descriptor(SlotPromotion))
    out.push(pass_descriptor(LoopUnrolling))
    out.push(pass_descriptor(InductionStrengthReduction))
    out.push(pass_descriptor(AggregateScalarization))
    out.push(pass_descriptor(FieldMemoryOptimization))
  }
  out.push(pass_descriptor(DeadStoreElimination))
  out.push(pass_descriptor(DeadCodeElimination))
  out.push(pass_descriptor(CfgSimplification))
  out.push(pass_descriptor(ReferenceOptimization))
  if config.enable_inlining {
    out.push(pass_descriptor(Inlining))
  }
  if config.opt_level >= 2 {
    out.push(pass_descriptor(DeadFunctionElimination))
    out.push(pass_descriptor(DeadGlobalElimination))
  }
  out
}

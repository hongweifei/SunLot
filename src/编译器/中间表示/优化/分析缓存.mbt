/// 优化分析缓存：按函数与模块缓存分析结果，并按遍效应声明失效。
///
/// 缓存只保存不可变分析结果，不在遍执行过程中共享可变中间态；
/// 遍的效应声明决定哪些缓存条目失效，保证失效规则可测试且确定。

/// 遍对模块与函数结构的效应声明。
pub(all) struct PassEffects {
  /// 修改基本块集合、终止指令或块参数结构。
  changes_cfg : Bool
  /// 修改任意指令或值编号使用。
  changes_instructions : Bool
  /// 修改槽位集合、槽位读写或清理/根协议相关结构。
  changes_slots : Bool
  /// 修改函数调用关系（含新增或删除可调用目标）。
  changes_calls : Bool
  /// 修改模块函数表或模块级结构。
  changes_module : Bool
}

/// 构造遍效应声明；缺省均为假。
pub fn pass_effects(
  cfg~ : Bool = false,
  instructions~ : Bool = false,
  slots~ : Bool = false,
  calls~ : Bool = false,
  module~ : Bool = false,
) -> PassEffects {
  {
    changes_cfg: cfg,
    changes_instructions: instructions,
    changes_slots: slots,
    changes_calls: calls,
    changes_module: module,
  }
}

/// 单个函数的分析缓存条目。
pub(all) struct FunctionCache {
  mut cfg : CfgInfo?
  mut dominators : DominatorInfo?
  mut def_use : DefUseInfo?
  mut liveness : LivenessInfo?
  mut facts : FunctionFacts?
  mut depths : FlowDepthInfo?
  mut loops : LoopInfo?
  mut alias : AliasEscapeInfo?
}

fn empty_function_cache() -> FunctionCache {
  {
    cfg: None,
    dominators: None,
    def_use: None,
    liveness: None,
    facts: None,
    depths: None,
    loops: None,
    alias: None,
  }
}

/// 模块级分析缓存。
pub(all) struct AnalysisCache {
  mut functions : Array[FunctionCache]
  mut call_graph : CallGraph?
  mut effects : ModuleEffects?
  mut hits : Int
  mut misses : Int
}

/// 创建与模块函数表等长的空缓存。
pub fn new_analysis_cache(module : Module) -> AnalysisCache {
  let entries : Array[FunctionCache] = []
  for _ in 0..<module.functions.length() {
    entries.push(empty_function_cache())
  }
  { functions: entries, call_graph: None, effects: None, hits: 0, misses: 0 }
}

/// 确保缓存条目数量覆盖当前函数表。
fn AnalysisCache::ensure_size(self : AnalysisCache, module : Module) -> Unit {
  while self.functions.length() < module.functions.length() {
    self.functions.push(empty_function_cache())
  }
}

/// 按遍效应声明失效受影响的分析缓存。
pub fn AnalysisCache::invalidate(self : AnalysisCache, effects : PassEffects) -> Unit {
  if effects.changes_module {
    for i in 0..<self.functions.length() {
      self.functions[i] = empty_function_cache()
    }
    self.call_graph = None
    self.effects = None
    return
  }
  if effects.changes_calls {
    self.call_graph = None
    self.effects = None
  }
  if effects.changes_instructions {
    self.effects = None
  }
  if effects.changes_slots {
    self.effects = None
  }
  for i in 0..<self.functions.length() {
    let entry = self.functions[i]
    if effects.changes_cfg {
      entry.cfg = None
      entry.dominators = None
      entry.def_use = None
      entry.liveness = None
      entry.facts = None
      entry.depths = None
      entry.loops = None
    }
    if effects.changes_cfg || effects.changes_instructions ||
      effects.changes_slots {
      entry.alias = None
    }
    if effects.changes_instructions || effects.changes_calls {
      entry.facts = None
    }
    if effects.changes_instructions {
      entry.def_use = None
      entry.liveness = None
      entry.facts = None
      entry.depths = None
    } else if effects.changes_slots {
      entry.liveness = None
      entry.facts = None
      entry.depths = None
    }
    self.functions[i] = entry
  }
}

/// 清空命中与未命中统计，便于测试缓存行为。
pub fn AnalysisCache::reset_stats(self : AnalysisCache) -> Unit {
  self.hits = 0
  self.misses = 0
}

/// 读取缓存统计 `(命中次数, 未命中次数)`。
pub fn AnalysisCache::stats(self : AnalysisCache) -> (Int, Int) {
  (self.hits, self.misses)
}

/// 获取函数控制流图分析，命中缓存时直接返回。
pub fn AnalysisCache::cfg(
  self : AnalysisCache,
  module : Module,
  func_index : Int,
) -> CfgInfo {
  self.ensure_size(module)
  let entry = self.functions[func_index]
  match entry.cfg {
    Some(value) => {
      self.hits = self.hits + 1
      value
    }
    None => {
      self.misses = self.misses + 1
      let value = compute_cfg(module.functions[func_index])
      entry.cfg = Some(value)
      self.functions[func_index] = entry
      value
    }
  }
}

/// 获取函数支配关系分析。
pub fn AnalysisCache::dominators(
  self : AnalysisCache,
  module : Module,
  func_index : Int,
) -> DominatorInfo {
  self.ensure_size(module)
  let entry = self.functions[func_index]
  match entry.dominators {
    Some(value) => {
      self.hits = self.hits + 1
      value
    }
    None => {
      self.misses = self.misses + 1
      let value = compute_dominators(module.functions[func_index])
      entry.dominators = Some(value)
      self.functions[func_index] = entry
      value
    }
  }
}

/// 获取函数定义使用链分析。
pub fn AnalysisCache::def_use(
  self : AnalysisCache,
  module : Module,
  func_index : Int,
) -> DefUseInfo {
  self.ensure_size(module)
  let entry = self.functions[func_index]
  match entry.def_use {
    Some(value) => {
      self.hits = self.hits + 1
      value
    }
    None => {
      self.misses = self.misses + 1
      let value = compute_def_use(module.functions[func_index])
      entry.def_use = Some(value)
      self.functions[func_index] = entry
      value
    }
  }
}

/// 获取函数活跃性分析。
pub fn AnalysisCache::liveness(
  self : AnalysisCache,
  module : Module,
  func_index : Int,
) -> LivenessInfo {
  self.ensure_size(module)
  let entry = self.functions[func_index]
  match entry.liveness {
    Some(value) => {
      self.hits = self.hits + 1
      value
    }
    None => {
      self.misses = self.misses + 1
      let value = compute_liveness(module.functions[func_index])
      entry.liveness = Some(value)
      self.functions[func_index] = entry
      value
    }
  }
}

/// 获取函数槽位/根/清理事实。
pub fn AnalysisCache::facts(
  self : AnalysisCache,
  module : Module,
  func_index : Int,
) -> FunctionFacts {
  self.ensure_size(module)
  let entry = self.functions[func_index]
  match entry.facts {
    Some(value) => {
      self.hits = self.hits + 1
      value
    }
    None => {
      self.misses = self.misses + 1
      let value = compute_function_facts(module.functions[func_index])
      entry.facts = Some(value)
      self.functions[func_index] = entry
      value
    }
  }
}

/// 获取函数清理栈与根栈深度信息。
pub fn AnalysisCache::depths(
  self : AnalysisCache,
  module : Module,
  func_index : Int,
) -> FlowDepthInfo {
  self.ensure_size(module)
  let entry = self.functions[func_index]
  match entry.depths {
    Some(value) => {
      self.hits = self.hits + 1
      value
    }
    None => {
      self.misses = self.misses + 1
      let value = compute_flow_depths(module.functions[func_index])
      entry.depths = Some(value)
      self.functions[func_index] = entry
      value
    }
  }
}

/// 获取模块调用图分析。
pub fn AnalysisCache::call_graph(
  self : AnalysisCache,
  module : Module,
) -> CallGraph {
  match self.call_graph {
    Some(value) => {
      self.hits = self.hits + 1
      value
    }
    None => {
      self.misses = self.misses + 1
      let value = compute_call_graph(module)
      self.call_graph = Some(value)
      value
    }
  }
}


/// 获取函数自然循环分析。
pub fn AnalysisCache::loops(
  self : AnalysisCache,
  module : Module,
  func_index : Int,
) -> LoopInfo {
  self.ensure_size(module)
  let entry = self.functions[func_index]
  match entry.loops {
    Some(value) => {
      self.hits = self.hits + 1
      value
    }
    None => {
      self.misses = self.misses + 1
      let value = compute_loop_info(module.functions[func_index])
      entry.loops = Some(value)
      self.functions[func_index] = entry
      value
    }
  }
}

/// 获取函数别名与逃逸分析。
pub fn AnalysisCache::alias(
  self : AnalysisCache,
  module : Module,
  func_index : Int,
) -> AliasEscapeInfo {
  self.ensure_size(module)
  let entry = self.functions[func_index]
  match entry.alias {
    Some(value) => {
      self.hits = self.hits + 1
      value
    }
    None => {
      self.misses = self.misses + 1
      let value = compute_alias_escape(module.functions[func_index])
      entry.alias = Some(value)
      self.functions[func_index] = entry
      value
    }
  }
}

/// 获取模块过程间效果摘要。
pub fn AnalysisCache::effects(
  self : AnalysisCache,
  module : Module,
) -> ModuleEffects {
  match self.effects {
    Some(value) => {
      self.hits = self.hits + 1
      value
    }
    None => {
      self.misses = self.misses + 1
      let value = compute_module_effects(module)
      self.effects = Some(value)
      value
    }
  }
}

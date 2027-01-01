///|
/// 降级赋值：赋值表达式、复合赋值与目标写回。

fn LowerCtx::lower_assign_value(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  assign : @sem.AssignStmt,
  binop : @sem.BinaryOp?,
  target_ty : Ty,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  match binop {
    Some(op) => {
      let bin : @sem.BinaryExpr = {
        op,
        left: assign.target,
        right: assign.value,
        meta,
      }
      self.lower_binary(b, env, bin, meta, Some(target_ty))
    }
    None => self.lower_expr(b, env, assign.value, Some(target_ty))
  }
}

fn LowerCtx::lower_assign(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  assign : @sem.AssignStmt,
  meta : @sem.NodeMeta,
) -> Unit {
  let binop = lower_assign_op_to_bin(assign.op)
  match assign.target.kind {
    @sem.ExprKind::Var(name) => {
      match find_lower_var(env, name) {
        Some((_, info)) => {
          let (value, vty) = match binop {
            Some(op) => {
              let bin : @sem.BinaryExpr = { op, left: assign.target, right: assign.value, meta }
              self.lower_binary(b, env, bin, meta, Some(info.ty))
            }
            None => self.lower_expr(b, env, assign.value, Some(info.ty))
          }
          let coerced = lower_coerce(self, b, value, vty, info.ty, meta)
          if binop is None {
            match self.checked_semantic_types.get(checked_meta_key(assign.value.meta)) {
              Some(sem_ty) =>
                self.validate_refined_value(b, coerced, info.ty, sem_ty, meta)
              None => ()
            }
          }
          self.write_lower_var(b, info, coerced, meta)
        }
        None => match self.globals.get(name) {
          Some(gty) => {
            let (value, vty) = match binop {
              Some(op) => {
                let bin : @sem.BinaryExpr = { op, left: assign.target, right: assign.value, meta }
                self.lower_binary(b, env, bin, meta, Some(gty))
              }
              None => self.lower_expr(b, env, assign.value, Some(gty))
            }
            let coerced = lower_coerce(self, b, value, vty, gty, meta)
            if binop is None {
              match self.checked_semantic_types.get(checked_meta_key(assign.value.meta)) {
                Some(sem_ty) =>
                  self.validate_refined_value(b, coerced, gty, sem_ty, meta)
                None => ()
              }
            }
            let gi = self.module.find_global(self.global_symbol_name(name))
            // 单元值没有值编号（`-1`），`置全局` 不能带它；单元赋值本身无可观察效果，跳过。
            if coerced.to_int() >= 0 {
              b.emit(instr_set_global(gi, coerced))
            }
          }
          None => self.report(meta, "赋值目标“" + name + "”未定义。")
        }
      }
    }
    @sem.ExprKind::Index(index) => {
      let (obj, obj_ty) = self.lower_expr(b, env, index.object, None)
      let (idx, idx_ty) = self.lower_expr(b, env, index.index, None)
      let custom_set = self.is_subscript_alias_call(meta, "_[_]=_")
      match obj_ty {
        @ir.TStruct(_) => if custom_set {
          match self.resolve_subscript_alias_sig(obj_ty, "_[_]=_", meta) {
            Some(sig) => {
              let value_ty = if sig.params.length() > 2 {
                sig.params[2]
              } else {
                @ir.TRawPtr
              }
              let (v, vt) = self.lower_assign_value(
                b, env, assign, binop, value_ty, meta,
              )
              let val = lower_coerce(self, b, v, vt, value_ty, meta)
              let _ = self.call_subscript_alias_sig(
                b, env, sig, obj, [idx, val], [idx_ty, value_ty], meta, None,
              )
            }
            None => self.report(meta, "找不到下标改写方法“_[_]=_”。")
          }
        } else {
          // 源码 `Map` 结构体的 `_[_]=_` 别名在语义侧按内建映射检查，
          // 降级侧改按声明方法 `set` 生成调用。
          match self.source_map_struct_args(obj_ty) {
            Some((key_ty, value_ty)) => match self.resolve_member_sig(
              obj_ty, "set", meta,
            ) {
              Some(sig) => {
                let set_value_ty = if sig.params.length() > 2 {
                  sig.params[2]
                } else {
                  value_ty
                }
                let k = lower_coerce(self, b, idx, idx_ty, key_ty, meta)
                let (v, vt) = self.lower_assign_value(
                  b, env, assign, binop, set_value_ty, meta,
                )
                let val = lower_coerce(self, b, v, vt, set_value_ty, meta)
                let _ = self.call_named(
                  b, sig.name, [obj, k, val],
                  [obj_ty, key_ty, set_value_ty], meta, None,
                )
              }
              None => self.report(meta, "找不到下标改写方法“_[_]=_”。")
            }
            None => self.report(meta, "该下标赋值目标类型不受支持。")
          }
        }
        @ir.TArray(elem) => {
          let len = b.new_value(ty_i32())
          b.emit(instr_array_len(len, obj))
          let i = self.checked_index(
            b, meta, idx, idx_ty, len, ty_i32(), "表序号超出范围。",
          )
          let (v, vt) = self.lower_assign_value(
            b, env, assign, binop, elem, meta,
          )
          let val = lower_coerce(self, b, v, vt, elem, meta)
          b.emit(instr_array_set(obj, i, val))
        }
        @ir.TFixedArray(elem, _) => {
          let len = b.new_value(ty_i32())
          b.emit(instr_fixed_array_len(len, obj))
          let i = self.checked_index(
            b, meta, idx, idx_ty, len, ty_i32(), "定长表序号超出范围。",
          )
          let (v, vt) = self.lower_assign_value(
            b, env, assign, binop, elem, meta,
          )
          let val = lower_coerce(self, b, v, vt, elem, meta)
          b.emit(instr_fixed_array_set(obj, i, val))
        }
        @ir.TArrayView(elem, @ir.ViewMutable) => {
          let len = self.runtime_call(b, "运行库_数组视图长度", [obj], ty_i32(), meta)
          let i = self.checked_index(
            b, meta, idx, idx_ty, len, ty_i32(), "表视图序号超出范围。",
          )
          let (v, vt) = self.lower_assign_value(
            b, env, assign, binop, elem, meta,
          )
          let val = lower_coerce(self, b, v, vt, elem, meta)
          let word = self.value_to_word(b, val, elem, meta)
          let _ = self.runtime_call(
            b, "运行库_数组视图置", [obj, i, word], @ir.TUnit, meta,
          )
        }
        @ir.TMap(key_ty, value_ty) => {
          let k = lower_coerce(self, b, idx, idx_ty, key_ty, meta)
          let (v, vt) = self.lower_assign_value(
            b, env, assign, binop, value_ty, meta,
          )
          let val = lower_coerce(self, b, v, vt, value_ty, meta)
          self.lower_map_set_value(b, obj, key_ty, value_ty, k, val, meta)
        }
        @ir.TAny => {
          // 任意表按运行时种类分派；下标已按中间表示零基约定归约。
          self.emit_position(b, meta)
          let i = lower_coerce(self, b, idx, idx_ty, ty_i32(), meta)
          let (v, vt) = self.lower_assign_value(b, env, assign, binop, @ir.TAny, meta)
          let element = self.box_any(b, v, vt, meta)
          let element_ptr = self.any_raw(b, element)
          let _ = self.runtime_call(b, "运行库_动态元素保存", [
            self.any_raw(b, obj), i, element_ptr,
          ], @ir.TUnit, meta)
        }
        _ => self.report(meta, "该下标赋值目标类型不受支持。")
      }
    }
    @sem.ExprKind::Member(member) => {
      let (obj, obj_ty) = self.lower_expr(b, env, member.object, None)
      match obj_ty {
        @ir.TRefCell(inner) => {
          if member.member_name != "val" {
            self.report(meta, "引用单元没有字段“" + member.member_name + "”。")
          } else {
            let (v, vt) = match binop {
              Some(op) => {
                let current = b.new_value(inner)
                b.emit(instr_ref_cell_get(current, obj))
                let temp_name = self.fresh("赋值旧值")
                let temp_slot = b.add_slot(temp_name, inner, true, false)
                b.emit(instr_slot_write(temp_slot, current))
                let temp_env = env.copy()
                temp_env.push({
                  name: temp_name,
                  slot: temp_slot,
                  ty: inner,
                  mutable: true,
                })
                let bin : @sem.BinaryExpr = {
                  op,
                  left: { kind: @sem.ExprKind::Var(temp_name), meta },
                  right: assign.value,
                  meta,
                }
                self.lower_binary(b, temp_env, bin, meta, Some(inner))
              }
              None => self.lower_expr(b, env, assign.value, Some(inner))
            }
            let val = lower_coerce(self, b, v, vt, inner, meta)
            b.emit(instr_ref_cell_set(obj, val))
          }
        }
        @ir.TStruct(id) => {
          let type_name = self.struct_name_of(id)
          let idx = self.field_index(type_name, member.member_name)
          if idx < 0 {
            self.report(meta, "结构体“" + type_name + "”没有字段“" + member.member_name + "”。")
          } else {
            let fty = self.struct_field_ty(id, idx)
            let (v, vt) = match binop {
              Some(op) => {
                let current = b.new_value(fty)
                b.emit(instr_struct_get(current, obj, idx))
                let temp_name = self.fresh("赋值旧值")
                let temp_slot = b.add_slot(temp_name, fty, true, false)
                b.emit(instr_slot_write(temp_slot, current))
                let temp_env = env.copy()
                temp_env.push({
                  name: temp_name,
                  slot: temp_slot,
                  ty: fty,
                  mutable: true,
                })
                let bin : @sem.BinaryExpr = {
                  op,
                  left: { kind: @sem.ExprKind::Var(temp_name), meta },
                  right: assign.value,
                  meta,
                }
                self.lower_binary(b, temp_env, bin, meta, Some(fty))
              }
              None => self.lower_expr(b, env, assign.value, Some(fty))
            }
            let val = lower_coerce(self, b, v, vt, fty, meta)
            b.emit(instr_struct_set(obj, idx, val))
          }
        }
        @ir.TAny => {
          self.lower_any_member_store(
            b, env, assign, binop, obj, member.member_name, meta,
          )
        }
        @ir.TEnum(id) => {
          let (idx, fty) = self.enum_payload_field(id, member.member_name)
          if idx < 0 {
            self.report(meta, "枚举没有字段“" + member.member_name + "”。")
          } else {
            let (v, vt) = match binop {
              Some(op) => {
                let current = b.new_value(fty)
                b.emit(instr_enum_payload(current, obj, idx))
                let temp_name = self.fresh("赋值旧值")
                let temp_slot = b.add_slot(temp_name, fty, true, false)
                b.emit(instr_slot_write(temp_slot, current))
                let temp_env = env.copy()
                temp_env.push({
                  name: temp_name,
                  slot: temp_slot,
                  ty: fty,
                  mutable: true,
                })
                let bin : @sem.BinaryExpr = {
                  op,
                  left: { kind: @sem.ExprKind::Var(temp_name), meta },
                  right: assign.value,
                  meta,
                }
                self.lower_binary(b, temp_env, bin, meta, Some(fty))
              }
              None => self.lower_expr(b, env, assign.value, Some(fty))
            }
            let val = lower_coerce(self, b, v, vt, fty, meta)
            b.emit(instr_enum_payload_set(obj, idx, val))
          }
        }
        _ => self.report(meta, "该成员赋值目标类型不受支持。")
      }
    }
    _ => self.report(meta, "不支持的赋值目标。")
  }
}

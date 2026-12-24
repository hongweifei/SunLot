/// 浮点比较谓词的 IEEE-754 语义。
///
/// 该定义是中间表示、常量折叠与两个后端条件码选择的唯一判定依据：
/// - 等于、小于、小于等于、大于、大于等于为有序比较，任一操作数为 NaN 时结果为假；
/// - 不等于为无序比较，NaN 与任何值（含 NaN 自身）比较为真；
/// - 正零与负零相等，且互不小于、不大于。

/// 判定浮点比较谓词在给定操作数下的结果。
pub fn float_pred_holds(pred : Pred, left : Double, right : Double) -> Bool {
  // Double 的 ==、<、<= 按 IEEE-754 有序比较实现：NaN 参与时全部为假。
  match pred {
    PEqual => left == right
    PNotEqual => left != right
    PLess => left < right
    PLessEqual => left <= right
    PGreater => left > right
    PGreaterEqual => left >= right
  }
}

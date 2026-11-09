import Foundation

/// 判断列表里「哪些条目是刚出现的」，驱动行描边的闪烁动效。
///
/// 只比较「这次比上次多了什么」在启动时会整片误判：首页的列表来自两批
/// 数据（文件系统快照 + 压缩包库首扫），谁先到不确定。先到的那批被当成
/// 基线，后到的那批就全被算作「新增」——于是每次重开 App，之前解压出来
/// 的文件都要闪一遍。
///
/// 所以基线不由第一次变化隐式建立，而是由视图在**首帧完整快照**之后显式
/// `arm(ids:)`。武装之前的所有快照一律忽略、也不更新基线，这样后到的
/// 数据不会被当成新增。
public struct EntryFlashTracker {

    /// nil = 还没建立基线。启动过程中的快照不参与比较。
    private var known: Set<String>?

    public init() {}

    public var isArmed: Bool { known != nil }

    /// 以当前快照为基线。启动完成、或重新进入页面时调用。
    public mutating func arm(ids: Set<String>) {
        known = ids
    }

    /// 消费一次快照，返回其中「基线里没有」的 id。
    ///
    /// 未武装时返回空集，并且**不**顺手建立基线——否则又回到了「谁先到
    /// 谁当基线」的老问题。
    public mutating func consume(ids: Set<String>) -> Set<String> {
        guard let known else { return [] }
        self.known = ids
        return ids.subtracting(known)
    }
}

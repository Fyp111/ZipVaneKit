import Foundation
import Testing
import ZipVaneFiles

@testable import ZipVaneKit

/// 重命名弹窗的预选：打开就选中主名，扩展名不在选区里。
@MainActor
struct RenameSelectionTests {

    private func makeModel(_ space: TestSpace) -> FileRowActionsModel {
        FileRowActionsModel(
            browser: space.browser,
            actions: space.actions,
            clipboard: space.clipboard,
            coordinator: space.coordinator
        )
    }

    @Test("重命名文件：文本框带完整文件名，但只选中主名")
    func selectsBaseName() {
        let space = TestSpace()
        defer { space.cleanUp() }
        let url = space.makeFile("照片.jpg")

        let model = makeModel(space)
        model.requestRename(space.item(at: url))

        #expect(model.renameText == "照片.jpg")
        #expect(model.renameSelection == 0..<2)
        #expect(model.pendingRename?.name == "照片.jpg")
    }

    @Test("重命名文件夹：整体选中")
    func selectsWholeFolderName() {
        let space = TestSpace()
        defer { space.cleanUp() }
        let url = space.makeFolder("作品集")

        let model = makeModel(space)
        model.requestRename(space.item(at: url))

        #expect(model.renameText == "作品集")
        #expect(model.renameSelection == 0..<3)
    }

    @Test("确认后清掉选区，下一次打开重新计算")
    func clearsSelectionOnConfirm() {
        let space = TestSpace()
        defer { space.cleanUp() }
        let url = space.makeFile("草稿.txt")

        let model = makeModel(space)
        model.requestRename(space.item(at: url))
        model.renameText = "定稿.txt"
        model.confirmRename()

        #expect(model.renameSelection == nil)
        #expect(model.pendingRename == nil)
    }
}

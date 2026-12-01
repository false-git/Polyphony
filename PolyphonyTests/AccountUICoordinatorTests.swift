import XCTest
@testable import Polyphony

@MainActor
final class AccountUICoordinatorTests: XCTestCase {
    func testBeginAddSetsSuggestedName() {
        let ui = AccountUICoordinator()

        ui.beginAdd(accountsCount: 2)

        XCTAssertEqual(ui.editorRequest?.suggestedName, "アカウント 3")
        if case .add = ui.editorRequest?.mode {
            // expected
        } else {
            XCTFail("add mode expected")
        }
    }

    func testBeginEditAndDeleteSetTarget() {
        let account = Account(
            id: UUID(),
            displayName: "テスト",
            email: "test@example.com",
            createdAt: Date()
        )
        let ui = AccountUICoordinator()

        ui.beginEdit(account)
        XCTAssertEqual(ui.editorRequest?.suggestedName, "テスト")
        XCTAssertEqual(ui.editorRequest?.initialEmail, "test@example.com")
        if case .edit(let target) = ui.editorRequest?.mode {
            XCTAssertEqual(target.id, account.id)
        } else {
            XCTFail("edit mode expected")
        }

        ui.beginDelete(account)
        XCTAssertEqual(ui.pendingDeletion?.id, account.id)
    }
}

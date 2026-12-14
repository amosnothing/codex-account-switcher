import Foundation
import Testing
@testable import SwitcherCore

struct AccountTitleTests {
    @Test func titlePlacesNoteBeforeEmailAndFallsBackWhenMissing() {
        var profile = AccountProfile(
            id: UUID(), displayName: "Fallback", email: "work@example.test",
            accountID: nil, createdAt: Date(timeIntervalSince1970: 0)
        )
        #expect(profile.inlineTitle == "work@example.test")
        profile.note = "  Work \n"
        #expect(profile.inlineTitle == "Work work@example.test")
        profile.note = " \n "
        #expect(profile.inlineTitle == "work@example.test")

        let manual = AccountProfile(
            id: UUID(), displayName: "Manual", email: nil,
            accountID: nil, createdAt: Date(timeIntervalSince1970: 0), note: "Local"
        )
        #expect(manual.inlineTitle == "Local")
    }
}

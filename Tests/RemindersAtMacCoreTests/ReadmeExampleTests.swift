import XCTest
import RemindersAtMacCore

/// Keeps the README's "Use the logic in your own app" example compiling and correct.
final class ReadmeExampleTests: XCTestCase {
    func testReadmeExample() {
        let matcher = Matcher(genericTags: ["@mac", "@computer"],
                              thisMacAliases: ["macbookpro", "annasmacbookpro"],
                              otherMacAliases: ["studio"])
        let qualifier = Qualifier(matcher: matcher, dueRule: .onlyOnceDue,
                                  searchNotes: false, cooldownMinutes: 30)

        let undated = ReminderSnapshot(id: "1", title: "Pay invoice @mac")
        XCTAssertEqual(qualifier.status(of: undated, now: .now, cooldown: CooldownTable()), .willFire)

        let elsewhere = ReminderSnapshot(id: "2", title: "Export video @studio")
        XCTAssertEqual(qualifier.status(of: elsewhere, now: .now, cooldown: CooldownTable()),
                       .notMatched(.otherMac(tag: "studio")))

        XCTAssertEqual(TagParser.tags(in: "Call bank @mac."), ["mac"])
        XCTAssertEqual(AliasDeriver.defaultAlias(computerName: "Anna's MacBook Pro"), "macbookpro")
    }
}

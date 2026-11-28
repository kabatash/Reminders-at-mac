import XCTest
import RemindersAtMacCore

final class TagParserTests: XCTestCase {
    func testSimpleTag() {
        XCTAssertEqual(TagParser.tags(in: "Call bank @mac"), ["mac"])
    }

    func testEmailIsNotATag() {
        XCTAssertEqual(TagParser.tags(in: "Email anna@example.com"), [])
        XCTAssertEqual(TagParser.tags(in: "Email anna@example.com @mac"), ["mac"])
    }

    func testTrailingPunctuationIsNotPartOfTag() {
        XCTAssertEqual(TagParser.tags(in: "Call bank @mac."), ["mac"])
        XCTAssertEqual(TagParser.tags(in: "Call bank @mac, then go"), ["mac"])
        XCTAssertEqual(TagParser.tags(in: "(@mac)"), ["mac"])
    }

    func testTagAnywhereAndTwoTags() {
        XCTAssertEqual(TagParser.tags(in: "@studio print and @mac backup"), ["studio", "mac"])
    }

    func testNotATag() {
        XCTAssertEqual(TagParser.tags(in: "@ mac"), [])
        XCTAssertEqual(TagParser.tags(in: "@@mac"), [])
        XCTAssertEqual(TagParser.tags(in: "x.@mac"), [])
        XCTAssertEqual(TagParser.tags(in: "@-mac"), [])
        XCTAssertEqual(TagParser.tags(in: "no tags here"), [])
    }

    func testHyphenAndUnderscoreKept() {
        XCTAssertEqual(TagParser.tags(in: "Back up @MacBook-Pro now"), ["MacBook-Pro"])
        XCTAssertEqual(TagParser.tags(in: "@macbook_pro"), ["macbook_pro"])
    }

    func testNormalise() {
        XCTAssertEqual(TagParser.normalise("@MacBook-Pro"), "macbookpro")
        XCTAssertEqual(TagParser.normalise("macbookpro"), "macbookpro")
        XCTAssertEqual(TagParser.normalise("macbook_pro"), "macbookpro")
        XCTAssertEqual(TagParser.normalise("Mac mini 2"), "macmini2")
    }

    func testHyphenatedTagMatchesSquashedAlias() {
        XCTAssertEqual(TagParser.normalise(TagParser.tags(in: "@MacBook-Pro")[0]),
                       TagParser.normalise("@macbookpro"))
    }
}

final class MatcherTests: XCTestCase {
    let matcher = Matcher(genericTags: ["@mac", "@computer"],
                          thisMacAliases: ["macbookpro", "annasmacbookpro"],
                          otherMacAliases: ["studio"])

    func testGenericFiresEverywhere() {
        XCTAssertEqual(matcher.decide(title: "Backup @mac", notes: nil, searchNotes: false), .generic(tag: "mac"))
        XCTAssertEqual(matcher.decide(title: "Backup @Computer", notes: nil, searchNotes: false), .generic(tag: "computer"))
    }

    func testThisMacAlias() {
        XCTAssertEqual(matcher.decide(title: "Print @MacBook-Pro", notes: nil, searchNotes: false), .thisMac(tag: "macbookpro"))
        XCTAssertEqual(matcher.decide(title: "Print @Annas-MacBook-Pro", notes: nil, searchNotes: false), .thisMac(tag: "annasmacbookpro"))
    }

    func testOtherMacAndUnknown() {
        XCTAssertEqual(matcher.decide(title: "Print @studio", notes: nil, searchNotes: false), .otherMac(tag: "studio"))
        XCTAssertEqual(matcher.decide(title: "Water plants @home", notes: nil, searchNotes: false), .ignored)
        XCTAssertEqual(matcher.decide(title: "Email anna@example.com", notes: nil, searchNotes: false), .ignored)
        XCTAssertEqual(matcher.decide(title: "No tag", notes: nil, searchNotes: false), .ignored)
    }

    func testGenericWinsOverOtherMac() {
        XCTAssertEqual(matcher.decide(title: "@studio or @mac", notes: nil, searchNotes: false), .generic(tag: "mac"))
        XCTAssertEqual(matcher.decide(title: "@studio or @macbookpro", notes: nil, searchNotes: false), .thisMac(tag: "macbookpro"))
    }

    func testNotesOnlyWhenEnabled() {
        XCTAssertEqual(matcher.decide(title: "Backup", notes: "do this @mac", searchNotes: false), .ignored)
        XCTAssertEqual(matcher.decide(title: "Backup", notes: "do this @mac", searchNotes: true), .generic(tag: "mac"))
    }

    func testFires() {
        XCTAssertTrue(MatchDecision.generic(tag: "mac").fires)
        XCTAssertTrue(MatchDecision.thisMac(tag: "x").fires)
        XCTAssertFalse(MatchDecision.otherMac(tag: "x").fires)
        XCTAssertFalse(MatchDecision.ignored.fires)
    }
}

final class AliasDeriverTests: XCTestCase {
    func testPossessiveStripped() {
        XCTAssertEqual(AliasDeriver.defaultAlias(computerName: "Anna's MacBook Pro"), "macbookpro")
        XCTAssertEqual(AliasDeriver.defaultAlias(computerName: "Anna’s Mac mini"), "macmini") // curly apostrophe
    }

    func testNoPossessive() {
        XCTAssertEqual(AliasDeriver.defaultAlias(computerName: "Studio"), "studio")
        XCTAssertEqual(AliasDeriver.defaultAlias(computerName: "Mac Studio"), "macstudio")
    }

    func testPossessiveOnlyKeepsWholeName() {
        XCTAssertEqual(AliasDeriver.defaultAlias(computerName: "Anna's"), "annas")
    }

    func testNetworkAlias() {
        XCTAssertEqual(AliasDeriver.networkAlias(localHostName: "Annas-MacBook-Pro"), "annasmacbookpro")
    }
}

final class DueRuleTests: XCTestCase {
    var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/London")!
        return c
    }()

    func date(_ d: Int, _ h: Int, _ m: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: d, hour: h, minute: m))!
    }

    func testUndatedAlwaysQualifies() {
        for rule in DueRule.allCases {
            XCTAssertTrue(rule.qualifies(due: nil, now: date(28, 9), calendar: calendar))
        }
    }

    func testOnlyOnceDueWithTime() {
        let due = DateComponents(year: 2026, month: 11, day: 28, hour: 22, minute: 0)
        XCTAssertFalse(DueRule.onlyOnceDue.qualifies(due: due, now: date(28, 21), calendar: calendar))
        XCTAssertTrue(DueRule.onlyOnceDue.qualifies(due: due, now: date(28, 22), calendar: calendar))
        XCTAssertTrue(DueRule.onlyOnceDue.qualifies(due: due, now: date(28, 22, 30), calendar: calendar))
    }

    func testAnyTime() {
        let due = DateComponents(year: 2026, month: 11, day: 28, hour: 22, minute: 0)
        XCTAssertTrue(DueRule.anyTime.qualifies(due: due, now: date(28, 21), calendar: calendar))
    }

    func testDateOnlyDueFromMidnight() {
        let due = DateComponents(year: 2026, month: 11, day: 28)
        XCTAssertFalse(DueRule.onlyOnceDue.qualifies(due: due, now: date(27, 23, 59), calendar: calendar))
        XCTAssertTrue(DueRule.onlyOnceDue.qualifies(due: due, now: date(28, 0), calendar: calendar))
        XCTAssertEqual(DueDate.start(of: due, calendar: calendar), date(28, 0))
    }

    func testComponentsTimeZoneRespected() {
        // 22:00 in New York = 03:00 next day in London.
        var due = DateComponents(year: 2026, month: 11, day: 28, hour: 22, minute: 0)
        due.timeZone = TimeZone(identifier: "America/New_York")
        XCTAssertEqual(DueDate.start(of: due, calendar: calendar), date(29, 3))
    }
}

final class CooldownTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_000_000)

    func testNeverFiredMayFire() {
        XCTAssertNil(CooldownTable().remaining(for: "a", now: t0, minutes: 30))
    }

    func testCooldownWindow() {
        var table = CooldownTable()
        table.record("a", at: t0)
        XCTAssertEqual(table.remaining(for: "a", now: t0.addingTimeInterval(5 * 60), minutes: 30), 25 * 60)
        XCTAssertNil(table.remaining(for: "a", now: t0.addingTimeInterval(30 * 60), minutes: 30))
        XCTAssertNil(table.remaining(for: "a", now: t0.addingTimeInterval(31 * 60), minutes: 30))
        XCTAssertNil(table.remaining(for: "b", now: t0, minutes: 30))
    }

    func testPrune() {
        var table = CooldownTable()
        table.record("old", at: t0)
        table.record("new", at: t0.addingTimeInterval(3600 * 5))
        table.prune(now: t0.addingTimeInterval(3600 * 6), olderThan: 3600 * 4)
        XCTAssertEqual(Set(table.lastFired.keys), ["new"])
    }

    func testCodableRoundTrip() throws {
        var table = CooldownTable()
        table.record("a", at: t0)
        let data = try JSONEncoder().encode(table)
        XCTAssertEqual(try JSONDecoder().decode(CooldownTable.self, from: data), table)
    }
}

final class QualifierTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    var qualifier: Qualifier {
        Qualifier(matcher: Matcher(genericTags: ["@mac"], thisMacAliases: ["macmini"], otherMacAliases: ["studio"]),
                  dueRule: .onlyOnceDue, searchNotes: false, cooldownMinutes: 30, calendar: Calendar(identifier: .gregorian))
    }

    func reminder(_ title: String, due: DateComponents? = nil, completed: Bool = false) -> ReminderSnapshot {
        ReminderSnapshot(id: title, title: title, notes: nil, due: due, isCompleted: completed,
                         listTitle: "Reminders", accountTitle: "iCloud")
    }

    func testWillFire() {
        XCTAssertEqual(qualifier.status(of: reminder("Backup @mac"), now: now, cooldown: .init()), .willFire)
    }

    func testCompleted() {
        XCTAssertEqual(qualifier.status(of: reminder("Backup @mac", completed: true), now: now, cooldown: .init()), .completed)
    }

    func testNotMatched() {
        XCTAssertEqual(qualifier.status(of: reminder("Print @studio"), now: now, cooldown: .init()),
                       .notMatched(.otherMac(tag: "studio")))
    }

    func testNotDueYet() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .current
        let later = now.addingTimeInterval(3600)
        var due = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: later)
        due.timeZone = .current
        XCTAssertEqual(qualifier.status(of: reminder("Backup @mac", due: due), now: now, cooldown: .init()),
                       .notDueUntil(later))
    }

    func testCoolingDown() {
        var cooldown = CooldownTable()
        cooldown.record("Backup @mac", at: now.addingTimeInterval(-5 * 60))
        XCTAssertEqual(qualifier.status(of: reminder("Backup @mac"), now: now, cooldown: cooldown),
                       .coolingDown(until: now.addingTimeInterval(25 * 60)))
    }
}

final class TriggerGateTests: XCTestCase {
    func testCoalescesWithinWindow() {
        var gate = TriggerGate()
        let t0 = Date(timeIntervalSince1970: 0)
        XCTAssertTrue(gate.accept(at: t0))
        XCTAssertFalse(gate.accept(at: t0.addingTimeInterval(5)))
        XCTAssertFalse(gate.accept(at: t0.addingTimeInterval(9.9)))
        XCTAssertTrue(gate.accept(at: t0.addingTimeInterval(10)))
    }

    func testClockGoingBackwardsDoesNotBlock() {
        var gate = TriggerGate()
        let t0 = Date(timeIntervalSince1970: 1000)
        XCTAssertTrue(gate.accept(at: t0))
        XCTAssertTrue(gate.accept(at: t0.addingTimeInterval(-60)))
    }
}

// apps/ergoptia/src/ios/tests/unit/ClipShelfTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// What the page of the copies lists, says and does, without its views.
final class ClipShelfTests: XCTestCase {
	private static let link = "https://ergopti.fr/a?utm_source=x"
	private let photo = Clips.Picture(file: "a.png", type: "public.png", bytes: 10)

	/// Two texts, a link and a private one, the last one copied first: « secret », the link, « deux », « un ».
	private func shelf(
		_ change: (inout Settings) -> Void = { _ in }, fill: (inout Clips) -> Void = { _ in }
	) throws -> ClipShelf {
		var settings = try Settings(SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8)))
		(settings["clipSensitive"], settings["clipDays"]) = (.number(60), .number(0))
		(settings["clipSensitiveMask"], settings["clipClean"]) = (.flag(true), .flag(true))
		change(&settings)
		var clips = Clips(
			[], limits: .init(settings), rules: try ClipRules(json: Data(Fixtures.text("clipboard.json").utf8)), now: 0)
		for (i, text) in ["un", "deux", Self.link].enumerated() { clips.add(text, now: Double(i)) }
		clips.add("secret", isSensitive: true, now: 3)
		fill(&clips)
		return ClipShelf(clips: clips, settings: settings)
	}

	private func clip(_ shelf: ClipShelf, _ id: String) throws -> Clips.Clip { try XCTUnwrap(shelf.clips.all.first { $0.id == id }) }

	private func listed(_ shelf: ClipShelf, _ asked: String = "") -> [[String]] {
		shelf.sections(asked, day: { "jour \(Int($0) / 2)" }).map { [$0.title] + $0.clips.map(\.id) }
	}

	// ======= List =======

	func testTheCopiesStandInOneListOrUnderTheirDays() throws {
		var plain = try shelf { $0["clipStyle"] = .text("lines") }
		XCTAssertEqual(plain.style, .lines)
		XCTAssertEqual(listed(plain), [["", "secret", Self.link, "deux", "un"]])
		XCTAssertTrue(plain.act(.pin, on: try clip(plain, "un")))
		XCTAssertEqual(listed(plain), [["", "un", "secret", Self.link, "deux"]])
		var days = try shelf { $0["clipStyle"] = .text("days") }
		XCTAssertEqual(listed(days), [["jour 1", "secret", Self.link], ["jour 0", "deux", "un"]])
		XCTAssertTrue(days.act(.pin, on: try clip(days, "deux")))
		XCTAssertEqual(listed(days), [["Épinglés", "deux"], ["jour 1", "secret", Self.link], ["jour 0", "un"]])
		XCTAssertEqual(days.sections("").map(\.title), ["Épinglés", "Lundi 1 janvier 2001"], "the days of the calendar")
		XCTAssertEqual(try shelf().style, .cards)
	}

	func testADayIsCalledByItsPlaceBesideToday() throws {
		let calendar = Calendar.current
		func moment(_ day: Int, _ hour: Int) throws -> Date {
			try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour)))
		}
		func said(_ day: Int, _ hour: Int, now: Date) throws -> String {
			ClipShelf.day(try moment(day, hour).timeIntervalSinceReferenceDate, now: now)
		}
		let morning = try moment(12, 1)
		XCTAssertEqual(try said(12, 0, now: morning), "Aujourd’hui")
		XCTAssertEqual(try said(11, 23, now: morning), "Hier", "two hours ago, and yesterday")
		XCTAssertEqual(try said(10, 1, now: morning), "Avant-hier")
		XCTAssertEqual(try said(9, 23, now: morning), "Lundi 9 mars 2026")
		XCTAssertEqual(try said(13, 1, now: morning), "Vendredi 13 mars 2026", "a clock that was put back")
		XCTAssertEqual(ClipShelf.day(Date().timeIntervalSinceReferenceDate), "Aujourd’hui")
	}

	func testAnEmptyListSaysWhy() throws {
		var shelf = try shelf()
		XCTAssertNil(shelf.notice("", empty: "rien"))
		XCTAssertEqual(shelf.notice("zzz", empty: "rien"), "Aucune copie pour « zzz »")
		XCTAssertFalse(shelf.isEmpty)
		shelf.clear()
		XCTAssertEqual(shelf.notice("", empty: "rien"), "rien")
		XCTAssertTrue(shelf.isEmpty)
	}

	// ======= Cards =======

	func testACardSaysWhatItsCopyIs() throws {
		var shelf = try shelf(fill: { $0.add("a\nb ", now: 4) })
		let text = shelf.face(try clip(shelf, "a\nb "))
		XCTAssertEqual([text.text, text.spoken], ["a b", "a b"], "one line, and a plain text has no kind")
		XCTAssertNil(text.symbol)
		XCTAssertTrue(text.hasMore)
		let link = shelf.face(try clip(shelf, Self.link))
		XCTAssertEqual(link.text, "https://ergopti.fr/a", "without its trackers")
		XCTAssertEqual(link.spoken, "\(shelf.clips.rules.name(.link)), https://ergopti.fr/a")
		shelf.name(try clip(shelf, "un"), "Nombre")
		let named = shelf.face(try clip(shelf, "un"))
		XCTAssertEqual(named.spoken, "Épinglé, Nombre → un")
		XCTAssertEqual(named.symbol, "pin.fill")
	}

	func testAPrivateCopyIsHiddenUntilItIsAskedFor() throws {
		var shelf = try shelf()
		let secret = try clip(shelf, "secret")
		XCTAssertEqual(shelf.face(secret).text, Clips.dots)
		XCTAssertEqual(shelf.face(secret).symbol, "lock.fill")
		XCTAssertEqual(shelf.acts(secret), [.pin, .show, .name, .forget, .back])
		XCTAssertFalse(shelf.act(.show, on: secret))
		XCTAssertEqual(shelf.face(secret).text, "secret")
		XCTAssertEqual(shelf.acts(secret), [.pin, .name, .forget, .back])
		let clear = try self.shelf { $0["clipSensitiveMask"] = .flag(false) }
		XCTAssertEqual(clear.face(secret).text, "secret")
	}

	func testTheNameOfAPrivateCopyIsHiddenWithIt() throws {
		var shelf = try shelf()
		shelf.name(try clip(shelf, "secret"), "Banque")
		XCTAssertEqual(shelf.face(try clip(shelf, "secret")).text, Clips.dots)
	}

	func testAPictureIsShownUnlessItIsPrivate() throws {
		let hidden = Clips.Picture(file: "b.png", type: "public.png", bytes: 10)
		var shelf = try shelf(fill: { [photo] in
			$0.add(photo, now: 4)
			$0.add(hidden, isSensitive: true, now: 5)
		})
		let face = shelf.face(try clip(shelf, "a.png"))
		XCTAssertEqual(face.picture, photo)
		XCTAssertEqual(face.text, shelf.clips.rules.name(.image))
		XCTAssertNil(shelf.face(try clip(shelf, "b.png")).picture)
		XCTAssertEqual(shelf.acts(try clip(shelf, "a.png")), [.pin, .name, .forget, .back], "a picture has no parts")
		shelf.name(try clip(shelf, "a.png"), "Plan")
		XCTAssertEqual(shelf.face(try clip(shelf, "a.png")).text, "Plan")
	}

	func testTheActsOfACopyChangeIt() throws {
		var shelf = try shelf()
		let un = try clip(shelf, "un")
		XCTAssertFalse(shelf.isOpen(un))
		shelf.open(un)
		XCTAssertTrue(shelf.isOpen(un))
		XCTAssertNil(shelf.tap(un), "its actions are there: the card behind them is not written")
		XCTAssertFalse(shelf.act(.back, on: un))
		XCTAssertFalse(shelf.isOpen(un))
		XCTAssertTrue(shelf.act(.pin, on: un))
		XCTAssertEqual(shelf.acts(try clip(shelf, "un")).first, .unpin)
		XCTAssertTrue(shelf.act(.unpin, on: un))
		XCTAssertFalse(try clip(shelf, "un").isPinned)
		XCTAssertTrue(shelf.act(.forget, on: un))
		XCTAssertFalse(shelf.clips.all.contains { $0.id == "un" })
	}

	func testACopyBeingNamedStandsAlone() throws {
		var shelf = try shelf()
		let un = try clip(shelf, "un")
		shelf.open(un)
		XCTAssertFalse(shelf.act(.name, on: un))
		XCTAssertEqual(listed(shelf), [[Texts.Clips.named, "un"]])
		XCTAssertFalse(shelf.isOpen(un))
		shelf.name(un, "Nombre")
		shelf.endName()
		XCTAssertEqual(listed(shelf).first?.first, "")
		XCTAssertEqual(shelf.acts(try clip(shelf, "un")), [.unpin, .rename, .forget, .back])
		XCTAssertFalse(shelf.act(.rename, on: un))
		XCTAssertEqual(listed(shelf), [[Texts.Clips.named, "un"]])
	}

	func testThePartsOfATextTakeThePlaceOfTheList() throws {
		let message = "Voir https://ergopti.fr/b?utm_source=x ou a@b.fr"
		var shelf = try shelf(fill: { $0.add(message, now: 4) })
		let clip = try clip(shelf, message)
		XCTAssertEqual(shelf.acts(clip), [.pin, .parts, .name, .forget, .back])
		XCTAssertFalse(shelf.act(.parts, on: clip))
		XCTAssertEqual(listed(shelf), [[Texts.Clips.parts, "https://ergopti.fr/b", "a@b.fr"]])
		XCTAssertEqual(shelf.foot(isSearching: false), .back)
		XCTAssertNil(shelf.notice("zzz", empty: ""), "the parts are no search")
		let part = try XCTUnwrap(shelf.sections("").first?.clips.last)
		XCTAssertFalse(shelf.face(part).hasMore)
		XCTAssertEqual(shelf.tap(part), .text("a@b.fr"))
		shelf.leaveParts()
		XCTAssertEqual(listed(shelf).first?.count, 6)
		XCTAssertEqual(shelf.foot(isSearching: false), .nothing)
	}

	func testATapWritesACopy() throws {
		var shelf = try shelf(fill: { [photo] in $0.add(photo, now: 4) })
		XCTAssertEqual(shelf.tap(try clip(shelf, Self.link)), .text("https://ergopti.fr/a"))
		XCTAssertEqual(shelf.tap(try clip(shelf, "secret")), .text("secret"))
		XCTAssertEqual(shelf.tap(try clip(shelf, "a.png")), .picture(photo))
		let whole = try self.shelf { $0["clipClean"] = .flag(false) }
		XCTAssertEqual(whole.take(try clip(whole, Self.link)), .text(Self.link))
	}

	// ======= Several together =======

	func testSeveralCopiesArePastedInTheOrderOfTheTaps() throws {
		var shelf = try shelf(fill: { [photo] in $0.add(photo, now: 4) })
		let joins = shelf.clips.rules.joins
		XCTAssertNil(shelf.pasted)
		shelf.open(try clip(shelf, "un"))
		shelf.choose()
		XCTAssertFalse(shelf.isOpen(try clip(shelf, "un")))
		XCTAssertEqual(shelf.foot(isSearching: false), .choice(paste: Texts.Clips.pick, join: joins[0].name))
		XCTAssertNil(shelf.pasted)
		for id in ["un", "secret", "deux", "a.png", "secret"] { XCTAssertNil(shelf.tap(try clip(shelf, id))) }
		XCTAssertEqual(["un", "deux", "secret", "a.png"].map { shelf.face(try! clip(shelf, $0)).rank }, [1, 2, nil, nil])
		XCTAssertFalse(shelf.face(try clip(shelf, "un")).hasMore)
		XCTAssertEqual(shelf.foot(isSearching: false), .choice(paste: "Coller (2)", join: joins[0].name))
		XCTAssertEqual(shelf.foot(isSearching: true), .nothing)
		XCTAssertEqual(shelf.pasted, "un\(joins[0].text)deux")
		XCTAssertEqual(shelf.changeJoin(), joins[1].id)
		XCTAssertEqual(shelf.pasted, "un\(joins[1].text)deux")
		for _ in 2..<joins.count { _ = shelf.changeJoin() }
		XCTAssertEqual(shelf.changeJoin(), joins[0].id, "after the last one, the first again")
		shelf.choose()
		XCTAssertNil(shelf.pasted)
		XCTAssertNil(shelf.face(try clip(shelf, "un")).rank)
	}

	func testWhatStandsBetweenTheTextsIsTheSetting() throws {
		let last = try XCTUnwrap(try shelf().clips.rules.joins.last)
		var shelf = try shelf { $0["clipJoin"] = .text(last.id) }
		shelf.choose()
		XCTAssertEqual(shelf.foot(isSearching: false), .choice(paste: Texts.Clips.pick, join: last.name))
	}

	// ======= Order =======

	func testThePinnedCopiesArePutInOrder() throws {
		var shelf = try shelf()
		XCTAssertFalse(shelf.hasOrder)
		XCTAssertTrue(shelf.act(.pin, on: try clip(shelf, "un")))
		XCTAssertFalse(shelf.hasOrder, "one alone has no order")
		XCTAssertTrue(shelf.act(.pin, on: try clip(shelf, "secret")))
		XCTAssertTrue(shelf.hasOrder)
		shelf.choose()
		XCTAssertEqual(shelf.order(), [.init(id: "secret", text: Clips.dots), .init(id: "un", text: "un")])
		XCTAssertNil(shelf.order(), "they are already there")
		XCTAssertEqual(shelf.foot(isSearching: false), .orderDone, "nothing is chosen any more")
		shelf.move("un", to: 0)
		XCTAssertEqual(shelf.clips.pinned.map(\.id), ["un", "secret"])
		shelf.endOrder()
		XCTAssertEqual(shelf.foot(isSearching: false), .nothing)
		XCTAssertNotNil(shelf.order())
		shelf.choose()
		XCTAssertEqual(shelf.foot(isSearching: false), .choice(paste: Texts.Clips.pick, join: shelf.clips.rules.joins[0].name))
	}

	// ======= Emptying =======

	func testThePicturesGoAlone() throws {
		let kept = Clips.Picture(file: "b.png", type: "public.png", bytes: 10)
		var shelf = try shelf(fill: { [photo] in
			$0.add(photo, now: 4)
			$0.add(kept, now: 5)
			$0.pin("b.png", true)
		})
		XCTAssertTrue(shelf.hasPictures)
		shelf.forgetPictures()
		XCTAssertFalse(shelf.hasPictures, "a pinned one stays, and is not counted")
		XCTAssertEqual(shelf.clips.all.map(\.id), ["b.png", "secret", Self.link, "deux", "un"])
		shelf.clear()
		XCTAssertEqual(shelf.clips.all.map(\.id), ["b.png"])
	}
}

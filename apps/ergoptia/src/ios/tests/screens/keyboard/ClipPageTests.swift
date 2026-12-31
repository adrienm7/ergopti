// apps/ergoptia/src/ios/tests/screens/keyboard/ClipPageTests.swift

import KeyboardCore
import UIKit
import XCTest

/// The page of the copies as the user has it: what VoiceOver reads, and what each touch writes, keeps or changes.
@MainActor
final class ClipPageTests: ScreenTests {
	private static let link = "https://ergopti.fr/a?utm_source=x"
	private static let mail = "écrire à moi@ergopti.fr"
	private static let nothing = "Rien de copié"
	private static let hidden = "••••••••"
	/// What stands above the copies: the search, and its three buttons once several are pinned.
	private static let choose = "Choisir plusieurs copies"
	private static let order = "Ordonner les épinglés"

	private let keys = Keys()
	private var page: ClipPage!
	private var written: [String] = []
	private var kept: Clips?

	/// Shows a page of two texts, a link and what else is asked, the last one copied first.
	private func open(_ change: (inout Settings) -> Void = { _ in }, fill: (inout Clips) -> Void = { _ in }) throws {
		let settings = try Pages.settings { settings in
			settings["clipDays"] = .number(0)
			change(&settings)
		}
		let rules = try ClipRules(json: Store.carried.data("clipboard.json"))
		var clips = Clips([], limits: .init(settings), rules: rules, now: 0)
		for (i, text) in ["un", "deux", Self.link].enumerated() { clips.add(text, now: Double(i)) }
		fill(&clips)
		page = ClipPage(clips: clips, settings: settings, notice: Self.nothing, look: Pages.look(settings))
		page.host = keys
		page.onText = { [weak self] in self?.written.append($0) }
		page.onChange = { [weak self] in self?.kept = $0 }
		show(page)
	}

	/// What VoiceOver says of the copies, in their order.
	private var cards: [String] { screen.cards.compactMap(\.accessibilityLabel) }

	/// Opens what can be done with a copy, by the button at its end, which VoiceOver has as actions of the copy.
	private func openActs(_ name: String) throws {
		let cell = try screen.cell(name)
		let buttons = buttons(in: cell)
		XCTAssertEqual(buttons.count, 1, "a card has one button")
		screen.tap(buttons[0])
	}

	private func buttons(in view: UIView) -> [UIButton] {
		if view.isHidden { return [] }
		return (view as? UIButton).map { [$0] } ?? view.subviews.flatMap(buttons)
	}

	// ======= List =======

	func testListsTheCopiesUnderTheSearch() throws {
		try open(fill: { $0.add("secret", isSensitive: true, now: 3) })
		XCTAssertEqual(screen.names, ["Rechercher une copie", Self.choose, "Vider", "secret", "Lien, " + Self.link, "deux", "un"])
		XCTAssertFalse(screen.has(Self.order), "one copy alone has no order")
		XCTAssertTrue(try screen.find("deux").object.accessibilityTraits.contains(.button))
	}

	func testATouchWritesTheCopy() throws {
		try open({ $0["clipClean"] = .flag(true) })
		try screen.tap(card: "deux")
		try screen.tap(card: "Lien, https://ergopti.fr/a")
		XCTAssertEqual(written, ["deux", "https://ergopti.fr/a"], "a link is written as it is shown, without its tracker")
		XCTAssertNil(kept, "writing a copy changes none")
	}

	func testAnEmptyPageSaysWhy() throws {
		try open(fill: { $0.clear() })
		XCTAssertEqual(screen.names, ["Rechercher une copie", Self.choose, "Vider", Self.nothing])
		XCTAssertTrue(try screen.find("clips-choose").isOff)
		XCTAssertTrue(try screen.find("clips-bin").isOff)
	}

	func testStandsTheCopiesUnderTheirDay() throws {
		let now = ClipStore.now
		try open({ $0["clipStyle"] = .text("days") }) { clips in
			clips.clear()
			clips.add("ancien", now: now - 24 * 3600)
			clips.add("nouveau", now: now)
			clips.add("gardé", now: now)
			clips.pin("gardé", true)
		}
		let said = screen.all.drop { !$0.isTitle }
		XCTAssertEqual(said.map(\.name), ["Épinglés", "Épinglé, gardé", "Aujourd’hui", "nouveau", "Hier", "ancien"])
		XCTAssertEqual(said.filter(\.isTitle).map(\.name), ["Épinglés", "Aujourd’hui", "Hier"])
	}

	func testCardsStandTwoByTwoAndLinesAlone() throws {
		try open()
		let card = try screen.cell("deux").frame
		XCTAssertEqual(try screen.cell("Lien, " + Self.link).frame.minY, card.minY, "two cards fit an iPhone")
		try open({ $0["clipStyle"] = .text("lines") })
		let line = try screen.cell("deux").frame
		XCTAssertEqual(line.width, Reader.size.width - 2 * PageView.gap)
		XCTAssertEqual(line.height, PageView.target, "a line has the height a finger needs")
		XCTAssertLessThan(card.width, line.width / 2)
		XCTAssertGreaterThan(card.height, line.height)
	}

	// ======= Search =======

	func testTheSearchKeepsWhatItFindsAndEnterWritesTheFirst() throws {
		try open()
		try screen.tap("page-search")
		try keys.type("deu", screen)
		XCTAssertEqual(try screen.find("page-search").value, "deu")
		XCTAssertEqual(cards, ["deux"])
		try keys.type("\n", screen)
		XCTAssertEqual(written, ["deux"])
		try screen.tap("page-search-close")
		XCTAssertNil(keys.search, "the keys write in the application again")
		XCTAssertEqual(cards.count, 3)
		XCTAssertFalse(screen.has("page-search-close"))
	}

	func testASearchThatFindsNothingSaysSo() throws {
		try open()
		try screen.tap("page-search")
		try keys.type("zz", screen)
		XCTAssertEqual(cards, [])
		XCTAssertTrue(screen.has("Aucune copie pour « zz »"))
		try keys.type("\n", screen)
		XCTAssertEqual(written, [])
	}

	// ======= One copy =======

	func testTheButtonOfACopyShowsWhatCanBeDone() throws {
		try open()
		try openActs("deux")
		let acts = ["Épingler", "Nommer", "Oublier cette copie", "Revenir à la copie"]
		XCTAssertEqual(screen.names.filter(acts.contains), acts)
		XCTAssertFalse(cards.contains("deux"), "they stand in its place")
		for act in acts { XCTAssertGreaterThanOrEqual(try screen.find(act).frame.width, PageView.target, act) }
		try screen.tap("clip-back")
		XCTAssertTrue(cards.contains("deux"))
		XCTAssertNil(kept)
	}

	func testPinsAndForgetsACopy() throws {
		try open()
		try openActs("un")
		try screen.tap("clip-pin")
		XCTAssertEqual(cards, ["Épinglé, un", "Lien, " + Self.link, "deux"])
		XCTAssertEqual(kept?.pinned.map(\.text), ["un"])
		try openActs("deux")
		try screen.tap("clip-forget")
		XCTAssertEqual(cards, ["Épinglé, un", "Lien, " + Self.link])
		XCTAssertEqual(kept?.all.map(\.text), [Self.link, "un"])
	}

	func testVoiceOverPinsAndForgetsWithoutTheButton() throws {
		try open()
		try screen.act("Épingler", on: "un")
		XCTAssertEqual(kept?.pinned.map(\.text), ["un"])
		try screen.act("Ne plus épingler", on: "Épinglé, un")
		XCTAssertEqual(kept?.pinned.count, 0)
		try screen.act("Oublier cette copie", on: "un")
		XCTAssertEqual(cards, ["Lien, " + Self.link, "deux"])
	}

	func testAPrivateCopyIsHiddenUntilItIsAsked() throws {
		try open({ $0["clipSensitiveMask"] = .flag(true) }) { $0.add("secret", isSensitive: true, now: 3) }
		XCTAssertEqual(cards.first, Self.hidden)
		XCTAssertFalse(screen.names.joined().contains("secret"))
		try openActs(Self.hidden)
		try screen.tap("clip-show")
		XCTAssertEqual(cards.first, "secret")
		XCTAssertNil(kept, "showing a copy changes none")
	}

	func testWritesAPartOfACopy() throws {
		try open(fill: { $0.add(Self.mail, now: 3) })
		try openActs(Self.mail)
		try screen.tap("clip-parts")
		XCTAssertEqual(screen.all.filter(\.isTitle).map(\.name), ["Dans ce texte"])
		XCTAssertEqual(cards, ["Adresse e-mail, moi@ergopti.fr"])
		XCTAssertNil(try screen.find("Adresse e-mail, moi@ergopti.fr").object.accessibilityCustomActions?.first, "a part is no copy to keep")
		try screen.tap(card: "Adresse e-mail, moi@ergopti.fr")
		XCTAssertEqual(written, ["moi@ergopti.fr"])
		try screen.tap("clips-back")
		XCTAssertEqual(cards.count, 4)
		XCTAssertFalse(screen.has("clips-back"))
	}

	func testNamesACopyWithTheKeys() throws {
		try open()
		try openActs("deux")
		try screen.tap("clip-name")
		XCTAssertEqual(try screen.find("page-search").name, "Nom de cette copie")
		XCTAssertEqual(try screen.find("page-search-close").name, "Ne rien changer")
		XCTAssertEqual(cards, ["deux"], "the copy being named stands alone")
		try keys.type("nombre", screen)
		XCTAssertEqual(cards, ["deux"], "a name searches nothing")
		try keys.type("\n", screen)
		XCTAssertNil(keys.search)
		XCTAssertEqual(cards.first, "Épinglé, nombre → deux", "a copy that has a name is one to keep")
		XCTAssertEqual(kept?.pinned.map(\.name), ["nombre"])
		// Changing it begins with the name it has, and giving up leaves it.
		try openActs("Épinglé, nombre → deux")
		XCTAssertEqual(try screen.find("clip-name").name, "Changer le nom")
		try screen.tap("clip-name")
		XCTAssertEqual(try screen.find("page-search").value, "nombre")
		try keys.type("s", screen)
		try screen.tap("page-search-close")
		XCTAssertEqual(cards.first, "Épinglé, nombre → deux")
		XCTAssertEqual(cards.count, 3)
	}

	// ======= Several together =======

	func testPastesSeveralCopiesInTheOrderTheyWereChosen() throws {
		try open()
		var joins: [String] = []
		page.onJoin = { joins.append($0) }
		try screen.tap("clips-choose")
		try screen.tap("clips-paste")
		XCTAssertEqual(written, [], "nothing is chosen yet")
		try screen.tap(card: "un")
		try screen.tap(card: "deux")
		XCTAssertTrue(try screen.find("un").isChosen)
		XCTAssertFalse(try screen.find("Lien, " + Self.link).isChosen)
		XCTAssertEqual(buttons(in: try screen.cell("un")).count, 0, "a copy being chosen offers nothing else")
		try screen.tap("Coller (2)")
		XCTAssertEqual(written, ["un\ndeux"])
		try screen.tap("Une par ligne")
		XCTAssertEqual(joins, ["blank"])
		XCTAssertTrue(screen.has("Une ligne vide entre deux"))
		try screen.tap("clips-paste")
		XCTAssertEqual(written.last, "un\n\ndeux")
		try screen.tap("clips-choose")
		XCTAssertFalse(screen.has("clips-paste"))
		XCTAssertFalse(try screen.find("un").isChosen)
	}

	// ======= Order =======

	private func openOrder() throws {
		try open(fill: { for text in ["un", "deux"] { $0.pin(text, true) } })
		XCTAssertEqual(Array(cards.prefix(2)), ["Épinglé, deux", "Épinglé, un"])
		try screen.tap("clips-order")
	}

	func testPutsThePinnedCopiesInOrder() throws {
		try openOrder()
		XCTAssertTrue(screen.has("Garder cet ordre"))
		try screen.tap("Descendre : deux")
		XCTAssertEqual(kept?.pinned.map(\.text), ["un", "deux"])
		// At the end there is no place below.
		kept = nil
		try screen.tap("Descendre : deux")
		XCTAssertNil(kept)
		try screen.tap("clips-order-done")
		XCTAssertEqual(Array(cards.prefix(2)), ["Épinglé, un", "Épinglé, deux"])
		XCTAssertFalse(screen.has("clips-order-done"))
	}

	func testDragsAPinnedCopyByItsHandle() throws {
		try openOrder()
		let list = try XCTUnwrap(screen.views(ClipOrder.self).first)
		XCTAssertEqual(list.numberOfRows(inSection: 0), 2)
		let (first, second) = (IndexPath(row: 0, section: 0), IndexPath(row: 1, section: 0))
		XCTAssertTrue(list.isEditing)
		XCTAssertEqual(list.dataSource?.tableView?(list, canMoveRowAt: first), true)
		XCTAssertEqual(list.delegate?.tableView?(list, editingStyleForRowAt: first), UITableViewCell.EditingStyle.none, "no line has a red button")
		XCTAssertEqual(list.delegate?.tableView?(list, shouldIndentWhileEditingRowAt: first), false)
		list.dataSource?.tableView?(list, moveRowAt: second, to: first)
		XCTAssertEqual(kept?.pinned.map(\.text), ["un", "deux"])
	}

	func testTheSearchEndsTheOrder() throws {
		try openOrder()
		try screen.tap("page-search")
		XCTAssertEqual(screen.views(ClipOrder.self).count, 0)
		XCTAssertEqual(cards.count, 3)
	}

	// ======= Emptying =======

	private func addPicture(to clips: inout Clips) throws -> Clips.Picture {
		let picture = Clips.Picture(file: "test-\(UUID().uuidString).png", type: "public.png", bytes: 2_000_000)
		let image = UIGraphicsImageRenderer(size: CGSize(width: 300, height: 200)).pngData { context in
			UIColor.red.setFill()
			context.fill(CGRect(x: 0, y: 0, width: 300, height: 200))
		}
		let file = ClipStore.files.file(picture)
		try image.write(to: file)
		addTeardownBlock { try? FileManager.default.removeItem(at: file) }
		clips.add(picture, now: 4)
		return picture
	}

	func testEmptiesThePageAfterAQuestion() throws {
		var fault: Error?
		try open(fill: { clips in
			clips.pin("un", true)
			do { _ = try addPicture(to: &clips) } catch { fault = error }
		})
		XCTAssertNil(fault)
		try screen.tap("clips-bin")
		let title = try XCTUnwrap(screen.names.first { $0.hasPrefix("4 copies, ") })
		XCTAssertTrue(title.contains("2"), "the room of the picture is told: \(title)")
		try screen.tap("Ne rien oublier")
		XCTAssertNil(kept)
		XCTAssertFalse(screen.has("clips-empty-not"), "the question leaves with its answer")
		try screen.tap("clips-bin")
		try screen.tap("Oublier les images, sauf les épinglées")
		XCTAssertEqual(kept?.all.map(\.text), [Self.link, "deux", "un"])
		try screen.tap("clips-bin")
		XCTAssertFalse(screen.has("clips-empty-pictures"), "no picture is left")
		try screen.tap("Tout oublier, sauf ce qui est épinglé")
		XCTAssertEqual(cards, ["Épinglé, un"])
	}

	func testAPictureIsShownSmallAndGivenWhole() throws {
		var (picture, given): (Clips.Picture?, [Clips.Picture]) = (nil, [])
		try open(fill: { clips in picture = try? addPicture(to: &clips) })
		page.onPicture = { given.append($0) }
		let cell = try screen.cell("Image")
		let shown = try XCTUnwrap(pictures(in: cell).first { $0.contentMode == .scaleAspectFit }?.image)
		XCTAssertLessThan(shown.size.width * shown.scale, 300, "a page of photos must fit the memory of a keyboard")
		XCTAssertEqual(shown.size.width / shown.size.height, 1.5, accuracy: 0.05)
		try screen.tap(card: "Image")
		XCTAssertEqual(given.map(\.file), [picture?.file])
		XCTAssertEqual(written, [])
	}

	private func pictures(in view: UIView) -> [UIImageView] {
		if view.isHidden { return [] }
		return [view as? UIImageView].compactMap { $0 } + view.subviews.flatMap(pictures)
	}
}

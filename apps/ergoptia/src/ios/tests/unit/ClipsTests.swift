// apps/ergoptia/src/ios/tests/unit/ClipsTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// The copies kept, what the bar offers of the last one, and the cases of PartsTest.java for what a text holds.
final class ClipsTests: XCTestCase {
	private func rules() throws -> ClipRules { try ClipRules(json: Data(Fixtures.text("clipboard.json").utf8)) }

	private func clips(_ all: [Clips.Clip] = [], now: Double = 0, _ change: (inout Settings) -> Void = { _ in }) throws -> Clips {
		var settings = try Settings(SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8)))
		change(&settings)
		return try Clips(all, limits: .init(settings), rules: rules(), now: now)
	}

	func testACopyIsKeptOnceAndFirst() throws {
		var clips = try clips()
		for (i, text) in ["un", "deux", "un", "  \n"].enumerated() { clips.add(text, now: Double(i)) }
		XCTAssertEqual(clips.all.map(\.text), ["un", "deux"])
		clips.pin("deux", true)
		clips.add("trois", now: 5)
		XCTAssertEqual(clips.found("").map(\.text), ["deux", "trois", "un"], "the pinned ones first")
		clips.add("deux", now: 6)
		XCTAssertTrue(clips.all[0].isPinned, "copied again, it stays pinned")
		clips.clear()
		XCTAssertEqual(clips.all.map(\.text), ["deux"])
	}

	func testAPinnedCopyHasANameAndAPlace() throws {
		var clips = try clips()
		for (i, text) in ["un", "deux", "trois", "quatre"].enumerated() { clips.add(text, now: Double(i)) }
		for text in ["un", "deux"] { clips.pin(text, true) }
		clips.name("trois", " Été ")
		XCTAssertEqual(clips.pinned.map(\.text), ["trois", "deux", "un"], "a copy with a name is one to keep")
		clips.move("un", to: 0)
		XCTAssertEqual(clips.pinned.map(\.text), ["un", "trois", "deux"])
		XCTAssertEqual(clips.found("").map(\.text), ["un", "trois", "deux", "quatre"])
		XCTAssertEqual(clips.found("ete").map(\.text), ["trois"])
		clips.add("trois", now: 9)
		XCTAssertEqual(clips.pinned.map(\.text), ["un", "trois", "deux"], "copied again, it keeps its place")
		XCTAssertEqual(clips.all[0].name, "Été")
		clips.pin("quatre", true)
		XCTAssertEqual(clips.pinned.first?.text, "quatre", "one just pinned comes first")
		let kept = try JSONDecoder().decode([Clips.Clip].self, from: JSONEncoder().encode(clips.all))
		XCTAssertEqual(try self.clips(kept).pinned.map(\.text), ["quatre", "un", "trois", "deux"])
		clips.name("trois", "")
		XCTAssertNil(clips.all[0].name)
		XCTAssertTrue(clips.all[0].isPinned)
	}

	func testCopiesOfBeforeTheirNamesAreRead() throws {
		let old = try JSONDecoder().decode([Clips.Clip].self, from: Data(#"[{"text":"un","at":1,"isPinned":true}]"#.utf8))
		XCTAssertEqual(try clips(old).pinned.map(\.text), ["un"])
	}

	func testTheNameOfACopyOffersItsText() throws {
		var clips = try clips()
		let long = String(repeating: "mot ", count: 20)
		for text in ["12 rue des Lilas", long, "secret"] { clips.add(text, isSensitive: text == "secret", now: 0) }
		clips.name("12 rue des Lilas", "Adresse")
		clips.name(long, "Été")
		clips.name("secret", "adieu")
		XCTAssertEqual(
			clips.named("mon ad"), [Tip(label: "Adresse → 12 rue des Lilas", kind: .saved("12 rue des Lilas"), removed: "ad")],
			"never the private one")
		XCTAssertEqual(clips.named("éTé").first?.label.hasSuffix("…"), true)
		XCTAssertTrue(clips.named("a").isEmpty, "one letter is too little")
		XCTAssertTrue(clips.named("ad ").isEmpty)
	}

	func testCopiesLeaveAfterTheirTime() throws {
		let day = 24.0 * 3600
		var all = try clips()
		for (text, at) in [("vieux", 0.0), ("épinglé", 0), ("neuf", 29 * day), ("482913", 29 * day)] { all.add(text, now: at) }
		all.pin("épinglé", true)
		XCTAssertEqual(Set(try clips(all.all, now: 30.5 * day).all.map(\.text)), ["vieux", "épinglé", "neuf"], "no time ends a text at first; a code serves once")
		let later = try clips(all.all, now: 30.5 * day) { $0["clipDays"] = .number(30) }
		XCTAssertEqual(Set(later.all.map(\.text)), ["épinglé", "neuf"])
		XCTAssertTrue(try clips(all.all) { $0["clipDays"] = .number(-1) }.all.isEmpty)
		XCTAssertEqual(try clips(all.all, now: 29 * day) { $0["clipDays"] = .number(0) }.all.count, 4)
	}

	func testACopyIsFoundByItsWordsAndByWhatItIs() throws {
		var clips = try clips()
		for text in ["https://example.org/page", "Élan du matin", "moi@example.org", "#6cb6ff"] { clips.add(text, now: 0) }
		XCTAssertEqual(clips.found("elan mat").map(\.text), ["Élan du matin"])
		XCTAssertEqual(clips.found("lien").map(\.text), ["https://example.org/page"])
		XCTAssertEqual(clips.found("couleur").map(\.text), ["#6cb6ff"])
		XCTAssertTrue(clips.found("soir").isEmpty)
	}

	func testEachLimitIsTheUsersChoice() throws {
		var few = try clips { $0["clipMost"] = .number(200) }
		for i in 0..<250 { few.add("texte \(i)", now: Double(i)) }
		XCTAssertEqual(few.all.count, 200)
		XCTAssertEqual(few.all.last?.text, "texte 50", "the oldest leave")
		var short = try clips { $0["clipLongest"] = .number(10_000) }
		short.add(String(repeating: "a", count: 10_001), now: 0)
		XCTAssertTrue(short.all.isEmpty)
		var light = try clips { $0["clipWeight"] = .number(1_000_000) }
		for i in 0..<12 { light.add("\(i)" + String(repeating: "a", count: 99_000), now: Double(i)) }
		XCTAssertEqual(light.all.count, 10)
		var codes = try clips { $0["clipCodes"] = .number(-1) }
		codes.add("482913", now: 0)
		XCTAssertEqual(try clips(codes.all, now: 24 * 3600).all.count, 0, "an hour, until the user chooses")
		XCTAssertEqual(try clips(codes.all, now: 24 * 3600) { $0["clipCodes"] = .number(-1) }.all.count, 1)
	}

	/// What an application marks as private has a time of its own, and a search does not tell what it says.
	func testAPrivateCopyLeavesAfterItsTime() throws {
		var all = try clips()
		all.add("MotDePasse", isSensitive: true, now: 0)
		XCTAssertEqual(try clips(all.all, now: 3599).all.count, 1)
		XCTAssertTrue(try clips(all.all, now: 3600).all.isEmpty, "an hour, as the maintainer chose")
		XCTAssertEqual(try clips(all.all, now: 86_000) { $0["clipSensitive"] = .number(-1) }.all.count, 1)
		XCTAssertTrue(all.found("motdepasse").isEmpty)
		XCTAssertEqual(all.found("sensible").count, 1)
		all.add("MotDePasse", now: 5)
		XCTAssertEqual(all.all.map(\.isSensitive), [true], "copied again without the mark, it stays private")
		var never = try clips { $0["clipSensitive"] = .number(0) }
		never.add("MotDePasse", isSensitive: true, now: 0)
		XCTAssertTrue(never.all.isEmpty)
	}

	func testPicturesHaveTheirOwnLimits() throws {
		func picture(_ i: Int, _ bytes: Int = 1_000_000) -> Clips.Picture { .init(file: "\(i).png", type: "public.png", bytes: bytes) }
		var all = try clips { $0["clipPicturesMost"] = .number(10) }
		for i in 0..<12 { all.add(picture(i), now: Double(i)) }
		all.add("un texte", now: 20)
		XCTAssertEqual(all.files.count, 10)
		XCTAssertFalse(all.files.contains("0.png"))
		XCTAssertEqual(all.all.count, 11, "they take no place of the texts")
		all.add(picture(50, 16_000_001), now: 30)
		XCTAssertFalse(all.files.contains("50.png"), "too heavy")
		XCTAssertEqual(all.found("image").count, 10)
		XCTAssertEqual(try clips(all.all, now: 8 * 24 * 3600).all.map(\.text), ["un texte"], "a week, and the texts a month")
		var heavy = try clips { $0["clipPicturesTotal"] = .number(64) }
		for i in 0..<6 { heavy.add(picture(i, 15_000_000), now: Double(i)) }
		XCTAssertEqual(heavy.files, ["2.png", "3.png", "4.png", "5.png"])
		XCTAssertTrue(try clips(heavy.all) { $0["clipPictures"] = .flag(false) }.all.isEmpty)
	}

	func testTheBarOffersTheCopyAndWhatItHolds() throws {
		func offers(_ clips: Clips, now: Double = 1, cleans: Bool = false, masks: Bool = false, hasParts: Bool = true) -> [String] {
			clips.offers(now, hasParts: hasParts, cleans: cleans, hasSensitive: true, masks: masks).filter { $0.kind != .refuse }.map(\.label)
		}
		var all = try clips()
		all.add("Votre code est 482913 : https://exemple.fr/a?utm_source=sms&id=2", now: 0)
		let link = "https://exemple.fr/a?utm_source=sms&id=2"
		XCTAssertEqual(offers(all).dropFirst(), ["482913", link])
		XCTAssertEqual(offers(all, cleans: true).last, "https://exemple.fr/a?id=2")
		XCTAssertEqual(offers(all, hasParts: false).count, 1)
		XCTAssertTrue(offers(all, now: 601).isEmpty, "ten minutes after")
		all.use()
		XCTAssertTrue(offers(all).isEmpty, "once written, it is offered no more")
		all.add("un\ndeux", now: 2)
		let whole = try XCTUnwrap(all.offers(3, hasParts: true, cleans: false, hasSensitive: true, masks: false).first)
		XCTAssertEqual(whole.label, "un deux")
		let field = Field()
		let model = try Fixtures.model(field, Fixtures.words())
		XCTAssertFalse(model.isInWord)
		model.take(whole)
		XCTAssertEqual(field.before, "un\ndeux", "it is written whole")
		XCTAssertTrue(model.isInWord)
		all.add("secret", isSensitive: true, now: 4)
		XCTAssertEqual(offers(all, now: 5, masks: true), [Clips.dots])
		XCTAssertEqual(all.offers(5, hasParts: true, cleans: false, hasSensitive: false, masks: false), [])
	}

	// ======= What a text holds =======

	func testThePartsOfAText() throws {
		let rules = try rules()
		let cases = [
			("Voir https://ergopti.fr/a?b=1, puis www.exemple.fr.", "LINK=https://ergopti.fr/a?b=1;LINK=www.exemple.fr;"),
			("(https://fr.wikipedia.org/wiki/Clavier)", "LINK=https://fr.wikipedia.org/wiki/Clavier;"),
			("Écrire à moi+a@exemple.co.uk.", "MAIL=moi+a@exemple.co.uk;"),
			("Le 12/05/2026, votre code est 482 913.", "CODE=482 913;DATE=12/05/2026;"),
			("482913 est votre code de connexion", "CODE=482913;"),
			("Your code: 4829. Do not share it.", "CODE=4829;"),
			("Code postal 75011", ""),
			("2026 est votre année ? Non, 3 fois.", "CODE=2026;"),
			("Appeler le 06 12 34 56 78 ou +33 (0)1 23 45 67 89", "PHONE=06 12 34 56 78;PHONE=+33 (0)1 23 45 67 89;"),
			("Tél : 0612345678.", "PHONE=0612345678;"),
			("Rendez-vous mardi 3 février 2026 à 10 h", "DATE=mardi 3 février 2026;"),
			("Termin am Dienstag, den 3. Februar 2026 um 10 Uhr", "DATE=Dienstag, den 3. Februar 2026;"),
			("Vom 3. August 2026 bis zum 12. März.", "DATE=3. August 2026;DATE=12. März;"),
			("Cita el martes, 3 de febrero de 2026 a las 10", "DATE=martes, 3 de febrero de 2026;"),
			("Del 1.º de mayo al 5 de abril del 2027", "DATE=1.º de mayo;DATE=5 de abril del 2027;"),
			("Appuntamento martedì 3 febbraio 2026 alle 10", "DATE=martedì 3 febbraio 2026;"),
			("Aperto dal 1º maggio al 30 settembre", "DATE=1º maggio;DATE=30 settembre;"),
			("Reunião terça-feira, 3 de fevereiro de 2026 às 10h", "DATE=terça-feira, 3 de fevereiro de 2026;"),
			("De 1º de março a sábado, 5 de dezembro", "DATE=1º de março;DATE=sábado, 5 de dezembro;"),
			("Afspraak op dinsdag 3 februari 2026 om 10 uur", "DATE=dinsdag 3 februari 2026;"),
			("Van 3 mei tot vrijdag 4 september 2026", "DATE=3 mei;DATE=vrijdag 4 september 2026;"),
			("Am 3. Platz, 3 de cada 10, 3 maisons, 5 meisjes, il 3 per mille", ""),
			("Due by December 24, 2026 or 2026-12-31", "DATE=December 24, 2026;DATE=2026-12-31;"),
			("Total : 1 234,50 €, dont $12.99 de port", "AMOUNT=1 234,50 €;AMOUNT=$12.99;"),
			("12 euros et 3 chats", "AMOUNT=12 euros;"),
			("version 1.2.3, IP 192.168.1.10, 12:30, 3/4 de tasse", ""),
			("IBAN FR76 3000 6000 0112 3456 7890 189", ""),
			("Rien ici", ""),
			(" https://ergopti.fr ", ""),
			("06 12 34 56 78", ""),
			("a@b.fr puis a@b.fr", "MAIL=a@b.fr;")
		]
		for (text, parts) in cases {
			XCTAssertEqual(rules.parts(of: text).map { "\($0.kind.rawValue.uppercased())=\($0.text);" }.joined(), parts, text)
		}
		var many = (10..<40).map { "\($0) € " }.joined()
		XCTAssertEqual(rules.parts(of: many).count, 6)
		while many.utf16.count <= 5000 { many += many }
		XCTAssertTrue(rules.parts(of: many).isEmpty, "a book is not searched")
		for (text, kind) in [("06 12 34 56 78", ClipRules.Kind.phone), ("12/05/2026", .date), ("3. Februar 2026", .date), ("12,50 €", .amount), ("Bonjour", .text)] {
			XCTAssertEqual(rules.kind(text), kind, text)
		}
	}

	func testALinkLosesItsTrackers() throws {
		let rules = try rules()
		let cases = [
			("https://exemple.fr/a?utm_source=x&id=3&utm_medium=y&fbclid=Z#titre", "https://exemple.fr/a?id=3#titre"),
			("https://exemple.fr/a?utm_source=x", "https://exemple.fr/a"),
			("https://exemple.fr/a#xtor=RSS-1", "https://exemple.fr/a"),
			("https://exemple.fr/a?UTM_Source=x&b", "https://exemple.fr/a?b"),
			("https://youtu.be/abc?si=k3Y&t=42", "https://youtu.be/abc?t=42"),
			("https://www.youtube.com/watch?v=abc&si=k3Y&pp=z", "https://www.youtube.com/watch?v=abc"),
			("https://exemple.fr/?si=1&t=2&ref=3", "https://exemple.fr/?si=1&t=2&ref=3"),
			("https://notyoutube.com/?si=1", "https://notyoutube.com/?si=1"),
			("https://www.amazon.co.uk/dp/B0/ref=sr_1_1?qid=1&th=1&tag=me-21", "https://www.amazon.co.uk/dp/B0?th=1&tag=me-21"),
			("https://amazon.exemple.fr/dp/B0?qid=1", "https://amazon.exemple.fr/dp/B0?qid=1"),
			("https://www.google.com/url?sa=t&url=https%3A%2F%2Fexemple.fr%2Fa%3Futm_id%3D1%26b%3D2&ved=3", "https://exemple.fr/a?b=2"),
			("https://l.facebook.com/l.php?u=https%3A%2F%2Fexemple.fr%2F&h=x", "https://exemple.fr/"),
			("https://www.google.com/url?q=%zz", "https://www.google.com/url?q=%zz"),
			("https://www.google.com/url?q=javascript:alert(1)", "https://www.google.com/url?q=javascript:alert(1)"),
			("https://www.google.com/search?q=chat&ved=1&ei=2", "https://www.google.com/search?q=chat"),
			("Lire https://exemple.fr/?gclid=1, puis rire.", "Lire https://exemple.fr/, puis rire."),
			("https://exemple.fr/?q=$1\\2&gclid=1", "https://exemple.fr/?q=$1\\2"),
			("https://exemple.fr/?", "https://exemple.fr/?"),
			("utm_source=x", "utm_source=x"),
			("https://exemple.fr/?signature=1&sid=2&gclide=3&utm=4", "https://exemple.fr/?signature=1&sid=2&gclide=3&utm=4"),
			("https://youtu.be/a?signature=1&si=2#t=4", "https://youtu.be/a?signature=1#t=4")
		]
		for (text, clean) in cases { XCTAssertEqual(rules.clean(text), clean) }
	}
}

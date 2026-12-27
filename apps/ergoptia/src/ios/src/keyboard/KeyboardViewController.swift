// apps/ergoptia/src/ios/src/keyboard/KeyboardViewController.swift

import ErgoptiDictionary
import KeyboardCore
import UIKit

/// The keyboard as iOS starts it: gives the model the text of the app, and the screen what the model says.
final class KeyboardViewController: UIInputViewController, KeyboardViewDelegate {
	private static let mostClips = 50

	/// The field of the app, as the model writes in it.
	/// iOS calls a keyboard on its main thread alone, which the shared code cannot know.
	private final class Target: TextTarget, @unchecked Sendable {
		private let proxy: @MainActor () -> UITextDocumentProxy

		init(_ proxy: @escaping @MainActor () -> UITextDocumentProxy) { self.proxy = proxy }

		var before: String { MainActor.assumeIsolated { proxy().documentContextBeforeInput ?? "" } }
		var after: String { MainActor.assumeIsolated { proxy().documentContextAfterInput ?? "" } }
		var selected: String? { MainActor.assumeIsolated { proxy().selectedText } }
		func insert(_ text: String) { MainActor.assumeIsolated { proxy().insertText(text) } }
		func move(_ characters: Int) {
			MainActor.assumeIsolated { proxy().adjustTextPosition(byCharacterOffset: characters) }
		}
		func deleteBackward() { MainActor.assumeIsolated { proxy().deleteBackward() } }
	}

	/// What to take apart once this controller ends. iOS keeps the view of a closed keyboard, and with it all that
	/// stands on it: five openings held five engines.
	private final class Remains: @unchecked Sendable {
		var clear: (@MainActor () -> Void)?
	}

	private let remains = Remains()
	private lazy var target = Target { [unowned self] in textDocumentProxy }
	private var model: KeyboardModel!
	private var words: WordService!
	private var keys: KeyboardView!
	private var bar: TipsBar!
	private var pageView: UIView?
	private let strip = HandStrip()
	private var height: NSLayoutConstraint!
	private var keysHeight: NSLayoutConstraint!
	private var barHeight: NSLayoutConstraint!
	/// How far the bar and the keys stand from both sides of the screen.
	private var insets: (left: [NSLayoutConstraint], right: [NSLayoutConstraint]) = ([], [])
	private var settingsDate: Date?
	private var likely: [String: Float] = [:]
	private var emojis: Emojis?

	// ======= Life =======

	override func viewDidLoad() {
		super.viewDidLoad()
		load()
		remains.clear = { [weak view] in
			for part in view?.subviews ?? [] { part.removeFromSuperview() }
		}
	}

	// iOS ends a controller on its main thread, which a deinit cannot say.
	deinit {
		MainActor.assumeIsolated { [remains] in remains.clear?() }
		Memory.log("released")
	}

	/// Reads the settings and the data they choose, and builds the screen.
	private func load() {
		let started = ProcessInfo.processInfo.systemUptime
		Memory.log("at start")
		do {
			var settings = try Store.settings(Store.catalog())
			choices = try Store.choices()
			settings.follow(choices)
			settingsDate = Store.settingsDate
			words = try Store.words(settings)
			let typist = Typist(
				layout: try Store.layout(settings.layout), hotstrings: try Store.hotstrings(settings), words: words,
				wraps: try Store.wraps(), target: target)
			model = KeyboardModel(settings: settings, typist: typist, boards: try Store.boards(), target: target)
		} catch {
			Store.log.fault("the data cannot be read: \(error, privacy: .public)")
			fatalError("the keyboard cannot read its data: \(error)")
		}
		// Read after the first drawing: the emojis are not needed to type.
		if model.settings.flag("emojiTips") {
			DispatchQueue.main.async { [weak self] in self?.offerEmojis() }
		}
		if model.settings.flag("nameContacts") { offerNames() }
		Memory.log("with its data")
		build()
		Store.log.notice("built in \(Int((ProcessInfo.processInfo.systemUptime - started) * 1000)) ms")
	}

	/// Asks iOS for the names of the contacts. It gives the text replacements of its settings with them, which are none.
	private func offerNames() {
		requestSupplementaryLexicon { @Sendable [weak self] lexicon in
			// What it holds is read on the main thread alone, whichever one iOS answers on.
			Task { @MainActor in
				let names = lexicon.entries.filter { $0.userInput.lowercased() == $0.documentText.lowercased() }.map { $0.documentText }
				self?.model?.typist.names = Names(names)
			}
		}
	}

	private func offerEmojis() {
		let all = allEmojis()
		let uses = (try? Store.emojiUses()) ?? [:]
		model.typist.emojisNamed = { all.named($0, uses: uses, max: $1) }
	}

	private func allEmojis() -> Emojis {
		if let emojis { return emojis }
		do {
			let started = ProcessInfo.processInfo.systemUptime
			Memory.log("before the emojis")
			let every = try Emojis(list: Store.text("emoji-list.txt"), words: Store.text("emoji-words.txt"))
			Memory.log("with the emojis")
			let all = every.keeping(EmojiFont().draws)
			Memory.log("with those iOS draws")
			let counts = [all, every].map { $0.groups.reduce(0) { $0 + $1.emojis.count } }
			let time = Int((ProcessInfo.processInfo.systemUptime - started) * 1000)
			Store.log.notice("\(counts[0]) emojis of \(counts[1]) read in \(time) ms")
			emojis = all
			return all
		} catch {
			fatalError("the emojis cannot be read: \(error)")
		}
	}

	/// What the user chose over the keys, which iOS lets the keyboard keep in its own folder alone.
	private var choices = Settings.Choices()

	private var look: Look {
		let screen = UIScreen.main.bounds
		let sizes = Sizes(model.settings, model.mode, isLying: screen.width > screen.height)
		return Look(model.settings, sizes: sizes, isDark: traitCollection.userInterfaceStyle == .dark)
	}

	private var screenWidth: CGFloat { view.safeAreaLayoutGuide.layoutFrame.width }
	private var stand: Stand { Stand(model.settings, screen: screenWidth) }

	/// Gives the views the colors and the sizes of the settings, for the screen as it is held.
	private func dress() {
		let look = look
		(keys.look, bar.look) = (look, look)
		view.backgroundColor = UIColor(look.palette.back)
		strip.show(stand.side, look.palette)
		barHeight.constant = look.barHeight
	}

	/// Puts the keyboard at a side, or across the screen, and remembers it.
	private func put(_ side: Stand.Side) {
		choose(.text(side.rawValue), for: stand.id)
		fit()
		dress()
		changed()
	}

	private func choose(_ value: SettingsCatalog.Value, for id: String) {
		model.choose(value, for: id, in: &choices)
		do { try Store.save(choices) } catch { Store.log.error("a choice is not kept: \(error)") }
	}

	private func build() {
		for view in view.subviews { view.removeFromSuperview() }
		pageView = nil
		// A new model knows nothing of the screen yet.
		wasWide = false
		let look = look
		keys = KeyboardView(model: model, look: look)
		keys.delegate = self
		bar = TipsBar(
			look: look, keepsEmojis: model.settings.flag("emojiStays"), recalls: model.settings.flag("tipInput"))
		bar.isBelow = model.settings.flag("barBelow")
		keys.lentWidth = TipsBar.lentWidth
		bar.onTip = { [weak self] tip in
			self?.model.take(tip)
			self?.changed()
		}
		bar.onButton = { [weak self] kind in self?.press(kind) }
		view.backgroundColor = UIColor(look.palette.back)
		for part in [bar!, keys!] {
			part.translatesAutoresizingMaskIntoConstraints = false
			view.addSubview(part)
		}
		// The left and the right of the screen, whatever the direction of the language.
		let safe = view.safeAreaLayoutGuide
		insets = (
			[bar!, keys!].map { $0.leftAnchor.constraint(equalTo: safe.leftAnchor) },
			[bar!, keys!].map { safe.rightAnchor.constraint(equalTo: $0.rightAnchor) }
		)
		NSLayoutConstraint.activate(insets.left + insets.right)
		strip.onStand = { [weak self] in self?.put($0) }
		view.addSubview(strip)
		strip.show(stand.side, look.palette)
		barHeight = bar.heightAnchor.constraint(equalToConstant: look.barHeight)
		height = view.heightAnchor.constraint(equalToConstant: look.barHeight + keys.idealHeight)
		// The system holds its own height for an instant while the keyboard appears.
		height.priority = .required - 1
		// Under the letters, the offers leave them to the height of the thumbs.
		let (upper, lower): (UIView, UIView) = model.settings.flag("barBelow") ? (keys, bar) : (bar, keys)
		// iOS first gives a keyboard the whole screen: keys that followed it were drawn that large, for 12 MB a picture.
		keysHeight = keys.heightAnchor.constraint(equalToConstant: keys.idealHeight)
		NSLayoutConstraint.activate([
			height, keysHeight, barHeight,
			lower.topAnchor.constraint(equalTo: upper.bottomAnchor), lower.bottomAnchor.constraint(equalTo: view.bottomAnchor)
		])
	}

	override func viewWillAppear(_ animated: Bool) {
		super.viewWillAppear(animated)
		if Store.settingsDate != settingsDate { load() }
		start()
		keepClip()
		Memory.log("shown")
		DispatchQueue.main.asyncAfter(deadline: .now() + 2) { Memory.log("two seconds later") }
		Store.log.notice("shown on \(self.view.bounds.width) points, \(self.height.constant) high")
	}

	override func viewWillDisappear(_ animated: Bool) {
		super.viewWillDisappear(animated)
		do { try Store.save(learned: words.learned) } catch { Store.log.error("learned words not kept: \(error)") }
	}

	override func viewWillLayoutSubviews() {
		super.viewWillLayoutSubviews()
		fit()
		if keys.look.sizes != look.sizes || strip.side != stand.side { dress() }
		fitHeight()
	}

	/// Gives the keyboard its place across the screen: a wide one may be cut in two, one for a hand is narrow again.
	private func fit() {
		let screen = Double(screenWidth)
		let panel = stand.panel(in: screen)
		let isWide = panel.width >= KeyboardModel.wide
		if isWide != wasWide {
			wasWide = isWide
			model.setWide(isWide)
			changed()
		}
		let right = screen - panel.left - panel.width
		for inset in insets.left { inset.constant = panel.left }
		for inset in insets.right { inset.constant = right }
		let left = view.safeAreaLayoutGuide.layoutFrame.minX
		strip.frame = CGRect(
			x: left + (panel.left > 0 ? 0 : panel.width), y: 0, width: screen - panel.width, height: view.bounds.height)
	}

	private var wasWide = false

	override func traitCollectionDidChange(_ previous: UITraitCollection?) {
		super.traitCollectionDidChange(previous)
		guard model != nil, previous?.userInterfaceStyle != traitCollection.userInterfaceStyle else { return }
		dress()
		changed()
	}

	/// Releases what a page can read again: over its limit, iOS ends a keyboard without a word.
	override func didReceiveMemoryWarning() {
		super.didReceiveMemoryWarning()
		guard model != nil else { return }
		if model.page != .emojis {
			emojis = nil
			model.typist.emojisNamed = nil
		}
	}

	// ======= Fields =======

	private var field: FieldKind {
		switch textDocumentProxy.keyboardType {
		case .numberPad, .asciiCapableNumberPad: return .numbers(sign: nil)
		case .decimalPad: return .numbers(sign: Locale.current.decimalSeparator)
		case .emailAddress, .URL: return .address
		default: return .text
		}
	}

	private func start() {
		model.setNeedsGlobe(needsInputModeSwitchKey)
		bar.hasGlobe = needsInputModeSwitchKey
		model.start(field, isCode: textDocumentProxy.autocorrectionType == .no)
		changed()
	}

	override func textDidChange(_ textInput: UITextInput?) {
		super.textDidChange(textInput)
		guard isViewLoaded, model != nil else { return }
		if field != model.field { return start() }
		model.capitalize()
		changed()
	}

	/// Draws what a key, the app or the user changed.
	private func changed() {
		likely = model.typist.nextLetters()
		bar.keysHaveEmojis = model.keysHaveEmojis
		switch model.page {
		case .letters: bar.show(model.typist.tips())
		case .signs: bar.show(model.typist.sum().map { [$0] } ?? [])
		case .numbers: bar.show([])
		case .emojis, .clips: bar.showPageButtons()
		}
		placeWords()
		keys.refresh()
		showPage()
		fitHeight()
		keys.ready(model.page == .letters && model.typist.isStarReady)
	}

	/// The keys, then the keyboard, as high as the settings and the screen as it is held let them be.
	private func fitHeight() {
		keysHeight.constant = keys.idealHeight
		height.constant = keys.look.barHeight + keys.idealHeight
	}

	/// Tells the engine where the letters are, for the mistakes a finger makes.
	private func placeWords() {
		guard model.page == .letters else { return }
		words.place(model.board.keys.compactMap { key in
			let letter = key.kind == .space ? " " : key.code.flatMap { model.typist.layout.value($0, []) }
			guard let letter, letter.utf16.count == 1 else { return nil }
			return .init(letter: letter.utf16.first!, left: key.x, top: key.y, width: key.width, height: key.height)
		})
	}

	// ======= Keys =======

	func likelyLetters() -> [String: Float] { likely }

	func keyboardView(_ view: KeyboardView, movesCursorBy characters: Int) {
		textDocumentProxy.adjustTextPosition(byCharacterOffset: characters)
		model.typist.moved()
	}

	func keyboardView(_ view: KeyboardView, pressed key: Key, on level: Layout.Level?, touch: (x: Float, y: Float)?) {
		if let action = model.press(key, on: level, touch: touch, time: ProcessInfo.processInfo.systemUptime) {
			run(action)
			if action == .settings || action == .layouts { return }
		}
		changed()
	}

	func keyboardView(_ view: KeyboardView, drew trace: [(x: Float, y: Float)], ratio: Float) {
		var isWritten = false
		do { isWritten = try model.draw(trace, ratio: ratio) } catch { Store.log.error("no word drawn: \(error)") }
		changed()
		if !isWritten { bar.say("Aucun mot reconnu") }
	}

	func keyboardViewHeldShift(_ view: KeyboardView) -> Bool {
		guard model.holdShift() else { return false }
		changed()
		return true
	}

	/// A button of the bar does what its key would.
	private func press(_ kind: KeyKind) {
		let key = Key(kind: kind)
		if let action = model.press(key, time: ProcessInfo.processInfo.systemUptime) { run(action) }
		changed()
	}

	private func run(_ action: KeyAction) {
		let proxy = textDocumentProxy
		switch action {
		case .nextKeyboard: advanceToNextInputMode()
		case .hide: dismissKeyboard()
		// Apple forbids a keyboard to open an app other than the system settings.
		case .settings, .layouts: bar.say("Les réglages sont dans l’application du clavier")
		case .stand: put(stand.side == .full ? .right : .full)
		case .copy: copySelection()
		case .cut: if copySelection() { proxy.deleteBackward() }
		case .paste: if hasFullAccess, let text = UIPasteboard.general.string { model.write(text) }
		case .move(let by): move(by)
		case .moveLine(let by): move(lineLength(by))
		case .deleteForward: deleteForward(1)
		case .deleteWordForward: deleteForward(model.nextWord)
		}
	}

	private func move(_ by: Int) {
		textDocumentProxy.adjustTextPosition(byCharacterOffset: by)
		model.typist.moved()
	}

	/// The characters to the same column of the line above or below. Lines the app wraps cannot be seen from here.
	private func lineLength(_ by: Int) -> Int {
		let before = target.before.split(separator: "\n", omittingEmptySubsequences: false)
		let column = before.last?.count ?? 0
		if by < 0 {
			guard before.count > 1 else { return -column }
			let above = before[before.count - 2].count
			return -(column + 1 + max(0, above - column))
		}
		let after = target.after.split(separator: "\n", omittingEmptySubsequences: false)
		guard after.count > 1 else { return after.first?.count ?? 0 }
		return after[0].count + 1 + min(column, after[1].count)
	}

	private func deleteForward(_ count: Int) {
		let count = min(count, target.after.count)
		guard count > 0 else { return }
		move(count)
		for _ in 0..<count { textDocumentProxy.deleteBackward() }
	}

	@discardableResult
	private func copySelection() -> Bool {
		guard hasFullAccess, let text = textDocumentProxy.selectedText, !text.isEmpty else { return false }
		UIPasteboard.general.string = text
		keepClip()
		return true
	}

	// ======= Pages =======

	private func showPage() {
		let isPage = model.page == .emojis || model.page == .clips
		keys.isHidden = isPage
		bar.isBesideKeys = !isPage
		if !isPage || pageView?.tag != model.page.tag {
			pageView?.removeFromSuperview()
			pageView = nil
		}
		guard isPage, pageView == nil else { return }
		let page = model.page == .emojis ? emojiPage() : clipPage()
		page.tag = model.page.tag
		page.translatesAutoresizingMaskIntoConstraints = false
		view.addSubview(page)
		NSLayoutConstraint.activate([
			page.leftAnchor.constraint(equalTo: keys.leftAnchor), page.rightAnchor.constraint(equalTo: keys.rightAnchor),
			page.topAnchor.constraint(equalTo: keys.topAnchor), page.bottomAnchor.constraint(equalTo: keys.bottomAnchor)
		])
		pageView = page
		DispatchQueue.main.asyncAfter(deadline: .now() + 2) { Memory.log("on a page") }
	}

	private func emojiPage() -> UIView {
		let page = EmojiPage(emojis: allEmojis(), uses: (try? Store.emojiUses()) ?? [:])
		page.onEmoji = { [weak self] in self?.write(emoji: $0) }
		return page
	}

	private func write(emoji: String) {
		model.write(emoji)
		do {
			var uses = try Store.emojiUses()
			Emojis.use(emoji, in: &uses, now: Date().timeIntervalSinceReferenceDate)
			try Store.save(emojiUses: uses)
		} catch {
			Store.log.error("emoji not counted: \(error)")
		}
	}

	private func clipPage() -> UIView {
		let notice = hasFullAccess
			? "Rien de copié pour l’instant" : "iOS demande l’accès complet pour lire les textes copiés : Réglages, Clavier, Claviers"
		let page = ClipPage(clips: clips, notice: notice, look: look)
		page.onClip = { [weak self] text in
			self?.model.write(text)
			self?.model.show(.letters)
			self?.changed()
		}
		page.onForget = { [weak self] index in self?.clips.remove(at: index) }
		return page
	}

	private lazy var clips: [String] = (try? Store.clips()) ?? [] {
		didSet {
			do { try Store.save(clips: clips) } catch { Store.log.error("copied texts not kept: \(error)") }
		}
	}

	private var clipCount = 0

	/// Keeps the text copied last. iOS tells the user that the keyboard read it, so it is read once per copy.
	private func keepClip() {
		guard model.settings.flag("clips"), hasFullAccess, UIPasteboard.general.changeCount != clipCount else { return }
		clipCount = UIPasteboard.general.changeCount
		guard UIPasteboard.general.hasStrings, let text = UIPasteboard.general.string, !text.isEmpty else { return }
		clips = Array(([text] + clips.filter { $0 != text }).prefix(KeyboardViewController.mostClips))
	}
}

extension Page {
	/// Tells the views of the pages apart.
	fileprivate var tag: Int {
		switch self {
		case .letters: return 1
		case .signs: return 2
		case .numbers: return 3
		case .emojis: return 4
		case .clips: return 5
		}
	}
}

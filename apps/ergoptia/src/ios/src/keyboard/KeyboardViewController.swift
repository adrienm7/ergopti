// apps/ergoptia/src/ios/src/keyboard/KeyboardViewController.swift

import CoreMotion
import ErgoptiDictionary
import KeyboardCore
import UIKit

/// The keyboard as iOS starts it: gives the model the text of the app, and the screen what the model says.
final class KeyboardViewController: UIInputViewController, KeyboardViewDelegate, PageHost {
	/// The field of the app, as the model writes in it.
	/// iOS calls a keyboard on its main thread alone, which the shared code cannot know.
	private final class Target: TextTarget, @unchecked Sendable {
		private let proxy: @MainActor () -> UITextDocumentProxy
		/// The search of a page, which takes the keys while it is open.
		var search: SearchText?

		init(_ proxy: @escaping @MainActor () -> UITextDocumentProxy) { self.proxy = proxy }

		var before: String { search?.before ?? MainActor.assumeIsolated { proxy().documentContextBeforeInput ?? "" } }
		var after: String { search?.after ?? MainActor.assumeIsolated { proxy().documentContextAfterInput ?? "" } }
		var selected: String? { search == nil ? MainActor.assumeIsolated { proxy().selectedText } : nil }
		func insert(_ text: String) {
			if let search { return search.insert(text) }
			MainActor.assumeIsolated { proxy().insertText(text) }
		}
		func move(_ characters: Int) {
			if let search { return search.move(characters) }
			MainActor.assumeIsolated { proxy().adjustTextPosition(byCharacterOffset: characters) }
		}
		func deleteBackward() {
			if let search { return search.deleteBackward() }
			MainActor.assumeIsolated { proxy().deleteBackward() }
		}
	}

	/// What the big keys tell besides what a press does, on the main thread too.
	private final class Teller: BigKeysScreen, @unchecked Sendable {
		private weak var owner: KeyboardViewController?

		init(_ owner: KeyboardViewController) { self.owner = owner }

		func bigKeysChanged() { MainActor.assumeIsolated { owner?.changed() } }
		func bigKeysLit() { MainActor.assumeIsolated { owner?.showLight() } }
		func bigKeysRefused() { MainActor.assumeIsolated { owner?.feel(.refused) } }
		func bigKeysSound(_ milliseconds: Int) { MainActor.assumeIsolated { owner?.beeps.play(milliseconds) } }
	}

	/// What to take apart once this controller ends. iOS keeps the view of a closed keyboard, and with it all that
	/// stands on it: five openings held five engines.
	private final class Remains: @unchecked Sendable {
		var clear: (@MainActor () -> Void)?
	}

	private let remains = Remains()
	private let opening = Opening()
	private lazy var target = Target { [unowned self] in textDocumentProxy }
	private var model: KeyboardModel!
	private var words: WordService!
	private var keys: KeyboardView!
	private var bar: TipsBar!
	private var pageView: PageView?
	/// What holds the page: over the keys, or over the bar while the keys write in its search.
	private var pagePlace: [NSLayoutConstraint] = []
	private let feedback = Feedback()
	private let strip = HandStrip()
	/// The modes over the keys, then the handles and the sizes they try, which nothing keeps before « Terminé ».
	private var modes: ModesView?
	/// The block that edits the text.
	private var block: EditBlockView?
	private var handles: ResizeView?
	private var resizing: Resizing?
	private var tried: Settings?
	private let ground = GroundView()
	private let speech = Speech()
	private let motion = CMMotionManager()
	private let beeps = Beeps()
	private lazy var teller = Teller(self)
	private var height: NSLayoutConstraint!
	private var keysHeight: NSLayoutConstraint!
	private var barHeight: NSLayoutConstraint!
	/// How far the bar, then the keys, stand from both sides of the screen.
	private var insets: (left: [NSLayoutConstraint], right: [NSLayoutConstraint]) = ([], [])
	private var settingsDate: Date?
	private var wishesDate: Date?
	private var likely: [String: Float] = [:]
	private var hotstrings: Hotstrings!
	/// What the user chose when these were read. A keyboard just made by iOS finds what the one before it read.
	private struct Chosen: Equatable {
		let settings: Settings
		let wishes: Date?
	}
	private static let keptWords = Kept<Chosen, WordService>()
	private static let keptHotstrings = Kept<Settings, Hotstrings>()
	private static var emojis: Emojis?

	// ======= Life =======

	override func viewDidLoad() {
		super.viewDidLoad()
		Pace.onceDrawn { [weak self] in
			guard let self else { return }
			opening.log(over: model.settings.text("back").isEmpty ? "color" : "picture")
		}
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
		var laps = Laps()
		Memory.log("at start")
		do {
			var settings = try Store.settings(Store.catalog())
			Store.followBackups(settings)
			choices = Store.choices()
			settings.follow(choices)
			(settingsDate, wishesDate) = (Store.settingsDate, Store.wishesDate)
			layers = nil
			laps.end("settings")
			let wasDamaged = Store.hasDamagedWords
			words = try Self.keptWords.value(for: Chosen(settings: settings, wishes: wishesDate)) { try Store.words(settings) }
			if Store.hasDamagedWords, !wasDamaged { saying = Texts.Words.damagedNow }
			laps.end("words")
			hotstrings = Self.keptHotstrings.value(for: settings) { Store.hotstrings(settings) }
			let typist = Typist(
				layout: try Store.typed(settings), hotstrings: hotstrings, spaces: try Store.spaces(),
				rules: try Store.rules(), words: words, wraps: try Store.wraps(), target: target)
			laps.end("layout")
			if settings.flag("mail") { typist.addresses = try Store.addresses(settings) }
			if settings.flag("stats") {
				typist.counter = TypingCounter(Store.statistics(settings), rules: try Store.statisticsRules())
			}
			model = try KeyboardModel(
				settings: settings, typist: typist, boards: try Store.boards(), target: target, pause: Silence(), touches: Store.touches(settings))
			model.thumbs = Store.thumbs(settings)
			model.screen = teller
		} catch {
			Store.log.fault("the data cannot be read: \(error, privacy: .public)")
			fatalError("the keyboard cannot read its data: \(error)")
		}
		if model.settings.flag("nameContacts") { offerNames() }
		model.heldUses = Store.heldUses()
		Memory.log("with its data")
		laps.end("the rest")
		build()
		laps.end("views")
		Store.log.notice("built in \(laps.text, privacy: .public)")
	}

	/// Reads what the first drawing does without, once it is on the screen: iOS shows its own keyboard when ours is late.
	/// One thing at a time, so that a key pressed meanwhile waits for one alone.
	private func readTheRest() {
		if !hotstrings.isRead {
			var laps = Laps()
			hotstrings.read()
			laps.end("hotstrings")
			Store.log.notice("read after the drawing in \(laps.text, privacy: .public)")
			changed()
		}
		if layers == nil { DispatchQueue.main.async { [weak self] in self?.readLayers() } }
		guard model.settings.flag("emojiTips"), model.typist.emojisNamed == nil else { return }
		DispatchQueue.main.async { [weak self] in self?.offerEmojis() }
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

	/// What the keys do while the space bar is held, nil until it is read.
	private var layers: LayerBook?

	private func readLayers() {
		do { layers = try Store.layerBook(model.settings) } catch { Store.log.error("the layers cannot be read: \(error)") }
	}

	func layerBook() -> LayerBook? { layers }

	func keyboardView(_ view: KeyboardView, refuses why: String) {
		saying = why
		changed()
	}

	func keyboardViewTurned(_ view: KeyboardView) { changed() }

	private func offerEmojis() {
		let all = allEmojis()
		let uses = Store.emojiUses()
		model.typist.emojisNamed = { all.named($0, uses: uses, max: $1) }
	}

	private func allEmojis() -> Emojis {
		if let emojis = Self.emojis { return emojis }
		do {
			let started = ProcessInfo.processInfo.systemUptime
			Memory.log("before the emojis")
			let every = try Store.emojis()
			Memory.log("with the emojis")
			let all = every.keeping(EmojiFont().draws)
			Memory.log("with those iOS draws")
			let counts = [all, every].map { $0.groups.reduce(0) { $0 + $1.emojis.count } }
			let time = Int((ProcessInfo.processInfo.systemUptime - started) * 1000)
			Store.log.notice("\(counts[0]) emojis of \(counts[1]) read in \(time) ms")
			Self.emojis = all
			return all
		} catch {
			fatalError("the emojis cannot be read: \(error)")
		}
	}

	/// What the user chose over the keys, which iOS lets the keyboard keep in its own folder alone.
	private var choices = Settings.Choices()

	/// The settings the keys show: those the handles try, or those in force.
	private var shown: Settings { tried ?? model.settings }

	private var look: Look {
		let sizes = Sizes(shown, model.mode, screen: view.screen, share: stand.share)
		return Look(shown, sizes: sizes, isDark: traitCollection.userInterfaceStyle == .dark, isCalm: isSparing)
	}

	private var screenWidth: CGFloat { view.safeAreaLayoutGuide.layoutFrame.width }
	private var posture: Posture { Posture(width: screenWidth, least: min(view.screen.width, view.screen.height)) }
	private var stand: Stand { Stand(shown, posture) }

	/// Gives the views the colors and the sizes of the settings, for the screen as it is held.
	private func dress() {
		let look = look
		(keys.look, bar.look) = (look, look)
		view.backgroundColor = UIColor(look.palette.back)
		ground.show(look)
		strip.show(stand, look.palette)
		// A page is drawn once for all: it comes back with the new colors.
		guard pageView != nil else { return }
		if target.search != nil { startField() }
		closePage()
		showPage()
	}

	/// Gives the keyboard another mode for this way to hold the screen, and remembers it. The word being written goes on.
	private func put(_ mode: KeyboardMode) {
		closeModes()
		if mode == .thumbs, !model.parts(in: screenWidth) {
			saying = ModeData.Texts.noThumbs
			return changed()
		}
		choose(.text(mode.rawValue), for: stand.modeId)
		saying = mode.name
		settle()
	}

	/// Puts everything where the settings say, after a change of mode or of size.
	private func settle() {
		fit()
		dress()
		changed()
	}

	/// Shows the modes over the keys, or leaves them.
	private func toggleModes() {
		if modes != nil { return closeModes() }
		closeBlock()
		if handles != nil { return }
		if pageView != nil {
			closePage()
			startField()
			model.show(.letters)
			changed()
		}
		let list = ModesView(look: look, stand: stand, hasThumbs: model.parts(in: screenWidth))
		list.onMode = { [weak self] in self?.put($0) }
		list.onResize = { [weak self] in self?.resize() }
		list.onClose = { [weak self] in self?.closeModes() }
		cover(list, over: keys)
		modes = list
	}

	private func closeModes() {
		guard let list = modes else { return }
		modes = nil
		list.removeFromSuperview()
		UIAccessibility.post(notification: .layoutChanged, argument: keys)
	}

	/// Shows the block that edits the text in place of the keys, or beside them, or leaves it.
	private func toggleBlock() {
		if block != nil { return closeBlock() }
		if handles != nil { return }
		closeModes()
		if pageView != nil {
			closePage()
			startField()
			model.show(.letters)
			changed()
		}
		if layers == nil { readLayers() }
		guard let layers else { return }
		let block = EditBlockView(look: look, settings: model.settings, book: layers, hasSelection: target.selected != nil)
		block.onAct = { [weak self] action in
			guard let self else { return }
			keyboardView(keys, acts: action)
			// The copies have a page of their own.
			if model.page != .letters { closeBlock() }
		}
		block.onLetters = { [weak self] in self?.closeBlock() }
		block.onRefused = { [weak self] why in
			guard let self else { return }
			keyboardView(keys, refuses: why)
		}
		block.onFeel = { [weak self] in
			guard let self else { return }
			keyboardViewFeels(keys, .key)
		}
		let width = blockWidth
		if width > 0 { keys.keptHeight = keys.idealHeight }
		cover(block, over: keys, width: width)
		self.block = block
		if width > 0 { changed() }
	}

	private func closeBlock() {
		guard let block else { return }
		(self.block, keys.keptHeight) = (nil, nil)
		block.stop()
		block.removeFromSuperview()
		changed()
		UIAccessibility.post(notification: .layoutChanged, argument: keys)
	}

	/// How wide the block is beside the letters, or 0 when it takes their place.
	private var blockWidth: Double { stand.mode.isAcross ? EditBlock.beside(model.settings, width: Double(screenWidth)) : 0 }

	/// Puts a view over the keys alone, or over the whole keyboard, from one side of the screen to the other.
	/// - Parameter width: What it takes of that, at the side the settings say; 0 for all of it.
	private func cover(_ cover: UIView, over part: UIView, width: Double = 0) {
		cover.translatesAutoresizingMaskIntoConstraints = false
		view.addSubview(cover)
		let safe = view.safeAreaLayoutGuide
		let left = cover.leftAnchor.constraint(equalTo: safe.leftAnchor)
		let right = cover.rightAnchor.constraint(equalTo: safe.rightAnchor)
		let across = width == 0
			? [left, right] : [EditBlock.isMirrored(model.settings) ? left : right, cover.widthAnchor.constraint(equalToConstant: CGFloat(width))]
		NSLayoutConstraint.activate(across + [
			cover.topAnchor.constraint(equalTo: part.topAnchor), cover.bottomAnchor.constraint(equalTo: part.bottomAnchor)
		])
		UIAccessibility.post(notification: .screenChanged, argument: cover)
	}

	// ======= Sizes =======

	/// Shows the handles of this mode over the letters, whose sizes they change.
	private func resize() {
		closeModes()
		closeBlock()
		if model.page != .letters {
			model.show(.letters)
			changed()
		}
		let stand = stand
		resizing = Resizing(model.settings, stand, model.mode, screen: view.screen)
		let handles = ResizeView(look: look, handles: stand.mode.handles)
		handles.onAsk = { [weak self] in self?.answer($0) }
		cover(handles, over: view)
		self.handles = handles
		view.layoutIfNeeded()
		showHandles()
	}

	private func answer(_ ask: ResizeView.Ask) {
		guard var sizes = resizing else { return }
		let room = Resizing.Room(rows: Double(model.board.height), tallest: Double(keys.tallest), width: Double(screenWidth))
		switch ask {
		case .hold: sizes.hold()
		case .drag(let handle, let by): sizes.drag(handle, by: by, in: room)
		case .step(let handle, let isMore): sizes.step(handle, isMore: isMore, in: room)
		case .reset: sizes.reset()
		case .cancel: return endResizing()
		case .done:
			for change in sizes.changes { model.choose(change.value, for: change.id, in: &choices) }
			keepChoices()
			return endResizing()
		}
		resizing = sizes
		tried = sizes.tried
		fit()
		dress()
		fitHeight()
		view.layoutIfNeeded()
		showHandles()
	}

	private func endResizing() {
		(resizing, tried) = (nil, nil)
		handles?.removeFromSuperview()
		handles = nil
		if case .numbers = model.field { startField() }
		settle()
		UIAccessibility.post(notification: .layoutChanged, argument: keys)
	}

	/// Another field, or a keyboard that closes, ends what covers the keys: sizes nobody confirmed are not kept.
	private func leaveModes() {
		closeModes()
		closeBlock()
		if resizing != nil { endResizing() }
	}

	/// The handles follow the keys.
	private func showHandles() {
		guard let handles, let resizing else { return }
		let values = Dictionary(uniqueKeysWithValues: resizing.stand.mode.handles.map { ($0, resizing.value($0)) })
		handles.show(keys: handles.convert(keys.ground, from: keys), values: values, isSmall: model.hasSmallKeys)
	}

	private func keepChoices() {
		do { try Store.save(choices) } catch { Store.log.error("a choice is not kept: \(error)") }
	}

	private func choose(_ value: SettingsCatalog.Value, for id: String) {
		model.choose(value, for: id, in: &choices)
		keepChoices()
	}

	private func build() {
		for view in view.subviews { view.removeFromSuperview() }
		pageView = nil
		(modes, handles, resizing, tried) = (nil, nil, nil, nil)
		block = nil
		target.search = nil
		pagePlace = []
		read = nil
		// A new model knows nothing of the screen yet.
		(wasShown, placed) = ((false, false), nil)
		let look = look
		keys = KeyboardView(model: model, look: look)
		keys.delegate = self
		bar = TipsBar(look: look, choices: BarChoices(model.settings))
		bar.isBelow = model.settings.flag("barBelow")
		keys.lentWidth = bar.lentWidth
		bar.onTip = { [weak self] in self?.take($0) }
		bar.answers = { [weak self] in self?.model.typist.answers($0) ?? [] }
		bar.onAnswer = { [weak self] answer, tip in
			self?.model.typist.answer(answer, tip)
			self?.changed()
		}
		bar.onButton = { [weak self] kind in self?.press(kind) }
		view.backgroundColor = UIColor(look.palette.back)
		ground.frame = view.bounds
		ground.autoresizingMask = [.flexibleWidth, .flexibleHeight]
		view.addSubview(ground)
		ground.show(look)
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
		strip.onMode = { [weak self] in self?.put($0) }
		strip.onPlace = { [weak self] place in
			guard let self else { return }
			choose(.number(place), for: stand.placeId)
			settle()
		}
		view.addSubview(strip)
		strip.show(stand, look.palette)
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

	private func take(_ tip: Tip) {
		if case .copied = tip.kind { read?.use() }
		model.take(tip)
		changed()
	}

	override func viewWillAppear(_ animated: Bool) {
		super.viewWillAppear(animated)
		// Said first: a keyboard that is called and never shown would have stopped in what follows.
		Memory.log("called")
		if (Store.settingsDate, Store.wishesDate) != (settingsDate, wishesDate) { load() }
		start()
		followSteps()
		keepClip()
		Memory.log("shown")
		DispatchQueue.main.asyncAfter(deadline: .now() + 2) { Memory.log("two seconds later") }
		Store.log.notice("shown on \(self.view.bounds.width) points, \(self.height.constant) high")
		RunLines.keep()
	}

	override func viewDidAppear(_ animated: Bool) {
		super.viewDidAppear(animated)
		Opening.tell()
		DispatchQueue.main.async { [weak self] in self?.readTheRest() }
	}

	override func viewWillDisappear(_ animated: Bool) {
		super.viewWillDisappear(animated)
		leaveModes()
		keys.closeLayer()
		Memory.log("hidden")
		defer { RunLines.keep() }
		Pace.log()
		speech.stop()
		motion.stopAccelerometerUpdates()
		model.walk = nil
		// What waits for a silence, and the light, end with the keyboard.
		model.bigKeysLeave()
		model.typist.leave()
		model.leaveAlone(false)
		saveStatistics()
		do {
			// The user may have asked to forget them while this keyboard was open: they are read again without what goes.
			let (now, before) = (try Store.settings(Store.catalog()), model.settings)
			if let aims = model.aims, aims.hasLearned, now.forgottenTouches == before.forgottenTouches { try Store.save(touches: aims.encoded()) }
			guard (now.forgotten, now.forgottenAddresses) == (before.forgotten, before.forgottenAddresses), Store.wishesDate == wishesDate
			else { return }
			try Store.save(learned: words.learned)
			if model.thumbs.isChanged { try Store.save(model.thumbs) }
			let addresses = model.typist.addresses
			if let addresses { try Store.save(addresses) }
			if hasFullAccess {
				let known = words.known
				try Store.save(Store.Known(words: known.words, banned: known.banned, addresses: addresses?.all ?? [], isDamaged: Store.hasDamagedWords))
			}
		} catch { Store.log.error("what was learned is not kept: \(error)") }
	}

	/// Reads how the phone is shaken, to aim wider during a walk, for whoever asked for it and while the keyboard is open.
	private func followSteps() {
		guard model.settings.flag("walk"), !isSparing, motion.isAccelerometerAvailable, !motion.isAccelerometerActive else { return }
		model.walk = Walk()
		motion.accelerometerUpdateInterval = Walk.period
		motion.startAccelerometerUpdates(to: .main) { @Sendable [weak self] data, _ in
			guard let data else { return }
			let (pull, time) = (data.acceleration, data.timestamp)
			let strength = (pull.x * pull.x + pull.y * pull.y + pull.z * pull.z).squareRoot() * Walk.earth
			MainActor.assumeIsolated { self?.model?.walk?.felt(strength, at: time) }
		}
	}

	/// Writes what was counted, unless the user asked to erase it while this keyboard was open.
	private func saveStatistics() {
		slowed?.cancel()
		guard let counter = model.typist.counter, counter.hasChanged else { return }
		do {
			let now = try Store.settings(Store.catalog())
			guard now.forgottenStatistics == model.settings.forgottenStatistics else { return }
			try Store.save(counter.saved(), isShared: hasFullAccess)
		} catch { Store.log.error("the statistics are not kept: \(error)") }
	}

	/// Whether to do less because the battery is low, when the user asked for it.
	private var isSparing: Bool {
		guard model.settings.flag("lowBattery") else { return false }
		let device = UIDevice.current
		device.isBatteryMonitoringEnabled = true
		return ProcessInfo.processInfo.isLowPowerModeEnabled
			|| Battery.isLow(level: device.batteryLevel, isPlugged: device.batteryState == .charging || device.batteryState == .full)
	}

	override func viewWillLayoutSubviews() {
		super.viewWillLayoutSubviews()
		fit()
		// Handles of another way to hold the screen would size the wrong one.
		if let resizing, resizing.stand.posture != posture { endResizing() }
		if modes != nil, strip.stand?.posture != posture { closeModes() }
		if block != nil, strip.stand?.posture != posture { closeBlock() }
		if keys.look.sizes != look.sizes || strip.stand != stand {
			dress()
			fit()
		}
		fitHeight()
	}

	/// Gives the keyboard its place across the screen: it may be cut in two, and one for a hand is narrow again.
	private func fit() {
		let screen = Double(screenWidth)
		let stand = stand
		// The block that edits the text takes its room beside the letters.
		let beside = block == nil ? 0 : blockWidth
		var panel = stand.panel(in: screen - beside)
		if EditBlock.isMirrored(model.settings) { panel.left += beside }
		let now = (isWide: panel.width >= KeyboardModel.wide, isCut: stand.mode == .thumbs)
		if screen > 0, now != wasShown {
			wasShown = now
			model.setWide(now.isWide, isCut: now.isCut)
			return changed()
		}
		// The bar begins and ends where the keys do. A page, or the pad of numbers, takes the whole width.
		let sizes = keys.look.sizes
		let isLying = UIScreen.main.bounds.width > UIScreen.main.bounds.height
		model.standing = "\(stand.place)\(isLying ? "-flat" : "")"
		model.setHand(isLeft: stand.mode == .left || sizes.isLeft)
		let ground = sizes.keys(in: panel.width, isPad: false)
		model.setWidth(ground.width, centerMargin: sizes.apart)
		// The hand or the width may have moved the keys.
		keys.refresh()
		let isWhole = model.page == .numbers || pageView != nil
		func inset(_ free: Double) -> Double { isWhole ? 0 : max(0, free + sizes.space / 2 - TipsBar.inset) }
		let right = screen - panel.left - panel.width
		// The bar keeps the whole width over both.
		(insets.left[0].constant, insets.left[1].constant) = (beside > 0 ? 0 : panel.left + inset(ground.left), panel.left)
		(insets.right[0].constant, insets.right[1].constant) = (beside > 0 ? 0 : right + inset(panel.width - ground.left - ground.width), right)
		// The buttons stand beside the keys: a wide screen leaves a room where no thumb goes.
		let left = view.safeAreaLayoutGuide.layoutFrame.minX
		let buttons = stand.mode == .float ? Stand.target : Stand.beside
		strip.frame = CGRect(
			x: left + (panel.left > right ? panel.left - buttons : panel.left + panel.width), y: 0, width: buttons, height: view.bounds.height)
	}

	/// Whether the keyboard was wide, and in two halves.
	private var wasShown = (isWide: false, isCut: false)

	override func traitCollectionDidChange(_ previous: UITraitCollection?) {
		super.traitCollectionDidChange(previous)
		guard model != nil, previous?.userInterfaceStyle != traitCollection.userInterfaceStyle else { return }
		dress()
		changed()
	}

	/// Releases what a page can read again: over its limit, iOS ends a keyboard without a word.
	override func didReceiveMemoryWarning() {
		super.didReceiveMemoryWarning()
		GroundView.forget()
		guard model != nil else { return }
		if model.page != .emojis {
			Self.emojis = nil
			model.typist.emojisNamed = nil
		}
	}

	// ======= Fields =======

	private var field: FieldKind {
		switch textDocumentProxy.keyboardType {
		case .numberPad, .asciiCapableNumberPad: return .numbers(sign: nil)
		case .decimalPad: return .numbers(sign: Locale.current.decimalSeparator)
		case .emailAddress: return .mail
		case .URL: return .address
		default: return .text
		}
	}

	/// What the application asks of the text of this field, and of Enter there.
	private var manners: FieldManners {
		let proxy = textDocumentProxy
		var manners = FieldManners()
		manners.isCode = proxy.autocorrectionType == .no
		manners.hasCapitals = proxy.autocapitalizationType != UITextAutocapitalizationType.none
		switch proxy.returnKeyType {
		case .search, .google, .yahoo: manners.enter = .search
		case .send: manners.enter = .send
		case .go, .join, .route, .continue, .emergencyCall: manners.enter = .open
		case .next: manners.enter = .next
		case .done: manners.enter = .done
		default: manners.enter = .line
		}
		manners.isSearch = manners.enter == .search || proxy.keyboardType == .webSearch
		return manners
	}

	/// Writes in the field of the application from now on.
	private func startField() { model.start(field, manners) }

	private func start() {
		leaveModes()
		keys.closeLayer()
		model.setNeedsGlobe(needsInputModeSwitchKey)
		bar.hasGlobe = needsInputModeSwitchKey
		model.typist.options.guesses = !isSparing
		listen()
		startField()
		changed()
	}

	/// Counts the keys of this field, but for a password, which iOS should never give this keyboard, and for our own searches.
	private func listen() {
		model.typist.counter?.listens = target.search == nil && textDocumentProxy.isSecureTextEntry != true
	}

	/// What puts the speed back to 0 once the user stops.
	private var slowed: DispatchWorkItem?

	private func showSpeed() {
		guard let counter = model.typist.counter, model.settings.flag("statsBar") else { return }
		slowed?.cancel()
		bar.wordsPerMinute = counter.speed
		if counter.speed == 0 { return }
		let work = DispatchWorkItem { [weak self] in self?.showSpeed() }
		slowed = work
		// A little after the silence, not at its very end: the speed would still stand.
		DispatchQueue.main.asyncAfter(deadline: .now() + counter.idleSeconds + 0.1, execute: work)
	}

	override func textDidChange(_ textInput: UITextInput?) {
		super.textDidChange(textInput)
		guard isViewLoaded, model != nil, target.search == nil else { return }
		if field != model.field || manners != model.manners { return start() }
		model.capitalize()
		changed()
	}

	/// Draws what a key, the app or the user changed.
	private func changed() {
		likely = model.typist.nextLetters()
		(bar.keysHaveEmojis, bar.isWriting) = (model.keysHaveEmojis, model.typist.isWriting)
		bar.isQuiet = model.takesQuiet ? model.isQuiet : nil
		(bar.layoutName, bar.isCuttable) = (model.typist.layout.name, model.mode.isWide || stand.mode == .thumbs)
		switch model.page {
		case .letters: bar.show(numberTips() + copyTips() + namedTips() + model.tips())
		case .signs: bar.show(numberTips() + (model.typist.sum().map { [$0] } ?? []))
		case .numbers: bar.show(numberTips())
		case .emojis, .clips, .layouts: bar.showPageButtons()
		}
		showSpeed()
		placeWords()
		keys.refresh()
		showPage()
		fit()
		fitHeight()
		keys.ready(model.page == .letters && model.typist.isStarReady)
		if let text = saying { bar.say(text) }
		saying = nil
		block?.hasSelection = target.selected != nil
		if model.big?.scan != nil { model.offered = bar.inSight }
	}

	/// The light of the writing with one button moved.
	private func showLight() {
		guard let keys else { return }
		let scan = model.big?.scan
		bar.light { scan?.lights(.tip($0)) ?? false }
		keys.setNeedsDisplay()
	}

	/// Read only for a field of numbers: nothing else needs what was copied.
	private func numberTips() -> [Tip] {
		guard case .numbers = model.field else { return [] }
		let copied = hasFullAccess ? clips.fresh(ClipStore.now) : nil
		return model.numberTips(copied: copied?.isSensitive == true && !model.settings.flag("clipSensitiveTips") ? nil : copied?.text)
	}

	/// What was just copied, between two words.
	private func copyTips() -> [Tip] {
		guard hasFullAccess, model.field == .text, !model.isInWord, read?.isOn == true else { return [] }
		let settings = model.settings
		return clips.offers(
			ClipStore.now, hasParts: settings.flag("clipParts"), cleans: settings.flag("clipClean"),
			hasSensitive: settings.flag("clipSensitiveTips"), masks: settings.flag("clipSensitiveMask"))
	}

	/// The saved texts whose name is being typed.
	private func namedTips() -> [Tip] {
		guard hasFullAccess, model.field == .text, read?.isOn == true else { return [] }
		return clips.named(target.before)
	}

	/// What the bar says until the next key.
	private var saying: String?

	/// The keys, then the keyboard, as high as the settings and the screen as it is held let them be.
	private func fitHeight() {
		let isSearching = target.search != nil
		// A hidden view draws nothing, however high a list makes it.
		keysHeight.constant = isSearching ? keys.idealHeight : max(keys.idealHeight, pageView?.leastHeight ?? 0)
		let (page, look) = (pageView, keys.look)
		barHeight.constant = isSearching ? page?.searchHeight ?? 0 : page == nil ? look.barHeight : look.sizes.barHeight
		height.constant = barHeight.constant + keysHeight.constant
	}

	/// The board whose letters the engine knows, and how high its keys were for their width.
	private var placed: (board: Int, ratio: Float)?

	/// Tells the engine where the letters are, for the mistakes a finger makes.
	private func placeWords() {
		let ratio = keys.ratio
		guard model.page == .letters, placed?.board != model.boardVersion || placed?.ratio != ratio else { return }
		placed = (model.boardVersion, ratio)
		model.ratio = ratio
		words.place(model.neighbours)
	}

	// ======= Keys =======

	func likelyLetters() -> [String: Float] { likely }

	func keyboardView(_ view: KeyboardView, movesCursorBy characters: Int) {
		move(characters)
	}

	func keyboardView(_ view: KeyboardView, erasesWords count: Int?) {
		if let count { model.eraseWords(count) } else { model.endErasing() }
		changed()
	}

	func keyboardView(_ view: KeyboardView, pressed key: Key, on level: Layout.Level?, touch: (x: Float, y: Float)?) {
		if let action = model.press(key, on: level, touch: touch, time: view.moment) {
			run(action)
		}
		// A key led to another list: the search ends, and the keys write in the application again.
		if target.search != nil, model.page.isList {
			let page = model.page
			closePage()
			startField()
			model.show(page)
		}
		changed()
	}

	func keyboardView(_ view: KeyboardView, picked sign: String) {
		let before = model.heldUses
		model.pick(sign)
		if model.heldUses != before {
			do { try Store.save(model.heldUses) } catch { Store.log.error("the signs used most are not kept: \(error)") }
		}
		changed()
	}

	func keyboardView(_ view: KeyboardView, pressed key: Key, _ gesture: BigGesture, on level: Layout.Level?) {
		model.press(key, gesture, on: level, time: view.moment)
		changed()
	}

	func keyboardView(_ view: KeyboardView, pressedTogether keys: [Key]) {
		model.press(together: keys)
		changed()
	}

	func keyboardViewPressedAnywhere(_ view: KeyboardView) {
		feel(.key)
		guard let chosen = model.pressScan(time: view.moment) else { return }
		switch chosen {
		case .tip(let tip): take(tip)
		case .key(let action):
			if let action { run(action) }
			changed()
		}
		// Now that the bar shows what may follow, the light goes over it first.
		model.big?.scan?.start()
	}

	func keyboardView(_ view: KeyboardView, drew trace: [(x: Float, y: Float)], ratio: Float) {
		var isWritten = false
		do { isWritten = try model.draw(trace, ratio: ratio) } catch { Store.log.error("no word drawn: \(error)") }
		changed()
		if !isWritten { bar.say(Texts.Keyboard.nothingRead) }
	}

	func keyboardViewHeldShift(_ view: KeyboardView) -> Bool {
		guard model.holdShift() else { return false }
		changed()
		return true
	}

	func keyboardView(_ view: KeyboardView, acts action: String) {
		if let left = model.act(action, time: view.moment) { run(left) }
		changed()
	}

	/// A button of the bar does what its key would.
	private func press(_ kind: KeyKind) {
		let key = Key(kind: kind)
		if let action = model.press(key, time: ProcessInfo.processInfo.systemUptime) { run(action) }
		if kind == .quiet, model.isQuiet { saying = Texts.Keyboard.leftAlone }
		changed()
	}

	private func run(_ action: KeyAction) {
		let proxy = textDocumentProxy
		switch action {
		case .nextKeyboard: advanceToNextInputMode()
		case .hide: dismissKeyboard()
		// Apple forbids a keyboard to open an app other than the system settings.
		case .settings: saying = "Les réglages sont dans l’application du clavier"
		case .speak: readAloud()
		case .stand: toggleModes()
		case .edit: toggleBlock()
		case .hands: put(stand.mode == .thumbs ? .standard : .thumbs)
		case .copy where !hasFullAccess, .cut where !hasFullAccess, .paste where !hasFullAccess: saying = Self.askAccess
		case .copy: if copySelection(), model.settings.flag("copyDrops") { dropSelection() }
		case .cut: if copySelection() { proxy.deleteBackward() }
		case .paste: if let text = UIPasteboard.general.string { model.write(given(text)) }
		case .move(let by): move(by)
		case .moveLine(let by): move(lineLength(by))
		case .deleteForward: deleteForward(1)
		case .deleteWordForward: deleteForward(model.nextWord)
		case .mode(let mode): put(mode)
		case .nextLayout: if model.settings.recentLayouts.count > 1, let next = model.settings.recentLayouts.last { use(layout: next) }
		case .lastLayout: if let last = model.settings.recentLayouts.dropFirst().first { use(layout: last) }
		}
	}

	/// Reads the selection aloud, or what iOS shows of the text, and stops at the second press.
	private func readAloud() {
		guard let text = Voice.text(selected: target.selected, before: target.before, after: target.after) else {
			saying = "Rien à lire ici"
			return
		}
		speech.toggle(text, rate: Double(model.settings.number("voiceRate")) / 100)
	}

	private func move(_ by: Int) {
		target.move(by)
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
		for _ in 0..<count { target.deleteBackward() }
	}

	@discardableResult
	private func copySelection() -> Bool {
		guard hasFullAccess, let text = textDocumentProxy.selectedText, !text.isEmpty else { return false }
		UIPasteboard.general.string = text
		keepClip()
		return true
	}

	/// What was copied is selected no more: the next key would erase it. iOS has no word for that, but the cursor that
	/// moves leaves the selection, and comes back to its end.
	private func dropSelection() {
		let step = target.after.isEmpty ? -1 : 1
		move(step)
		move(-step)
	}

	// ======= Pages =======

	/// What full access is for, said where it is missing: typing never needs it.
	private static let askAccess = "iOS demande l’accès complet pour copier et coller"

	private func showPage() {
		let page = model.page
		let isSearching = target.search != nil
		if !isSearching, !page.isList || pageView?.tag != page.tag { closePage() }
		if pageView == nil, page.isList {
			let view = makePage(page)
			view.tag = page.tag
			view.host = self
			view.translatesAutoresizingMaskIntoConstraints = false
			self.view.addSubview(view)
			pageView = view
			place()
			DispatchQueue.main.asyncAfter(deadline: .now() + 2) { Memory.log("on a page") }
		}
		keys.isHidden = pageView != nil && !isSearching
		bar.isHidden = isSearching || (pageView == nil && !keys.look.sizes.hasBar)
		bar.isBesideKeys = pageView == nil
	}

	private func closePage() {
		target.search = nil
		listen()
		pageView?.removeFromSuperview()
		pageView = nil
	}

	/// Puts the page over the keys, or over the bar while the keys write in its search.
	private func place() {
		guard let page = pageView else { return }
		NSLayoutConstraint.deactivate(pagePlace)
		let under: UIView = target.search == nil ? keys : bar
		pagePlace = [
			page.leftAnchor.constraint(equalTo: under.leftAnchor), page.rightAnchor.constraint(equalTo: under.rightAnchor),
			page.topAnchor.constraint(equalTo: under.topAnchor), page.bottomAnchor.constraint(equalTo: under.bottomAnchor)
		]
		NSLayoutConstraint.activate(pagePlace)
	}

	func pageSearches(_ page: PageView, _ text: SearchText?) {
		let shown = model.page
		target.search = text
		listen()
		if text != nil { model.start(.search) } else {
			startField()
			// Closing the search goes back to the list it was opened from.
			if let list = [Page.emojis, .clips, .layouts].first(where: { $0.tag == page.tag }), !shown.isList { model.show(list) }
		}
		place()
		changed()
	}

	func pageResized(_ page: PageView) { fitHeight() }

	private func makePage(_ page: Page) -> PageView {
		switch page {
		case .emojis: return emojiPage()
		case .layouts: return layoutPage()
		default: return clipPage()
		}
	}

	private func emojiPage() -> PageView {
		do {
			let page = EmojiPage(
				emojis: allEmojis(), texts: try Store.emojiTexts(), uses: Store.emojiUses(), tones: Store.emojiTones(), look: look)
			page.onEmoji = { [weak self] in self?.write($0, as: $1) }
			page.onTone = { emoji, written in
				do {
					var tones = Store.emojiTones()
					tones[emoji.id] = written == emoji.id ? nil : written
					try Store.save(emojiTones: tones)
				} catch {
					Store.log.error("skin tone not kept: \(error)")
				}
			}
			return page
		} catch {
			fatalError("the page of emojis cannot be read: \(error)")
		}
	}

	private func write(_ emoji: Emojis.Emoji, as written: String) {
		// The emoji goes to the application, even while the keys write in the search.
		textDocumentProxy.insertText(written)
		if target.search == nil { model.typist.moved() }
		do {
			var uses = Store.emojiUses()
			Emojis.use(emoji.id, in: &uses, now: Date().timeIntervalSinceReferenceDate)
			try Store.save(emojiUses: uses)
		} catch {
			Store.log.error("emoji not counted: \(error)")
		}
	}

	/// Types with another layout from now on.
	private func use(layout id: String) {
		do {
			let layout = try Store.layout(id, model.settings)
			closePage()
			choose(.text(id), for: "layout")
			startField()
			model.use(layout)
			readLayers()
		} catch {
			Store.log.error("layout \(id) not read: \(error)")
		}
	}

	private func layoutPage() -> PageView {
		do {
			let page = LayoutPage(
				items: try Store.layouts(), scores: try Store.scores(), current: model.typist.layout.id, settings: model.settings, look: look)
			page.onChoice = { [weak self] in self?.choose(.number($1), for: $0) }
			page.onLayout = { [weak self] id in
				self?.use(layout: id)
				self?.changed()
			}
			return page
		} catch {
			fatalError("the layouts cannot be read: \(error)")
		}
	}

	// ======= Copied texts =======

	private func clipPage() -> PageView {
		let notice = !hasFullAccess
			? "iOS ne laisse un clavier lire les textes copiés qu’avec l’accès complet : Réglages, Apps, \(Bundle.appName), Claviers. Taper n’en a jamais besoin."
			: clips.isOn ? "Rien de copié pour l’instant" : "Ce qui est copié n’est pas gardé : réglages du clavier, Presse-papiers"
		var all = clips
		all.tidy(ClipStore.now)
		let page = ClipPage(clips: all, settings: model.settings, notice: notice, look: look)
		page.onText = { [weak self] in self?.write(copied: $0) }
		page.onPicture = { [weak self] picture in
			guard let self else { return }
			do {
				try ClipStore.copy(picture)
				closePage()
				startField()
				saying = "Image prête : toucher le texte, puis « Coller »"
			} catch {
				Store.log.error("picture not copied: \(error)")
			}
			changed()
		}
		page.onChange = { [weak self] in self?.keep($0) }
		page.onJoin = { [weak self] in self?.choose(.text($0), for: "clipJoin") }
		return page
	}

	private func write(copied text: String) {
		closePage()
		startField()
		model.write(text)
		changed()
	}

	/// Read when they are first needed, and again after the settings changed.
	private var read: Clips?

	private var clips: Clips {
		if let read { return read }
		do {
			let clips = try ClipStore.read(model.settings)
			read = clips
			return clips
		} catch {
			fatalError("the copied texts cannot be read: \(error)")
		}
	}

	private func keep(_ clips: Clips) {
		read = clips
		do { try ClipStore.save(clips) } catch { Store.log.error("copied texts not kept: \(error)") }
	}

	/// Keeps what was copied last. iOS tells the user that the keyboard read it, so it is read once per copy.
	private func keepClip() {
		guard hasFullAccess, clips.isOn, ClipStore.isNew else { return }
		ClipStore.take(keepsPictures: model.settings.flag("clipPictures")) { [weak self] copy, isSensitive in
			guard let self else { return }
			var all = clips
			switch copy {
			case .text(let text): all.add(text, isSensitive: isSensitive, now: ClipStore.now)
			case .picture(let picture): all.add(picture, isSensitive: isSensitive, now: ClipStore.now)
			}
			// Even when nothing was added: the file of a picture that is not kept goes.
			keep(all)
			changed()
		}
	}

	/// A copied text as the user wants it written: its links may lose their trackers.
	private func given(_ text: String) -> String { model.settings.flag("clipClean") ? clips.rules.clean(text) : text }

	func keyboardViewFeels(_ view: KeyboardView, _ touch: Feedback.Touch) { feel(touch) }

	private func feel(_ touch: Feedback.Touch) {
		feedback.give(touch, sounds: model.settings.flag("sound"), vibrates: hasFullAccess && model.settings.flag("vibrate"))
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
		case .layouts: return 6
		}
	}
}

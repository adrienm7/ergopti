// apps/ergoptia/src/ios/src/app/NoticesRow.swift

import KeyboardCore
import SwiftUI
@preconcurrency import UserNotifications

/// What iOS answered when it was asked to let the app notify, and the way to change it.
struct NoticesRow: View {
	let title: String
	@EnvironmentObject private var model: AppModel
	@Environment(\.openURL) private var openURL

	var body: some View {
		Group {
			switch model.noticeAccess {
			case .notDetermined where model.hasNotices:
				// A file of settings turned one on: nobody was asked.
				VStack(alignment: .leading) {
					Button(title) { model.asksToNotify = [] }
					Text(Texts.Notices.missing).foregroundStyle(Color.beside)
				}
			case .notDetermined: ValueRow(title: title, value: Texts.Notices.waiting)
			case .denied:
				VStack(alignment: .leading) {
					Text(Texts.Notices.refused)
					Button(Texts.Notices.allow) { openURL(URL(string: UIApplication.openNotificationSettingsURLString)!) }
				}
			default: ValueRow(title: title, value: Texts.Notices.given)
			}
		}
		.accessibilityIdentifier("notice-access")
		.task { await model.readNoticeAccess() }
	}
}

/// Plans the notifications each time the app opens or one of their settings changes: iOS shows them by itself, and the
/// app does not run meanwhile.
extension AppModel {
	private var center: UNUserNotificationCenter { .current() }

	/// The kinds that this phone offers and the user turned on.
	private var noticesOn: [String: Notices.Choice] {
		var on: [String: Notices.Choice] = [:]
		for kind in notices.kinds where catalog.row(kind.id) != nil && settings.flag(kind.id) {
			on[kind.id] = .init(hour: settings.number(kind.id + "Hour"), days: settings.text(kind.id + "Days"))
		}
		return on
	}

	func readNoticeAccess() async { noticeAccess = await center.notificationSettings().authorizationStatus }

	var hasNotices: Bool { !noticesOn.isEmpty }

	/// Follows a change of the settings, whoever made it. It asks for nothing.
	func follow(noticesOf before: Settings) {
		let isConcerned = catalog.pages.first { $0.id == "notices" }!.rows.contains { $0.type != .slot && settings[$0.id] != before[$0.id] }
		if isConcerned { Task { await planNotices() } }
	}

	/// The user turned a switch on: the first one of a notification asks for the permission, once they know why.
	func turned(on id: String) {
		guard notices.kinds.contains(where: { $0.id == id }) else { return }
		Task {
			await readNoticeAccess()
			switch noticeAccess {
			case .notDetermined: asksToNotify = [id]
			case .denied: turnOff([id])
			default: break
			}
		}
	}

	/// What the user answered to why the permission is asked.
	func answer(notify isWanted: Bool, for turned: [String]) {
		Task {
			if isWanted {
				do { _ = try await center.requestAuthorization(options: [.alert, .sound]) } catch { problem = error.localizedDescription }
				await readNoticeAccess()
			}
			if !isWanted || noticeAccess == .denied { turnOff(turned) }
			await planNotices()
		}
	}

	private func turnOff(_ ids: [String]) { for id in ids { settings[id] = .flag(false) } }

	/// Gives iOS the notifications of the next days, in place of those it had.
	func planNotices() async {
		let on = noticesOn
		let now = Date()
		var noticed = Store.noticed()
		let sent = noticed.planned.compactMapValues { $0.filter { $0 <= now }.max() }
		noticed.planned = sent.mapValues { [$0] }
		center.removePendingNotificationRequests(withIdentifiers: notices.kinds.flatMap { kind in (0..<notices.days).map { "\(kind.id)-\($0)" } })
		if !on.isEmpty {
			let words = known?.known.words.count ?? 0
			// Forgotten since: counted from now.
			noticed.words = min(noticed.words, words)
			var shipped = settings
			shipped.hotstrings = []
			var tricks: [Hotstrings.Entry] = []
			if on["noticeTrick"] != nil {
				do { tricks = Notices.tricks(try Store.hotstrings(shipped)) } catch { Store.log.error("no hotstring of the day: \(error)") }
			}
			let facts = notices.facts(saved: noticed.saved, newWords: words - noticed.words, tricks: tricks, now: now)
			var counts: [String: Int] = [:]
			for due in notices.plan(facts, on: on, sent: sent, most: settings.number("noticeMost"), now: now) {
				let content = UNMutableNotificationContent()
				(content.title, content.body) = (due.title, due.text)
				content.interruptionLevel = settings.flag("noticeSound") ? .active : .passive
				if settings.flag("noticeSound") { content.sound = .default }
				let parts = Notices.calendar.dateComponents([.year, .month, .day, .hour, .minute], from: max(due.at, now.addingTimeInterval(60)))
				let request = UNNotificationRequest(
					identifier: "\(due.id)-\(counts[due.id, default: 0])", content: content, trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
				counts[due.id, default: 0] += 1
				do { try await center.add(request) } catch { Store.log.error("a notification is not planned: \(error)") }
				noticed.planned[due.id, default: []].append(due.at)
			}
		}
		save(noticed)
	}

	/// The user wrote a file of the settings.
	func noteSaved() { note { $0.saved = Date() } }

	/// The user read the list of the learned words.
	func noteWordsRead() { note { $0.words = known?.known.words.count ?? 0 } }

	private func note(_ change: (inout Noticed) -> Void) {
		var noticed = Store.noticed()
		change(&noticed)
		save(noticed)
		Task { await planNotices() }
	}

	private func save(_ noticed: Noticed) {
		do { try Store.save(noticed) } catch { Store.log.error("the notifications forget: \(error)") }
	}
}

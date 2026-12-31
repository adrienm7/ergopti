// apps/ergoptia/src/ios/src/app/WebSite.swift

import Foundation
import KeyboardCore
import Network

/// Reads the files of the languages from the site. It sends nothing of the user nor of the phone: no cookie, no account,
/// a name that every phone gives, and no list of the languages of the phone, which iOS would add by itself.
final class WebSite: NSObject, FileSite, URLSessionDataDelegate, @unchecked Sendable {
	private static let found = 200 // system-api: a status of HTTP, which Foundation gives as a number
	private static let missing = 404 // system-api: the same
	/// What a certificate that is not the one of the site ends with: something on the way answers in its place.
	private static let intercepted: Set<URLError.Code> = [
		.secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateHasUnknownRoot,
		.serverCertificateNotYetValid, .clientCertificateRejected, .appTransportSecurityRequiresSecureConnection
	]

	/// A transfer on its way.
	private struct Coming {
		var data = Data()
		let most: Int
		let progress: @Sendable (Int) -> Void
		let end: CheckedContinuation<Data, Error>
		var trouble: FileTrouble?
	}

	private let waits: FilePolicy.Transfer
	private let lock = NSLock()
	private var coming: [Int: Coming] = [:]
	private lazy var session: URLSession = {
		let options = URLSessionConfiguration.ephemeral
		options.httpAdditionalHeaders = ["User-Agent": "keyboard", "Accept-Language": "*"]
		(options.timeoutIntervalForRequest, options.timeoutIntervalForResource) = (waits.silenceSeconds, waits.longestSeconds)
		(options.httpShouldSetCookies, options.httpCookieAcceptPolicy, options.urlCache) = (false, .never, nil)
		return URLSession(configuration: options, delegate: self, delegateQueue: nil)
	}()

	init(_ waits: FilePolicy.Transfer) { self.waits = waits }

	private func locked<Value>(_ body: () -> Value) -> Value {
		lock.lock()
		defer { lock.unlock() }
		return body()
	}

	func read(_ address: String, most: Int, progress: @escaping @Sendable (Int) -> Void) async throws -> Data {
		guard let url = URL(string: address) else { throw FileTrouble.missing }
		let task = session.dataTask(with: url)
		return try await withTaskCancellationHandler {
			try await withCheckedThrowingContinuation { end in
				locked { coming[task.taskIdentifier] = Coming(most: most, progress: progress, end: end) }
				task.resume()
			}
		} onCancel: {
			task.cancel()
		}
	}

	func urlSession(
		_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse
	) async -> URLSession.ResponseDisposition {
		let code = (response as? HTTPURLResponse)?.statusCode
		if code == WebSite.found { return .allow }
		locked { coming[dataTask.taskIdentifier]?.trouble = code == WebSite.missing ? .missing : .blocked }
		return .cancel
	}

	func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
		let id = dataTask.taskIdentifier
		let (count, progress) = locked { () -> (Int, (@Sendable (Int) -> Void)?) in
			coming[id]?.data.append(data)
			// More than expected is not the file: the rest is not worth its data, nor its memory.
			guard let now = coming[id], now.data.count <= now.most else {
				coming[id]?.trouble = .blocked
				return (0, nil)
			}
			return (now.data.count, now.progress)
		}
		if let progress { progress(count) } else { dataTask.cancel() }
	}

	func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
		guard let ended = locked({ coming.removeValue(forKey: task.taskIdentifier) }) else { return }
		if let trouble = ended.trouble {
			ended.end.resume(throwing: trouble)
		} else if let error {
			let isIntercepted = (error as? URLError).map { WebSite.intercepted.contains($0.code) } ?? false
			ended.end.resume(throwing: isIntercepted ? FileTrouble.blocked : FileTrouble.network)
		} else {
			ended.end.resume(returning: ended.data)
		}
	}

	/// What iOS says of the network now. Its « low data mode » is the data saver of the phone.
	func network() async -> (isSaving: Bool, isMetered: Bool) {
		let monitor = NWPathMonitor()
		defer { monitor.cancel() }
		return await withCheckedContinuation { answer in
			let once = Once()
			monitor.pathUpdateHandler = { path in
				if once.first() { answer.resume(returning: (path.isConstrained, path.isExpensive)) }
			}
			monitor.start(queue: DispatchQueue(label: "network"))
		}
	}

	/// The monitor may speak again before it stops, and an answer is given once.
	private final class Once: @unchecked Sendable {
		private let lock = NSLock()
		private var isDone = false

		func first() -> Bool {
			lock.lock()
			defer { lock.unlock() }
			defer { isDone = true }
			return !isDone
		}
	}
}

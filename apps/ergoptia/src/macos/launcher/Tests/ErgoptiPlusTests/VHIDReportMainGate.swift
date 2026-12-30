// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportMainGate.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Main Gate
// DESCRIPTION:
// Stands between one thread and the system: before each call it names, the thread
// waits while the test changes something, then the call goes on, is refused, or is
// given another answer. This is how a test meets what happens between two calls
// that follow each other. Only Linux lets a program do this to itself; elsewhere
// the test says that it was skipped.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest

#if os(Linux) && arch(x86_64)
@_silgen_name("syscall") private func ask(_ number: Int, _ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int
#endif

enum VHIDReportMainGate {
	/// The calls a test may wait for, under their numbers.
	enum Call: Int {
		case statNumber = 5, process = 39, socket = 41, bind = 49, listen = 50, signal = 62, control = 72, chmod = 90, user = 102, session = 124
		case open = 257, stat = 262, random = 318, monitor = 434
	}
	enum Answer { case goOn, refuse(Int32), give(Int) }
	struct Question {
		let call: Call, words: [Int]
		/// The path that is asked about, when there is one: a file known by its number only has an empty one.
		var path: String {
			let place: [Call: Int] = [.chmod: 0, .open: 1, .stat: 1]
			guard let word = place[call], let text = UnsafePointer<CChar>(bitPattern: words[word]) else { return "" }
			return String(cString: text)
		}
		/// Asks the system now, so that something can still change before the launcher hears the answer.
		func answered() -> Answer {
			#if os(Linux) && arch(x86_64)
			let result = ask(call.rawValue, words[0], words[1], words[2], words[3], words[4], words[5])
			return result == -1 ? .refuse(errno) : .give(result)
			#else
			return .goOn
			#endif
		}
		/// The same for a question about a file, with a change in what is said of it.
		func answered(changing change: (inout stat) -> Void) -> Answer {
			let answer = answered()
			if case .give = answer, let value = UnsafeMutablePointer<stat>(bitPattern: words[call == .stat ? 2 : 1]) { change(&value.pointee) }
			return answer
		}
		/// What the system says of a process, with a change in its fields (its state is the first one, its birth the twentieth).
		func answered(in folder: URL, changing change: (inout [String]) -> Void) -> Answer {
			guard let text = try? String(contentsOfFile: path, encoding: .utf8), let name = text.lastIndex(of: ")") else { return .refuse(ESRCH) }
			var fields = text[text.index(after: name)...].split(separator: " ").map(String.init)
			guard fields.count > 19 else { return .refuse(ESRCH) }
			change(&fields)
			let changed = folder.appendingPathComponent("process"), whole = text[...name] + " " + fields.joined(separator: " ")
			guard (try? Data(whole.utf8).write(to: changed)) != nil else { return .refuse(EIO) }
			return .give(Int(Darwin.open(changed.path, O_RDONLY | O_CLOEXEC)))
		}
	}

	/// Runs the body on a thread of its own; each of these calls it makes is answered here, on this thread.
	static func run<T>(_ calls: [Call], answer: (Question) -> Answer, during body: @escaping () -> T) throws -> T {
		#if os(Linux) && arch(x86_64)
		let last = 110, ready = DispatchSemaphore(value: 0)
		var gate = -1, thread = 0, result: T?
		Thread.detachNewThread {
			thread = ask(own, 0, 0, 0, 0, 0, 0)
			gate = close(over: calls.map(\.rawValue) + [last])
			ready.signal()
			guard gate >= 0 else { return }
			result = body()
			_ = getppid()
		}
		ready.wait()
		guard gate >= 0 else { throw XCTSkip("this computer does not let a program stand between itself and the system") }
		serve(gate, thread: thread, last: last, answer: answer)
		LeaseGuardianFixture.until("the thread is done") { result != nil }
		return try XCTUnwrap(result)
		#else
		throw XCTSkip("only Linux lets a program stand between itself and the system")
		#endif
	}

	/// Who answers the calls of a thread that is not the test's own; nobody once the test is over.
	private final class Served { var answer: ((Question) -> Answer)?; init(_ answer: @escaping (Question) -> Answer) { self.answer = answer } }
	private static let lock = NSLock()
	private static var served: [Served] = []

	/// Answers for the system to the thread that asks for it, from now on and until `release`: a thread the launcher took
	/// from the system lives on after it, so the gate stays and lets everything pass.
	/// - Returns: False where a program cannot do this to itself.
	static func answerThisThread(_ answer: @escaping (Question) -> Answer) -> Bool {
		#if os(Linux) && arch(x86_64)
		let key = "VHIDReportMainGate"
		if let known = Thread.current.threadDictionary[key] as? Served { lock.withLock { known.answer = answer }; return true }
		let calls: [Call] = [.statNumber, .stat, .open, .control, .signal, .session]
		let one = Served(answer), thread = ask(own, 0, 0, 0, 0, 0, 0), ready = DispatchSemaphore(value: 0)
		var gate = -1
		lock.withLock { served.append(one) }
		Thread.current.threadDictionary[key] = one
		// Whoever answers comes first: from the gate on, this thread can do nothing without an answer.
		Thread.detachNewThread {
			ready.wait()
			guard gate >= 0 else { return }
			serve(gate, thread: thread, last: nil, answer: { question in lock.withLock { one.answer }?(question) ?? .goOn })
		}
		gate = close(over: calls.map(\.rawValue))
		ready.signal()
		guard gate >= 0 else { Thread.current.threadDictionary[key] = nil; return false }
		return true
		#else
		return false
		#endif
	}
	static func release() { lock.withLock { served.forEach { $0.answer = nil } } }

	#if os(Linux) && arch(x86_64)
	private static let own = 186
	/// Answers what this thread asks until it makes the last call, or for as long as it lives. A program it starts
	/// is behind the same gate, and always let through.
	private static func serve(_ gate: Int, thread: Int, last: Int?, answer: (Question) -> Answer) {
		defer { _ = Darwin.close(Int32(gate)) }
		while true {
			// Its id, the thread, then the call: its number, where it comes from and its six words.
			var asked = [UInt64](repeating: 0, count: 10)
			let heard = asked.withUnsafeMutableBytes { ask(16, gate, 0xc050_2100, Int(bitPattern: $0.baseAddress), 0, 0, 0) }
			guard heard == 0 else {
				var item = pollfd(fd: Int32(gate), events: Int16(POLLIN), revents: 0)
				if Darwin.poll(&item, 1, 0) == 1, item.revents & Int16(POLLHUP) != 0 { return }
				continue
			}
			let number = Int(asked[2] & 0xffff_ffff)
			var reply: [UInt64] = [asked[0], 0, 1 << 32]
			if let call = Call(rawValue: number), Int(asked[1] & 0xffff_ffff) == thread {
				let words: [Int] = asked[4...].map { Int(truncatingIfNeeded: $0) }
				switch answer(Question(call: call, words: words)) {
				case .goOn: break
				case .refuse(let error): reply[2] = UInt64(UInt32(bitPattern: -error))
				case .give(let value): reply[1] = UInt64(bitPattern: Int64(value)); reply[2] = 0
				}
			}
			_ = reply.withUnsafeMutableBytes { ask(16, gate, 0xc018_2101, Int(bitPattern: $0.baseAddress), 0, 0, 0) }
			if number == last { return }
		}
	}
	/// Makes this thread, and it alone, wait at each of these calls.
	/// - Returns: The number of the gate that is told of them, or -1.
	private static func close(over numbers: [Int]) -> Int {
		// Reads the number of the call, compares it with each one, then lets it pass or tells the gate.
		var program: [UInt64] = [0x20]
		for (index, number) in numbers.enumerated() {
			let jump = UInt64(numbers.count - index) << 16, value = UInt64(number) << 32
			program.append(0x15 | jump | value)
		}
		program.append(0x06 | 0x7fff_0000 << 32)
		program.append(0x06 | 0x7fc0_0000 << 32)
		_ = ask(157, 38, 1, 0, 0, 0, 0)
		return program.withUnsafeMutableBufferPointer { lines in
			var whole: [UInt64] = [UInt64(lines.count), UInt64(UInt(bitPattern: lines.baseAddress))]
			return whole.withUnsafeMutableBytes { ask(317, 1, 8, Int(bitPattern: $0.baseAddress), 0, 0, 0) }
		}
	}
	#endif
}
#endif

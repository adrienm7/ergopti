// apps/ergoptia/src/ios/tools/software-keyboard.swift

// Keeps the Mac's own keyboard away from a simulator, whose screen keyboard it would hide:
// software-keyboard.swift <simulator identifier>
// The UI tests connect it now and then, so it is sent away again until this program is stopped.
// Neither simctl nor a setting does it for a simulator without a window: the method is private to Xcode's
// CoreSimulator, so that its form is checked before it is called.

import Foundation

typealias Shared = @convention(c) (AnyObject, Selector, NSString, UnsafeMutableRawPointer?) -> Unmanaged<AnyObject>?
typealias DeviceSet = @convention(c) (AnyObject, Selector, UnsafeMutableRawPointer?) -> Unmanaged<AnyObject>?
typealias Connect = @convention(c) (AnyObject, Selector, Bool, Int, UnsafeMutableRawPointer?) -> Bool

let framework = "/Library/Developer/PrivateFrameworks/CoreSimulator.framework/CoreSimulator"
let period: UInt32 = 3

func fail(_ message: String) -> Never {
	FileHandle.standardError.write(Data("software-keyboard: \(message)\n".utf8))
	exit(1)
}

/// The code of a method, once its form is known to be the one it is called with.
/// - Parameter form: Its encoding as an expression: a yes or no is « B » on Apple silicon and « c » on Intel.
func method(_ target: AnyObject, _ name: String, form: String) -> IMP {
	let kind: AnyClass = object_getClass(target)!
	guard let method = class_getInstanceMethod(kind, NSSelectorFromString(name)),
		let encoding = method_getTypeEncoding(method).map({ String(cString: $0) })
	else { fail("no method \(name)") }
	let found = encoding.filter { !$0.isNumber }
	guard found.range(of: "^\(form)$", options: .regularExpression) != nil else { fail("\(name) has the form \(found), not \(form)") }
	return method_getImplementation(method)
}

guard CommandLine.arguments.count == 2 else { fail("a simulator identifier expected") }
guard dlopen(framework, RTLD_NOW) != nil, let context = NSClassFromString("SimServiceContext") else {
	fail("CoreSimulator cannot be opened")
}
let developer = ProcessInfo.processInfo.environment["DEVELOPER_DIR"] ?? CommandLine.arguments[0]
let sharedName = "sharedServiceContextForDeveloperDir:error:"
let service = unsafeBitCast(method(context, sharedName, form: #"@@:@\^@"#), to: Shared.self)(
	context, NSSelectorFromString(sharedName), developer as NSString, nil)?.takeUnretainedValue()
guard let service else { fail("no simulator service for \(developer)") }
let setName = "defaultDeviceSetWithError:"
let set = unsafeBitCast(method(service, setName, form: #"@@:\^@"#), to: DeviceSet.self)(
	service, NSSelectorFromString(setName), nil)?.takeUnretainedValue()
let devices = set?.value(forKey: "devices") as? [NSObject] ?? []
guard let device = devices.first(where: { ($0.value(forKey: "UDID") as? UUID)?.uuidString == CommandLine.arguments[1] })
else { fail("no simulator \(CommandLine.arguments[1])") }
let connectName = "setHardwareKeyboardEnabled:keyboardType:error:"
let connect = unsafeBitCast(method(device, connectName, form: #"[Bc]@:[Bc][cCsSiIqQ]\^@"#), to: Connect.self)
print("software-keyboard: the Mac's keyboard stays away")
while true {
	if !connect(device, NSSelectorFromString(connectName), false, 0, nil) { print("software-keyboard: refused") }
	fflush(stdout)
	sleep(period)
}

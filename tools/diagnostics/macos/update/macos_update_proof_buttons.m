// tools/diagnostics/macos/update/macos_update_proof_buttons.m
//
// Loaded into the published launcher by macos_update_proof.py, on a hosted
// runner only: it opens the menu's update command and then presses the default
// button of each update window, as a user does with the Return key.
//
// A hosted runner grants no Accessibility, so no other process can press a
// button there. From inside, the launcher's own window, button and Sparkle
// session run unchanged; only the finger on the key is replaced. Every press is
// written with the window's title, so the report says what was accepted.
//
// The same process environment reaches the embedded engine: the library removes
// itself from it first, and does nothing in any other executable.

#import <AppKit/AppKit.h>

static NSString *const kDirectoryVariable = @"ERGOPTI_UPDATE_PROOF_DIRECTORY";
static NSString *const kCommandVariable = @"ERGOPTI_UPDATE_PROOF_COMMAND";
static NSString *const kUpdateWindowClass = @"UpdatePromptWindow";
static const NSTimeInterval kPollSeconds = 0.5;

static NSString *gLogPath;

static void writeLine(NSString *line) {
	NSString *text = [line stringByAppendingString:@"\n"];
	NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath:gLogPath];
	if (handle == nil) {
		[text writeToFile:gLogPath atomically:NO encoding:NSUTF8StringEncoding error:nil];
		return;
	}
	[handle seekToEndOfFile];
	[handle writeData:[text dataUsingEncoding:NSUTF8StringEncoding]];
	[handle closeFile];
}

static NSButton *defaultButton(NSView *view) {
	if ([view isKindOfClass:[NSButton class]]) {
		NSButton *button = (NSButton *)view;
		if ([button.keyEquivalent isEqualToString:@"\r"] && button.enabled) return button;
	}
	for (NSView *child in view.subviews) {
		NSButton *found = defaultButton(child);
		if (found != nil) return found;
	}
	return nil;
}

static void pressDefaultButtons(void) {
	for (NSWindow *window in [NSApp.windows copy]) {
		if (!window.visible || ![NSStringFromClass(window.class) containsString:kUpdateWindowClass]) continue;
		NSButton *button = defaultButton(window.contentView);
		if (button == nil) continue;
		writeLine([NSString stringWithFormat:@"pressed\t%@\t%@", window.title, button.title]);
		[button performClick:nil];
	}
}

__attribute__((constructor)) static void start(void) {
	@autoreleasepool {
		NSDictionary<NSString *, NSString *> *environment = NSProcessInfo.processInfo.environment;
		NSString *directory = environment[kDirectoryVariable];
		NSString *command = environment[kCommandVariable];
		unsetenv("DYLD_INSERT_LIBRARIES");
		unsetenv(kDirectoryVariable.UTF8String);
		unsetenv(kCommandVariable.UTF8String);
		if (directory == nil || command == nil) return;
		gLogPath = [directory stringByAppendingPathComponent:@"buttons.log"];
		writeLine([NSString stringWithFormat:@"loaded\t%@", NSBundle.mainBundle.bundlePath]);
		__block BOOL asked = NO;
		dispatch_async(dispatch_get_main_queue(), ^{
			[NSTimer scheduledTimerWithTimeInterval:kPollSeconds repeats:YES block:^(NSTimer *timer) {
				id<NSApplicationDelegate> delegate = NSApp.delegate;
				if (!asked && [delegate respondsToSelector:@selector(application:openURLs:)]) {
					asked = YES;
					writeLine([NSString stringWithFormat:@"asked\t%@", command]);
					[delegate application:NSApp openURLs:@[ [NSURL URLWithString:command] ]];
					return;
				}
				pressDefaultButtons();
			}];
		});
	}
}

package keyboard;

/**
 * The crashes of the keyboard. The log keeps the classes of the errors and where they came from, never their messages: one
 * may quote what was typed. Android then does what it always does.
 */
final class Crash implements Thread.UncaughtExceptionHandler {

	/** How many lines of a stack are kept: for a crash, and for an error the keyboard goes on after. */
	static final int WHOLE = Shared.Tuning.LOGS_FRAMES,
		BRIEF = 4;
	private final Thread.UncaughtExceptionHandler then;

	private Crash(Thread.UncaughtExceptionHandler then) {
		this.then = then;
	}

	/** Watches this process, once. */
	static void watch() {
		Thread.UncaughtExceptionHandler was = Thread.getDefaultUncaughtExceptionHandler();
		if (!(was instanceof Crash)) Thread.setDefaultUncaughtExceptionHandler(new Crash(was));
	}

	@Override
	public void uncaughtException(Thread t, Throwable e) {
		try {
			Logger.error("crash", "The keyboard stopped on the thread « " + t.getName() + " »: " + told(e, WHOLE));
			Logger j = Logger.now();
			if (j != null) j.saveAll();
		} finally {
			if (then != null) then.uncaughtException(t, e);
		}
	}

	/** « IllegalStateException at keyboard.Clips.load:120 < … by IOException at … ». */
	static String told(Throwable e, int most) {
		StringBuilder b = new StringBuilder();
		// A cause may lead back to its own effect.
		for (int depth = 0; e != null && depth < most; e = e.getCause(), depth++) {
			b.append(depth == 0 ? "" : " by ").append(e.getClass().getName());
			StackTraceElement[] l = e.getStackTrace();
			for (int i = 0; i < Math.min(l.length, most); i++) b.append(i == 0 ? " at " : " < ")
				.append(l[i].getClassName())
				.append('.')
				.append(l[i].getMethodName())
				.append(':')
				.append(l[i].getLineNumber());
		}
		return b.toString();
	}
}

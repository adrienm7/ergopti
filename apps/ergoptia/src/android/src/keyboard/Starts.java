package keyboard;

import android.app.ActivityManager;
import android.app.ApplicationExitInfo;
import android.content.Context;
import android.content.SharedPreferences;
import android.content.pm.PackageInfo;
import android.content.pm.PackageManager;
import android.os.Build;
import java.io.BufferedReader;
import java.io.IOException;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
import java.util.List;

/** What the log says when a process begins: which version runs, whether it is a new one, and how the last ones ended. */
final class Starts {

	private static final String MODULE = "process",
		VERSION = "version",
		SEEN = "exit";

	private Starts() {}

	static void tell(Context c, SharedPreferences kept) {
		String now = version(c),
			was = kept.getString(VERSION, ""); // local-state: the version that ran last
		if (Logger.knowsExits()) exits(c, kept);
		Logger.info(MODULE, "Process started, version " + now + ", Android " + Build.VERSION.RELEASE + ".");
		if (now.equals(was)) return;
		if (!was.isEmpty()) Logger.info(MODULE, "Updated from " + was + " to " + now + ".");
		kept.edit().putString(VERSION, now).apply(); // local-state: the version that ran last
	}

	/** « 0.50.0 (82) ». */
	static String version(Context c) {
		PackageInfo i = info(c);
		return i.versionName + " (" + i.versionCode + ")";
	}

	static PackageInfo info(Context c) {
		try {
			return c.getPackageManager().getPackageInfo(c.getPackageName(), 0);
		} catch (PackageManager.NameNotFoundException e) {
			throw new IllegalStateException("our own package", e);
		}
	}

	/** The ends Android remembers and the log does not yet, the oldest first. */
	private static void exits(Context c, SharedPreferences kept) {
		ActivityManager m = (ActivityManager) c.getSystemService(Context.ACTIVITY_SERVICE);
		long seen = kept.getLong(SEEN, 0); // local-state: the last end of a process that was told
		List<ApplicationExitInfo> l = m.getHistoricalProcessExitReasons(c.getPackageName(), 0, Shared.Tuning.LOGS_EXITS);
		for (int i = l.size() - 1; i >= 0; i--) {
			ApplicationExitInfo e = l.get(i);
			if (e.getTimestamp() <= seen) continue;
			String told =
				"Process ended: " +
				reason(e.getReason()) +
				" on " +
				Logger.stamp(e.getTimestamp()) +
				", status " +
				e.getStatus() +
				", importance " +
				e.getImportance() +
				", " +
				e.getPss() +
				" kB.";
			if (bad(e.getReason())) Logger.error(MODULE, told + stuck(e));
			else Logger.info(MODULE, told);
			seen = e.getTimestamp();
		}
		kept.edit().putLong(SEEN, seen).apply(); // local-state: the last end of a process that was told
	}

	private static boolean bad(int reason) {
		return (
			reason == ApplicationExitInfo.REASON_CRASH ||
			reason == ApplicationExitInfo.REASON_CRASH_NATIVE ||
			reason == ApplicationExitInfo.REASON_ANR ||
			reason == ApplicationExitInfo.REASON_INITIALIZATION_FAILURE ||
			reason == ApplicationExitInfo.REASON_EXCESSIVE_RESOURCE_USAGE
		);
	}

	/** The name Android gives it. */
	private static String reason(int reason) {
		switch (reason) {
			case ApplicationExitInfo.REASON_EXIT_SELF:
				return "EXIT_SELF";
			case ApplicationExitInfo.REASON_SIGNALED:
				return "SIGNALED";
			case ApplicationExitInfo.REASON_LOW_MEMORY:
				return "LOW_MEMORY";
			case ApplicationExitInfo.REASON_CRASH:
				return "CRASH";
			case ApplicationExitInfo.REASON_CRASH_NATIVE:
				return "CRASH_NATIVE";
			case ApplicationExitInfo.REASON_ANR:
				return "ANR";
			case ApplicationExitInfo.REASON_INITIALIZATION_FAILURE:
				return "INITIALIZATION_FAILURE";
			case ApplicationExitInfo.REASON_PERMISSION_CHANGE:
				return "PERMISSION_CHANGE";
			case ApplicationExitInfo.REASON_EXCESSIVE_RESOURCE_USAGE:
				return "EXCESSIVE_RESOURCE_USAGE";
			case ApplicationExitInfo.REASON_USER_REQUESTED:
				return "USER_REQUESTED";
			default:
				return "reason " + reason;
		}
	}

	/** Where the main thread was when the keyboard did not answer: Android keeps the stacks, which hold no text. */
	private static String stuck(ApplicationExitInfo e) {
		if (e.getReason() != ApplicationExitInfo.REASON_ANR) return "";
		try (InputStream in = e.getTraceInputStream()) {
			return in == null ? "" : stack(new BufferedReader(new InputStreamReader(in, StandardCharsets.UTF_8)));
		} catch (IOException x) {
			Logger.warn(MODULE, "The stacks of the process that did not answer cannot be read.");
			return "";
		}
	}

	/** The calls of the main thread, out of the stacks of every thread. */
	static String stack(BufferedReader all) throws IOException {
		StringBuilder b = new StringBuilder();
		boolean main = false;
		int left = Shared.Tuning.LOGS_FRAMES;
		for (String line; (line = all.readLine()) != null; ) {
			line = line.trim();
			if (line.startsWith("\"")) {
				if (main) break;
				main = line.startsWith("\"main\"");
			} else if (main && line.startsWith("at ") && left-- > 0) b.append(b.length() == 0 ? " " : " < ").append(line);
		}
		return b.toString();
	}
}

package probe;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.os.Build;

/** Answers « am broadcast », which prints the data of the result. */
final class Answers {

	/** What answers a question, on the main thread. */
	interface Source {
		String answer(String what) throws Exception;
	}

	private static final int DONE = 1,
		FAILED = 2;

	private Answers() {}

	/** Listens for the questions of the shell until the receiver it returns is taken away. */
	static BroadcastReceiver on(Context c, String action, final Source source) {
		BroadcastReceiver r = new BroadcastReceiver() {
			@Override
			public void onReceive(Context context, Intent i) {
				try {
					setResult(DONE, source.answer(i.getStringExtra("what")), null);
				} catch (Exception e) {
					setResult(FAILED, android.util.Log.getStackTraceString(e), null);
				}
			}
		};
		IntentFilter filter = new IntentFilter(action);
		if (Build.VERSION.SDK_INT >= 33) c.registerReceiver(r, filter, Context.RECEIVER_EXPORTED);
		else c.registerReceiver(r, filter);
		return r;
	}
}

package keyboard;

import android.os.Handler;
import android.os.Looper;

/** The silence that ends a letter. It runs while no finger is on the board: a key pressed slowly is no silence. */
final class Silence implements Runnable {

	/** No silence is waited for. */
	private static final int NONE = -1;

	private final Handler hand = new Handler(Looper.getMainLooper());
	private final Runnable end;
	private int asked = NONE;
	private boolean touched;

	/** @param end What it does. */
	Silence(Runnable end) {
		this.end = end;
	}

	/** Waits for so many milliseconds, instead of what was asked before. */
	void start(int ms) {
		asked = ms;
		begin();
	}

	void stop() {
		asked = NONE;
		hand.removeCallbacks(this);
	}

	/** A finger is on the board, or the last one left it: the silence then begins. */
	void touched(boolean on) {
		if (on == touched) return;
		touched = on;
		begin();
	}

	private void begin() {
		hand.removeCallbacks(this);
		if (!touched && asked != NONE) hand.postDelayed(this, asked);
	}

	@Override
	public void run() {
		asked = NONE;
		end.run();
	}
}

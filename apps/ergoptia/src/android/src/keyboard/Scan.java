package keyboard;

import android.content.SharedPreferences;
import android.os.Handler;
import android.os.Looper;
import java.util.ArrayList;
import java.util.List;

/**
 * Writing with one button: the suggestions then each row of keys light up in turn, and a press chooses; then the keys of
 * that row do the same. The button is the whole keyboard, or any key of a switch or of a physical keyboard.
 */
final class Scan {

	static final String ID = "scan";
	/** How long each row and each key stays lit. */
	static final String STEP = "scanStep";
	static final int STEP_USUAL = Shared.Tuning.SCAN_STEP_USUAL;
	/** A row whose keys went by so many times was chosen by mistake. */
	private static final int TURNS = Shared.Tuning.SCAN_TURNS;
	/** The light rests after the rows went by this many times: a phone put down spends nothing. A press wakes it. */
	private static final int REST = Shared.Tuning.SCAN_REST;

	/** What is lit and what a press does. */
	interface Host {
		/** The rows, the suggestions first when there are some: each a list of numbers of its own. */
		List<List<Integer>> rows();
		void press(int what);
		void lit();
	}

	private final Host host;
	private final SharedPreferences prefs;
	private final Handler hand = new Handler(Looper.getMainLooper());
	private List<List<Integer>> rows = new ArrayList<List<Integer>>();
	private int row, key, turns;
	private boolean inside, running;
	private final Runnable step = new Runnable() {
		public void run() {
			next();
		}
	};

	Scan(SharedPreferences prefs, Host host) {
		this.prefs = prefs;
		this.host = host;
	}

	/** Begins again from the first row. */
	void start() {
		stop();
		rows = host.rows();
		if (rows.isEmpty()) return;
		running = true;
		row = key = turns = 0;
		inside = false;
		wait(1);
	}

	void stop() {
		hand.removeCallbacks(step);
		running = false;
		host.lit();
	}

	/** The first one of a turn stays longer: it comes by surprise. */
	private void wait(int steps) {
		hand.postDelayed(step, (long) steps * prefs.getInt(STEP, STEP_USUAL));
		host.lit();
	}

	private void next() {
		int size = inside ? rows.get(row).size() : rows.size(),
			now = (inside ? key : row) + 1;
		if (now == size) {
			now = 0;
			turns++;
			if (inside && turns == TURNS) {
				start();
				return;
			}
			if (turns == REST) {
				stop();
				return;
			}
		}
		if (inside) key = now;
		else row = now;
		wait(1);
	}

	/** The button. */
	void press() {
		if (!running) {
			start();
			return;
		}
		hand.removeCallbacks(step);
		List<Integer> l = rows.get(row);
		if (!inside && l.size() > 1) {
			inside = true;
			key = turns = 0;
			wait(1);
			return;
		}
		int what = l.get(inside ? key : 0);
		stop();
		host.press(what);
		start();
	}

	/** Whether this one is lit. */
	boolean lights(int what) {
		if (!running) return false;
		List<Integer> l = rows.get(row);
		return inside ? l.get(key) == what : l.contains(what);
	}
}

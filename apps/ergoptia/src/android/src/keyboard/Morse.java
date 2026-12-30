package keyboard;

import android.content.SharedPreferences;
import android.media.AudioManager;
import android.media.ToneGenerator;
import android.os.Handler;
import android.os.Looper;
import java.util.ArrayList;
import java.util.List;

/** The Morse code of the ITU, on one key or two. A silence ends the letter. */
final class Morse extends Way {

	static final String ID = "morse";
	static final String PAUSE = "morsePause",
		DASH = "morseDash",
		SOUND = "morseSound";
	static final int PAUSE_USUAL = Shared.Tuning.MORSE_PAUSE_USUAL,
		DASH_USUAL = 250;
	private static final String DOT = ".",
		LONG = "-";
	/** The longest sign has six signals: more are no letter, whatever follows. */
	private static final int MOST = Shared.Tuning.MORSE_MOST;
	/** How many of the letters that begin so are shown. */
	private static final int NEXT = Shared.Tuning.MORSE_NEXT;
	/** The sound of a dot, in ms, a dash being three of them, and its strength out of 100. */
	private static final int BEEP = Shared.Tuning.MORSE_BEEP,
		LOUD = 50;

	private final SharedPreferences prefs;
	private final StringBuilder waiting = new StringBuilder();
	private final Handler hand = new Handler(Looper.getMainLooper());
	private ToneGenerator tone;
	private final Runnable silence = new Runnable() {
		public void run() {
			end();
		}
	};

	Morse(SharedPreferences prefs, Host host) {
		super(host);
		this.prefs = prefs;
	}

	static String pressed(long ms, SharedPreferences p) {
		return ms < p.getInt(DASH, DASH_USUAL) ? DOT : LONG;
	}

	/** With the signs one reads: « · – ». */
	static String show(String code) {
		return code.replace("", " ").trim().replace('.', '·').replace('-', '–');
	}

	static String said(String signal) {
		return signal.equals(DOT) ? "Point" : "Trait";
	}

	@Override
	void takes(String signal) {
		hand.removeCallbacks(silence);
		waiting.append(signal);
		if (prefs.getBoolean(SOUND, false)) beep(signal.equals(LONG) ? 3 * BEEP : BEEP);
		if (waiting.length() > MOST) {
			clear();
			host.refused();
			return;
		}
		hand.postDelayed(silence, prefs.getInt(PAUSE, PAUSE_USUAL));
		host.waits();
	}

	private void beep(int ms) {
		if (tone == null) tone = new ToneGenerator(AudioManager.STREAM_MUSIC, LOUD);
		tone.startTone(ToneGenerator.TONE_DTMF_5, ms);
	}

	@Override
	boolean back() {
		if (waiting.length() == 0) return false;
		hand.removeCallbacks(silence);
		waiting.setLength(waiting.length() - 1);
		if (waiting.length() > 0) hand.postDelayed(silence, prefs.getInt(PAUSE, PAUSE_USUAL));
		host.waits();
		return true;
	}

	@Override
	void end() {
		hand.removeCallbacks(silence);
		if (waiting.length() == 0) return;
		String code = waiting.toString();
		waiting.setLength(0);
		String text = read(code);
		if (text == null) host.refused();
		else host.wrote(text);
	}

	@Override
	void clear() {
		hand.removeCallbacks(silence);
		waiting.setLength(0);
		if (tone != null) tone.release();
		tone = null;
	}

	private interface Found {
		/** Whether to go on. */
		boolean sign(String text, String code);
	}

	private static void each(Found f) {
		String[][] all = {
			Shared.Morse.SIGNS_TEXT,
			Shared.Morse.SIGNS_CODE,
			Shared.Morse.MORE_TEXT,
			Shared.Morse.MORE_CODE,
		};
		for (int t = 0; t < all.length; t += 2) for (int i = 0; i < all[t].length; i++) if (
			!f.sign(all[t][i], all[t + 1][i])
		) return;
	}

	/** What a code writes, or null. */
	static String read(final String code) {
		final String[] r = new String[1];
		each(
			new Found() {
				public boolean sign(String text, String c) {
					if (c.equals(code)) r[0] = text;
					return r[0] == null;
				}
			}
		);
		return r[0];
	}

	@Override
	List<String> offers() {
		final List<String> l = new ArrayList<String>();
		final String now = waiting.toString();
		if (now.isEmpty()) return l;
		String text = read(now);
		l.add(show(now) + (text == null ? "" : "   " + text));
		// The shortest codes come first: those are the letters met the most.
		for (int more = 1; more <= MOST - now.length(); more++) {
			final int length = now.length() + more;
			each(
				new Found() {
					public boolean sign(String t, String c) {
						if (c.length() == length && c.startsWith(now)) l.add(show(c) + "   " + t);
						return l.size() <= NEXT;
					}
				}
			);
			if (l.size() > NEXT) break;
		}
		return l;
	}

	@Override
	String how(final String letter) {
		final String[] r = new String[1];
		each(
			new Found() {
				public boolean sign(String text, String c) {
					if (text.equals(letter)) r[0] = show(c);
					return r[0] == null;
				}
			}
		);
		return r[0];
	}

	@Override
	String help() {
		return "Des points et des traits : un silence termine la lettre.";
	}
}

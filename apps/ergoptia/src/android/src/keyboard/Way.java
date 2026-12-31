package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import java.util.List;
import java.util.Map;

/**
 * A way to write whose keys are only a part of a letter: the dot of the Morse code, a point of braille. The board gives
 * signals, and this makes letters of them. None is made until a board of its kind is in use.
 */
abstract class Way {

	/** Comes before a signal in a layout. */
	private static final char SIGNAL = 3;
	/** The one key whose signal depends on how long it is pressed. */
	private static final String PRESSED = "_";

	/** Who gets what was written. */
	interface Host {
		void wrote(String text);
		/** The signals waiting changed. */
		void waits();
		/** Signals that are no letter were let go. */
		void refused();
	}

	/** The words of the phone. */
	interface Known {
		/** Whether they are read yet. */
		boolean ready();
		/** How likely a word in small letters is, 0 when it does not exist. */
		int likely(String word);
	}

	/** The text itself, for a way whose signals change what they wrote before. */
	interface Line extends Known {
		String before();
		void write(int remove, String text);
		/** 1 when a capital comes next, 2 when all of them are, else 0. */
		int shift();
	}

	final Host host;
	final Silence silence = new Silence(
		new Runnable() {
			public void run() {
				silent();
			}
		}
	);

	Way(Host host) {
		this.host = host;
	}

	/**
	 * @param likely The letters likely to come, kept up to date by the application.
	 * @param line The text, or null where only letters are written: a password, an address, the training.
	 */
	static Way of(String id, Context c, Map<Character, Float> likely, Line line, Host host) {
		SharedPreferences p = Store.prefs(c);
		if (id.equals(Morse.ID)) return new Morse(p, host);
		if (id.equals(Braille.ID)) return new Braille(p, BrailleCode.chosen(c), line, host);
		if (id.equals(Chords.ID)) return new Chords(host);
		if (id.equals(Loops.ID)) return new Loops(p, host);
		if (id.equals(Pen.ID)) return new Pen(p, c.getAssets(), likely, host);
		throw new IllegalArgumentException("way " + id);
	}

	/** Whether the keys pressed together are one signal on a board of this kind. */
	static boolean together(String id) {
		return Braille.ID.equals(id) || Chords.ID.equals(id);
	}

	static boolean is(String v) {
		return v != null && v.length() > 1 && v.charAt(0) == SIGNAL;
	}

	/** The signal of a key, once it is known how long it was pressed. */
	static String signal(String v, long ms, SharedPreferences p) {
		String s = v.substring(1);
		return s.equals(PRESSED) ? Morse.pressed(ms, p) : s;
	}

	/** The value of a key for a signal already known. */
	static String value(String signal) {
		return SIGNAL + signal;
	}

	static String show(String v) {
		if (Pen.draws(v)) return Pen.show(v.substring(1));
		if (Loops.draws(v)) return "↻";
		return v.substring(1).equals(PRESSED) ? "·  –" : Morse.show(v.substring(1));
	}

	/** What a screen reader says of a key. */
	static String said(String v) {
		String s = v.substring(1);
		if (Pen.draws(v)) return Pen.said(s);
		if (Loops.draws(v)) return Loops.said(v);
		return s.equals(PRESSED) ? Shared.Texts.MORSE_KEY : Character.isDigit(s.charAt(0)) ? "Point " + s : Morse.said(s);
	}

	/** A finger is on the board, or the last one left it. */
	final void touched(boolean on) {
		silence.touched(on);
	}

	/** What the silence does. */
	void silent() {
		end();
	}

	/** One more signal. */
	abstract void takes(String signal);

	/** Takes the last signal back; false when none waits. */
	abstract boolean back();

	/** Ends the letter now: another key follows. */
	abstract void end();

	/** Lets go of what waits: the field changed. */
	abstract void clear();

	/** What the signals mean so far, then what they may become; nothing while none waits. */
	abstract List<String> offers();

	/** How a letter is written, or null when it cannot be. */
	abstract String how(String letter);

	/** What the training says first. */
	abstract String help();
}

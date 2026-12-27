package keyboard;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.List;

/** Eight fingers on an open screen: one of them, or a few together, make a letter. */
final class Chords extends Way {

	static final String ID = "chords";
	private static final String[] TEXTS = Shared.Chords.SIGNS_TEXT,
		FINGERS = Shared.Chords.SIGNS_FINGERS;
	private static final String[] NAMES = {
		"auriculaire gauche",
		"annulaire gauche",
		"majeur gauche",
		"index gauche",
		"index droit",
		"majeur droit",
		"annulaire droit",
		"auriculaire droit",
	};

	Chords(Host host) {
		super(host);
	}

	/** The name of a finger, from its number. */
	static String named(char finger) {
		return NAMES[finger - '1'];
	}

	/** The letter a finger writes alone, which its key shows. */
	static String alone(String finger) {
		return TEXTS[Arrays.asList(FINGERS).indexOf(finger)];
	}

	@Override
	void takes(String signal) {
		char[] all = signal.toCharArray();
		Arrays.sort(all);
		int i = Arrays.asList(FINGERS).indexOf(new String(all));
		if (i < 0) host.refused();
		else host.wrote(TEXTS[i]);
	}

	@Override
	boolean back() {
		return false;
	}

	@Override
	void end() {}

	@Override
	void clear() {}

	@Override
	List<String> offers() {
		return Collections.emptyList();
	}

	@Override
	String how(String letter) {
		int i = Arrays.asList(TEXTS).indexOf(letter);
		if (i < 0) return null;
		List<String> l = new ArrayList<String>();
		for (char c : FINGERS[i].toCharArray()) l.add(named(c));
		return String.join(" + ", l);
	}

	@Override
	String help() {
		return "Un doigt sur chaque touche. Les lettres fréquentes prennent un doigt, les autres deux ou trois ensemble.";
	}
}

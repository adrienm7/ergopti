package keyboard;

import android.content.SharedPreferences;
import java.util.Arrays;
import java.util.Collections;
import java.util.List;

/** Letters written by loops around a circle: Loop follows the finger, this knows what each loop writes. */
final class Loops extends Way {

	static final String ID = "loops";
	/** Whether lifting the finger after a letter writes a space. */
	static final String SPACES = "loopSpace";
	/** The two sets, as the board names them: letters, or digits and signs once their key is on. */
	private static final char LETTERS = '@',
		SIGNS = '%';
	/** After the set: a finger that lifts, a loop that is no letter, and the first of the loops. */
	private static final char LIFTED = '.',
		LOST = '?',
		FIRST = 'A';
	private static final String[] SIDES = {
		"en haut",
		"en haut à droite",
		"en bas à droite",
		"en bas",
		"en bas à gauche",
		"en haut à gauche",
	};
	private static final String[] TURNS = { "", "d’un secteur", "de deux secteurs", "de trois secteurs" };

	private final SharedPreferences prefs;

	Loops(SharedPreferences prefs, Host host) {
		super(host);
		this.prefs = prefs;
	}

	/** Whether loops are drawn on this key. */
	static boolean draws(String v) {
		return Way.is(v) && (v.charAt(1) == LETTERS || v.charAt(1) == SIGNS);
	}

	/** What a loop on this key writes. */
	static String text(String v, int loop) {
		return (v.charAt(1) == LETTERS ? Shared.Loops.LETTERS : Shared.Loops.SIGNS)[loop];
	}

	/** The loop of a letter, or Loop.NONE. */
	static int of(String letter) {
		return Arrays.asList(Shared.Loops.LETTERS).indexOf(letter);
	}

	/** The value of a loop that ended on this key. */
	static String ended(String v, int loop) {
		return v + (loop == Loop.NONE ? LOST : (char) (FIRST + loop));
	}

	static String lifted(String v) {
		return v + LIFTED;
	}

	static String said(String v) {
		return v.charAt(1) == LETTERS
			? "Cercle d’où une boucle écrit une lettre"
			: "Cercle d’où une boucle écrit un chiffre ou un signe";
	}

	@Override
	void takes(String signal) {
		// A screen reader pressed the area, which draws nothing.
		if (signal.length() == 1) return;
		char c = signal.charAt(1);
		if (c == LIFTED) {
			if (prefs.getBoolean(SPACES, false)) host.wrote(" ");
		} else if (c == LOST) host.refused();
		else host.wrote(text(Way.value(signal), c - FIRST));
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
		int loop = of(letter);
		if (loop < 0) return null;
		int turn = (loop % Loop.TURNS) - Loop.MOST;
		return (
			"sortir " +
			SIDES[loop / Loop.TURNS] +
			(turn == 0
				? ""
				: ", tourner " +
					TURNS[Math.abs(turn)] +
					(turn > 0 ? " dans le sens des aiguilles d’une montre" : " dans l’autre sens")) +
			", revenir"
		);
	}

	@Override
	String help() {
		return "Le doigt part du cercle, sort par un côté, tourne et revient. Il peut rester posé d’une lettre à l’autre.";
	}
}

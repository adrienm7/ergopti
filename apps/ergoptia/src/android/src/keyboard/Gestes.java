package keyboard;

import android.content.SharedPreferences;
import java.util.Arrays;

/** The gestures of several fingers on the keys, and what each one does: a key of Bottom, or an action without a key. */
final class Gestes {

	static final String NONE = "none",
		TAP = "tap",
		LEFT = "left",
		RIGHT = "right",
		UP = "up",
		DOWN = "down";
	static final String[] MOVES = { TAP, LEFT, RIGHT, UP, DOWN },
		MOVE_NAMES = { "Appui", "Glisser à gauche", "Glisser à droite", "Glisser vers le haut", "Glisser vers le bas" };
	/** The actions of the keyboard itself; those it shares with the computers follow, then a text of the user. */
	private static final String[] OWN_IDS = {
		NONE,
		"undo",
		"redo",
		"copy",
		"cut",
		"paste",
		"all",
		"back",
		"delete",
		"word",
		"deleteword",
		"enter",
		"tab",
		"left",
		"right",
		"wordleft",
		"wordright",
		"start",
		"end",
		"lock",
		"emoji",
		"clips",
		"voice",
		"speak",
		"layouts",
		"lastlayout",
		"globe",
		"hands",
		"stand",
		"settings",
		"hide",
		"newline",
		"backtab",
		"selectleft",
		"selectright",
		"selectup",
		"selectdown",
		"selectword",
	};
	private static final String[] OWN_NAMES = {
		"Rien",
		"Annuler",
		"Rétablir",
		"Copier",
		"Couper",
		"Coller",
		"Tout sélectionner",
		"Effacer",
		"Supprimer après le curseur",
		"Effacer un mot",
		"Supprimer le mot suivant",
		"Entrée",
		"Tabulation",
		"Curseur à gauche",
		"Curseur à droite",
		"Mot précédent",
		"Mot suivant",
		"Début de ligne",
		"Fin de ligne",
		"Bloquer les majuscules",
		"Emojis",
		"Presse-papiers",
		"Dictée",
		"Lire à voix haute",
		"Choisir la disposition",
		"Disposition précédente",
		"Changer de clavier",
		"Deux mains ou fusionné",
		"À une main ou flottant",
		"Réglages du clavier",
		"Fermer le clavier",
		"Aller à la ligne",
		"Champ précédent",
		"Sélectionner à gauche",
		"Sélectionner à droite",
		"Sélectionner vers le haut",
		"Sélectionner vers le bas",
		"Sélectionner le mot, puis la phrase",
	};
	static final String[] IDS = joined(OWN_IDS, Actions.IDS, Bottom.TEXT),
		NAMES = joined(OWN_NAMES, Actions.NAMES, "Écrire un texte…");
	/** One finger that slides from a letter, whose moves do nothing until the user chooses; several fingers together. */
	static final int ALONE = 1,
		FEWEST = 2,
		MOST = 3;

	private Gestes() {}

	private static String[] joined(String[] own, String[] shared, String last) {
		String[] all = Arrays.copyOf(own, own.length + shared.length + 1);
		System.arraycopy(shared, 0, all, own.length, shared.length);
		all[all.length - 1] = last;
		return all;
	}

	static String key(int fingers, String move) {
		return "gesture_" + fingers + "_" + move;
	}

	/** The action of a gesture: an identity of IDS, or « text= » and the text. */
	static String action(SharedPreferences p, int fingers, String move) {
		return p.getString(
			key(fingers, move),
			fingers != FEWEST || move.equals(TAP)
				? NONE
				: move.equals(LEFT)
					? "word"
					: move.equals(RIGHT)
						? "undo"
						: move.equals(UP)
							? "clips"
							: "hide"
		);
	}

	static String name(String action) {
		return action.startsWith(Bottom.TEXT + "=")
			? "« " + action.substring(Bottom.TEXT.length() + 1) + " »"
			: NAMES[Math.max(0, Arrays.asList(IDS).indexOf(action))];
	}

	/** Where a finger went from here, when it went this far; or null. */
	static String move(float dx, float dy, float far) {
		if (Math.max(Math.abs(dx), Math.abs(dy)) < far) return null;
		if (Math.abs(dx) > Math.abs(dy)) return dx < 0 ? LEFT : RIGHT;
		return dy < 0 ? UP : DOWN;
	}

	/** Whether the keys must watch for several fingers at once. */
	static boolean any(SharedPreferences p) {
		for (int n = FEWEST; n <= MOST; n++) for (String m : MOVES) if (!action(p, n, m).equals(NONE)) return true;
		return false;
	}
}

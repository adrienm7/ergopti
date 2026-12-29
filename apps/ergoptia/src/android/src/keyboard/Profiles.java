package keyboard;

import java.util.HashMap;
import java.util.Map;

/**
 * Ready-made sets of settings. Each one says a value for some settings of a common list, and puts the others of that
 * list back to their usual value, so that nothing of one profile is left when another takes its place. What no profile
 * names, as the layout, the colors or the hotstrings, never changes.
 */
final class Profiles {

	/** An id, a name, what it is for, then « setting=value »; a name that ends with « * » is one setting for each mode. */
	static final String[][] ALL = {
		{
			"simple",
			"Simple",
			"Peu de boutons et de signes, deux propositions",
			"tips=2",
			"tipsFill=false",
			"cornerShift=false",
			Dress.STAR + "=plain",
			"emojiTips=false",
			"tool" + 7 + "=false",
			"tool" + 9 + "=false",
			"tool" + 10 + "=false",
		},
		{
			"complete",
			"Complet",
			"Tous les signes, tous les boutons, mots tracés du doigt",
			"tips=5",
			"cornerAlt=true",
			"cornerBoth=true",
			"barStay=true",
			Drawn.ON + "=true",
			"tool0=true",
			"tool1=true",
			"tool2=true",
			"tool3=true",
			"tool5=true",
			"beyondFold=undo,up,down,delete",
		},
		{
			"large",
			"Grandes touches",
			"Touches hautes, lettres grandes et grasses, appui long plus lent",
			"height*=72",
			"text=120",
			"heavy=true",
			"digitsFold=false",
			"cornerShift=false",
			"tips=2",
			"barHeight=58",
			"hold=450",
			"reach=50",
			Pad.HEIGHT + "=80",
			Pad.TEXT + "=140",
			"rowFold=shift,star,space:4,back,enter",
		},
		{
			"developer",
			"Développeur",
			"Tab, Ctrl et Échap, signes d’AltGr visibles, rien n’est corrigé seul",
			Modifiers.ROW + "*=true",
			"cornerAlt=true",
			"cornerBoth=true",
			Clavier.CORRECT + "=offer",
			"caps=false",
			"point=false",
			"plainPaste=true",
			"lastFold=show",
			"font=monospace",
		},
	};
	/** Where the settings of a profile begin in its line. */
	private static final int FIRST = 3;

	private Profiles() {}

	/** The settings once this profile took the place of any other. */
	static Map<String, Object> over(Map<String, ?> now, String[] profile) {
		Map<String, Object> after = new HashMap<String, Object>(now);
		for (String[] p : ALL) for (String k : values(p).keySet()) after.remove(k);
		after.putAll(values(profile));
		return after;
	}

	/** What one profile sets. */
	static Map<String, Object> values(String[] profile) {
		Map<String, Object> r = new HashMap<String, Object>();
		for (int i = FIRST; i < profile.length; i++) {
			int at = profile[i].indexOf('=');
			String name = profile[i].substring(0, at),
				v = profile[i].substring(at + 1);
			Object value =
				v.equals("true") || v.equals("false")
					? (Object) Boolean.valueOf(v)
					: v.matches("[0-9]+")
						? (Object) Integer.valueOf(v)
						: v;
			if (!name.endsWith("*")) r.put(name, value);
			else for (Mode m : Mode.values()) r.put(name.substring(0, name.length() - 1) + m.key, value);
		}
		return r;
	}
}

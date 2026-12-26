package keyboard;

import android.content.SharedPreferences;
import android.text.InputType;
import android.view.inputmethod.EditorInfo;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Set;

/**
 * E-mail addresses: no capital at the start, no space after, and those typed before are offered again. They stay in the
 * settings of the app, on the phone.
 */
final class Mails {

	static final String ON = "mail",
		LEARN = "mailLearn",
		KNOWN = "mails";
	private static final int MOST = 30,
		SHORTEST = 2;
	private static final String[] DOMAINS = {
		"gmail.com",
		"outlook.fr",
		"hotmail.fr",
		"orange.fr",
		"free.fr",
		"laposte.net",
		"icloud.com",
		"yahoo.fr",
	};

	private Mails() {}

	static boolean whole(String s) {
		return s.matches("[^\\s@,;:<>()\"]+@[^\\s@,;:<>()\"]+\\.\\p{L}{2,}");
	}

	/** Whether a field asks for an address: its type says so, or the words it shows while empty. */
	static boolean field(EditorInfo a) {
		if ((a.inputType & InputType.TYPE_MASK_CLASS) != InputType.TYPE_CLASS_TEXT) return false;
		if (typed(a)) return true;
		String hint = a.hintText == null ? "" : Words.fold(a.hintText.toString());
		return (
			(a.inputType & InputType.TYPE_TEXT_FLAG_MULTI_LINE) == 0 &&
			hint.matches(".*\\b(e-?mail|courriel|adresse mail)\\b.*")
		);
	}

	/** Whether the type itself says it is an address. */
	private static boolean typed(EditorInfo a) {
		int v = a.inputType & InputType.TYPE_MASK_VARIATION;
		return (
			(a.inputType & InputType.TYPE_MASK_CLASS) == InputType.TYPE_CLASS_TEXT &&
			(v == InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS || v == InputType.TYPE_TEXT_VARIATION_WEB_EMAIL_ADDRESS)
		);
	}

	/** Whether nothing but one address fits: neither a name, which a hint may allow too, nor several people. */
	static boolean alone(EditorInfo a) {
		return (
			typed(a) &&
			(a.inputType & (InputType.TYPE_TEXT_FLAG_MULTI_LINE | InputType.TYPE_TEXT_FLAG_AUTO_COMPLETE)) == 0
		);
	}

	/** Whether a field asks for the address of a site, which has no capital either. */
	static boolean site(EditorInfo a) {
		return (
			(a.inputType & InputType.TYPE_MASK_CLASS) == InputType.TYPE_CLASS_TEXT &&
			(a.inputType & InputType.TYPE_MASK_VARIATION) == InputType.TYPE_TEXT_VARIATION_URI
		);
	}

	/** The beginning of an address without the capital a sentence gave it; a capital elsewhere was meant. */
	static String small(String typed) {
		String rest = typed.isEmpty() ? "" : typed.substring(Character.charCount(typed.codePointAt(0)));
		return rest.equals(Hotstrings.lower(rest)) ? Hotstrings.lower(typed) : typed;
	}

	static List<String> known(SharedPreferences p) {
		List<String> l = new ArrayList<String>();
		for (String s : p.getString(KNOWN, "").split(" ")) if (!s.isEmpty()) l.add(s);
		return l;
	}

	static void keep(SharedPreferences p, List<String> l) {
		StringBuilder b = new StringBuilder();
		for (int i = 0; i < l.size() && i < MOST; i++) b.append(i == 0 ? "" : " ").append(l.get(i));
		p.edit().putString(KNOWN, b.toString()).apply();
	}

	/** Remembers an address, the last one first. */
	static void learn(SharedPreferences p, String address) {
		if (!whole(address) || !p.getBoolean(ON, true) || !p.getBoolean(LEARN, true)) return;
		List<String> l = known(p);
		if (!l.isEmpty() && l.get(0).equals(address)) return;
		l.remove(address);
		l.add(0, address);
		keep(p, l);
	}

	/** The addresses `typed` may be the beginning of: the known ones, then the known and common domains after the @. */
	static List<String> suggest(SharedPreferences p, String typed, boolean field, int max) {
		List<String> r = new ArrayList<String>();
		String w = Hotstrings.lower(typed);
		if (w.length() < SHORTEST && !field) return r;
		List<String> known = known(p);
		for (String s : known) if (Hotstrings.lower(s).startsWith(w) && s.length() > w.length()) r.add(s);
		int at = w.indexOf('@');
		if (at > 0) {
			Set<String> domains = new LinkedHashSet<String>();
			for (String s : known) domains.add(s.substring(s.indexOf('@') + 1));
			domains.addAll(Arrays.asList(DOMAINS));
			for (String d : domains) {
				String s = small(typed.substring(0, at)) + "@" + d;
				if (d.startsWith(w.substring(at + 1)) && !s.equals(w) && !r.contains(s)) r.add(s);
			}
		}
		return r.size() > max ? r.subList(0, max) : r;
	}
}

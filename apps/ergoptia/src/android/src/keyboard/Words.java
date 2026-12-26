package keyboard;

import java.text.Normalizer;
import java.util.Locale;

/** What every search and comparison of words here shares. */
final class Words {

	private Words() {}

	/** A text in small letters without its accents. */
	static String fold(String s) {
		boolean plain = true;
		for (int i = 0; i < s.length(); i++) plain &= s.charAt(i) < 128;
		String l = s.toLowerCase(Locale.ROOT);
		return plain
			? l
			: Normalizer.normalize(l, Normalizer.Form.NFD).replaceAll("\\p{M}", "").replace("œ", "oe").replace("æ", "ae");
	}
}

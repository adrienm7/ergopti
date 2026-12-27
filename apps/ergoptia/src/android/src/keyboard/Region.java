package keyboard;

import android.content.Context;
import android.os.LocaleList;
import ergopti.dictionary.Letters;
import ergopti.dictionary.Rules;
import java.util.Locale;

/**
 * How one country writes a language: « colour » in Britain, « Strasse » in Switzerland. The dictionaries hold one spelling;
 * what the keyboard writes takes that of the country, and what the user types is right in both.
 */
final class Region {

	/** The country of each language that has several, the one of the phone until the user chooses. */
	static final String ENGLISH = "wordsEnglish",
		FRENCH = "wordsFrench",
		GERMAN = "wordsGerman",
		CANADA = "ca";
	private static final String[][] KEYS = {
		{ "en", ENGLISH },
		{ "fr", FRENCH },
		{ "de", GERMAN },
	};
	private static final String PHONE = Shared.Choices.WORDS_ENGLISH_ID[0];
	/** A stem that changes wherever it stands in the word, and not at its start alone. */
	private static final char ANYWHERE = '*';

	final String language;
	private final String[][] stems;
	private final java.util.Set<String> endings;

	private Region(String language, String[] pairs, String[] endings) {
		this.language = language;
		stems = new String[pairs.length][];
		for (int i = 0; i < pairs.length; i++) stems[i] = pairs[i].split(" ");
		this.endings = new java.util.HashSet<String>(java.util.Arrays.asList(endings));
		this.endings.add("");
	}

	/** The country a language is written for, in lower case, or nothing. */
	static String country(Context c, String language) {
		String chosen = PHONE;
		for (String[] k : KEYS) if (k[0].equals(language)) chosen = Store.prefs(c).getString(k[1], PHONE);
		if (!chosen.equals(PHONE)) return chosen;
		LocaleList l = c.getResources().getConfiguration().getLocales();
		for (int i = 0; i < l.size(); i++) if (l.get(i).getLanguage().equals(language)) return l
			.get(i)
			.getCountry()
			.toLowerCase(Locale.ROOT);
		return "";
	}

	/** How the user's country writes a language, or null when it writes as the dictionary does. */
	static Region of(Context c, String language, Rules rules) {
		String country = country(c, language);
		if (country.isEmpty()) return null;
		for (String group : rules.texts("languages." + language + ".regions")) {
			String[] countries = group.split(" ");
			if (!java.util.Arrays.asList(countries).contains(country)) continue;
			return new Region(
				language,
				rules.texts("languages." + language + ".written_" + countries[0]),
				rules.texts("languages." + language + ".written_endings")
			);
		}
		return null;
	}

	/** A word of the dictionary as this country writes it. */
	String write(String word, Letters letters) {
		String lower = letters.toLower(word);
		if (lower == null) return word;
		for (String[] s : stems) {
			if (s[0].charAt(0) == ANYWHERE) {
				String written = lower.replace(s[0].substring(1), s[1]);
				if (!written.equals(lower)) return letters.write(written, letters.shape(word));
			} else if (lower.startsWith(s[0]) && endings.contains(lower.substring(s[0].length()))) return letters.write(
				s[1] + lower.substring(s[0].length()),
				letters.shape(word)
			);
		}
		return word;
	}
}

// packages/features/dictionary/src/android/engine/Conjugations.java
package ergopti.dictionary;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collection;
import java.util.HashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * The verb right after its subject takes the person of that subject: « tu a fait » is « tu as fait », « he go » is
 * « he goes ». The rules are the conjugation_ lines of a language in context.toml; a language without them is left
 * alone. Only a sure answer is given: no subject, two forms that could be meant, or a question that puts the subject
 * after its verb, and there is none.
 */
final class Conjugations {
	/** A person a line of forms leaves alone. */
	private static final String NONE = "*";
	/** No ending at all. */
	private static final String BARE = "-";
	/** Before a form that is told only: it is never written for another one. */
	private static final char TOLD = '?';
	/** Between the forms that are all right for one person, the first one written for a wrong one. */
	private static final String EITHER = "\\|";

	/** The forms one person may take, as a line of context.toml writes them. */
	private static final class Slot {
		final List<String> forms;
		/** Whether a wrong form is written so for this person. */
		final boolean written;
		/** Whether this person is left alone. */
		final boolean none;

		Slot(String text) {
			none = text.equals(NONE);
			written = !none && text.charAt(0) != TOLD;
			forms = none ? new ArrayList<String>() : Arrays.asList((written ? text : text.substring(1)).split(EITHER));
		}
	}

	/** Before what the stem of a line of endings must end with: « ~s|sh ». */
	private static final char STEM = '~';

	/**
	 * One verb, or the endings of many: what the verb itself ends with (null for any) or what its stem ends with, then a
	 * slot per person.
	 */
	private static final class Line {
		final String lemma;
		final List<String> stems;
		final List<Slot> slots = new ArrayList<Slot>();

		Line(String text, boolean isEndings, int persons) {
			String[] parts = text.split(" ");
			int first = isEndings ? 1 : 0;
			boolean isStem = isEndings && parts[0].charAt(0) == STEM;
			lemma = isEndings && !isStem && !parts[0].equals(NONE) ? parts[0] : null;
			stems = isStem ? Arrays.asList(parts[0].substring(1).split(EITHER)) : null;
			for (int i = first; i < parts.length; i++) slots.add(new Slot(parts[i]));
			if (slots.size() != persons) throw new IllegalArgumentException("conjugation « " + text + " »: one form for each of " + persons + " persons");
		}
	}

	/** What a language says of its verbs. */
	private static final class Language {
		final List<List<String>> persons = new ArrayList<List<String>>();
		final List<String> openers, notAfter, between, kept, vowels, inverted, moods;
		final Map<String, String> elided = new HashMap<String, String>();
		final List<Line> verbs = new ArrayList<Line>(), endings = new ArrayList<Line>();

		Language(Rules rules, String prefix) {
			for (String line : rules.texts(prefix + "persons")) persons.add(Arrays.asList(line.split(" ")));
			openers = Arrays.asList(rules.texts(prefix + "openers"));
			notAfter = Arrays.asList(rules.texts(prefix + "not_after"));
			between = Arrays.asList(rules.texts(prefix + "between"));
			kept = Arrays.asList(rules.texts(prefix + "kept"));
			vowels = Arrays.asList(rules.texts(prefix + "vowels"));
			inverted = Arrays.asList(rules.texts(prefix + "inverted"));
			moods = Arrays.asList(rules.texts(prefix + "moods_after"));
			for (String pair : rules.texts(prefix + "elided")) {
				String[] two = pair.split(" ");
				elided.put(two[0], two[1]);
			}
			for (String line : rules.texts(prefix + "verbs")) verbs.add(new Line(line, false, persons.size()));
			for (String line : rules.texts(prefix + "endings")) endings.add(new Line(line, true, persons.size()));
		}

		int personOf(String word) {
			for (int i = 0; i < persons.size(); i++) if (persons.get(i).contains(word)) return i;
			return -1;
		}
	}

	private final Map<String, Language> languages = new HashMap<String, Language>();
	private final Letters letters;
	/** The letters a stem keeps at least. */
	private final int stem;

	Conjugations(Rules rules, Collection<Vocabulary> vocabularies, Letters letters) {
		this.letters = letters;
		stem = rules.number("correction.min_stem");
		for (Vocabulary vocabulary : vocabularies) {
			String prefix = "languages." + vocabulary.language + ".conjugation_";
			if (rules.texts(prefix + "persons").length > 0) languages.put(vocabulary.language, new Language(rules, prefix));
		}
	}

	/**
	 * The form of the typed verb that agrees with its subject, or null when it agrees already or nothing is sure.
	 *
	 * @param typed The word, in lower case.
	 * @param next The word after it, as WordEngine.correct() is told it.
	 */
	String agreeing(Vocabulary vocabulary, Context context, String typed, String next) {
		Language language = languages.get(vocabulary.language);
		if (language == null || language.kept.contains(typed) || language.between.contains(typed)) return null;
		// « a-t-il », « as-tu »: the subject comes after its verb.
		if (next != null && language.inverted.contains(next)) return null;
		String[] back = { context.second, context.first, context.third };
		int person = -1;
		String before = null;
		for (int at = 0; at < back.length; at++) {
			String word = back[at];
			int found = language.personOf(word);
			// At the start of the text the word before is « », as at the start of a sentence; beyond the third, unknown.
			before = at + 1 < back.length ? (back[at + 1].isEmpty() ? Context.START : back[at + 1]) : null;
			if (found >= 0 && isSubject(language, vocabulary, word, before)) {
				person = found;
				break;
			}
			if (!language.between.contains(word)) return null;
		}
		if (person < 0) return null;
		Set<String> found = new LinkedHashSet<String>();
		boolean[] agrees = { false };
		boolean isVerb = false;
		// « qu’elle ait »: the lines of verbs hold one mood only.
		if (before == null || !language.moods.contains(before)) {
			for (Line line : language.verbs) isVerb |= formsOf(line, person, typed, "", found, agrees);
		}
		if (!isVerb) {
			for (Line line : language.endings) {
				for (Slot slot : line.slots) {
					for (String form : slot.forms) {
						String end = form.equals(BARE) ? "" : form;
						if (!typed.endsWith(end) || typed.length() - end.length() < stem) continue;
						String start = typed.substring(0, typed.length() - end.length());
						if (line.lemma != null && vocabulary.placeOf(start + line.lemma) < 0) continue;
						if (line.stems != null && !endsWithAny(start, line.stems)) continue;
						formsOf(line, person, end, start, found, agrees);
					}
				}
			}
		}
		if (agrees[0]) return null;
		for (java.util.Iterator<String> i = found.iterator(); i.hasNext(); ) if (vocabulary.placeOf(i.next()) < 0) i.remove();
		if (found.size() != 1) return null;
		String agreeing = found.iterator().next();
		return isElidedRight(language, back[0], agreeing) ? agreeing : null;
	}

	/**
	 * Adds the form of a line for a person when the typed one is another person's.
	 *
	 * @param typed The form, or the ending, the user wrote.
	 * @param start What stands before the ending: « » for a whole verb.
	 * @param agrees Set when the typed form is right for this person.
	 * @return Whether the line holds the typed form.
	 */
	private static boolean formsOf(Line line, int person, String typed, String start, Set<String> found, boolean[] agrees) {
		String bare = typed.isEmpty() ? BARE : typed;
		boolean isHeld = false;
		for (Slot slot : line.slots) isHeld |= slot.forms.contains(bare);
		Slot own = line.slots.get(person);
		if (!isHeld || own.none) return isHeld;
		if (own.forms.contains(bare)) agrees[0] = true;
		else if (own.written) {
			String form = own.forms.get(0);
			found.add(start + (form.equals(BARE) ? "" : form));
		}
		return true;
	}

	private static boolean endsWithAny(String word, List<String> endings) {
		for (String ending : endings) if (word.endsWith(ending)) return true;
		return false;
	}

	/** Whether a word is the subject of what follows it, after this word (START at the start, null when unknown). */
	private boolean isSubject(Language language, Vocabulary vocabulary, String word, String before) {
		if (language.openers.contains(word)) return Context.START.equals(before);
		return before == null || (!language.notAfter.contains(before) && !isVerb(language, vocabulary, before));
	}

	/** Whether a word is a form of a verb the lines know: « vas » in « vas-tu », « parles » in « parles-tu ». */
	private boolean isVerb(Language language, Vocabulary vocabulary, String word) {
		for (Line line : language.verbs) for (Slot slot : line.slots) if (slot.forms.contains(word)) return true;
		for (Line line : language.endings) {
			if (line.lemma == null) continue;
			for (Slot slot : line.slots) {
				for (String form : slot.forms) {
					String end = form.equals(BARE) ? "" : form;
					if (word.endsWith(end) && word.length() - end.length() >= stem
						&& vocabulary.placeOf(word.substring(0, word.length() - end.length()) + line.lemma) >= 0) return true;
				}
			}
		}
		return false;
	}

	/** « je » and « ne » stand before no vowel, « j’ » and « n’ » before nothing else. */
	private boolean isElidedRight(Language language, String word, String form) {
		boolean isVowel = language.vowels.contains(letters.fold(form.substring(0, 1)));
		if (language.elided.containsKey(word)) return !isVowel;
		return !language.elided.containsValue(word) || isVowel;
	}
}

// packages/features/dictionary/src/android/engine/Conjugations.java
package ergopti.dictionary;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collection;
import java.util.Collections;
import java.util.HashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * The verb right after its subject takes the person of that subject: « tu a fait » is « tu as fait », « he go » is
 * « he goes ». The rules are the conjugation_ lines of a language in context.toml; a language without them is left
 * alone. Only a sure answer is given: no subject, two forms that could be meant, or a question that puts the subject
 * after its verb, and there is none. A line may hold a second mood, which some words call for: « il faut que tu fais »
 * is « il faut que tu fasses ».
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

	/** Between the forms of one mood and those of the other. */
	private static final String MOODS = " / ";
	/** Which moods may stand somewhere. */
	private enum Moods {
		FIRST, SECOND, EITHER;

		/** Whether the mood of this rank in a line of forms may stand there. */
		boolean allow(int rank) {
			return this == EITHER || ordinal() == rank;
		}
	}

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
			String[] named = none ? new String[0] : (written ? text : text.substring(1)).split(EITHER);
			forms = named.length == 1 ? Collections.singletonList(named[0]) : Arrays.asList(named);
		}
	}

	/** Before what the stem of a line of endings must end with: « ~s|sh ». */
	private static final char STEM = '~';

	/**
	 * One verb, or the endings of many: what the verb itself ends with (null for any) or what its stem ends with, then a
	 * slot per person, for each mood.
	 */
	private static final class Line {
		final String lemma;
		final List<String> stems;
		/** One list for each mood, the second one empty when the line has none. */
		final List<List<Slot>> moods;

		/** @param known The slots read so far: many persons share their form, held once in memory. */
		Line(String text, boolean isEndings, int persons, Map<String, Slot> known) {
			String[] parts = text.split(MOODS);
			String[] first = parts[0].split(" ");
			boolean isStem = isEndings && first[0].charAt(0) == STEM;
			lemma = isEndings && !isStem && !first[0].equals(NONE) ? first[0] : null;
			stems = isStem ? Arrays.asList(first[0].substring(1).split(EITHER)) : null;
			List<Slot> own = slots(first, isEndings ? 1 : 0, text, persons, known);
			List<Slot> second = parts.length > 1 ? slots(parts[1].split(" "), 0, text, persons, known) : Collections.<Slot>emptyList();
			moods = Arrays.asList(own, second);
		}

		/** Adds every form, after what stands before the ending. */
		void addAll(Set<String> found, String start) {
			for (List<Slot> mood : moods) for (Slot slot : mood) {
				for (String form : slot.forms) found.add(start + (form.equals(BARE) ? "" : form));
			}
		}

		private static List<Slot> slots(String[] forms, int first, String text, int persons, Map<String, Slot> known) {
			Slot[] slots = new Slot[forms.length - first];
			for (int i = 0; i < slots.length; i++) {
				String form = forms[first + i];
				if (!known.containsKey(form)) known.put(form, new Slot(form));
				slots[i] = known.get(form);
			}
			if (slots.length != persons) throw new IllegalArgumentException("conjugation « " + text + " »: one form for each of " + persons + " persons");
			return Arrays.asList(slots);
		}
	}

	/** What a language says of its verbs. */
	private static final class Language {
		final List<List<String>> persons = new ArrayList<List<String>>();
		final List<String> openers, opensAfter, objectAfter, notAfter, between, kept, keptApart, vowels, inverted, moods, second;
		final Map<String, String> elided = new HashMap<String, String>();
		final List<Line> endings = new ArrayList<Line>();
		/** The lines of whole verbs that hold each form. */
		final Map<String, List<Line>> verbs = new HashMap<String, List<Line>>();

		Language(Rules rules, String prefix) {
			for (String line : rules.texts(prefix + "persons")) persons.add(Arrays.asList(line.split(" ")));
			openers = Arrays.asList(rules.texts(prefix + "openers"));
			opensAfter = Arrays.asList(rules.texts(prefix + "opens_after"));
			objectAfter = Arrays.asList(rules.texts(prefix + "object_after"));
			notAfter = Arrays.asList(rules.texts(prefix + "not_after"));
			between = Arrays.asList(rules.texts(prefix + "between"));
			kept = Arrays.asList(rules.texts(prefix + "kept"));
			keptApart = Arrays.asList(rules.texts(prefix + "kept_apart"));
			vowels = Arrays.asList(rules.texts(prefix + "vowels"));
			inverted = Arrays.asList(rules.texts(prefix + "inverted"));
			moods = Arrays.asList(rules.texts(prefix + "moods_after"));
			second = Arrays.asList(rules.texts(prefix + "second_after"));
			for (String pair : rules.texts(prefix + "elided")) {
				String[] two = pair.split(" ");
				elided.put(two[0], two[1]);
			}
			Map<String, Slot> known = new HashMap<String, Slot>();
			for (String line : rules.texts(prefix + "verbs")) keep(new Line(line, false, persons.size(), known));
			for (String line : rules.texts(prefix + "endings")) endings.add(new Line(line, true, persons.size(), known));
		}

		private void keep(Line line) {
			for (List<Slot> mood : line.moods) for (Slot slot : mood) for (String form : slot.forms) {
				List<Line> held = verbs.get(form);
				if (held == null) {
					// Nearly every form belongs to one verb: a list that can grow would weigh more than the form.
					verbs.put(form, Collections.singletonList(line));
				} else if (!held.contains(line)) {
					List<Line> more = new ArrayList<Line>(held);
					more.add(line);
					verbs.put(form, more);
				}
			}
		}

		int personOf(String word) {
			for (int i = 0; i < persons.size(); i++) if (persons.get(i).contains(word)) return i;
			return -1;
		}
	}

	private final Map<String, Language> languages = new HashMap<String, Language>();
	private final Letters letters;
	private final Subjects nouns;
	private final Homophones homophones;
	/** The letters a stem keeps at least. */
	private final int stem;
	/** How many words back a subject is looked for. */
	private final int reach;

	Conjugations(Rules rules, Collection<Vocabulary> vocabularies, Letters letters, Subjects nouns, Homophones homophones) {
		this.letters = letters;
		this.nouns = nouns;
		this.homophones = homophones;
		stem = rules.number("correction.min_stem");
		reach = rules.number("correction.subject_reach");
		for (Vocabulary vocabulary : vocabularies) {
			String prefix = "languages." + vocabulary.language + ".conjugation_";
			if (rules.texts(prefix + "persons").length > 0) languages.put(vocabulary.language, new Language(rules, prefix));
		}
	}

	/** How sure a form is, from what tells it: the names of the margins in context.toml. */
	static final String CONJUGATED = "conjugated", OPENED = "opened", NOUN = "noun", CALLED = "called";

	/** The form a verb should have had, and what tells it. */
	static final class Agreement {
		final String form;
		final String reason;
		/** Whether nothing else can be meant: « il faut que tu fais », « je pense que tu a ». */
		final boolean isSure;
		/** Whether a pronoun asks it of a form that only verbs have: « il ai », but not « she aid » nor « une fois parent ». */
		final boolean isFirm;

		Agreement(String form, String reason, boolean isSure, boolean isFirm) {
			this.isSure = isSure;
			this.isFirm = isFirm;
			this.form = form;
			this.reason = reason;
		}
	}

	/**
	 * The form of the typed verb that agrees with its subject, or null when it agrees already or nothing is sure.
	 *
	 * @param typed The word, in lower case.
	 * @param next The word after it, as WordEngine.correct() is told it.
	 */
	Agreement agreeing(Vocabulary vocabulary, Context context, String typed, String next) {
		Agreement judged = judge(vocabulary, context, typed, next);
		return judged == RIGHT || judged == SETTLED ? null : judged;
	}

	/** The other forms of a verb, of every person and mood the lines know. */
	Set<String> others(Vocabulary vocabulary, String word) {
		final Set<String> found = new LinkedHashSet<String>();
		Language language = languages.get(vocabulary.language);
		if (language == null) return found;
		List<Line> whole = language.verbs.get(word);
		if (whole != null) for (Line line : whole) line.addAll(found, "");
		else for (Line line : language.endings) {
			if (line.lemma == null) continue;
			for (String start : startsOf(line, vocabulary, word)) {
				found.add(start + line.lemma);
				line.addAll(found, start);
			}
		}
		for (java.util.Iterator<String> i = found.iterator(); i.hasNext(); ) {
			String other = i.next();
			if (other.equals(word) || vocabulary.placeOf(other) < 0) i.remove();
		}
		return found;
	}

	/** What stands before the ending of a word in the verbs a line of endings makes. */
	private List<String> startsOf(Line line, Vocabulary vocabulary, String word) {
		List<String> starts = new ArrayList<String>();
		for (List<Slot> slots : line.moods) for (Slot slot : slots) for (String form : slot.forms) {
			String end = form.equals(BARE) ? "" : form;
			if (!word.endsWith(end) || word.length() - end.length() < stem) continue;
			String start = word.substring(0, word.length() - end.length());
			if (!starts.contains(start) && vocabulary.placeOf(start + line.lemma) >= 0) starts.add(start);
		}
		return starts;
	}

	/** Whether a word may stand between a subject and its verb: « je les mange ». */
	boolean isBetween(Vocabulary vocabulary, String word) {
		Language language = languages.get(vocabulary.language);
		return language != null && language.between.contains(word);
	}

	/** Whether the typed word is the form of a verb its subject asks for; {@link #isSettled} is asked first. */
	boolean agrees(Vocabulary vocabulary, Context context, String typed, String next) {
		Agreement judged = judge(vocabulary, context, typed, next);
		return judged == RIGHT;
	}

	/** Whether only the second mood explains the typed word, and it is right there: « il faut que je voie » is no « vois ». */
	boolean isSettled(Vocabulary vocabulary, Context context, String typed, String next) {
		return judge(vocabulary, context, typed, next) == SETTLED;
	}

	private static final Agreement RIGHT = new Agreement(null, null, true, true);
	private static final Agreement SETTLED = new Agreement(null, null, true, true);

	private Agreement judge(Vocabulary vocabulary, Context context, String typed, String next) {
		Language language = languages.get(vocabulary.language);
		if (language == null || language.kept.contains(typed) || language.between.contains(typed)) return null;
		// « a-t-il », « as-tu »: the subject comes after its verb.
		if (language.inverted.contains(next)) return null;
		int at = subjectAt(language, vocabulary, context);
		if (at < 0) return null;
		if (at > 0 && language.keptApart.contains(typed)) return null;
		int person = language.personOf(subject(language, vocabulary, context, at));
		int before = placeBefore(vocabulary, context, at, language);
		Moods mood = moodAfter(language, vocabulary, context, before);
		Forms found = formsFor(language, vocabulary, person, mood, typed);
		// « ce que nous dit la voisine »: « nous » may be no subject there, so the form of another person is right.
		if (!found.agrees && mood != Moods.SECOND && language.openers.contains(context.back(at))
			&& language.objectAfter.contains(context.back(at + 1)) && isOther(language, vocabulary, typed)) return null;
		boolean isOpened = language.openers.contains(context.back(at));
		// « vous manger », « vous mangé »: no form of a verb, but one that sounds like it is right.
		boolean isHeard = !found.isHeld && isOpened;
		if (isHeard) {
			for (String other : homophones.endings(vocabulary, typed)) {
				if (formsFor(language, vocabulary, person, mood, other).agrees) found.words.add(other);
			}
		}
		// « yo esta aquí » is « estoy »: the endings read « esta » as « estar », and make it « esto », a word but no form
		// of that verb; with its accent left out, « esta » is « está », whose own line tells the person.
		Set<String> accented = found.agrees || !found.isHeld || language.verbs.containsKey(typed) || isListed(language, found.words)
			? Collections.<String>emptySet() : accentedForms(language, vocabulary, person, mood, typed);
		if (!accented.isEmpty()) {
			found.words.clear();
			found.words.addAll(accented);
		}
		if (!isElidedRight(language, context.second, typed) && isCut(language, typed)) return null;
		if (found.agrees) {
			boolean isSecond = mood == Moods.SECOND || (mood == Moods.EITHER && !formsFor(language, vocabulary, person, Moods.FIRST, typed).agrees);
			return isSecond ? SETTLED : found.isRight ? RIGHT : null;
		}
		for (java.util.Iterator<String> i = found.words.iterator(); i.hasNext(); ) if (vocabulary.placeOf(i.next()) < 0) i.remove();
		if (found.words.size() != 1) return null;
		String agreeing = found.words.iterator().next();
		if (!isElidedRight(language, context.second, agreeing)) return null;
		boolean isNoun = language.personOf(context.back(at)) < 0;
		boolean opens = context.back(at + 1).equals(Context.START) || language.opensAfter.contains(context.back(at + 1));
		boolean isSure = mood == Moods.SECOND || (at == 0 && opens && !isHeard && found.isWritten);
		String reason = mood == Moods.SECOND ? CALLED : isNoun ? NOUN : isSure || isHeard ? OPENED : CONJUGATED;
		return new Agreement(agreeing, reason, isSure, isSure || (!isNoun && !isHeard && found.isWritten));
	}

	/** Whether a verb's own line holds one of these forms: « wir ware » is « waren », that the endings make. */
	private static boolean isListed(Language language, Set<String> forms) {
		for (String form : forms) if (language.verbs.containsKey(form)) return true;
		return false;
	}

	/** The forms for a person on the lines of the verbs that differ from the typed word by their accents only. */
	private Set<String> accentedForms(Language language, Vocabulary vocabulary, int person, Moods mood, String typed) {
		Set<String> forms = new LinkedHashSet<String>();
		byte[] fold = Vocabulary.bytes(letters.fold(typed));
		for (int i = vocabulary.firstFold(fold); vocabulary.foldIs(i, fold); i++) {
			String other = vocabulary.word(vocabulary.placeAtFold(i));
			List<Line> whole = language.verbs.get(other);
			// « ich wüssten » is no « wussten »: an accent typed is meant.
			if (whole == null || !letters.keepsAccents(typed, other)) continue;
			Forms found = new Forms();
			for (Line line : whole) found.add(line, person, mood, other, "");
			// « lui e » is « è », that the accent alone writes.
			if (!found.agrees) forms.addAll(found.words);
		}
		return forms;
	}

	/** Whether a word is the form some person other than the openers asks for. */
	private boolean isOther(Language language, Vocabulary vocabulary, String typed) {
		for (int i = 0; i < language.persons.size(); i++) {
			if (!language.openers.containsAll(language.persons.get(i)) && formsFor(language, vocabulary, i, Moods.FIRST, typed).agrees) return true;
		}
		return false;
	}

	/** How many words before the typed one its subject is, or -1. */
	private int subjectAt(Language language, Vocabulary vocabulary, Context context) {
		// « les gars en joue » holds no verb, « les gars se joue » does.
		boolean isNounNear = true;
		for (int at = 0; at < reach; at++) {
			String word = context.back(at);
			if (language.personOf(word) >= 0 && isSubject(language, vocabulary, word, context.back(at + 1), context.back(at + 2))) return at;
			if (language.between.contains(word)) {
				isNounNear &= nouns.isBetween(vocabulary, word);
				continue;
			}
			if (!isNounNear) return -1;
			String pronoun = nouns.pronounOf(vocabulary, context, at);
			return pronoun != null && language.personOf(pronoun) >= 0 ? at : -1;
		}
		return -1;
	}

	/** The pronoun at a place, or the one that stands for the noun there. */
	private String subject(Language language, Vocabulary vocabulary, Context context, int at) {
		String word = context.back(at);
		return language.personOf(word) >= 0 ? word : nouns.pronounOf(vocabulary, context, at);
	}

	/** The place of the word before a subject, its article included. */
	private int placeBefore(Vocabulary vocabulary, Context context, int at, Language language) {
		int before = at + 1;
		if (language.personOf(context.back(at)) < 0) while (nouns.pronounOf(vocabulary, context, before - 1) != null) before++;
		return before;
	}

	/** Which moods may follow the words that end at a place: « il faut que » calls for the second one. */
	private Moods moodAfter(Language language, Vocabulary vocabulary, Context context, int at) {
		if (context.back(at).isEmpty()) return Moods.FIRST;
		for (String name : nouns.names(vocabulary, context, at)) if (language.second.contains(name)) return Moods.SECOND;
		return language.moods.contains(context.back(at)) ? Moods.EITHER : Moods.FIRST;
	}

	/** The forms the lines give for a person, the typed one being another person's. */
	private final class Forms {
		final Set<String> words = new LinkedHashSet<String>();
		/** Whether the typed form is right for this person. */
		boolean agrees;
		/** Whether it is one the lines write there: « I likes » ends like no other person's verb, and is none of « I ». */
		boolean isRight;
		/** Whether the typed one is a form of a verb. */
		boolean isHeld;
		/** Whether the lines write it for some person: « she id » is a word that any ending fits. */
		boolean isWritten;

		/**
		 * Adds the form of a line for a person.
		 *
		 * @param typed The form, or the ending, the user wrote.
		 * @param start What stands before the ending: « » for a whole verb.
		 */
		void add(Line line, int person, Moods mood, String typed, String start) {
			String bare = typed.isEmpty() ? BARE : typed;
			boolean isKnown = false;
			for (int m = 0; m < line.moods.size(); m++) {
				boolean isAsked = mood.allow(m);
				// The first mood is what a hand writes for the second one, never the other way round.
				if (!isAsked && mood != Moods.SECOND) continue;
				for (Slot slot : line.moods.get(m)) {
					if (!slot.forms.contains(bare)) continue;
					isKnown = true;
					isWritten |= slot.written;
				}
			}
			if (!isKnown) return;
			isHeld = true;
			for (int m = 0; m < line.moods.size(); m++) {
				if (!mood.allow(m) || line.moods.get(m).isEmpty()) continue;
				Slot own = line.moods.get(m).get(person);
				if (own.forms.contains(bare)) {
					agrees = true;
					isRight |= own.written;
				} else if (own.written && isMeant(line, m, mood, bare, own)) {
					String form = own.forms.get(0);
					words.add(start + (form.equals(BARE) ? "" : form));
				}
			}
		}

		/** Where both moods may stand, the typed form tells its own, or starts like the other one: « qu’elle ai ». */
		private boolean isMeant(Line line, int own, Moods mood, String typed, Slot slot) {
			if (mood != Moods.EITHER || (typed.length() >= stem && slot.forms.get(0).startsWith(typed))) return true;
			for (Slot other : line.moods.get(own)) if (other.forms.contains(typed)) return true;
			return false;
		}
	}

	private Forms formsFor(Language language, Vocabulary vocabulary, int person, Moods mood, String typed) {
		Forms found = new Forms();
		List<Line> whole = language.verbs.get(typed);
		if (whole != null) for (Line line : whole) found.add(line, person, mood, typed, "");
		if (found.isHeld) return found;
		for (Line line : language.endings) {
			for (List<Slot> slots : line.moods) for (Slot slot : slots) for (String form : slot.forms) {
				String end = form.equals(BARE) ? "" : form;
				if (!typed.endsWith(end) || typed.length() - end.length() < stem) continue;
				String start = typed.substring(0, typed.length() - end.length());
				if (line.lemma != null && vocabulary.placeOf(start + line.lemma) < 0) continue;
				if (line.stems != null && !endsWithAny(start, line.stems)) continue;
				found.add(line, person, mood, end, start);
			}
		}
		return found;
	}

	private static boolean endsWithAny(String word, List<String> endings) {
		for (String ending : endings) if (word.endsWith(ending)) return true;
		return false;
	}

	/**
	 * Whether a word is the subject of what follows it, after these two words (START at the start, « » when unknown):
	 * « tú » is not in « más que tú puede ».
	 */
	private boolean isSubject(Language language, Vocabulary vocabulary, String word, String before, String further) {
		if (language.openers.contains(word)) return before.equals(Context.START) || language.opensAfter.contains(before);
		return before.isEmpty()
			|| (!language.notAfter.contains(before)
				&& !language.notAfter.contains(further + Subjects.JOINED + before)
				&& !isVerb(language, vocabulary, before));
	}

	/** Whether a word is a form of a verb the lines know: « vas » in « vas-tu », « parles » in « parles-tu ». */
	private boolean isVerb(Language language, Vocabulary vocabulary, String word) {
		if (language.verbs.containsKey(word)) return true;
		for (Line line : language.endings) {
			if (line.lemma == null) continue;
			for (List<Slot> slots : line.moods) for (Slot slot : slots) {
				for (String form : slot.forms) {
					String end = form.equals(BARE) ? "" : form;
					if (word.endsWith(end) && word.length() - end.length() >= stem
						&& vocabulary.placeOf(word.substring(0, word.length() - end.length()) + line.lemma) >= 0) return true;
				}
			}
		}
		return false;
	}

	/** « je es » is no form for another one: « je les » lost its first letter. */
	private static boolean isCut(Language language, String typed) {
		for (String word : language.between) if (word.endsWith(typed) && word.length() == typed.length() + 1) return true;
		return false;
	}

	/** « je » and « ne » stand before no vowel, « j’ » and « n’ » before nothing else. */
	private boolean isElidedRight(Language language, String word, String form) {
		boolean isVowel = language.vowels.contains(letters.fold(form.substring(0, 1)));
		if (language.elided.containsKey(word)) return !isVowel;
		return !language.elided.containsValue(word) || isVowel;
	}
}

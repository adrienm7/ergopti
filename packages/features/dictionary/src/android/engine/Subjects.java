// packages/features/dictionary/src/android/engine/Subjects.java
package ergopti.dictionary;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collection;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * The noun that is the subject of what follows it, read as the pronoun that stands for it: after « la voiture » the
 * rules of « elle » apply, after « les enfants » those of a plural. The rules are the noun_subjects lines of a language
 * in context.toml; a language without them has pronouns alone.
 */
final class Subjects {
	/** Joins the words that tell something together: « elle_est ». */
	static final char JOINED = '_';
	/** After an article that tells something only before a consonant. */
	private static final char CONSONANT = '+';
	/** Before what is an ending in noun_genders: « -tion ». */
	private static final String ENDING = "-";
	private static final String SPACE = " ";
	/** What noun_subjects calls a noun whose article tells no gender, alone and in the plural. */
	private static final String GENDERLESS = "@";
	private static final String GENDERLESS_PLURAL = "@s";
	private static final List<String> PLURALS = Arrays.asList("s", "x");

	/**
	 * What tells one gender by itself: whole nouns, and endings after ENDING. They stay the text of context.toml, since
	 * a phone has less memory to give than the few microseconds of looking through it.
	 */
	private static final class Gender {
		final String alone;
		final String plural;
		/** The words, each between two spaces. */
		final String words;

		Gender(String line) {
			String[] parts = line.split(SPACE, 3);
			alone = parts[0];
			plural = parts[1];
			words = SPACE + parts[2] + SPACE;
		}
	}

	/** What a language says of its nouns. */
	private static final class Language {
		/** The pronoun each article makes of its noun. */
		final Map<String, String> pronouns = new HashMap<String, String>();
		/** The same before a noun that starts with no vowel: « mon père » is « il », « mon amie » is not. */
		final Map<String, String> beforeConsonant = new HashMap<String, String>();
		/** The nouns and the endings of each gender. */
		final List<Gender> genders = new ArrayList<Gender>();
		final Set<String> vowels;
		/** What may stand before the article: elsewhere the noun may be no subject (« la mère des enfants est »). */
		final Set<String> after;
		/** The small words that may stand between a noun and its verb. */
		final Set<String> between;
		/** Nouns that tell no number: « la plupart sont ». */
		final Set<String> not;
		/** What parts a subject from its verb and tells nothing: « elle n’est ». */
		final Set<String> negations;

		Language(Rules rules, String prefix) {
			for (String line : rules.texts(prefix + "noun_subjects")) {
				String[] words = line.split(" ");
				for (int i = 1; i < words.length; i++) {
					int last = words[i].length() - 1;
					if (words[i].charAt(last) == CONSONANT) beforeConsonant.put(words[i].substring(0, last), words[0]);
					else pronouns.put(words[i], words[0]);
				}
			}
			for (String line : rules.texts(prefix + "noun_genders")) genders.add(new Gender(line));
			vowels = setOf(rules, prefix + "conjugation_vowels");
			after = setOf(rules, prefix + "noun_subjects_after");
			between = setOf(rules, prefix + "noun_subjects_between");
			not = setOf(rules, prefix + "noun_subjects_not");
			negations = setOf(rules, prefix + "negations");
		}

		/** The pronoun of a noun whose article tells no gender: what the noun tells by itself, or the same. */
		String gendered(String pronoun, String noun) {
			boolean isPlural = GENDERLESS_PLURAL.equals(pronoun);
			if (genders.isEmpty() || !isPlural && !GENDERLESS.equals(pronoun)) return pronoun;
			String one = isPlural && isPlural(noun) ? noun.substring(0, noun.length() - 1) : noun;
			// « les cours » are no « cour ».
			Gender found = holding(noun);
			if (found == null) found = holding(one);
			for (int from = 1; found == null && from < one.length(); from++) found = holding(ENDING + one.substring(from));
			return found == null ? pronoun : isPlural ? found.plural : found.alone;
		}

		private Gender holding(String word) {
			for (Gender gender : genders) if (gender.words.contains(SPACE + word + SPACE)) return gender;
			return null;
		}

		/** Whether a word may be a noun: « ce que » holds none. */
		boolean isNoun(String word) {
			return !word.isEmpty() && word.charAt(word.length() - 1) != Letters.APOSTROPHE && !not.contains(word)
				&& !after.contains(word) && !pronouns.containsKey(word);
		}
	}

	private final Map<String, Language> languages = new HashMap<String, Language>();
	private final Letters letters;
	/** The most words the name of a subject holds. */
	private final int longest;

	Subjects(Rules rules, Collection<Vocabulary> vocabularies, Letters letters) {
		this.letters = letters;
		longest = rules.number("correction.subject_words");
		for (Vocabulary vocabulary : vocabularies) {
			languages.put(vocabulary.language, new Language(rules, "languages." + vocabulary.language + "."));
		}
	}

	static Set<String> setOf(Rules rules, String key) {
		return new HashSet<String>(Arrays.asList(rules.texts(key)));
	}

	/**
	 * The pronoun that stands for a noun and its article, or null when these words are no subject.
	 *
	 * @param at How many words before the typed one the noun is.
	 */
	String pronounOf(Vocabulary vocabulary, Context context, int at) {
		Language language = languages.get(vocabulary.language);
		String noun = context.back(at);
		if (language.pronouns.isEmpty() || !language.isNoun(noun)) return null;
		String article = context.back(at + 1);
		String pronoun = language.pronouns.get(article);
		if (language.beforeConsonant.containsKey(article) && !language.vowels.contains(letters.fold(noun.substring(0, 1)))) {
			pronoun = language.beforeConsonant.get(article);
		}
		int before = at + 2;
		// « les petites voitures »: what stands between them agrees with the noun.
		if (pronoun == null && isPlural(noun) && isPlural(context.back(at + 1))) {
			pronoun = language.pronouns.get(context.back(at + 2));
			before++;
		}
		String opening = context.back(before);
		return opening.equals(Context.START) || language.after.contains(opening) ? language.gendered(pronoun, noun) : null;
	}

	/** Whether a small word may stand between a noun and its verb: « les gens se parlent ». */
	boolean isBetween(Vocabulary vocabulary, String word) {
		return languages.get(vocabulary.language).between.contains(word);
	}

	/** Whether the two words before are an article and what agrees with it, in the plural: « les petites », « des voitures ». */
	boolean isPluralGroup(Vocabulary vocabulary, Context context) {
		Language language = languages.get(vocabulary.language);
		return language.isNoun(context.second) && isPlural(context.second) && isPlural(context.first)
			&& language.pronouns.containsKey(context.first);
	}

	private static boolean isPlural(String word) {
		for (String ending : PLURALS) if (word.endsWith(ending)) return true;
		return false;
	}

	/**
	 * The words that end at a place as names of context.toml, the longest last: « est », « elle_est ». A noun is its
	 * pronoun, and a negation is left out.
	 */
	String[] names(Vocabulary vocabulary, Context context, int at) {
		Set<String> negations = languages.get(vocabulary.language).negations;
		String[] names = new String[longest];
		String name = context.back(at);
		int found = 0;
		names[found++] = name;
		for (int i = at + 1; found < longest; i++) {
			String word = context.back(i);
			if (word.isEmpty()) break;
			if (negations.contains(word)) continue;
			String pronoun = pronounOf(vocabulary, context, i);
			name = (pronoun == null ? word : pronoun) + JOINED + name;
			names[found++] = name;
			if (pronoun != null || word.equals(Context.START) || word.equals(Context.BREAK)) break;
		}
		return Arrays.copyOf(names, found);
	}
}

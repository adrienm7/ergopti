// packages/features/dictionary/tests/android/integration/MeasureMistakes.java
package ergopti.dictionary;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.HashSet;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Random;
import java.util.Set;

/**
 * Measures each kind of typing mistake alone, on sentences the engine never
 * learned from: how often the word is repaired when it ends, then once the next
 * word is known, and how often it becomes a third one. The right words are
 * typed too, and must stay. The fingers fall as Typist says.
 *
 * <p>Arguments: catalog folder, language, folder of the language, sentences,
 * confused_words.txt, with written_wrong.txt beside it; then « --show kind » to print what is not repaired (« right »: the right words changed),
 * « --strength eager », or « --words 500 » to measure fewer of each kind.
 */
public final class MeasureMistakes {
	/** The kinds, in the order they are printed; the names are those of context_quality.json. */
	enum Kind { MISSING, DOUBLED, TRIPLED, SWAPPED, NEIGHBOUR, EXTRA, ACCENTS, APOSTROPHE, GLUED, SPACE, TWO, HOMOPHONE, REAL, SHORT, SOUND, SPACED, STRAY, UNSPACED, PERSON, AGREEMENT }

	/** Words measured for each kind at most: more would not move a figure by one percent. */
	private int wanted = 3000;
	private static final int SHORTEST = 3;
	/** A word that takes two mistakes has at least this many letters. */
	private static final int SHORTEST_TWO = 5;
	/** The least frequent word a finger may write in the place of another, in zipf10. */
	private static final int USUAL = 40;
	/** The start of an order of words that does not follow the text. */
	private static final long SHUFFLE = 0x9E3779B97F4A7C15L;

	/** A word of a sentence, with the words around it. */
	private static final class Word {
		String before;
		/** As the text writes it, without what an apostrophe joins to it. */
		String shown;
		String lower;
		/** The word after it, « j’ » included, or the mark of Context for what ends the sentence or cuts it; null for a dash. */
		String next;
		/** The same as the text writes it. */
		String nextShown;
		/** The word after it when only a space or an apostrophe parts them, else null. */
		Word follower;
		/** Whether an apostrophe joins it to the word before. */
		boolean isJoined;
		boolean isName;
	}

	/** Endings written one for the other. */
	private static final class Endings {
		final List<List<String>> sets = new ArrayList<>();
		/** The least letters before them. */
		int stem;

		/** « 3 - s x|- e es ». */
		void read(String text) {
			int cut = text.indexOf(' ');
			stem = Integer.parseInt(text.substring(0, cut));
			for (String set : text.substring(cut + 1).split("\\|")) sets.add(Arrays.asList(set.split(" ")));
		}

		/** The spellings of a word with another ending of its set. */
		Set<String> others(String word) {
			Set<String> found = new LinkedHashSet<>();
			for (List<String> set : sets) {
				for (String ending : set) {
					String end = ending.equals("-") ? "" : ending;
					if (!word.endsWith(end) || word.length() - end.length() < stem) continue;
					for (String other : set) found.add(word.substring(0, word.length() - end.length()) + (other.equals("-") ? "" : other));
				}
			}
			return found;
		}
	}

	/** What a kind of mistake became. */
	private static final class Tally {
		int all;
		int repaired;
		int wrong;
		int followed;
		int repairedNext;
		int wrongNext;
		int repairedBeyond;
		int wrongBeyond;
	}

	private final Letters letters;
	private final Rules rules;
	private final Vocabulary vocabulary;
	private final WordEngine engine;
	private final Typist typist;
	private final String language;
	private final String[] elisions;
	private final List<List<String>> confused = new ArrayList<>();
	private final Endings endings = new Endings();
	/** The forms of a verb for each person, whole verbs then endings, and the words before that tell it is a verb. */
	private final List<List<String>> persons = new ArrayList<>();
	/** The articles one is written for another, whatever stands before: « het huis », « de huis ». */
	private final List<List<String>> articles = new ArrayList<>();
	private final Endings personEndings = new Endings();
	private final Set<String> personAfter = new HashSet<>();
	/** The endings that agree in gender and number, and the words they stand after. */
	private final Endings agreements = new Endings();
	private final Set<String> agreementAfter = new HashSet<>();
	/** The mistakes of the sentences themselves: « written right », then the next word when it matters. */
	private final Set<String> writtenWrong = new HashSet<>();
	/** Letters, then what they are heard as. */
	private final List<List<String>> sounds = new ArrayList<>();
	private Kind shown;
	/** Whether the right words that change are printed. */
	private boolean isRightShown;
	private Rules.Strength strength = Rules.Strength.NORMAL;
	private final List<Long> nanos = new ArrayList<>();

	private MeasureMistakes(Path catalog, String language, String folder, Path lists) throws IOException {
		this.language = language;
		letters = new Letters(Measure.read(catalog.resolve("common/charset.txt")));
		rules = new Rules(Measure.read(catalog.resolve("languages/context.toml")));
		vocabulary = new Vocabulary(Files.readAllBytes(Measure.dictionary(catalog, language, folder)),
			Files.readAllBytes(catalog.resolve("languages/" + folder + "/context.txt")), letters);
		List<KeyNeighbours.Key> keys = Measure.keyboard(language);
		List<Vocabulary> all = Collections.singletonList(vocabulary);
		engine = new WordEngine(letters, rules, all, all, new KeyNeighbours(keys), new UserWords(letters, rules));
		typist = new Typist(letters, keys, Measure.SPREAD);
		elisions = rules.elisions(language);
		for (String line : Measure.read(lists.resolveSibling("written_wrong.txt")).split("\n")) {
			if (line.startsWith(language + " ")) writtenWrong.add(line.substring(language.length() + 1));
		}
		for (String line : Measure.read(lists).split("\n")) {
			String[] parts = line.split(" ", 3);
			if (!parts[0].equals(language)) continue;
			read(parts[1], parts[2]);
		}
	}

	private void read(String name, String text) {
		switch (name) {
			case "endings":
				endings.read(text);
				break;
			case "person_endings":
				personEndings.read(text);
				break;
			case "agreement_endings":
				agreements.read(text);
				break;
			case "person_after":
				personAfter.addAll(Arrays.asList(text.split(" ")));
				break;
			case "agreement_after":
				agreementAfter.addAll(Arrays.asList(text.split(" ")));
				break;
			default:
				List<List<String>> into = name.equals("words") ? confused : name.equals("sounds") ? sounds : name.equals("persons") ? persons : name.equals("articles") ? articles : null;
				if (into == null) throw new IllegalArgumentException("confused_words.txt: " + name);
				for (String set : text.split("\\|")) into.add(Arrays.asList(set.split(" ")));
		}
	}

	// ======= Sentences =======

	private static boolean isInWord(String line, int at) {
		return at < line.length() && (Character.isLetter(line.charAt(at)) || "'’".indexOf(line.charAt(at)) >= 0);
	}

	/** What stands after a word when it is no other word: the end of the sentence, or what cuts it. */
	private String markAt(String line, int end) {
		int at = end;
		while (at < line.length() && Character.isWhitespace(line.charAt(at))) at++;
		if (at == line.length()) return Context.START;
		String mark = Context.of(line.substring(0, at + 1), elisions, letters).second;
		return mark.equals(Context.START) || mark.equals(Context.BREAK) ? mark : null;
	}

	/** Whether what follows a word tells something of it. */
	private boolean isTold(String next) {
		return next != null && (next.equals(Context.START) || next.equals(Context.BREAK) || engine.knows(next));
	}

	/** The words of a sentence. */
	private List<Word> words(String line) {
		List<Word> out = new ArrayList<>();
		for (int start = 0; start < line.length(); start++) {
			if (!Character.isLetter(line.charAt(start)) || (start > 0 && isInWord(line, start - 1))) continue;
			int end = start;
			while (isInWord(line, end)) end++;
			// « j’ai » is two words here, as the engine reads it.
			for (int from = start; from < end;) {
				int to = from;
				while (to < end && Character.isLetter(line.charAt(to))) to++;
				String head = letters.toLower(line.substring(from, to));
				boolean isHead = to < end - 1 && head != null && Arrays.asList(elisions).contains(head);
				int cut = isHead ? to + 1 : end;
				Word word = new Word();
				word.before = line.substring(0, from);
				word.shown = line.substring(from, cut).replace('\'', Letters.APOSTROPHE);
				word.lower = letters.toLower(word.shown);
				word.isJoined = from > start;
				boolean isFirst = Context.of(line.substring(0, from), elisions, letters).startsSentence();
				word.isName = word.lower == null || (!isFirst && letters.shape(word.shown) != Letters.Shape.LOWER);
				Word last = out.isEmpty() ? null : out.get(out.size() - 1);
				boolean follows = last != null && (word.isJoined || line.substring(last.before.length() + last.shown.length(), from).equals(" "));
				if (follows && word.lower != null) {
					last.next = word.lower;
					last.nextShown = word.shown;
					last.follower = word;
				}
				if (cut == end) word.next = markAt(line, end);
				out.add(word);
				from = cut;
			}
			start = end;
		}
		return out;
	}

	// ======= Mistakes =======

	private static int letterOf(String word, Random random) {
		return random.nextInt(word.length());
	}

	/** Makes one mistake of a kind, or answers false when this word does not allow it. */
	private boolean spoil(Kind kind, Typist.Typed typed, Random random) {
		String text = typed.text.toString();
		int at = letterOf(text, random);
		switch (kind) {
			case STRAY:
				stray = Collections.singletonList(typist.astray(text.charAt(at), at, random));
				typed.remove(at);
				return true;
			case MISSING:
				typed.remove(at);
				return true;
			case DOUBLED:
			case TRIPLED:
				typist.repeat(typed, at, kind == Kind.DOUBLED ? 1 : 2, random);
				return true;
			case SWAPPED:
				if (at + 1 == text.length() || text.charAt(at) == text.charAt(at + 1)) return false;
				typed.swap(at);
				return true;
			case NEIGHBOUR:
				return typist.slip(typed, at, random);
			case EXTRA:
				return typist.brush(typed, at, random);
			default:
				throw new IllegalArgumentException("no slip: " + kind);
		}
	}

	private static final Kind[] SLIPS = { Kind.NEIGHBOUR, Kind.NEIGHBOUR, Kind.MISSING, Kind.DOUBLED, Kind.SWAPPED, Kind.EXTRA };

	/** The words this one is written for: whole words, else endings that sound alike. */
	private List<String> confusedWith(String word) {
		return known(word, confused, endings);
	}

	/** The words of a language in the sets that hold this one, else those its endings make. */
	private List<String> known(String word, List<List<String>> sets, Endings endings) {
		Set<String> found = new LinkedHashSet<>();
		for (List<String> set : sets) if (set.contains(word)) found.addAll(set);
		if (found.isEmpty()) found.addAll(endings.others(word));
		found.remove(word);
		List<String> out = new ArrayList<>();
		for (String other : found) if (vocabulary.placeOf(other) >= 0) out.add(other);
		return out;
	}

	/** A word as someone writes what they hear, or null when each of its letters is heard as it is written. */
	private String asHeard(String word, Random random) {
		List<String> found = new ArrayList<>();
		for (List<String> sound : sounds) {
			for (int at = word.indexOf(sound.get(0)); at >= 0; at = word.indexOf(sound.get(0), at + 1)) {
				String heard = sound.get(1).equals("-") ? "" : sound.get(1);
				found.add(word.substring(0, at) + heard + word.substring(at + sound.get(0).length()));
			}
		}
		return found.isEmpty() ? null : found.get(random.nextInt(found.size()));
	}

	/** A question and its right answer. */
	private static final class Case {
		String before;
		Typist.Typed typed;
		String right;
		String next;
		/** The word after the next one, or null. */
		String beyond;
		/** Whether a space cut the word, so that the one before is a part of it. */
		boolean isCut;
	}

	/** Whether one finger alone makes this mistake. */
	private static boolean isSlip(Kind kind) {
		return kind.ordinal() <= Kind.EXTRA.ordinal() || kind == Kind.SHORT || kind == Kind.STRAY;
	}

	/** The word before one, in lower case, or the mark that stands there. */
	private String before(Word word) {
		return Context.of(word.before, elisions, letters).second;
	}

	/** Types a word with a mistake; null when it takes no such one. */
	private Case make(Kind kind, Word word, Random random) {
		if (word.isName || !vocabulary.knows(word.lower)) return null;
		Case made = new Case();
		made.before = word.before;
		made.right = word.lower;
		made.next = word.next;
		// The next word is one with this one for these two.
		boolean isAlone = word.follower != null && kind != Kind.APOSTROPHE && kind != Kind.GLUED && kind != Kind.UNSPACED;
		made.beyond = isAlone ? word.follower.next : null;
		boolean isLong = word.lower.length() >= SHORTEST && word.lower.indexOf(Letters.APOSTROPHE) < 0;
		String asTyped = word.lower;
		switch (kind) {
			case ACCENTS:
				asTyped = letters.fold(word.lower);
				if (asTyped.equals(word.lower) || word.lower.indexOf(Letters.APOSTROPHE) >= 0) return null;
				break;
			case APOSTROPHE:
				boolean isHead = word.lower.endsWith("’") && word.nextShown != null;
				if (word.lower.indexOf(Letters.APOSTROPHE) < 0) return null;
				if (isHead) {
					made.right = word.lower + word.next;
					made.next = word.follower.next;
				}
				asTyped = made.right.replace("’", "");
				break;
			case GLUED:
			case UNSPACED:
				if (word.nextShown == null || word.lower.endsWith("’") || word.next.endsWith("’") || word.next.length() < 2 || word.lower.length() < 2) return null;
				if (!word.next.equals(word.nextShown) || !vocabulary.knows(word.next)) return null;
				made.right = word.lower + " " + word.next;
				asTyped = word.lower + word.next;
				made.next = word.follower.next;
				break;
			case SPACE:
				if (word.lower.length() < SHORTEST_TWO || !isLong) return null;
				int cut = 2 + random.nextInt(word.lower.length() - 3);
				made.before += word.lower.substring(0, cut) + " ";
				made.isCut = true;
				asTyped = word.lower.substring(cut);
				break;
			case SPACED:
				if (word.lower.length() < SHORTEST_TWO || !isLong) return null;
				int missed = 1 + random.nextInt(word.lower.length() - 2);
				if (!typist.isBesideSpace(word.lower.charAt(missed))) return null;
				made.before += word.lower.substring(0, missed) + " ";
				made.isCut = true;
				asTyped = word.lower.substring(missed + 1);
				break;
			case HOMOPHONE:
			case PERSON:
			case AGREEMENT:
				boolean isArticle = kind == Kind.AGREEMENT && articles.stream().anyMatch(set -> set.contains(word.lower));
				if (kind != Kind.HOMOPHONE && !isArticle && !(kind == Kind.PERSON ? personAfter : agreementAfter).contains(before(word))) return null;
				List<String> others = kind == Kind.HOMOPHONE ? confusedWith(word.lower)
					: kind == Kind.PERSON ? known(word.lower, persons, personEndings)
					: known(word.lower, isArticle ? articles : Collections.<List<String>>emptyList(), agreements);
				if (others.isEmpty()) return null;
				asTyped = others.get(random.nextInt(others.size()));
				break;
			case TWO:
				if (word.lower.length() < SHORTEST_TWO || !isLong) return null;
				break;
			case SOUND:
				if (word.lower.length() < SHORTEST_TWO || !isLong) return null;
				asTyped = asHeard(word.lower, random);
				if (asTyped == null || vocabulary.knows(asTyped)) return null;
				break;
			case REAL:
				if (word.lower.length() < 2) return null;
				break;
			case SHORT:
				if (word.lower.length() != 2 || word.lower.indexOf(Letters.APOSTROPHE) >= 0) return null;
				break;
			default:
				if (!isLong) return null;
		}
		if (!typist.canType(asTyped.replace("’", ""))) return null;
		if (asTyped.indexOf(Letters.APOSTROPHE) >= 0) {
			// No touch is known for the apostrophe, which is on another layer.
			made.typed = new Typist.Typed();
			for (char letter : asTyped.toCharArray()) made.typed.add(letter, null);
			return made;
		}
		made.typed = typist.right(asTyped, random);
		if (kind == Kind.REAL) {
			for (int i = 0; i < 40; i++) {
				Typist.Typed tried = typist.right(asTyped, random);
				if (!spoil(SLIPS[random.nextInt(SLIPS.length)], tried, random)) continue;
				String text = tried.text.toString();
				int place = vocabulary.placeOf(text);
				if (place < 0 || vocabulary.alone(place) < USUAL || vocabulary.isOnlyName(text) || text.equals(word.lower)) continue;
				made.typed = tried;
				return made;
			}
			return null;
		}
		if (kind == Kind.TWO) {
			if (!spoil(SLIPS[random.nextInt(SLIPS.length)], made.typed, random)) return null;
			if (!spoil(SLIPS[random.nextInt(SLIPS.length)], made.typed, random)) return null;
		} else if (isSlip(kind) && !spoil(kind == Kind.SHORT ? Kind.NEIGHBOUR : kind, made.typed, random)) return null;
		// Two mistakes may undo each other, and one may write a word that exists: REAL measures those.
		String text = made.typed.text.toString();
		if (text.equals(made.right) || (isSlip(kind) && vocabulary.knows(text))) return null;
		return made;
	}

	// ======= Answers =======

	/** The touch of the letter that the last word lacks, where it is known. */
	private List<Stray> stray = Collections.<Stray>emptyList();

	/** The text a word ends up as, in lower case. */
	private String answer(Case asked, String next) {
		return answer(asked, next, null);
	}

	private String answer(Case asked, String next, String beyond) {
		String typed = asked.typed.text.toString();
		Context context = Context.of(asked.before + typed, elisions, letters);
		if (!letters.toLower(context.typed).equals(typed)) return typed;
		float[] touches = typed.indexOf(Letters.APOSTROPHE) >= 0 ? null : asked.typed.places();
		long start = System.nanoTime();
		WordEngine.Correction made = beyond == null && asked.before.endsWith(" ") ? engine.join(context, next, strength) : null;
		if (made == null) made = engine.correct(context, next, beyond, strength, touches, stray);
		nanos.add(System.nanoTime() - start);
		if (made != null && made.kind == WordEngine.Kind.JOIN && asked.isCut) return made.text;
		return made == null ? typed : made.kind == WordEngine.Kind.JOIN ? "+" + made.text : made.text;
	}

	private String lower(String text) {
		StringBuilder out = new StringBuilder();
		for (String part : text.split(" ")) out.append(out.length() == 0 ? "" : " ").append(part.startsWith("+") ? part : letters.toLower(part));
		return out.toString();
	}

	private void count(Kind kind, Case asked, Tally tally) {
		if (kind == Kind.UNSPACED) stray = Collections.singletonList(typist.besideBar(asked.right.indexOf(' '), new Random(tally.all)));
		else if (kind != Kind.STRAY) stray = Collections.<Stray>emptyList();
		String typed = asked.typed.text.toString();
		String alone = lower(answer(asked, null));
		tally.all++;
		if (alone.equals(asked.right)) tally.repaired++;
		else if (!alone.equals(typed)) tally.wrong++;
		if (!isTold(asked.next)) {
			if (kind == shown && !alone.equals(asked.right)) show(asked, alone);
			return;
		}
		// What was corrected at the space stays when the next word has nothing to say.
		String then = lower(answer(asked, asked.next));
		String last = then.equals(typed) ? alone : then;
		// A word left alone so far is judged once more behind a second one.
		String late = last.equals(typed) && asked.beyond != null ? lower(answer(asked, asked.next, asked.beyond)) : last;
		tally.followed++;
		if (last.equals(asked.right)) tally.repairedNext++;
		else if (!last.equals(typed)) tally.wrongNext++;
		if (late.equals(asked.right)) tally.repairedBeyond++;
		else if (!late.equals(typed)) tally.wrongBeyond++;
		if (kind == shown && !late.equals(asked.right)) show(asked, late);
	}

	private void show(Case asked, String answer) {
		String before = asked.before.substring(Math.max(0, asked.before.length() - 24));
		System.out.println("  " + before + "[" + asked.typed.text + "] " + (asked.next == null ? "" : asked.next) + " => " + answer
			+ " (" + asked.right + ")");
	}

	private static String line(String name, Tally t) {
		return String.format(Locale.ROOT, "%s: %d words, repaired %s %%, wrong %s %%; %d with the next word, repaired %s %%, wrong %s %%; with two, repaired %s %%, wrong %s %%",
			name, t.all, Measure.percent(t.repaired, Math.max(1, t.all)), Measure.percent(t.wrong, Math.max(1, t.all)), t.followed,
			Measure.percent(t.repairedNext, Math.max(1, t.followed)), Measure.percent(t.wrongNext, Math.max(1, t.followed)),
			Measure.percent(t.repairedBeyond, Math.max(1, t.followed)), Measure.percent(t.wrongBeyond, Math.max(1, t.followed)));
	}

	private void measure(Path sentences) throws IOException {
		List<Word> words = new ArrayList<>();
		for (String line : Measure.read(sentences).split("\n")) words.addAll(words(line));
		for (Kind kind : Kind.values()) {
			Tally tally = new Tally();
			// Another order for each kind, so that a rare one is not the first sentences alone.
			for (int i = 0; i < words.size() && tally.all < wanted; i++) {
				int at = (int) Math.floorMod(i * 7919L + kind.ordinal() * 104729L, (long) words.size());
				Random random = new Random(Measure.SEED ^ (at + 1) * SHUFFLE ^ kind.ordinal());
				Case asked = make(kind, words.get(at), random);
				if (asked != null) count(kind, asked, tally);
			}
			System.out.println(line(kind.toString().toLowerCase(Locale.ROOT), tally));
		}
		measureRight(words);
		System.out.println("time: " + Measure.times(nanos));
	}

	/** The right words, typed right: how many change, for a thousand of them. */
	private void measureRight(List<Word> words) {
		int alone = 0;
		int followed = 0;
		int after = 0;
		int late = 0;
		int all = 0;
		for (int at = 0; at < words.size(); at++) {
			Word word = words.get(at);
			if (word.lower == null || word.lower.endsWith("’")) continue;
			all++;
			Random random = new Random(Measure.SEED ^ (at + 1) * SHUFFLE);
			boolean canTouch = typist.canType(word.lower);
			float[] touches = canTouch ? typist.right(word.lower, random).places() : null;
			Context context = Context.of(word.before + word.shown, elisions, letters);
			// Two words that a dash joins are no word cut by a space.
			boolean isApart = word.before.endsWith(" ");
			WordEngine.Correction made = isApart ? engine.join(context, null, strength) : null;
			if (made == null) made = engine.correct(context, null, strength, touches);
			if (isSpoilt(word, made)) alone++;
			WordEngine.Correction then = made;
			if (isTold(word.next)) {
				followed++;
				WordEngine.Correction better = isApart ? engine.join(context, word.next, strength) : null;
				if (better == null) better = engine.correct(context, word.next, strength, touches);
				if (better != null) then = better;
				if (isSpoilt(word, then)) after++;
				String beyond = word.follower == null ? null : word.follower.next;
				if (then == null && beyond != null) then = engine.correct(context, word.next, beyond, strength, touches);
				if (isSpoilt(word, then)) late++;
			}
			if (isRightShown && isSpoilt(word, then)) System.out.println("  right: " + word.before + "[" + word.shown + "] " + word.next + " => " + then.text);
		}
		System.out.println(String.format(Locale.ROOT, "right words: %d, changed %.2f in 1000; %d with the next word, changed %.2f in 1000; with two, changed %.2f in 1000",
			all, 1000.0 * alone / all, followed, 1000.0 * after / Math.max(1, followed), 1000.0 * late / Math.max(1, followed)));
	}

	/** Whether a right word was changed: a mistake of the text itself may be repaired. */
	private boolean isSpoilt(Word word, WordEngine.Correction made) {
		if (made == null) return false;
		String repair = word.lower + " " + lower(made.text);
		return !writtenWrong.contains(repair) && !writtenWrong.contains(repair + " " + word.next);
	}

	public static void main(String[] arguments) throws IOException {
		MeasureMistakes measure = new MeasureMistakes(Paths.get(arguments[0]), arguments[1], arguments[2], Paths.get(arguments[4]));
		for (int i = 5; i + 1 < arguments.length; i += 2) {
			String value = arguments[i + 1].toUpperCase(Locale.ROOT);
			if (arguments[i].equals("--words")) measure.wanted = Integer.parseInt(value);
			else if (arguments[i].equals("--show") && value.equals("RIGHT")) measure.isRightShown = true;
			else if (arguments[i].equals("--show")) measure.shown = Kind.valueOf(value);
			else if (arguments[i].equals("--strength")) measure.strength = Rules.Strength.valueOf(value);
			else throw new IllegalArgumentException(arguments[i]);
		}
		measure.measure(Paths.get(arguments[3]));
	}
}

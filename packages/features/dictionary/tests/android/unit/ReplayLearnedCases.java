// packages/features/dictionary/tests/android/unit/ReplayLearnedCases.java
package ergopti.dictionary;

import java.io.BufferedReader;
import java.io.IOException;
import java.io.InputStreamReader;
import java.io.PrintStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Paths;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.List;

/**
 * Answers the shared stories of learned words (learned_vectors.json) with the
 * Java generated from learned.lua. The check that starts it
 * (test-word-context.cjs) turns each step into one line and compares the
 * answers: « operation TAB value », answered by one line each. The suite of the
 * Android keyboard asks it the same (CommonTest).
 */
public final class ReplayLearnedCases {
	private final Letters letters;
	private final LearnedCore.Limits limits;
	private final int most;
	private final int keepDay;
	private final int usual;
	private final List<String> domains;
	private LearnedCore.Memory memory = LearnedCore.create();

	/** @param f charset.txt, how many suggestions, the day of keep, the domains, the limits, then the usual count. */
	public ReplayLearnedCases(String[] f) throws IOException {
		letters = new Letters(new String(Files.readAllBytes(Paths.get(f[0])), StandardCharsets.UTF_8));
		most = Integer.parseInt(f[1]);
		keepDay = Integer.parseInt(f[2]);
		domains = Arrays.asList(f[3].split(","));
		limits = new LearnedCore.Limits(Integer.parseInt(f[4]), Integer.parseInt(f[5]), Integer.parseInt(f[6]),
			Integer.parseInt(f[7]), Integer.parseInt(f[8]), Integer.parseInt(f[9]));
		usual = Integer.parseInt(f[10]);
	}

	private static List<String> one(Object answer) {
		return Collections.singletonList(String.valueOf(answer));
	}

	private static List<String> words(List<LearnedCore.Entry> entries) {
		List<String> words = new ArrayList<>();
		for (LearnedCore.Entry entry : entries) words.add(entry.word);
		return words;
	}

	/** A file as the stories write it. */
	private static String file(String text) {
		return text.replace('/', '\n').replace('→', '\t').replace('␍', '\r');
	}

	private LearnedShare.Shared read(String text) {
		return LearnedShare.read(limits, letters, file(text), usual);
	}

	private static List<String> counts(String refusal, int... all) {
		List<String> answer = new ArrayList<>(one(refusal));
		for (int count : all) answer.add(String.valueOf(count));
		return answer;
	}

	private List<String> bring(String text) {
		LearnedShare.Shared file = read(text);
		LearnedShare.Brought b = LearnedShare.merge(memory, limits, letters, file, keepDay);
		return counts(file.refusal, b.added, b.raised, b.never, b.known, file.refused, b.full);
	}

	private List<String> ask(String what, String value) {
		switch (what) {
			case "starting":
				return LearnedCore.starting(memory, limits, letters, value, most);
			case "following":
				return LearnedCore.following(memory, limits, letters, value, most);
			case "bring":
				return bring(value);
			case "read":
				LearnedShare.Shared file = read(value);
				return counts(file.refusal, file.held.wordCount, file.held.never.size(), file.refused);
			case "ban":
				return one(LearnedShare.ban(memory, limits, letters, value));
			case "text":
				return one(LearnedShare.text(memory, letters).replace('\n', '/').replace('\t', '→'));
			case "proposes":
				return one(LearnedShare.proposes(memory, letters, value));
			case "never":
				return words(LearnedShare.never(memory));
			case "shown":
				return words(LearnedShare.known(memory, limits, letters));
			case "known":
				return words(LearnedCore.known(memory, limits));
			case "pairs":
				return words(LearnedCore.bestPairs(memory));
			case "owns":
				return one(LearnedCore.owns(memory, limits, letters, value));
			case "size":
				return one(memory.wordCount + " " + memory.pairCount);
			case "save":
				return one(LearnedCore.save(memory).replace('\n', '/'));
			case "load":
				return one(LearnedCore.load(letters, value.replace('/', '\n')) == null ? "damaged" : "read");
			case "addresses":
				return LearnedAddresses.starting(memory.addresses, letters, value, domains, most);
			case "list_addresses":
				return memory.addresses;
			case "is_address":
				return one(LearnedAddresses.isAddress(value));
			default:
				throw new IllegalArgumentException("unknown question " + what);
		}
	}

	private void act(String[] f) {
		switch (f[0]) {
			case "begin":
				memory = LearnedCore.create();
				break;
			case "learn":
				for (int i = 0; i < Integer.parseInt(f[5]); i++) {
					LearnedCore.learn(memory, limits, letters, f[1], f[2], Boolean.parseBoolean(f[3]), Integer.parseInt(f[4]));
				}
				break;
			case "restore":
				LearnedCore.restore(memory, letters, f[1], f[2], Integer.parseInt(f[5]), Integer.parseInt(f[4]));
				break;
			case "keep":
				LearnedCore.keep(memory, limits, letters, f[1], keepDay);
				break;
			case "never":
				LearnedCore.neverPropose(memory, f[1]);
				break;
			case "allow":
				LearnedShare.allow(memory, letters, f[1]);
				break;
			case "forget":
				LearnedCore.forget(memory, letters, f[1]);
				break;
			case "trim":
				LearnedCore.trim(memory, limits);
				break;
			case "address":
				LearnedAddresses.learn(memory.addresses, limits.mostAddresses, f[1]);
				break;
			case "forget_address":
				LearnedAddresses.forget(memory.addresses, f[1]);
				break;
			case "reload":
				memory = LearnedCore.load(letters, LearnedCore.save(memory));
				break;
			default:
				throw new IllegalArgumentException("unknown step " + f[0]);
		}
	}

	/** Does what a line says; a question answers, anything else gives an empty text. */
	public String answer(String line) {
		String[] f = line.split("\t", -1);
		if (f[0].equals("ask")) return String.join("|", ask(f[1], f[2]));
		act(f);
		return "";
	}

	/** @param arguments What the constructor takes. */
	public static void main(String[] arguments) throws IOException {
		ReplayLearnedCases replay = new ReplayLearnedCases(arguments);
		BufferedReader lines = new BufferedReader(new InputStreamReader(System.in, StandardCharsets.UTF_8));
		PrintStream out = new PrintStream(System.out, false, "UTF-8");
		for (String line = lines.readLine(); line != null; line = lines.readLine()) {
			out.println(replay.answer(line));
		}
		out.flush();
	}
}

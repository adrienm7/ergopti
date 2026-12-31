package ergopti.search;

import java.util.Arrays;
import java.util.HashSet;
import java.util.Set;

/** What the search knows of a language: its empty words, its endings and its sounds. */
final class Language {

	/** The least letters an ending leaves. */
	final int root;
	final Set<String> empty;
	final String[] endings;
	/** Each sound and what replaces it, one after the other. */
	final String[] sounds;

	Language(int root, String empty, String endings, String sounds) {
		this.root = root;
		this.empty = new HashSet<String>(Arrays.asList(cut(empty)));
		this.endings = cut(endings);
		String[] pairs = cut(sounds);
		this.sounds = new String[pairs.length * 2];
		for (int i = 0; i < pairs.length; i++) {
			int equal = pairs[i].indexOf('=');
			this.sounds[2 * i] = pairs[i].substring(0, equal);
			this.sounds[2 * i + 1] = pairs[i].substring(equal + 1);
		}
	}

	private static String[] cut(String list) {
		return list.isEmpty() ? new String[0] : list.split(" ");
	}
}

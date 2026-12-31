package keyboard;

/**
 * The number of the word that each character belongs to, for the detailed logs: a letter erased and the one typed in its
 * place have the same, even once the whole word was erased. It knows the text near the cursor alone, as it was written.
 */
final class WordIds {

	private static final int MOST = Shared.Tuning.LOGS_WORD_CHARS;

	/** Characters with the word of each, the last one first out; the oldest go. */
	private static final class Row {

		private final int[] words = new int[MOST];
		private final boolean[] letters = new boolean[MOST];
		int size;

		void push(int word, boolean letter) {
			if (size == MOST) {
				size--;
				System.arraycopy(words, 1, words, 0, size);
				System.arraycopy(letters, 1, letters, 0, size);
			}
			words[size] = word;
			letters[size++] = letter;
		}

		int word() {
			return size == 0 ? 0 : words[size - 1];
		}

		boolean letter() {
			return size > 0 && letters[size - 1];
		}
	}

	private final Row text = new Row(),
		/** What was erased, the leftmost last: what is typed next takes their places. */
		erased = new Row();
	private int count;

	private static boolean letter(int c) {
		return Character.isAlphabetic(c) || c == '\'' || c == '’' || c == '-';
	}

	/** Another field, or a text that is not told: what stands before the cursor is unknown. */
	void forget() {
		text.size = erased.size = 0;
	}

	/** One character erased: its word, or 0 when it is unknown. */
	int erase() {
		int word = text.word();
		if (text.size > 0) {
			erased.push(word, text.letter());
			text.size--;
		}
		return word;
	}

	/** A text written in the place of so many characters: the word of its first one. */
	int write(int gone, String s) {
		for (int i = 0; i < gone; i++) erase();
		int first = 0;
		for (int i = 0; i < s.length(); i += Character.charCount(s.codePointAt(i))) {
			int word = put(letter(s.codePointAt(i)));
			if (first == 0) first = word;
		}
		// A text put in the place of another one leaves nothing of it to type again.
		if (gone > 0) erased.size = 0;
		return first == 0 ? text.word() : first;
	}

	private int put(boolean letter) {
		boolean again = erased.size > 0 && erased.letter() == letter;
		int word = text.letter() ? text.word() : again ? erased.word() : letter || text.size == 0 ? ++count : text.word();
		// A word that ends elsewhere than before: what followed is another text.
		if (again || letter) erased.size = Math.max(0, erased.size - 1);
		else erased.size = 0;
		text.push(word, letter);
		return word;
	}
}

package keyboard;

import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.List;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/** What a longer text holds and is worth pasting alone: a link, an e-mail address, a code, a telephone number, a date, an amount. */
final class ClipParts {

	/** Whether they are offered beside a text just copied. */
	static final String ON = "clipParts";
	private static final int MOST = Shared.Clipboard.PARTS_MOST,
		LONGEST = Shared.Clipboard.PARTS_UP_TO;
	/** The group of a pattern that holds the part, when words around it are what tells it. */
	private static final String IT = "it";
	private static final ClipKind[] KINDS = new ClipKind[Shared.Clipboard.PARTS_KIND.length];
	private static final Pattern[] PATTERNS = new Pattern[KINDS.length];

	static {
		for (int i = 0; i < KINDS.length; i++) {
			KINDS[i] = ClipKind.valueOf(Shared.Clipboard.PARTS_KIND[i].toUpperCase(java.util.Locale.ROOT));
			PATTERNS[i] = Pattern.compile(Shared.Clipboard.PARTS_PATTERN[i]);
		}
	}

	static final class Part {

		final ClipKind kind;
		final String text;
		private final int from, to;

		Part(ClipKind kind, String text, int from, int to) {
			this.kind = kind;
			this.text = text;
			this.from = from;
			this.to = to;
		}
	}

	private ClipParts() {}

	/** What a text that is one part and nothing else is. */
	static ClipKind whole(String t) {
		for (int i = 0; i < KINDS.length; i++) if (PATTERNS[i].matcher(t).matches()) return KINDS[i];
		return ClipKind.TEXT;
	}

	/** The parts of a text, the code first as it is what one waits for, then in their order; none when the text is one itself. */
	static List<Part> of(String text) {
		List<Part> l = new ArrayList<Part>();
		if (text.length() > LONGEST) return l;
		String all = text.trim();
		for (int i = 0; i < KINDS.length; i++) {
			Matcher m = PATTERNS[i].matcher(all);
			boolean inside = PATTERNS[i].pattern().contains("(?<" + IT + ">");
			while (m.find() && l.size() < MOST) {
				Part p = inside
					? new Part(KINDS[i], m.group(IT), m.start(IT), m.end(IT))
					: new Part(KINDS[i], m.group(), m.start(), m.end());
				if (p.text.length() == all.length()) return new ArrayList<Part>();
				if (free(l, p)) l.add(p);
			}
		}
		Collections.sort(
			l,
			new Comparator<Part>() {
				public int compare(Part a, Part b) {
					boolean first = a.kind == ClipKind.CODE;
					return first == (b.kind == ClipKind.CODE) ? a.from - b.from : first ? -1 : 1;
				}
			}
		);
		return l;
	}

	/** Whether no part has this place yet, nor says the same. */
	private static boolean free(List<Part> l, Part p) {
		for (Part o : l) if ((p.from < o.to && o.from < p.to) || p.text.equals(o.text)) return false;
		return true;
	}
}

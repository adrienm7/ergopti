package ergopti.search;

import java.util.Map;

/** How well a typed word answers a written one, as words.js does. */
final class SearchWords {

	/** What a typed word and a written one have in common. */
	static final class Answer {

		final double value;
		final String kind;

		Answer(double value, String kind) {
			this.value = value;
			this.kind = kind;
		}
	}

	private SearchWords() {}

	private static double swapCost(char typed, char meant, Map<Character, String> near) {
		if (typed == meant) return 0;
		String around = near.get(typed);
		return around != null && around.indexOf(meant) >= 0 ? SearchData.NEIGHBOR_COST : 1;
	}

	/** Letters changed, missing, added, or two that changed places; more than « most » when they are too far. */
	static double distance(String typed, String meant, int most, Map<Character, String> near) {
		int width = meant.length();
		double[] before = new double[width + 1],
			last = new double[width + 1],
			line = new double[width + 1];
		for (int i = 0; i <= width; i++) last[i] = i;
		for (int row = 1; row <= typed.length(); row++) {
			line[0] = row;
			double least = row;
			for (int at = 1; at <= width; at++) {
				char a = typed.charAt(row - 1),
					b = meant.charAt(at - 1);
				double cost = Math.min(Math.min(last[at] + 1, line[at - 1] + 1), last[at - 1] + swapCost(a, b, near));
				if (row > 1 && at > 1 && a == meant.charAt(at - 2) && typed.charAt(row - 2) == b) cost = Math.min(
					cost,
					before[at - 2] + 1
				);
				line[at] = cost;
				least = Math.min(least, cost);
			}
			if (least > most) return most + 1;
			double[] free = before;
			before = last;
			last = line;
			line = free;
		}
		return last[width];
	}

	private static double startValue(String typed, String written, boolean isLast) {
		if (typed.length() < SearchData.START_FROM && !isLast) return 0;
		double share = (double) typed.length() / written.length();
		return (
			(isLast ? SearchData.START_LAST : SearchData.START) *
			(SearchData.START_LEAST + (1 - SearchData.START_LEAST) * share)
		);
	}

	/** Slips aside; null when they have nothing in common. */
	static Answer match(SearchIndex.Typed typed, SearchIndex.Word written) {
		if (typed.text.equals(written.text)) return new Answer(1, "word");
		if (typed.stem.equals(written.stem)) return new Answer(SearchData.STEM, "stem");
		int at = written.text.indexOf(typed.text);
		if (at == 0) {
			double value = startValue(typed.text, written.text, typed.isLast);
			if (value > 0) return new Answer(value, "start");
		}
		if (typed.sound.length() >= SearchData.SOUND_FROM && typed.sound.equals(written.sound)) return new Answer(
			SearchData.SOUND,
			"slip"
		);
		return at > 0 && typed.text.length() >= SearchData.INSIDE_FROM ? new Answer(SearchData.INSIDE, "start") : null;
	}

	/** The same but for a slip, or null. */
	static Answer matchSlip(SearchIndex.Typed typed, SearchIndex.Word written, Map<Character, String> near) {
		int length = typed.text.length(),
			most = length >= SearchData.TWO_SLIPS_FROM ? 2 : length >= SearchData.ONE_SLIP_FROM ? 1 : 0;
		if (most == 0 || Math.abs(length - written.text.length()) > most) return null;
		double cost = distance(typed.text, written.text, most, near);
		return cost > most ? null : new Answer(SearchData.SLIP - SearchData.SLIP_COST * cost, "slip");
	}
}

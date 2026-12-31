package ergopti.search;

import java.util.Collections;
import java.util.List;

/** One answer of a search. */
public final class SearchResult {

	/** What answered a typed word: how (word, start, stem, slip, synonym), and which text of the entry. */
	public static final class Reason {

		public final String word, kind, field;

		Reason(String word, String kind, String field) {
			this.word = word;
			this.kind = kind;
			this.field = field;
		}
	}

	public final String id;
	/** That of the entry that answers: the parts to highlight are places in its texts. */
	public final String language;
	/** From 0 to 1. */
	public final double score;
	/** False for a « maybe », to be shown as such. */
	public final boolean sure;
	public final List<Reason> reasons;
	/** The start and the end of each part to highlight. */
	public final List<int[]> inTitle, inDescription;

	SearchResult(
		String id,
		String language,
		double score,
		boolean sure,
		List<Reason> reasons,
		List<int[]> inTitle,
		List<int[]> inDescription
	) {
		this.id = id;
		this.language = language;
		this.score = score;
		this.sure = sure;
		this.reasons = Collections.unmodifiableList(reasons);
		this.inTitle = Collections.unmodifiableList(inTitle);
		this.inDescription = Collections.unmodifiableList(inDescription);
	}
}

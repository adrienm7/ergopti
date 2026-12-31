package ergopti.search;

import java.util.Collections;
import java.util.List;

/** One thing a search may find, as the caller gives it. */
public final class SearchEntry {

	final String id, language, title, description, section;
	final List<String> synonyms, keywords;

	public SearchEntry(String id, String language, String title) {
		this(id, language, title, "", "", Collections.<String>emptyList(), Collections.<String>emptyList());
	}

	/**
	 * @param language The one its texts are written in, « fr ».
	 * @param synonyms Other names and everyday complaints, each a short text.
	 * @param keywords What it holds, such as the names of its choices.
	 */
	public SearchEntry(
		String id,
		String language,
		String title,
		String description,
		String section,
		List<String> synonyms,
		List<String> keywords
	) {
		this.id = id;
		this.language = language;
		this.title = title;
		this.description = description;
		this.section = section;
		this.synonyms = synonyms;
		this.keywords = keywords;
	}
}

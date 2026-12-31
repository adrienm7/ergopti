package ergopti.search;

import java.io.BufferedReader;
import java.io.InputStreamReader;
import java.io.PrintStream;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * Reads lines of fields separated by a tab (« near letter around », « entry id language title description section
 * synonyms keywords », the lists by « | », « ask query »), and writes the answers of each query as one line of JSON:
 * the test of the package compares them with the other ports.
 */
public final class ReplaySearchCases {

	private static List<String> list(String field) {
		return field.isEmpty() ? Collections.<String>emptyList() : Arrays.asList(field.split("\\|"));
	}

	private static String places(List<int[]> places) {
		StringBuilder out = new StringBuilder("[");
		for (int[] place : places) out.append(out.length() > 1 ? "," : "").append(Arrays.toString(place));
		return out.append("]").toString();
	}

	private static String json(SearchResult hit) {
		StringBuilder reasons = new StringBuilder();
		for (SearchResult.Reason r : hit.reasons) reasons
			.append(reasons.length() > 0 ? "," : "")
			.append('"')
			.append(r.word + " " + r.kind + " " + r.field)
			.append('"');
		return (
			"{\"id\":\"" + hit.id + "\",\"language\":\"" + hit.language + "\",\"score\":" + Math.round(hit.score * 10000) +
			",\"sure\":" + hit.sure + ",\"reasons\":[" + reasons + "],\"title\":" + places(hit.inTitle) +
			",\"description\":" + places(hit.inDescription) + "}"
		);
	}

	public static void main(String[] args) throws Exception {
		BufferedReader in = new BufferedReader(new InputStreamReader(System.in, "UTF-8"));
		PrintStream out = new PrintStream(System.out, false, "UTF-8");
		Map<Character, String> near = new HashMap<Character, String>();
		List<SearchEntry> entries = new ArrayList<SearchEntry>();
		List<String> queries = new ArrayList<String>();
		for (String line; (line = in.readLine()) != null; ) {
			String[] f = line.split("\t", -1);
			if (f[0].equals("near")) near.put(f[1].charAt(0), f[2]);
			else if (f[0].equals("ask")) queries.add(f[1]);
			else entries.add(new SearchEntry(f[1], f[2], f[3], f[4], f[5], list(f[6]), list(f[7])));
		}
		long start = System.nanoTime();
		SearchIndex index = new SearchIndex(entries, near);
		long built = System.nanoTime();
		List<List<SearchResult>> answers = new ArrayList<List<SearchResult>>();
		for (String query : queries) answers.add(index.search(query));
		long done = System.nanoTime();
		for (List<SearchResult> answer : answers) {
			StringBuilder line = new StringBuilder("[");
			for (SearchResult hit : answer) line.append(line.length() > 1 ? "," : "").append(json(hit));
			out.println(line.append("]"));
		}
		out.println("{\"build\":" + (built - start) / 1e6 + ",\"search\":" + (done - built) / 1e6 / Math.max(1, queries.size()) + "}");
		out.flush();
	}
}

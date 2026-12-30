package keyboard;

import java.util.ArrayList;
import java.util.List;

/**
 * The hotstrings of the user as they are kept: one « abréviation = texte » per line, a line of the text written \n. The sign
 * with its spaces ends the abbreviation, which may hold one: « =&gt; ». Like Backup.swift; both replay own_vectors.json.
 */
final class Mine {

	private static final String SIGN = " = ",
		LINE = "\\n";

	private Mine() {}

	/** The abbreviation and the text of each line that has both. */
	static List<String[]> read(String lines) {
		List<String[]> all = new ArrayList<String[]>();
		for (String line : lines.split("\n")) {
			int end = line.indexOf(SIGN),
				from = end + SIGN.length();
			if (end < 0) {
				end = line.indexOf('=');
				from = end + 1;
			}
			if (end < 0) continue;
			String key = line.substring(0, end).trim(),
				text = line.substring(from).trim();
			if (!key.isEmpty() && !text.isEmpty()) all.add(new String[] { key, text.replace(LINE, "\n") });
		}
		return all;
	}

	static String write(List<String[]> all) {
		StringBuilder b = new StringBuilder();
		for (String[] one : all) b.append(one[0]).append(SIGN).append(one[1].replace("\n", LINE)).append('\n');
		return b.toString();
	}

	/** Whether an abbreviation would be cut when it is read again. */
	static boolean cut(String key) {
		return key.contains(SIGN);
	}
}

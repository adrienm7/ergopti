package keyboard;

import android.content.SharedPreferences;
import java.io.UnsupportedEncodingException;
import java.net.URLDecoder;
import java.util.Locale;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/** The links of a copy without what only tells who follows whom, nor the pages that merely lead to them. Nothing is asked to any site. */
final class ClipLinks {

	/** Whether a copy is given with its links cleaned, unless the user asks for it as it was. */
	static final String ON = "clipClean";
	private static final Pattern LINK = Pattern.compile(
		Shared.Clipboard.PARTS_PATTERN[java.util.Arrays.asList(Shared.Clipboard.PARTS_KIND).indexOf("link")]
	);
	private static final Pattern PARTS = Pattern.compile(
		"(?i)((?:https?://)?([^/?#]+))([^?#]*)(?:\\?([^#]*))?(?:#(.*))?"
	);
	private static final int LONGEST = Shared.Clipboard.PARTS_UP_TO,
		/** A page that leads to a page that leads to another one: further, it is a trap. */
		DEEPEST = 3;

	private ClipLinks() {}

	/** The text to paste for this copy, as the user chose. */
	static String given(SharedPreferences p, String text) {
		return p.getBoolean(ON, Shared.Defaults.CLIP_CLEAN) ? clean(text) : text;
	}

	/** The text with every link in it cleaned; the same one when there is nothing to remove. */
	static String clean(String text) {
		// Nearly every copy has no parameter at all, and stops here.
		if (text.length() > LONGEST || !(text.contains("://") || text.contains("www."))) return text;
		Matcher m = LINK.matcher(text);
		StringBuffer b = new StringBuffer();
		while (m.find()) m.appendReplacement(b, Matcher.quoteReplacement(link(m.group(), DEEPEST)));
		return m.appendTail(b).toString();
	}

	private static String link(String address, int deep) {
		Matcher m = PARTS.matcher(address);
		if (!m.matches()) return address;
		String start = m.group(1),
			site = m.group(2).toLowerCase(Locale.ROOT),
			path = m.group(3),
			asked = m.group(4),
			place = m.group(5);
		String behind = deep == 0 ? null : behind(site, path, asked);
		if (behind != null) return link(behind, deep - 1);
		for (int i = 0; i < Shared.Clipboard.TRACKERS_PATHS_SITE.length; i++) if (
			is(site, Shared.Clipboard.TRACKERS_PATHS_SITE[i])
		) path = path.replaceAll(Shared.Clipboard.TRACKERS_PATHS_PATTERN[i], "");
		String left = asked == null ? "" : kept(site, asked);
		// A place in the page is a name; some sites write their trackers there too.
		String end = place == null || place.indexOf('=') < 0 ? place : kept(site, place);
		return (
			start +
			path +
			(asked == null || (left.isEmpty() && !asked.isEmpty()) ? "" : "?" + left) +
			(end == null || (end.isEmpty() && !place.isEmpty()) ? "" : "#" + end)
		);
	}

	/** The parameters that do something. */
	private static String kept(String site, String asked) {
		StringBuilder b = new StringBuilder();
		for (String one : asked.split("&"))
			if (!follows(site, one.split("=", 2)[0].toLowerCase(Locale.ROOT))) b.append(b.length() == 0 ? "" : "&").append(
				one
			);
		return b.toString();
	}

	private static boolean follows(String site, String name) {
		if (among(name, Shared.Clipboard.TRACKERS_EVERYWHERE)) return true;
		for (int i = 0; i < Shared.Clipboard.TRACKERS_SITES_SITE.length; i++) if (
			is(site, Shared.Clipboard.TRACKERS_SITES_SITE[i]) && among(name, Shared.Clipboard.TRACKERS_SITES_NAMES[i])
		) return true;
		return false;
	}

	private static boolean among(String name, String[] all) {
		for (String s : all)
			if (s.endsWith("*") ? name.startsWith(s.substring(0, s.length() - 1)) : name.equals(s)) return true;
		return false;
	}

	/** Whether an address is of this site or of a part of it; « amazon.* » is that site in every country. */
	private static boolean is(String host, String site) {
		String h = "." + host,
			s = "." + site;
		if (!s.endsWith(".*")) return h.endsWith(s);
		int at = h.lastIndexOf(s.substring(0, s.length() - 1));
		return at >= 0 && h.substring(at + s.length() - 1).matches("[a-z]{2,3}(?:\\.[a-z]{2})?");
	}

	/** The address that a page which only leads there carries, or null. */
	private static String behind(String site, String path, String asked) {
		if (asked == null) return null;
		for (int i = 0; i < Shared.Clipboard.TRACKERS_REDIRECTS_SITE.length; i++) {
			if (
				!is(site, Shared.Clipboard.TRACKERS_REDIRECTS_SITE[i]) ||
				!path.equals(Shared.Clipboard.TRACKERS_REDIRECTS_PATH[i])
			) continue;
			for (String name : Shared.Clipboard.TRACKERS_REDIRECTS_NAMES[i])
				for (String one : asked.split("&")) {
					String[] w = one.split("=", 2);
					if (!w[0].equals(name) || w.length < 2) continue;
					String to = decoded(w[1]);
					if (to != null && to.matches("(?i)https?://\\S+")) return to;
				}
		}
		return null;
	}

	private static String decoded(String s) {
		try {
			return URLDecoder.decode(s, "UTF-8");
		} catch (IllegalArgumentException e) {
			return null; // A lone « % »: the address stays as it was.
		} catch (UnsupportedEncodingException e) {
			throw new IllegalStateException("UTF-8", e);
		}
	}
}

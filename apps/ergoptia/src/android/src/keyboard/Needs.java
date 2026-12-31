package keyboard;

import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.net.Uri;
import java.util.Arrays;
import java.util.List;
import java.util.Locale;

/**
 * The actions that need something the user gives them: the application to open, the link, the workflow, the signs that
 * go around the selection, the text. One is stored as its identity, « = », then what was given.
 */
final class Needs {

	static final String WRAP = "wrap",
		APP = "app",
		LINK = "link",
		WORKFLOW = "workflow",
		KEYBOARD = "keyboard";
	/** Their identities, in the order of their names; the text stays the last of all. */
	static final String[] IDS = { WRAP, APP, LINK, WORKFLOW, KEYBOARD };
	static final String[] NAMES = {
		Shared.Texts.ACTIONS_WRAP,
		Shared.Texts.ACTIONS_APP,
		Shared.Texts.ACTIONS_LINK,
		Shared.Texts.ACTIONS_WORKFLOW,
		Shared.Texts.ACTIONS_KEYBOARD,
	};
	/** What a link may open: a page, a message to write, a number to call. No file, nor the inside of an application. */
	private static final List<String> SCHEMES = Arrays.asList(Shared.Tuning.LINKS_SCHEMES);
	private static final String USUAL_SCHEME = "https://";

	private Needs() {}

	/** Whether this identity needs something. */
	static boolean asks(String id) {
		return id.equals(Bottom.TEXT) || Arrays.asList(IDS).contains(id);
	}

	static String of(String id, String given) {
		return id + "=" + given;
	}

	/** The identity of a stored action, whatever was given to it. */
	static String id(String action) {
		int i = action.indexOf('=');
		return i > 0 && asks(action.substring(0, i)) ? action.substring(0, i) : action;
	}

	/** What was given to a stored action, or null when nothing was or when it needs nothing. */
	static String given(String action) {
		String id = id(action);
		return id.length() < action.length() ? action.substring(id.length() + 1) : null;
	}

	/** Whether a stored value is one of these actions, with what it needs. */
	static boolean takes(String action) {
		String id = id(action),
			given = given(action);
		if (given == null) return false;
		if (id.equals(WRAP)) return pair(given) >= 0;
		if (id.equals(LINK)) return link(given) != null;
		return id.equals(Bottom.TEXT) || !given.isEmpty();
	}

	// ----- The signs around the selection -----

	/** The pair that begins with this sign in the catalog of the computers, or -1. */
	private static int pair(String left) {
		return Arrays.asList(Shared.WrapSymbols.PAIRS_LEFT).indexOf(left);
	}

	/** The pair a stored action goes around the selection with. */
	static Wrap wrap(String left) {
		return new Wrap(left, Shared.WrapSymbols.PAIRS_RIGHT[pair(left)]);
	}

	// ----- Links -----

	/** The address to open, with « https » when it has none, or null when a keyboard must not open it. */
	static Uri link(String written) {
		String s = written.trim();
		if (s.isEmpty() || s.matches("(?s).*\\s.*")) return null;
		Uri u = Uri.parse(s);
		String scheme = u.getScheme();
		// « exemple.fr:8080 » names a port, not a scheme.
		if (scheme == null || scheme.indexOf('.') >= 0) return Uri.parse(USUAL_SCHEME + s);
		return SCHEMES.contains(scheme.toLowerCase(Locale.ROOT)) ? u.normalizeScheme() : null;
	}

	// ----- Applications -----

	/** What opens an application, or null when it is gone. */
	static Intent opening(Context c, String app) {
		return c.getPackageManager().getLaunchIntentForPackage(app);
	}

	private static String app(Context c, String id) {
		PackageManager p = c.getPackageManager();
		try {
			return p.getApplicationLabel(p.getApplicationInfo(id, 0)).toString();
		} catch (PackageManager.NameNotFoundException e) {
			return id;
		}
	}

	// ----- Their names -----

	static String name(Context c, String action) {
		String id = id(action),
			given = given(action);
		if (id.equals(WRAP)) return "Encadrer : " + given + "…" + Shared.WrapSymbols.PAIRS_RIGHT[pair(given)];
		if (id.equals(APP)) return "Ouvrir " + app(c, given);
		if (id.equals(LINK)) return "Ouvrir " + given;
		if (id.equals(KEYBOARD)) return Shared.Texts.ACTIONS_GIVEN_KEYBOARD.replace("{keyboard}", InUse.titled(c, given));
		if (id.equals(WORKFLOW)) return Workflows.name(c, given);
		return "« " + given + " »";
	}
}

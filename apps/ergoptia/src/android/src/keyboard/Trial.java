package keyboard;

import android.content.Context;

/**
 * A layout tried in the page that changes it, before it is kept: the keyboard has it in the fields of this application
 * and nowhere else, and nothing of it is written.
 */
final class Trial {

	private static final String ID = "trial-";
	private static int tried;
	private static volatile Trial now;

	private final String id, layout, held;

	private Trial(String id, String layout, String held) {
		this.id = id;
		this.layout = layout;
		this.held = held;
	}

	/** @param layout In the shape of the library. */
	static void begin(String layout, String held) throws org.json.JSONException {
		Trial t = new Trial(ID + ++tried, layout, held);
		Layout.parse(t.id, layout);
		now = t;
	}

	static void end() {
		now = null;
	}

	/** The layout to use in a field of this application, or null. */
	static String of(Context c, String app) {
		Trial t = now;
		return t != null && app.equals(c.getPackageName()) ? t.id : null;
	}

	/** The layout tried under this id, or null. */
	static Layout layout(String id) throws org.json.JSONException {
		Trial t = now;
		return t != null && t.id.equals(id) ? Layout.parse(id, t.layout) : null;
	}

	/** The signs of its long presses, or null when it is another layout. */
	static String held(String id) {
		Trial t = now;
		return t != null && t.id.equals(id) ? t.held : null;
	}
}

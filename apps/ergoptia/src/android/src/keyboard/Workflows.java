package keyboard;

import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Context;
import android.os.Handler;
import android.util.Log;
import android.view.KeyEvent;
import ergopti.workflows.Combo;
import ergopti.workflows.Fields;
import ergopti.workflows.Model;
import ergopti.workflows.Run;
import ergopti.workflows.Runner;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashSet;
import java.util.Iterator;
import java.util.List;
import java.util.Set;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * The workflows of the user: the file every system reads, kept in one setting, and what the phone does for each step.
 * None runs in a password field; entering one stops it, and so does hiding the keyboard.
 */
final class Workflows implements Runner.Host {

	/** The setting that holds them, as the file of the computers. */
	static final String KEY = "workflows";
	/** The action of a step that runs another one, as every system writes it. */
	private static final String RUN = "run_workflow";
	private static final String LOCAL = "local",
		TYPES = "type_text",
		OPENS = "open",
		URL = "url";
	private static volatile JSONObject rules;

	private final Clavier k;
	private final Handler hand = new Handler();
	private final Runner runner;
	/** The one that runs, for the button that stops it; or null. */
	private String now;

	Workflows(Clavier k) throws JSONException {
		this.k = k;
		runner = new Runner(this, rules(k).getJSONObject("catalogue"), rules(k).getJSONObject("timings"));
	}

	/** The rules of the shared data, read once. */
	static JSONObject rules(Context c) {
		JSONObject r = rules;
		if (r == null) try {
			rules = r = new JSONObject(Store.asset(c, "workflows.json"));
		} catch (IOException | JSONException e) {
			// The build wrote it: a phone that cannot read it cannot read the app.
			throw new IllegalStateException(e);
		}
		return r;
	}

	/** The fields of a step that hold steps. */
	static List<String> branches(Context c) throws JSONException {
		return Model.branches(rules(c).getJSONObject("catalogue"));
	}

	// ----- The file -----

	static boolean is(String action) {
		return Needs.id(action).equals(Needs.WORKFLOW) && Needs.given(action) != null;
	}

	/** Every workflow, checked: what the rules refuse is no list. */
	static JSONArray all(Context c) throws Model.Refusal, JSONException {
		String text = Store.prefs(c).getString(KEY, "");
		if (text.isEmpty()) return new JSONArray();
		JSONObject file = new JSONObject(text);
		JSONArray all = file.optJSONArray(Fields.WORKFLOWS);
		// The first version of the phone did not say that they were made on it.
		for (int i = 0; all != null && i < all.length(); i++) {
			JSONObject w = all.optJSONObject(i);
			if (w != null && !w.has(Fields.ORIGIN)) w.put(Fields.ORIGIN, LOCAL);
		}
		check(c, file);
		return file.getJSONArray(Fields.WORKFLOWS);
	}

	/**
	 * Whether a stored text is a list of workflows. A wrong one inside it is not lost for that: its page says what is wrong,
	 * and nothing runs until it is right.
	 */
	static boolean reads(String stored) {
		try {
			return (
				stored.isEmpty() ||
				new JSONObject(stored).getJSONArray(Fields.WORKFLOWS).length() <= Shared.Workflows.WORKFLOWS_MAX
			);
		} catch (JSONException e) {
			return false;
		}
	}

	/** How many there are, in words. */
	static String told(Context c) {
		int n = usable(c).length();
		return n == 0
			? ""
			: n == 1
				? Shared.Workflows.ONE_MADE
				: Shared.Workflows.MANY_MADE.replace("{n}", String.valueOf(n));
	}

	/** Why a workflow cannot have this name, or null. */
	static String wrongName(String name) {
		String n = name.trim();
		if (n.isEmpty()) return Shared.Texts.WORKFLOWS_NEEDS_NAME;
		return n.getBytes(StandardCharsets.UTF_8).length > Shared.Workflows.NAME_BYTES
			? Shared.Texts.WORKFLOWS_LONG_NAME
			: null;
	}

	/** Makes one without any step. */
	static JSONObject added(JSONArray all, String name) throws JSONException {
		int n = 1;
		while (find(all, "wf_" + n) != null) n++;
		JSONObject w = new JSONObject()
			.put(Fields.ID, "wf_" + n)
			.put(Fields.NAME, name.trim())
			.put(Fields.ORIGIN, LOCAL)
			.put(Fields.STEPS, new JSONArray());
		all.put(w);
		return w;
	}

	/** Keeps them; why the rules refuse them, or null. */
	static String kept(Context c, JSONArray all) {
		try {
			save(c, all);
			return null;
		} catch (Model.Refusal e) {
			return named(Shared.Workflows.REFUSALS_ID, Shared.Workflows.REFUSALS_NAME, e.reason);
		} catch (JSONException e) {
			throw new IllegalStateException(e);
		}
	}

	/** The same, or none when the file is at fault, which the page of the workflows says. */
	static JSONArray usable(Context c) {
		try {
			return all(c);
		} catch (Model.Refusal | JSONException e) {
			Log.w("Clavier", "workflows", e);
			return new JSONArray();
		}
	}

	private static void check(Context c, JSONObject file) throws Model.Refusal, JSONException {
		new Model(rules(c).getJSONObject("catalogue"), rules(c).getJSONObject("timings")).check(file);
	}

	/** Keeps them, unless the rules refuse them. */
	static void save(Context c, JSONArray all) throws Model.Refusal, JSONException {
		int version = rules(c).getJSONObject("catalogue").getInt(Fields.VERSION);
		JSONObject file = new JSONObject().put(Fields.VERSION, version).put(Fields.WORKFLOWS, all);
		check(c, file);
		Store.prefs(c).edit().putString(KEY, file.toString()).apply();
	}

	static JSONObject find(JSONArray all, String id) {
		for (int i = 0; i < all.length(); i++) if (
			all.optJSONObject(i).optString(Fields.ID).equals(id)
		) return all.optJSONObject(i);
		return null;
	}

	/** What the action that runs this one is called. */
	static String name(Context c, String id) {
		JSONObject w = find(usable(c), id);
		return w == null
			? Shared.Texts.WORKFLOWS_GONE
			: Shared.Workflows.ACTION.replace("{name}", w.optString(Fields.NAME));
	}

	/** What a step may run here: the actions of the keyboard, and another workflow. */
	static Set<String> actions() {
		Set<String> all = new HashSet<String>(Arrays.asList(Gestes.IDS));
		all.removeAll(Arrays.asList(Gestes.NONE, Bottom.TEXT, Needs.WORKFLOW));
		all.add(RUN);
		return all;
	}

	/** The action a step runs, as the keyboard stores it. */
	static String action(JSONObject step) throws JSONException {
		String id = step.getString(Fields.ACTION);
		return step.has(Fields.PARAMETER)
			? Needs.of(id.equals(RUN) ? Needs.WORKFLOW : id, step.getString(Fields.PARAMETER))
			: id;
	}

	/** Makes of a step what does this action: every system has a kind of its own for a text, an application and a link. */
	static void becomes(JSONObject step, String action) throws JSONException {
		List<String> old = new ArrayList<String>();
		for (Iterator<String> i = step.keys(); i.hasNext(); ) old.add(i.next());
		for (String key : old) step.remove(key);
		String id = Needs.id(action),
			given = Needs.given(action);
		if (id.equals(Bottom.TEXT)) step.put(Fields.KIND, TYPES).put(Fields.TEXT, given);
		else if (id.equals(Needs.APP) || id.equals(Needs.LINK)) step
			.put(Fields.KIND, OPENS)
			.put(Fields.TARGET, id.equals(Needs.APP) ? Needs.APP : URL)
			.put(Fields.VALUE, given);
		else {
			step.put(Fields.KIND, "run_action").put(Fields.ACTION, id.equals(Needs.WORKFLOW) ? RUN : id);
			if (given != null) step.put(Fields.PARAMETER, given);
		}
	}

	/** What a step opens, as an action. */
	static String opened(JSONObject step) throws JSONException {
		return Needs.of(
			step.getString(Fields.TARGET).equals(Needs.APP) ? Needs.APP : Needs.LINK,
			step.getString(Fields.VALUE)
		);
	}

	static String named(String[] ids, String[] names, String id) {
		int i = Arrays.asList(ids).indexOf(id);
		return i < 0 ? id : names[i];
	}

	/** The place of a step as a person reads it: « 3 › Alors 2 ». */
	static String place(String path) {
		return path
			.replace("." + Fields.THEN + ".", " › " + Shared.Workflows.YES + " ")
			.replace("." + Fields.ELSE + ".", " › " + Shared.Workflows.NO + " ")
			.replace(".", " › ");
	}

	// ----- A run -----

	void start(String id, boolean secret) {
		if (secret) {
			k.said(Shared.Workflows.SECRET);
			return;
		}
		if (runner.running()) {
			k.said(Shared.Workflows.BUSY);
			return;
		}
		try {
			JSONObject w = find(id);
			if (w == null) {
				k.said(Shared.Texts.WORKFLOWS_GONE);
				return;
			}
			String[] m = Runner.missing(w.getJSONArray(Fields.STEPS), "", rules(k), actions());
			if (m == null) runner.start(w);
			else k.said(
				failed(w.getString(Fields.NAME), m[0], named(Shared.Workflows.WHY_ID, Shared.Workflows.WHY_NAME, m[1]))
			);
		} catch (JSONException e) {
			throw new IllegalStateException(e);
		}
	}

	private static String failed(String name, String path, String reason) {
		return Shared.Workflows.FAILED.replace("{name}", name).replace("{step}", place(path)).replace("{reason}", reason);
	}

	/** Stops the one that runs; whether there was one. */
	boolean stop() {
		boolean was = runner.running();
		runner.abort();
		return was;
	}

	/** The button that stops it, before anything else in the bar. */
	void offers(List<Tip> bar) {
		if (now == null) return;
		Tip t = new Tip("", Shared.Workflows.RUNNING.replace("{name}", now), null) {
			public void run() {
				stop();
			}
		};
		t.change = true;
		bar.add(t);
	}

	@Override
	public JSONObject find(String id) {
		return find(usable(k), id);
	}

	@Override
	public String copied() {
		ClipData d = board().getPrimaryClip();
		if (d == null || d.getItemCount() == 0) return "";
		CharSequence s = d.getItemAt(0).coerceToText(k);
		return s == null ? "" : s.toString();
	}

	private ClipboardManager board() {
		return (ClipboardManager) k.getSystemService(Context.CLIPBOARD_SERVICE);
	}

	@Override
	public boolean front(String app) {
		return app.equals(k.app());
	}

	@Override
	public void later(Runnable r, long ms) {
		hand.postDelayed(r, ms);
	}

	@Override
	public void forget(Runnable r) {
		hand.removeCallbacks(r);
	}

	@Override
	public void running(String name) {
		now = name;
		k.follows(name == null ? "" : Shared.Workflows.RUNNING.replace("{name}", name));
	}

	@Override
	public void ended(String name, JSONObject outcome) {
		String op = outcome.optString(Run.OP);
		if (op.equals(Run.ABORTED)) k.said(Shared.Workflows.ABORTED.replace("{name}", name));
		else if (op.equals(Run.FAILED)) k.said(
			failed(
				name,
				outcome.optString(Run.PATH),
				named(Shared.Workflows.RUN_WHY_ID, Shared.Workflows.RUN_WHY_NAME, outcome.optString(Run.REASON))
			)
		);
	}

	@Override
	public boolean does(JSONObject step) throws JSONException {
		// The one that starts was looked at whole, but not those its steps run.
		if (!Runner.reason(step, rules(k), actions()).isEmpty()) return false;
		String kind = step.getString(Fields.KIND);
		if (kind.equals("notify")) {
			k.said(step.getString(Fields.TEXT));
			return true;
		}
		if (kind.equals("clipboard_set")) {
			board().setPrimaryClip(ClipData.newPlainText("", step.getString(Fields.TEXT)));
			return true;
		}
		if (kind.equals(OPENS)) return Needs.takes(opened(step)) && Actions.open(k, opened(step));
		// The rest is for the field, which may have closed.
		if (k.getCurrentInputConnection() == null) return false;
		if (kind.equals("send_keys")) return struck(Combo.of(step.getString(Fields.COMBO), words()));
		String action = kind.equals(TYPES) ? Needs.of(Bottom.TEXT, step.getString(Fields.TEXT)) : action(step);
		if (!Gestes.takes(action)) return false;
		k.act(action);
		return true;
	}

	private JSONObject words() throws JSONException {
		return rules(k).getJSONObject("catalogue").getJSONObject("vocabulary");
	}

	private boolean struck(Combo c) {
		int code = code(c.key),
			meta = 0;
		if (code == KeyEvent.KEYCODE_UNKNOWN) return false;
		for (String m : c.modifiers)
			meta |= m.equals("alt")
				? KeyEvent.META_ALT_ON | KeyEvent.META_ALT_LEFT_ON
				: m.equals("shift")
					? KeyEvent.META_SHIFT_ON | KeyEvent.META_SHIFT_LEFT_ON
					: m.equals("super")
						? KeyEvent.META_META_ON | KeyEvent.META_META_LEFT_ON
						: KeyEvent.META_CTRL_ON | KeyEvent.META_CTRL_LEFT_ON;
		k.go(code, meta);
		return true;
	}

	/** The key of Android a combination names; unknown for a sign that has no key of its own on every keyboard. */
	static int code(String key) {
		if (key.length() == 1) {
			char c = key.charAt(0);
			if (c >= 'a' && c <= 'z') return KeyEvent.KEYCODE_A + c - 'a';
			if (c >= '0' && c <= '9') return KeyEvent.KEYCODE_0 + c - '0';
			return c == '.' ? KeyEvent.KEYCODE_PERIOD : c == ',' ? KeyEvent.KEYCODE_COMMA : KeyEvent.KEYCODE_UNKNOWN;
		}
		switch (key) {
			case "enter":
				return KeyEvent.KEYCODE_ENTER;
			case "tab":
				return KeyEvent.KEYCODE_TAB;
			case "escape":
				return KeyEvent.KEYCODE_ESCAPE;
			case "backspace":
				return KeyEvent.KEYCODE_DEL;
			case "delete":
				return KeyEvent.KEYCODE_FORWARD_DEL;
			case "insert":
				return KeyEvent.KEYCODE_INSERT;
			case "space":
				return KeyEvent.KEYCODE_SPACE;
			case "up":
				return KeyEvent.KEYCODE_DPAD_UP;
			case "down":
				return KeyEvent.KEYCODE_DPAD_DOWN;
			case "left":
				return KeyEvent.KEYCODE_DPAD_LEFT;
			case "right":
				return KeyEvent.KEYCODE_DPAD_RIGHT;
			case "home":
				return KeyEvent.KEYCODE_MOVE_HOME;
			case "end":
				return KeyEvent.KEYCODE_MOVE_END;
			case "page_up":
				return KeyEvent.KEYCODE_PAGE_UP;
			case "page_down":
				return KeyEvent.KEYCODE_PAGE_DOWN;
			default:
				// f1 to f20, of which Android knows twelve.
				int n = Integer.parseInt(key.substring(1)) - 1,
					last = KeyEvent.KEYCODE_F12 - KeyEvent.KEYCODE_F1;
				return n <= last ? KeyEvent.KEYCODE_F1 + n : KeyEvent.KEYCODE_UNKNOWN;
		}
	}
}

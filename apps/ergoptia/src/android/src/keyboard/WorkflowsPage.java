package keyboard;

import android.app.AlertDialog;
import android.content.DialogInterface;
import ergopti.workflows.Fields;
import ergopti.workflows.Model;
import ergopti.workflows.Runner;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * The workflows, in the settings: their list, then the steps of one, a line each. A step is made or changed by short lists
 * and one text at a time, and moved by name, so that nothing needs to be dragged or seen.
 */
final class WorkflowsPage {

	private static final String PLUS = "+";
	private final Reglages page;
	private final Ui ui;
	private JSONArray all;

	WorkflowsPage(Reglages page, Ui ui) {
		this.page = page;
		this.ui = ui;
	}

	/** What an answer does; org.json asks for the exception, which no key written here can raise. */
	private abstract static class Then {

		/** What is wrong with the answer, or null once it was taken. */
		abstract String got(String s) throws JSONException;

		final String take(String s) {
			try {
				return got(s);
			} catch (JSONException e) {
				throw new IllegalStateException(e);
			}
		}
	}

	// ----- The list -----

	void draw() {
		try {
			all = Workflows.all(page);
			JSONObject open = page.suite == null ? null : Workflows.find(all, page.suite);
			if (open == null) list();
			else one(open);
		} catch (Model.Refusal e) {
			broken(why(e));
		} catch (JSONException e) {
			broken(Workflows.named(Shared.Workflows.REFUSALS_ID, Shared.Workflows.REFUSALS_NAME, "not_object"));
		}
	}

	/** A file no version can read, as an import may leave: said, and the way to start again. */
	private void broken(String why) {
		ui.note(why);
		ui.button(
			Shared.Workflows.DELETE,
			false,
			new Act() {
				void run() {
					ui.prefs.edit().remove(Workflows.KEY).apply();
					page.show(Reglages.WORKFLOWS);
				}
			}
		);
	}

	private static String why(Model.Refusal r) {
		return Workflows.named(Shared.Workflows.REFUSALS_ID, Shared.Workflows.REFUSALS_NAME, r.reason) + "\n" + r.path;
	}

	private void list() {
		ui.note(Shared.Workflows.ABOUT);
		if (all.length() > 0) ui.note(Shared.Workflows.USE);
		for (int i = 0; i < all.length(); i++) {
			final JSONObject w = all.optJSONObject(i);
			ui.link(
				w.optString(Fields.NAME),
				count(w.optJSONArray(Fields.STEPS).length()),
				"",
				new Act() {
					void run() {
						page.workflow(w.optString(Fields.ID));
					}
				}
			);
		}
		ui.button(
			Shared.Workflows.ADD,
			true,
			new Act() {
				void run() {
					ActionPick.make(ui, all, null);
				}
			}
		);
	}

	private static String count(int n) {
		return n == 1 ? Shared.Workflows.ONE : Shared.Workflows.MANY.replace("{n}", String.valueOf(n));
	}

	/** Keeps what changed; why the rules refuse it, or null. */
	private String save() {
		String wrong = Workflows.kept(page, all);
		if (wrong == null) page.show(Reglages.WORKFLOWS);
		return wrong;
	}

	/** Says why nothing changed: the page is then drawn as it was. */
	private void told(String wrong) {
		if (wrong == null) return;
		ui.say(wrong);
		page.show(Reglages.WORKFLOWS);
	}

	// ----- One workflow -----

	private void one(final JSONObject w) throws JSONException {
		ui.link(
			Shared.Texts.WORKFLOWS_NAME,
			"",
			w.getString(Fields.NAME),
			new Act() {
				void run() {
					write(
						Shared.Texts.WORKFLOWS_NAME,
						w.optString(Fields.NAME),
						false,
						new Then() {
							String got(String s) throws JSONException {
								String wrong = Workflows.wrongName(s);
								if (wrong != null) return wrong;
								w.put(Fields.NAME, s.trim());
								return save();
							}
						}
					);
				}
			}
		);
		JSONArray steps = w.getJSONArray(Fields.STEPS);
		if (steps.length() == 0) ui.note(Shared.Workflows.NONE);
		lines(steps, "");
		adds(Shared.Texts.WORKFLOWS_ADD_STEP, steps, true);
		ui.note(Shared.Texts.WORKFLOWS_WAITS);
		ui.button(
			Shared.Texts.WORKFLOWS_DELETE,
			false,
			new Act() {
				void run() {
					remove(all, w);
					page.suite = null;
					told(save());
				}
			}
		);
	}

	private void adds(String name, final JSONArray steps, boolean strong) {
		ui.button(
			name,
			strong,
			new Act() {
				void run() {
					kind(steps);
				}
			}
		);
	}

	private static void remove(JSONArray from, JSONObject what) {
		for (int i = 0; i < from.length(); i++) if (from.opt(i) == what) {
			from.remove(i);
			return;
		}
	}

	private void lines(final JSONArray steps, String prefix) throws JSONException {
		for (int i = 0; i < steps.length(); i++) {
			final JSONObject s = steps.getJSONObject(i);
			final int at = i;
			String path = prefix + (i + 1);
			ui.link(
				Workflows.place(path) + " · " + name(s.getString(Fields.KIND)),
				told(s),
				"",
				new Act() {
					void run() {
						change(steps, at, s);
					}
				}
			);
			for (String b : Workflows.branches(page))
				if (s.has(b)) lines(s.getJSONArray(b), path + "." + (b.equals(Fields.STEPS) ? "" : b + "."));
		}
	}

	private static String name(String kind) {
		return Workflows.named(Shared.Workflows.ALL_ID, Shared.Workflows.ALL_NAME, kind);
	}

	/** What a step does, in a line; why it cannot run on a phone when it cannot. */
	private String told(JSONObject s) throws JSONException {
		String reason = Runner.reason(s, Workflows.rules(page), Workflows.actions());
		if (!reason.isEmpty()) return Workflows.named(Shared.Workflows.WHY_ID, Shared.Workflows.WHY_NAME, reason);
		String kind = s.getString(Fields.KIND);
		if (kind.equals("wait")) return Shared.Workflows.MILLIS.replace("{n}", s.getString(Fields.DURATION));
		if (kind.equals("repeat")) return Shared.Workflows.TIMES.replace("{n}", s.getString(Fields.COUNT));
		if (kind.equals("send_keys")) return combo(s.getString(Fields.COMBO));
		if (kind.equals("clipboard_get")) return s.getString(Fields.INTO);
		if (kind.equals("set_variable")) return s.getString(Fields.NAME) + " : " + s.getString(Fields.VALUE);
		if (kind.equals("open")) return Needs.name(page, Workflows.opened(s));
		if (kind.equals("run_action")) {
			String action = Workflows.action(s);
			return Gestes.takes(action) ? Gestes.name(page, action) : action;
		}
		if (!kind.equals("if")) return s.getString(Fields.TEXT);
		JSONObject c = s.getJSONObject(Fields.CONDITION);
		String type = Workflows.named(
			Shared.Workflows.CONDITIONS_ID,
			Shared.Workflows.CONDITIONS_NAME,
			c.getString(Fields.TYPE)
		);
		if (c.has(Fields.APP)) return type + " : " + ClipApps.label(page, c.getString(Fields.APP));
		return (
			(c.has(Fields.VARIABLE)
				? c.getString(Fields.VARIABLE)
				: Workflows.named(Shared.Workflows.SOURCES_ID, Shared.Workflows.SOURCES_NAME, c.getString(Fields.SOURCE))) +
			" · " +
			Workflows.named(Shared.Workflows.OPS_ID, Shared.Workflows.OPS_NAME, c.getString(Fields.OP)) +
			" " +
			c.optString(Fields.VALUE)
		);
	}

	/** A combination by the names of the lists; one a computer wrote with other keys stays as it is. */
	private static String combo(String c) {
		// The key may be « + » itself.
		int last = c.lastIndexOf(PLUS, c.length() - 2);
		String under = Workflows.named(Shared.Workflows.UNDER_ID, Shared.Workflows.UNDER_NAME, c.substring(0, last));
		return under + " + " + Workflows.named(Shared.Workflows.KEYS_ID, Shared.Workflows.KEYS_NAME, c.substring(last + 1));
	}

	// ----- One step -----

	private void change(final JSONArray steps, final int at, final JSONObject s) {
		List<String> ids = new ArrayList<String>(),
			names = new ArrayList<String>();
		final String kind = s.optString(Fields.KIND);
		if (Arrays.asList(Shared.Workflows.KINDS_ID).contains(kind)) offer(ids, names, "edit", Shared.Workflows.EDIT);
		if (s.has(Fields.THEN) || s.has(Fields.STEPS)) offer(ids, names, "inside", Shared.Workflows.INSIDE);
		if (s.has(Fields.THEN)) offer(ids, names, Fields.ELSE, Shared.Workflows.OTHERWISE);
		if (at > 0) offer(ids, names, "up", Shared.Workflows.UP);
		if (at < steps.length() - 1) offer(ids, names, "down", Shared.Workflows.DOWN);
		offer(ids, names, "remove", Shared.Workflows.REMOVE_STEP);
		pick(
			name(kind),
			ids,
			names,
			new Then() {
				String got(String what) throws JSONException {
					if (what.equals("edit")) fill(kind, s, null);
					else if (what.equals("inside")) kind(s.getJSONArray(s.has(Fields.THEN) ? Fields.THEN : Fields.STEPS));
					else if (what.equals(Fields.ELSE)) {
						if (!s.has(Fields.ELSE)) s.put(Fields.ELSE, new JSONArray());
						kind(s.getJSONArray(Fields.ELSE));
					} else {
						if (what.equals("remove")) remove(steps, s);
						else {
							int to = what.equals("up") ? at - 1 : at + 1;
							Object other = steps.get(to);
							steps.put(to, s);
							steps.put(at, other);
						}
						return save();
					}
					return null;
				}
			}
		);
	}

	private static void offer(List<String> ids, List<String> names, String id, String name) {
		ids.add(id);
		names.add(name);
	}

	private void pick(String title, final List<String> ids, List<String> names, final Then then) {
		ActionPick.list(
			ui,
			title,
			names.toArray(new String[0]),
			new ActionPick.Item() {
				void chosen(int i) {
					told(then.take(ids.get(i)));
				}
			}
		);
	}

	private void pick(String title, String[] ids, String[] names, Then then) {
		pick(title, Arrays.asList(ids), Arrays.asList(names), then);
	}

	/** The window that asks for a text. */
	private AlertDialog window;

	/** Asks for a text; a wrong one is said and nothing changes. */
	private void write(String title, String was, boolean lines, final Then then) {
		write(title, title, was, lines, false, then);
	}

	private void write(String title, String hint, String was, boolean lines, boolean number, final Then then) {
		window = ActionPick.write(
			ui,
			title,
			hint,
			was,
			lines,
			number,
			new ActionPick.Written() {
				String wrong(String text) {
					String wrong = then.take(text);
					// What was tried stays in the steps held here: once the window closes, the page reads them again.
					if (wrong != null) window.setOnDismissListener(
						new DialogInterface.OnDismissListener() {
							public void onDismiss(DialogInterface d) {
								page.show(Reglages.WORKFLOWS);
							}
						}
					);
					return wrong;
				}
			}
		);
	}

	private void kind(final JSONArray into) {
		pick(
			Shared.Texts.WORKFLOWS_ADD_STEP,
			Shared.Workflows.KINDS_ID,
			Shared.Workflows.KINDS_NAME,
			new Then() {
				String got(String kind) throws JSONException {
					fill(kind, new JSONObject().put(Fields.KIND, kind), into);
					return null;
				}
			}
		);
	}

	/**
	 * Asks what a step needs, one question at a time, then keeps it.
	 *
	 * @param into Where a new step goes, last; null when the step is already there.
	 */
	private void fill(final String kind, final JSONObject s, final JSONArray into) throws JSONException {
		if (kind.equals("if")) {
			condition(s, into);
			return;
		}
		if (kind.equals("run_action")) {
			action(s, into);
			return;
		}
		if (kind.equals("send_keys")) {
			keys(s, into);
			return;
		}
		if (kind.equals("wait")) number(
			Shared.Workflows.DURATION,
			Shared.Workflows.WAITS,
			Shared.Workflows.MILLIS,
			"duration_ms",
			s,
			into
		);
		else if (kind.equals("repeat")) {
			if (!s.has(Fields.STEPS)) s.put(Fields.STEPS, new JSONArray());
			number(Shared.Workflows.COUNT, Shared.Workflows.REPEATS, Shared.Workflows.TIMES, Fields.COUNT, s, into);
		} else if (kind.equals("open")) pick(
			name(kind),
			new String[] { Needs.APP, Needs.LINK },
			new String[] { Shared.Texts.ACTIONS_APP, Shared.Texts.ACTIONS_LINK },
			new Then() {
				String got(String what) throws JSONException {
					String now = s.has(Fields.TARGET) ? Workflows.opened(s) : "";
					ActionPick.need(ui, what, Needs.id(now).equals(what) ? Needs.given(now) : "", becomes(s, into));
					return null;
				}
			}
		);
		else if (kind.equals("clipboard_get")) text(Shared.Workflows.INTO, Fields.INTO, false, s, into);
		else if (kind.equals("set_variable")) write(
			Shared.Workflows.VARIABLE_NAME,
			s.optString(Fields.NAME),
			false,
			new Then() {
				String got(String name) throws JSONException {
					s.put(Fields.NAME, name.trim());
					text(Shared.Workflows.VALUE, Fields.VALUE, true, s, into);
					return null;
				}
			}
		);
		else text(name(kind), Fields.TEXT, true, s, into);
	}

	/** Keeps a step; why the rules refuse it, or null. */
	private String keep(JSONObject s, JSONArray into) {
		// A second try after a wrong answer: it is there already.
		if (into != null && (into.length() == 0 || into.opt(into.length() - 1) != s)) into.put(s);
		return save();
	}

	/** Makes of a step what does the action chosen. */
	private ActionPick.Chosen becomes(final JSONObject s, final JSONArray into) {
		return new ActionPick.Chosen() {
			void chosen(String action) {
				try {
					Workflows.becomes(s, action);
				} catch (JSONException e) {
					throw new IllegalStateException(e);
				}
				told(keep(s, into));
			}
		};
	}

	private void text(String title, final String field, final boolean lines, final JSONObject s, final JSONArray into) {
		write(
			title,
			s.optString(field),
			lines,
			new Then() {
				String got(String t) throws JSONException {
					s.put(field, lines ? t : t.trim());
					return keep(s, into);
				}
			}
		);
	}

	private void number(
		String title,
		int[] values,
		String name,
		final String field,
		final JSONObject s,
		final JSONArray into
	) {
		List<String> ids = new ArrayList<String>(),
			names = new ArrayList<String>();
		for (int v : values) offer(ids, names, String.valueOf(v), name.replace("{n}", String.valueOf(v)));
		if (field.equals(Fields.DURATION)) offer(ids, names, "", Shared.Workflows.OTHER);
		pick(
			title,
			ids,
			names,
			new Then() {
				String got(String v) throws JSONException {
					if (v.isEmpty()) {
						lasts(s, into);
						return null;
					}
					s.put(field, Integer.parseInt(v));
					return keep(s, into);
				}
			}
		);
	}

	/** Asks for a time that is not in the list. */
	private void lasts(final JSONObject s, final JSONArray into) {
		write(
			name("wait"),
			Shared.Texts.WORKFLOWS_DURATION,
			s.optString(Fields.DURATION),
			false,
			true,
			new Then() {
				String got(String t) throws JSONException {
					if (
						!t.matches("[0-9]{1,9}") || Integer.parseInt(t) > Shared.Workflows.WAIT_MAX_MS
					) return Shared.Workflows.RANGE.replace("{most}", String.valueOf(Shared.Workflows.WAIT_MAX_MS));
					s.put(Fields.DURATION, Integer.parseInt(t));
					return keep(s, into);
				}
			}
		);
	}

	/** The actions of the keyboard, with what some of them need. */
	private void action(final JSONObject s, final JSONArray into) throws JSONException {
		List<String> ids = new ArrayList<String>(),
			names = new ArrayList<String>();
		for (int i = 0; i < Gestes.IDS.length; i++) if (!Gestes.IDS[i].equals(Gestes.NONE)) offer(
			ids,
			names,
			Gestes.IDS[i],
			Gestes.NAMES[i]
		);
		ActionPick.open(
			ui,
			name("run_action"),
			ids.toArray(new String[0]),
			names.toArray(new String[0]),
			s.has(Fields.ACTION) ? Workflows.action(s) : "",
			becomes(s, into)
		);
	}

	private void keys(final JSONObject s, final JSONArray into) {
		pick(
			name("send_keys"),
			Shared.Workflows.UNDER_ID,
			Shared.Workflows.UNDER_NAME,
			new Then() {
				String got(final String under) {
					pick(
						Workflows.named(Shared.Workflows.UNDER_ID, Shared.Workflows.UNDER_NAME, under),
						Shared.Workflows.KEYS_ID,
						Shared.Workflows.KEYS_NAME,
						new Then() {
							String got(String key) throws JSONException {
								s.put(Fields.COMBO, under + PLUS + key);
								return keep(s, into);
							}
						}
					);
					return null;
				}
			}
		);
	}

	// ----- A condition -----

	private void condition(final JSONObject s, final JSONArray into) {
		pick(
			name("if"),
			Shared.Workflows.CONDITIONS_ID,
			Shared.Workflows.CONDITIONS_NAME,
			new Then() {
				String got(String type) throws JSONException {
					JSONObject c = new JSONObject().put(Fields.TYPE, type);
					if (type.equals("app_front")) app(c, s, into);
					else source(c, s, into);
					return null;
				}
			}
		);
	}

	private String keep(JSONObject condition, JSONObject s, JSONArray into) throws JSONException {
		s.put(Fields.CONDITION, condition);
		if (!s.has(Fields.THEN)) s.put(Fields.THEN, new JSONArray());
		return keep(s, into);
	}

	private void app(final JSONObject c, final JSONObject s, final JSONArray into) {
		List<String> ids = PerApp.seen(ui.prefs),
			names = new ArrayList<String>();
		for (String a : ids) names.add(ClipApps.label(page, a));
		if (ids.isEmpty()) {
			ui.say(Shared.Workflows.APPS);
			return;
		}
		pick(
			Workflows.named(Shared.Workflows.CONDITIONS_ID, Shared.Workflows.CONDITIONS_NAME, "app_front"),
			ids,
			names,
			new Then() {
				String got(String a) throws JSONException {
					return keep(c.put(Fields.APP, a), s, into);
				}
			}
		);
	}

	private void source(final JSONObject c, final JSONObject s, final JSONArray into) {
		pick(
			Workflows.named(Shared.Workflows.CONDITIONS_ID, Shared.Workflows.CONDITIONS_NAME, "matches"),
			Shared.Workflows.SOURCES_ID,
			Shared.Workflows.SOURCES_NAME,
			new Then() {
				String got(String source) throws JSONException {
					c.put(Fields.SOURCE, source);
					if (source.equals("variable")) write(
						Shared.Workflows.VARIABLE_NAME,
						"",
						false,
						new Then() {
							String got(String v) throws JSONException {
								compare(c.put(Fields.VARIABLE, v.trim()), s, into);
								return null;
							}
						}
					);
					else compare(c, s, into);
					return null;
				}
			}
		);
	}

	private void compare(final JSONObject c, final JSONObject s, final JSONArray into) {
		pick(
			Shared.Workflows.OP,
			Shared.Workflows.OPS_ID,
			Shared.Workflows.OPS_NAME,
			new Then() {
				String got(String op) throws JSONException {
					c.put(Fields.OP, op);
					if (op.equals("empty")) return keep(c, s, into);
					write(
						Shared.Workflows.VALUE,
						"",
						true,
						new Then() {
							String got(String v) throws JSONException {
								return keep(c.put(Fields.VALUE, v), s, into);
							}
						}
					);
					return null;
				}
			}
		);
	}
}

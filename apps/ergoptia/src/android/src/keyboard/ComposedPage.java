package keyboard;

import android.content.DialogInterface;
import android.content.Intent;
import android.net.Uri;
import android.view.Gravity;
import android.widget.LinearLayout;
import java.io.IOException;
import java.io.InputStream;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * The widgets the user composes, in the settings: their list, then one of them as it looks, with a line for each choice and
 * each part. A part is moved by name, so that nothing needs to be dragged or seen.
 */
final class ComposedPage {

	/** The code of the choice of a picture, among the answers the settings receive. */
	static final int ASKED = MemesPage.ASKED + 1;
	private final Reglages page;
	private final Ui ui;
	private final Say say;
	/** The width of the page, in dp. */
	private final float room;

	ComposedPage(Reglages page, Ui ui, float room) {
		this.page = page;
		this.ui = ui;
		this.room = room;
		say = Say.of(page);
	}

	/** What an answer changes; org.json asks for the exception, which no field written here can raise. */
	private abstract class Then {

		abstract void got(String s) throws JSONException;

		final void take(String s) {
			try {
				got(s);
			} catch (JSONException e) {
				throw new IllegalStateException(e);
			}
		}
	}

	private String said(String name) {
		return say.get("composed." + name);
	}

	/** Draws the one that is changed, or the list that comes before the other widgets; whether it was one. */
	boolean draw() {
		JSONObject d = page.mine == null ? null : Composed.of(page, page.mine);
		if (d == null) {
			list();
			return false;
		}
		try {
			one(d);
		} catch (JSONException e) {
			throw new IllegalStateException(page.mine, e);
		}
		return true;
	}

	private void list() {
		ui.menu(say.get("group.own"));
		ui.note(say.get("about." + Composed.WIDGET));
		for (final JSONObject d : Composed.all(page))
			ui.link(
				d.optString(Composed.NAME),
				"",
				size(d.optString(Composed.SIZE)),
				new Act() {
					void run() {
						page.mine(d.optString(Composed.ID));
					}
				}
			);
		ui.button(
			said("new"),
			false,
			new Act() {
				void run() {
					JSONObject d = Composed.made(say.get("name." + Composed.WIDGET));
					Composed.keep(page, d);
					page.mine(d.optString(Composed.ID));
				}
			}
		);
	}

	private String size(String id) {
		return said("size_" + id);
	}

	// ----- One of them -----

	private void one(final JSONObject d) throws JSONException {
		final String size = d.getString(Composed.SIZE);
		final Choice o = new Choice(Composed.WIDGET);
		o.made = d.getString(Composed.ID);
		LinearLayout shown = new LinearLayout(page);
		shown.setGravity(Gravity.CENTER);
		shown.setPadding(0, ui.px(8), 0, ui.px(8));
		int[] place = Widgets.place(size);
		Figures f = Figures.of(page, System.currentTimeMillis());
		WidgetsPage.picture(ui, say, o, f, Math.min(place[0], room - 32), place, shown);
		ui.put(shown);
		final JSONArray parts = d.getJSONArray(Composed.PARTS);
		left(parts, size);
		if (secret(d, size)) ui.note(say.get("page.private"));
		text(d, d, Composed.NAME, said(Composed.NAME), false);
		text(d, d, Composed.TITLE, said(Composed.TITLE), true);
		choice(d, Composed.SIZE, said(Composed.SIZE), Shared.Composed.SIZES);
		choice(d, Composed.COLOR, say.get("option.color"), Shared.Composed.COLORS);
		String[] shares = new String[Shared.Composed.TRANSPARENCY.length];
		for (int i = 0; i < shares.length; i++) shares[i] = String.valueOf(Shared.Composed.TRANSPARENCY[i]);
		choice(d, Composed.TRANSPARENCY, say.get("option.transparency"), shares);
		for (int i = 0; i < parts.length(); i++) {
			final JSONObject part = parts.getJSONObject(i);
			final int at = i;
			ui.link(
				kind(part.getString(Composed.KIND)),
				told(part),
				"",
				new Act() {
					void run() {
						change(d, parts, at, part);
					}
				}
			);
		}
		ui.button(
			said("add_part"),
			false,
			new Act() {
				void run() {
					add(d);
				}
			}
		);
		if (Widgets.adds(page)) ui.button(
			say.get("page.add"),
			true,
			new Act() {
				void run() {
					Widgets.next(page, o);
					Widgets.add(page, Composed.WIDGET);
				}
			}
		);
		ui.button(
			said("delete"),
			false,
			new Act() {
				void run() {
					Composed.remove(page, o.made);
					page.mine(null);
				}
			}
		);
	}

	/** Says which parts this size has no room for. */
	private void left(JSONArray parts, String size) throws JSONException {
		List<Integer> left = new ArrayList<Integer>();
		Composed.shown(parts, size, false, left);
		StringBuilder b = new StringBuilder();
		for (int i : left) {
			JSONObject part = parts.getJSONObject(i);
			if (Composed.here(part)) b.append(b.length() == 0 ? "" : ", ").append(told(part));
		}
		if (b.length() > 0) ui.note(say.get("composed.left", "parts", b.toString()));
	}

	/** Whether a locked phone hides something of it. */
	private static boolean secret(JSONObject d, String size) throws JSONException {
		JSONArray parts = d.getJSONArray(Composed.PARTS);
		List<Integer> left = new ArrayList<Integer>();
		return (
			d.has(Composed.TITLE) ||
			Composed.shown(parts, size, true, left).size() < Composed.shown(parts, size, false, left).size()
		);
	}

	private String kind(String id) {
		return id.equals(Composed.FIGURE) ? say.get("option.metric") : said("part_" + id);
	}

	private String action(String id) {
		if (id.equals("dictation")) return say.get("name.dictation");
		return id.equals("copy") || id.equals("stats") ? said("action_" + id) : say.get("shortcut." + id);
	}

	/** What a part is, in a line; that this phone has it not, when it has not. */
	private String told(JSONObject part) {
		if (!Composed.here(part)) return said("elsewhere");
		if (part.has(Composed.METRIC)) return WidgetsPage.named(say, Composed.METRIC, part.optString(Composed.METRIC));
		if (part.has(Composed.LABEL)) return part.optString(Composed.LABEL);
		return part.has(Composed.TEXT) ? part.optString(Composed.TEXT) : said("part_image");
	}

	/** Keeps what changed and draws the page again, or says why it was refused. */
	private void keep(JSONObject d) {
		if (Composed.keep(page, d).isEmpty()) page.mine(d.optString(Composed.ID));
		else ui.say(said("missing"));
	}

	// ----- Its choices -----

	private void choice(final JSONObject d, final String field, final String title, final String[] ids) {
		final String[] names = new String[ids.length];
		for (int i = 0; i < ids.length; i++) names[i] = field.equals(Composed.SIZE)
			? size(ids[i])
			: field.equals(Composed.COLOR) && !ids[i].equals(Composed.THEME)
				? said("color_" + ids[i])
				: WidgetsPage.named(say, field, ids[i]);
		final int at = Arrays.asList(ids).indexOf(d.optString(field));
		ui.link(
			title,
			"",
			names[at],
			new Act() {
				void run() {
					ui.pick(
						title,
						names,
						at,
						new DialogInterface.OnClickListener() {
							public void onClick(DialogInterface w, int i) {
								w.dismiss();
								try {
									d.put(field, field.equals(Composed.TRANSPARENCY) ? (Object) Integer.valueOf(ids[i]) : ids[i]);
								} catch (JSONException e) {
									throw new IllegalStateException(field, e);
								}
								keep(d);
							}
						}
					);
				}
			}
		);
	}

	/** A line for a text of the description; an empty one erases it where it is not needed. */
	private void text(
		final JSONObject d,
		final JSONObject of,
		final String field,
		final String title,
		final boolean free
	) {
		ui.link(
			title,
			"",
			of.optString(field),
			new Act() {
				void run() {
					write(
						title,
						field,
						of.optString(field),
						free,
						new Then() {
							void got(String s) throws JSONException {
								if (s.isEmpty()) of.remove(field);
								else of.put(field, s);
								keep(d);
							}
						}
					);
				}
			}
		);
	}

	/** Asks for a text; one that is empty or too long is said, and the window stays. */
	private void write(String title, final String field, String was, final boolean free, final Then then) {
		ActionPick.write(
			ui,
			title,
			title,
			was,
			field.equals(Composed.TEXT) || field.equals(Composed.VALUE),
			false,
			new ActionPick.Written() {
				String wrong(String text) {
					String s = text.trim();
					if (s.isEmpty() && !free) return said("missing");
					if (s.codePointCount(0, s.length()) > Composed.most(field)) return say.get(
						"composed.too_long",
						"count",
						say.number(Composed.most(field))
					);
					then.take(s);
					return null;
				}
			}
		);
	}

	// ----- Its parts -----

	private void pick(String title, final List<String> ids, List<String> names, final Then then) {
		ActionPick.list(
			ui,
			title,
			names.toArray(new String[0]),
			new ActionPick.Item() {
				void chosen(int i) {
					then.take(ids.get(i));
				}
			}
		);
	}

	private void change(final JSONObject d, final JSONArray parts, final int at, final JSONObject part) {
		List<String> ids = new ArrayList<String>(),
			names = new ArrayList<String>();
		if (Composed.here(part)) ids.add("edit");
		if (at > 0) ids.add("up");
		if (at < parts.length() - 1) ids.add("down");
		// A widget shows something.
		if (parts.length() > 1) ids.add("remove");
		for (String id : ids) names.add(said(id));
		pick(
			told(part),
			ids,
			names,
			new Then() {
				void got(String what) throws JSONException {
					if (what.equals("edit")) {
						fill(d, part, null);
						return;
					}
					if (what.equals("remove")) parts.remove(at);
					else {
						int to = what.equals("up") ? at - 1 : at + 1;
						Object other = parts.get(to);
						parts.put(to, part);
						parts.put(at, other);
					}
					keep(d);
				}
			}
		);
	}

	private void add(final JSONObject d) {
		List<String> ids = new ArrayList<String>(),
			names = new ArrayList<String>();
		JSONArray parts = d.optJSONArray(Composed.PARTS);
		for (int k = 0; k < Shared.Composed.KINDS_ID.length; k++) {
			String id = Shared.Composed.KINDS_ID[k];
			int many = 0;
			for (int i = 0; i < parts.length(); i++) if (parts.optJSONObject(i).optString(Composed.KIND).equals(id)) many++;
			if (!Shared.Composed.KINDS_HERE[k] || many >= Shared.Composed.KINDS_MOST[k]) continue;
			ids.add(id);
			names.add(kind(id));
		}
		pick(
			said("add_part"),
			ids,
			names,
			new Then() {
				void got(String kind) throws JSONException {
					fill(d, new JSONObject().put(Composed.KIND, kind), d.getJSONArray(Composed.PARTS));
				}
			}
		);
	}

	/**
	 * Asks what a part needs, one question at a time, then keeps it.
	 *
	 * @param into Where a new part goes, last; null when it is there already.
	 */
	private void fill(final JSONObject d, final JSONObject part, final JSONArray into) throws JSONException {
		String kind = part.getString(Composed.KIND);
		if (kind.equals(Composed.IMAGE)) {
			page.startActivityForResult(
				new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("image/*"),
				ASKED
			);
			return;
		}
		if (kind.equals(Composed.TEXT)) {
			write(kind(kind), Composed.TEXT, part.optString(Composed.TEXT), false, put(d, part, into, Composed.TEXT));
			return;
		}
		List<String> ids = new ArrayList<String>(),
			names = new ArrayList<String>();
		if (kind.equals(Composed.FIGURE)) {
			for (String id : Shared.Widgets.OPTIONS_METRIC) {
				ids.add(id);
				names.add(WidgetsPage.named(say, Composed.METRIC, id));
			}
			pick(kind(kind), ids, names, put(d, part, into, Composed.METRIC));
			return;
		}
		for (int i = 0; i < Shared.Composed.ACTIONS_ID.length; i++) if (Shared.Composed.ACTIONS_HERE[i]) {
			ids.add(Shared.Composed.ACTIONS_ID[i]);
			names.add(action(Shared.Composed.ACTIONS_ID[i]));
		}
		pick(
			kind(kind),
			ids,
			names,
			new Then() {
				void got(String action) {
					button(d, part, into, action);
				}
			}
		);
	}

	/** Asks for the text of a button, then for what it copies. */
	private void button(final JSONObject d, final JSONObject part, final JSONArray into, final String action) {
		write(
			said(Composed.LABEL),
			Composed.LABEL,
			part.optString(Composed.LABEL),
			false,
			new Then() {
				void got(String label) throws JSONException {
					part.put(Composed.ACTION, action).put(Composed.LABEL, label);
					if (action.equals("copy")) write(
						said(Composed.VALUE),
						Composed.VALUE,
						part.optString(Composed.VALUE),
						false,
						put(d, part, into, Composed.VALUE)
					);
					else {
						part.remove(Composed.VALUE);
						put(d, part, into, Composed.ACTION).take(action);
					}
				}
			}
		);
	}

	/** Keeps the last answer about a part, and the part with it. */
	private Then put(final JSONObject d, final JSONObject part, final JSONArray into, final String field) {
		return new Then() {
			void got(String s) throws JSONException {
				part.put(field, s);
				if (into != null) into.put(part);
				keep(d);
			}
		};
	}

	/** The picture that was chosen: read beside the page, then put in the place of the one before. */
	void chosen(final Uri u) {
		final String id = page.mine;
		new Thread("picture") {
			@Override
			public void run() {
				String file = "";
				try {
					InputStream in = Captures.open(page.getContentResolver(), u);
					try {
						file = Composed.picture(page, in);
					} finally {
						in.close();
					}
				} catch (IOException e) {
					android.util.Log.w("Clavier", "picture of a widget", e);
				}
				final String read = file;
				page.runOnUiThread(
					new Runnable() {
						public void run() {
							pictured(id, read);
						}
					}
				);
			}
		}.start();
	}

	private void pictured(String id, String file) {
		// The page was left meanwhile.
		if (id == null || !id.equals(page.mine)) return;
		if (file.isEmpty()) {
			ui.say(said("picture_refused"));
			return;
		}
		JSONObject d = Composed.of(page, id);
		try {
			JSONArray parts = d.getJSONArray(Composed.PARTS);
			for (int i = 0; i < parts.length(); i++) if (parts.getJSONObject(i).has(Composed.IMAGE_FILE)) parts.remove(i);
			parts.put(new JSONObject().put(Composed.KIND, Composed.IMAGE).put(Composed.IMAGE_FILE, file));
			keep(d);
		} catch (JSONException e) {
			throw new IllegalStateException(id, e);
		}
	}
}

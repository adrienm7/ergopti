package keyboard;

import android.app.AlertDialog;
import android.content.DialogInterface;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.content.pm.ResolveInfo;
import android.widget.EditText;
import android.widget.LinearLayout;
import ergopti.workflows.Fields;
import ergopti.workflows.Model;
import java.text.Collator;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.Comparator;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONException;

/** The windows that choose an action of the keyboard, then ask for what some of them need. */
final class ActionPick {

	private ActionPick() {}

	/** Receives the action chosen, as it is stored. */
	abstract static class Chosen {

		abstract void chosen(String action);
	}

	/** Receives the place of a line. */
	abstract static class Item {

		abstract void chosen(int i);
	}

	/** Receives a text; whether it was right, else the window says so and stays. */
	abstract static class Written {

		/** What is wrong with it, or null once it was taken. */
		abstract String wrong(String text);
	}

	// ----- The windows -----

	/** A list whose lines each do something. */
	static void list(Ui ui, String title, String[] names, final Item then) {
		new AlertDialog.Builder(ui.a)
			.setTitle(title)
			.setItems(
				names,
				new DialogInterface.OnClickListener() {
					public void onClick(DialogInterface d, int i) {
						then.chosen(i);
					}
				}
			)
			.setNegativeButton("Fermer", null)
			.show();
	}

	/** What may be done with something the user made. */
	static void manage(Ui ui, String title, String[] names, final Act[] acts) {
		list(
			ui,
			title,
			names,
			new Item() {
				void chosen(int i) {
					acts[i].run();
				}
			}
		);
	}

	/** Asks for a text; a wrong one is said and the window stays open. */
	static AlertDialog write(
		final Ui ui,
		String title,
		String hint,
		String now,
		boolean lines,
		boolean number,
		final Written then
	) {
		LinearLayout v = new LinearLayout(ui.a);
		v.setOrientation(LinearLayout.VERTICAL);
		v.setPadding(ui.px(20), ui.px(8), ui.px(20), 0);
		// A field goes in the current column: the window needs one of its own, or the page keeps the field.
		Ui w = new Ui(ui.a);
		w.begin(v);
		final EditText t = w.field(hint, lines);
		if (number) t.setInputType(android.text.InputType.TYPE_CLASS_NUMBER);
		t.setText(now);
		t.setSelection(t.length());
		final AlertDialog d = new AlertDialog.Builder(ui.a)
			.setTitle(title)
			.setView(v)
			.setNegativeButton("Annuler", null)
			.setPositiveButton("Enregistrer", null)
			.create();
		d.show();
		d.getButton(DialogInterface.BUTTON_POSITIVE).setOnClickListener(
			new Act() {
				void run() {
					String wrong = then.wrong(t.getText().toString());
					if (wrong == null) d.dismiss();
					else ui.say(wrong);
				}
			}
		);
		return d;
	}

	// ----- An action -----

	/**
	 * Chooses among these actions, then asks for what the one chosen needs.
	 *
	 * @param now The action as it is stored; one that is not in the list leaves the first line chosen.
	 */
	static void open(final Ui ui, String title, final String[] ids, String[] names, final String now, final Chosen then) {
		ui.pick(
			title,
			names,
			Math.max(0, Arrays.asList(ids).indexOf(Needs.id(now))),
			new DialogInterface.OnClickListener() {
				public void onClick(DialogInterface d, int i) {
					d.dismiss();
					String given = Needs.id(now).equals(ids[i]) ? Needs.given(now) : null;
					if (Needs.asks(ids[i])) need(ui, ids[i], given == null ? "" : given, then);
					else then.chosen(ids[i]);
				}
			}
		);
	}

	/**
	 * A line of settings that chooses the action of a key.
	 *
	 * @param usual What it does until the user chooses.
	 * @param again What draws the page anew, or null when only the line changes.
	 */
	static void line(
		final Ui ui,
		final String title,
		final String[] ids,
		final String[] names,
		final String usual,
		final String key,
		final Act again
	) {
		final android.widget.TextView[] shown = new android.widget.TextView[1];
		shown[0] = ui.link(
			title,
			"",
			named(ui, ids, names, ui.prefs.getString(key, usual)),
			new Act() {
				void run() {
					open(
						ui,
						title,
						ids,
						names,
						ui.prefs.getString(key, usual),
						new Chosen() {
							void chosen(String action) {
								ui.prefs.edit().putString(key, action).apply();
								shown[0].setText(named(ui, ids, names, action));
								if (again != null) again.run();
							}
						}
					);
				}
			}
		);
	}

	/** An action as a line says it: with what was given to it, or as the list names it. */
	private static String named(Ui ui, String[] ids, String[] names, String action) {
		return Needs.given(action) != null
			? Needs.name(ui.a, action)
			: names[Math.max(0, Arrays.asList(ids).indexOf(action))];
	}

	/** Asks for what an action needs. */
	static void need(final Ui ui, final String id, String given, final Chosen then) {
		if (id.equals(Needs.APP)) apps(ui, then);
		else if (id.equals(Needs.WRAP)) wraps(ui, given, then);
		else if (id.equals(Needs.WORKFLOW)) workflows(ui, then);
		else if (id.equals(Needs.KEYBOARD)) keyboards(ui, then);
		else {
			final boolean link = id.equals(Needs.LINK);
			write(
				ui,
				link ? "Lien à ouvrir" : "Texte à écrire",
				link ? "exemple.fr" : "Texte à écrire",
				given,
				!link,
				false,
				new Written() {
					String wrong(String text) {
						if (text.isEmpty()) return link ? Shared.Texts.WORKFLOWS_NEEDS_ADDRESS : Shared.Texts.WORKFLOWS_NEEDS_TEXT;
						if (!Needs.takes(Needs.of(id, text))) return Shared.Texts.WORKFLOWS_WRONG_ADDRESS;
						then.chosen(Needs.of(id, text));
						return null;
					}
				}
			);
		}
	}

	/** One of the keyboards of the user. */
	private static void keyboards(Ui ui, final Chosen then) {
		final List<OwnKeyboards.One> all = InUse.all(ui.a).all;
		String[] names = new String[all.size()];
		for (int i = 0; i < names.length; i++) names[i] = InUse.title(ui.a, all.get(i));
		list(
			ui,
			Shared.Texts.KEYBOARDS_MINE,
			names,
			new Item() {
				void chosen(int i) {
					then.chosen(Needs.of(Needs.KEYBOARD, all.get(i).id));
				}
			}
		);
	}

	private static void wraps(Ui ui, String given, final Chosen then) {
		final String[] left = Shared.WrapSymbols.PAIRS_LEFT;
		String[] names = new String[left.length];
		for (int i = 0; i < names.length; i++) names[i] = left[i] + "…" + Shared.WrapSymbols.PAIRS_RIGHT[i];
		ui.pick(
			Shared.Texts.WORKFLOWS_WRAP,
			names,
			Arrays.asList(left).indexOf(given),
			new DialogInterface.OnClickListener() {
				public void onClick(DialogInterface d, int i) {
					d.dismiss();
					then.chosen(Needs.of(Needs.WRAP, left[i]));
				}
			}
		);
	}

	/** The applications of the phone; their names are read away from the screen, since there may be hundreds. */
	private static void apps(final Ui ui, final Chosen then) {
		new Thread("apps") {
			@Override
			public void run() {
				final List<String[]> all = apps(ui.a.getPackageManager());
				ui.a.runOnUiThread(
					new Runnable() {
						public void run() {
							if (!ui.a.isFinishing() && !ui.a.isDestroyed()) apps(ui, all, then);
						}
					}
				);
			}
		}.start();
	}

	private static List<String[]> apps(PackageManager p) {
		List<String[]> all = new ArrayList<String[]>();
		List<String> seen = new ArrayList<String>();
		Intent opened = new Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER);
		for (ResolveInfo i : p.queryIntentActivities(opened, 0)) {
			if (seen.contains(i.activityInfo.packageName)) continue;
			seen.add(i.activityInfo.packageName);
			all.add(new String[] { i.activityInfo.packageName, String.valueOf(i.loadLabel(p)) });
		}
		final Collator order = Collator.getInstance();
		Collections.sort(
			all,
			new Comparator<String[]>() {
				public int compare(String[] a, String[] b) {
					return order.compare(a[1], b[1]);
				}
			}
		);
		return all;
	}

	private static void apps(Ui ui, final List<String[]> all, final Chosen then) {
		String[] names = new String[all.size()];
		for (int i = 0; i < names.length; i++) names[i] = all.get(i)[1];
		list(
			ui,
			"Application à ouvrir",
			names,
			new Item() {
				void chosen(int i) {
					then.chosen(Needs.of(Needs.APP, all.get(i)[0]));
				}
			}
		);
	}

	// ----- Workflows -----

	/** Chooses a workflow, or makes one, whose page then opens for its steps. */
	private static void workflows(final Ui ui, final Chosen then) {
		final Reglages page = (Reglages) ui.a;
		final JSONArray all;
		try {
			all = Workflows.all(page);
		} catch (Model.Refusal | JSONException e) {
			// Its page says what is wrong with the file, and nothing is written over it.
			page.workflow(null);
			return;
		}
		String[] names = new String[all.length() + 1];
		for (int i = 0; i < all.length(); i++) names[i] = all.optJSONObject(i).optString(Fields.NAME);
		names[all.length()] = Shared.Workflows.ADD + "…";
		list(
			ui,
			Shared.Workflows.WHICH,
			names,
			new Item() {
				void chosen(int i) {
					if (i < all.length()) then.chosen(Needs.of(Needs.WORKFLOW, all.optJSONObject(i).optString(Fields.ID)));
					else make(ui, all, then);
				}
			}
		);
	}

	/** Asks for its name: it is chosen, then its page opens. */
	static void make(final Ui ui, final JSONArray all, final Chosen then) {
		if (all.length() >= Shared.Workflows.WORKFLOWS_MAX) {
			ui.say(Shared.Texts.WORKFLOWS_TOO_MANY);
			return;
		}
		write(
			ui,
			Shared.Texts.WORKFLOWS_NAME,
			Shared.Texts.WORKFLOWS_NAME_HINT,
			"",
			false,
			false,
			new Written() {
				String wrong(String text) {
					String wrong = Workflows.wrongName(text);
					if (wrong != null) return wrong;
					try {
						String id = Workflows.added(all, text).getString(Fields.ID);
						wrong = Workflows.kept(ui.a, all);
						if (wrong != null) {
							all.remove(all.length() - 1);
							return wrong;
						}
						if (then != null) then.chosen(Needs.of(Needs.WORKFLOW, id));
						((Reglages) ui.a).workflow(id);
						return null;
					} catch (JSONException e) {
						throw new IllegalStateException(e);
					}
				}
			}
		);
	}
}

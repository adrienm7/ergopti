package keyboard;

import android.app.AlertDialog;
import android.content.DialogInterface;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.content.pm.ResolveInfo;
import android.widget.EditText;
import android.widget.LinearLayout;
import java.text.Collator;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.Comparator;
import java.util.List;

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
	private abstract static class Written {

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
	private static void write(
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

	private static void need(final Ui ui, final String id, String given, final Chosen then) {
		if (id.equals(Needs.APP)) apps(ui, then);
		else if (id.equals(Needs.WRAP)) wraps(ui, given, then);
		else if (id.equals(Needs.WORKFLOW)) workflows(ui, then);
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

	/** Chooses a workflow, or makes one. */
	private static void workflows(final Ui ui, final Chosen then) {
		final List<Workflows.Workflow> all = Workflows.all(ui.prefs);
		String[] names = new String[all.size() + 1];
		for (int i = 0; i < all.size(); i++) names[i] = all.get(i).name;
		names[all.size()] = "Nouveau workflow…";
		list(
			ui,
			"Workflow à lancer",
			names,
			new Item() {
				void chosen(int i) {
					if (i < all.size()) then.chosen(Needs.of(Needs.WORKFLOW, all.get(i).id));
					else make(
						ui,
						new Chosen() {
							void chosen(String action) {
								// It may have been deleted from its own window.
								if (Workflows.get(ui.prefs, Needs.given(action)) != null) then.chosen(action);
							}
						}
					);
				}
			}
		);
	}

	/** One line for each workflow, and what makes another. */
	static void workflows(final Ui ui, final Act again) {
		for (final Workflows.Workflow w : Workflows.all(ui.prefs))
			ui.link(
				w.name,
				w.steps.isEmpty() ? "Aucune étape" : w.steps.size() > 1 ? w.steps.size() + " étapes" : "1 étape",
				"",
				new Act() {
					void run() {
						edit(ui, w, again);
					}
				}
			);
		ui.button(
			"Nouveau workflow",
			false,
			new Act() {
				void run() {
					make(
						ui,
						new Chosen() {
							void chosen(String action) {
								again.run();
							}
						}
					);
				}
			}
		);
	}

	/** Asks for its name, then for its steps; it is chosen once its window closes. */
	private static void make(final Ui ui, final Chosen then) {
		if (!Workflows.room(ui.prefs)) {
			ui.say(Shared.Texts.WORKFLOWS_TOO_MANY);
			return;
		}
		final Workflows.Workflow w = new Workflows.Workflow(
			Long.toString(System.currentTimeMillis(), Character.MAX_RADIX),
			""
		);
		name(
			ui,
			w,
			new Act() {
				void run() {
					edit(
						ui,
						w,
						new Act() {
							void run() {
								then.chosen(Needs.of(Needs.WORKFLOW, w.id));
							}
						}
					);
				}
			}
		);
	}

	private static void name(final Ui ui, final Workflows.Workflow w, final Act then) {
		write(
			ui,
			Shared.Texts.WORKFLOWS_NAME,
			Shared.Texts.WORKFLOWS_NAME_HINT,
			w.name,
			false,
			false,
			new Written() {
				String wrong(String text) {
					if (!Workflows.named(text)) return text.trim().isEmpty()
						? Shared.Texts.WORKFLOWS_NEEDS_NAME
						: Shared.Texts.WORKFLOWS_LONG_NAME;
					w.name = text.trim();
					Workflows.keep(ui.prefs, w);
					then.run();
					return null;
				}
			}
		);
	}

	/** The window of a workflow: its name, then its steps in their order. */
	private static void edit(final Ui ui, final Workflows.Workflow w, final Act after) {
		final LinearLayout column = new LinearLayout(ui.a);
		column.setOrientation(LinearLayout.VERTICAL);
		column.setPadding(ui.px(20), ui.px(8), ui.px(20), 0);
		android.widget.ScrollView scroll = new android.widget.ScrollView(ui.a);
		scroll.addView(column);
		final AlertDialog d = new AlertDialog.Builder(ui.a)
			.setTitle("Workflow")
			.setView(scroll)
			.setPositiveButton("Fermer", null)
			.create();
		draw(ui, column, w, d);
		d.setOnDismissListener(
			new DialogInterface.OnDismissListener() {
				public void onDismiss(DialogInterface x) {
					after.run();
				}
			}
		);
		d.show();
	}

	private static void draw(final Ui ui, final LinearLayout column, final Workflows.Workflow w, final AlertDialog d) {
		final Act again = new Act() {
			void run() {
				Workflows.keep(ui.prefs, w);
				draw(ui, column, w, d);
			}
		};
		column.removeAllViews();
		Ui in = new Ui(ui.a);
		in.begin(column);
		in.link(
			"Nom",
			"",
			w.name,
			new Act() {
				void run() {
					name(ui, w, again);
				}
			}
		);
		for (int i = 0; i < w.steps.size(); i++) {
			final int n = i;
			final String title = i + 1 + ". " + named(ui, w.steps.get(i));
			in.link(
				title,
				"",
				"",
				new Act() {
					void run() {
						step(ui, title, w, n, again);
					}
				}
			);
		}
		if (w.steps.size() < Shared.Workflows.STEPS_MAX) in.button(
			Shared.Texts.WORKFLOWS_ADD_STEP,
			false,
			new Act() {
				void run() {
					step(ui, w, w.steps.size(), again);
				}
			}
		);
		in.note(Shared.Texts.WORKFLOWS_WAITS);
		in.button(
			Shared.Texts.WORKFLOWS_DELETE,
			false,
			new Act() {
				void run() {
					Workflows.remove(ui.prefs, w.id);
					d.dismiss();
				}
			}
		);
	}

	private static String named(Ui ui, String step) {
		int wait = Workflows.wait(step);
		return wait < 0 ? Gestes.name(ui.a, step) : "Attendre " + wait + " ms";
	}

	/** What may be done with a step. */
	private static void step(final Ui ui, String title, final Workflows.Workflow w, final int n, final Act again) {
		manage(
			ui,
			title,
			new String[] { "Changer", "Monter", "Descendre", "Retirer" },
			new Act[] {
				new Act() {
					void run() {
						step(ui, w, n, again);
					}
				},
				swap(w, n, n - 1, again),
				swap(w, n, n + 1, again),
				new Act() {
					void run() {
						w.steps.remove(n);
						again.run();
					}
				},
			}
		);
	}

	private static Act swap(final Workflows.Workflow w, final int n, final int to, final Act again) {
		return new Act() {
			void run() {
				if (to < 0 || to >= w.steps.size()) return;
				Collections.swap(w.steps, n, to);
				again.run();
			}
		};
	}

	/** Chooses what a step does: the one at this place, or a new one after the last. */
	private static void step(final Ui ui, final Workflows.Workflow w, final int n, final Act again) {
		final List<String> ids = new ArrayList<String>(),
			names = new ArrayList<String>();
		ids.add(Workflows.WAIT);
		names.add("Attendre…");
		for (int i = 0; i < Gestes.IDS.length; i++) {
			if (Gestes.IDS[i].equals(Gestes.NONE) || Gestes.IDS[i].equals(Needs.WORKFLOW)) continue;
			ids.add(Gestes.IDS[i]);
			names.add(Gestes.NAMES[i]);
		}
		final String now = n < w.steps.size() ? w.steps.get(n) : "";
		final Chosen then = new Chosen() {
			void chosen(String action) {
				if (n < w.steps.size()) w.steps.set(n, action);
				else w.steps.add(action);
				again.run();
			}
		};
		open(
			ui,
			"Étape",
			ids.toArray(new String[0]),
			names.toArray(new String[0]),
			now,
			new Chosen() {
				void chosen(String action) {
					if (action.equals(Workflows.WAIT)) waits(ui, Workflows.wait(now), then);
					else then.chosen(action);
				}
			}
		);
	}

	private static void waits(final Ui ui, int now, final Chosen then) {
		write(
			ui,
			"Attendre",
			Shared.Texts.WORKFLOWS_DURATION,
			now < 0 ? "" : String.valueOf(now),
			false,
			true,
			new Written() {
				String wrong(String text) {
					String step = Needs.of(Workflows.WAIT, text);
					if (Workflows.wait(step) < 0) return "De 0 à " + Shared.Workflows.WAIT_MAX_MS + " millisecondes";
					then.chosen(step);
					return null;
				}
			}
		);
	}
}

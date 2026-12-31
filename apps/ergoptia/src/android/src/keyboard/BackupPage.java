package keyboard;

import android.app.AlertDialog;
import android.content.DialogInterface;
import android.content.Intent;
import android.net.Uri;
import android.view.View;
import android.view.ViewGroup;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.Switch;
import android.widget.TextView;
import java.io.File;
import java.io.IOException;
import java.io.OutputStream;
import java.util.List;
import java.util.Map;
import org.json.JSONException;

/**
 * The page « Sauvegarde »: the ready-made profiles, the file of the settings, and the way back. Whatever replaces many
 * settings at once first shows the keyboard it gives and what it changes, and what was there before is kept.
 */
final class BackupPage {

	interface Host {
		/** Every setting may have changed: the page and its colors are made again. */
		void again();

		byte[] read(Uri u) throws IOException;

		/** What the picture of a keyboard answers to. */
		KeyboardView.Host picture();

		Mode mode();
	}

	static final int SAVE = 5,
		RESTORE = 6,
		SAVE_CONFIG = 22;
	/** The lines of a preview before « … et n autres ». */
	private static final int SHOWN = Shared.Tuning.BACKUP_SHOWN;
	private final Ui ui;
	private final UndoBar undo;
	private final Host host;
	/** What was just replaced, said once the page is made again. */
	private static String done;

	BackupPage(Ui ui, UndoBar undo, Host host) {
		this.ui = ui;
		this.undo = undo;
		this.host = host;
	}

	/** The settings as they were before the last replacement. */
	private static File before(android.content.Context c) {
		return new File(c.getFilesDir(), "reglages-avant.json");
	}

	/** After the page was made again: offers to take back what was just done. */
	void tell() {
		if (done == null) return;
		undo.offer(
			done,
			new Act() {
				void run() {
					back();
				}
			}
		);
		done = null;
	}

	void draw() {
		ui.card("Profils", Shared.Texts.BACKUP_PROFILES);
		for (final String[] p : Profiles.ALL)
			ui.link(
				p[1],
				p[2],
				"",
				new Act() {
					void run() {
						profile(p);
					}
				}
			);
		if (before(ui.a).exists()) {
			ui.card("Retour en arrière");
			ui.link(
				Shared.Texts.BACKUP_BACK,
				"Ceux d’avant le dernier profil, import ou retour à l’origine",
				"",
				new Act() {
					void run() {
						back();
					}
				}
			);
		}
		ui.card(Shared.Texts.BACKUP_SYSTEM_TITLE, Shared.Texts.BACKUP_ANDROID_UNENCRYPTED);
		ui.toggle(
			Shared.Texts.BACKUP_SYSTEM.replace("{system}", "Android"),
			Shared.Texts.BACKUP_SYSTEM_HINT,
			SystemBackup.ON,
			Shared.Defaults.SYSTEM_BACKUP
		);
		ui.card("Fichier");
		ui.link(
			"Exporter les réglages",
			"Réglages, hotstrings et dispositions importées ; ni textes copiés, ni image de fond",
			"",
			new Act() {
				void run() {
					save("application/json", "reglages-clavier.json", SAVE);
				}
			}
		);
		ui.link(
			Shared.Texts.BACKUP_CONFIG,
			Shared.Texts.BACKUP_CONFIG_HINT,
			"",
			new Act() {
				void run() {
					// A type Android does not know keeps the name of the file as it is.
					save("application/octet-stream", ConfigFile.FILE, SAVE_CONFIG);
				}
			}
		);
		ui.toggle(
			"Avec les mots appris",
			"Ils en disent long sur ce qui a été écrit : à garder pour soi",
			Backup.WORDS,
			false
		);
		ui.link(
			"Importer des réglages",
			Shared.Texts.BACKUP_READ_HINT,
			"",
			new Act() {
				void run() {
					ui.a.startActivityForResult(
						new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*"),
						RESTORE
					);
				}
			}
		);
		ui.card("Origine");
		ui.link(
			Shared.Texts.BACKUP_RESET,
			"",
			"",
			new Act() {
				void run() {
					reset();
				}
			}
		);
	}

	private void save(String type, String name, int request) {
		ui.a.startActivityForResult(
			new Intent(Intent.ACTION_CREATE_DOCUMENT)
				.addCategory(Intent.CATEGORY_OPENABLE)
				.setType(type)
				.putExtra(Intent.EXTRA_TITLE, name),
			request
		);
	}

	/** What replaces the settings once the user agreed. */
	private interface Change {
		void make() throws IOException, JSONException;
	}

	private void profile(final String[] p) {
		final Map<String, Object> after = Profiles.over(ui.prefs.getAll(), p);
		show(
			Shared.Texts.BACKUP_PROFILE.replace("{name}", p[1]),
			after,
			null,
			"",
			new Change() {
				public void make() {
					Worn.put(ui.prefs, after);
				}
			},
			"Profil « " + p[1] + " » appliqué"
		);
	}

	/** Puts these settings back to their own values, once the user saw what that changes. */
	void origin(final java.util.Collection<String> keys) {
		final Map<String, Object> after = new java.util.HashMap<String, Object>(ui.prefs.getAll());
		after.keySet().removeAll(keys);
		show(
			Shared.Texts.SETTINGS_ORIGIN_PAGE,
			after,
			null,
			"",
			new Change() {
				public void make() {
					Worn.put(ui.prefs, after);
				}
			},
			Shared.Texts.SETTINGS_ORIGIN_PAGE_DONE
		);
	}

	private void bring(String file) throws JSONException {
		final Backup.Plan plan = Backup.plan(ui.a, file);
		final Switch[] words = new Switch[1];
		if (plan.learned != null) {
			words[0] = new Switch(ui.a);
			words[0].setChecked(true);
			String add = "Ajouter les mots appris du fichier (" + plan.learned.getJSONObject("words").length() + ")";
			words[0].setText(add);
			words[0].setTextColor(ui.ink);
			words[0].setTextSize(16);
			words[0].setMinHeight(ui.px(Ui.TARGET));
		}
		show(
			Shared.Texts.BACKUP_READ_TITLE,
			plan.after,
			words[0],
			left(plan),
			new Change() {
				public void make() throws IOException, JSONException {
					plan.apply(ui.a);
					if (words[0] == null || !words[0].isChecked()) return;
					Learned l = new Learned(ui.a);
					l.merge(plan.learned);
					l.save();
					relearn();
				}
			},
			"Réglages importés" +
				(plan.left.isEmpty()
					? ""
					: plan.left.size() == 1
						? ", sauf 1 que cette version ne connaît pas"
						: ", sauf " + plan.left.size() + " que cette version ne connaît pas")
		);
	}

	/** What the file holds and this version leaves out, by name; nothing when it takes all. */
	private static String left(Backup.Plan plan) {
		StringBuilder b = new StringBuilder();
		int n = plan.left.size();
		if (n > 0) b.append(
			(n == 1 ? Shared.Texts.BACKUP_LEFT_ONE : Shared.Texts.BACKUP_LEFT.replace("{count}", String.valueOf(n))).replace(
				"{names}",
				android.text.TextUtils.join(", ", plan.left)
			)
		);
		n = plan.broken.size();
		if (n > 0) b.append(b.length() == 0 ? "" : "\n").append(
			(n == 1 ? Shared.Texts.BACKUP_BROKEN_ONE : Shared.Texts.BACKUP_BROKEN).replace(
				"{lines}",
				android.text.TextUtils.join(", ", plan.broken)
			)
		);
		return b.toString();
	}

	/** Shows the keyboard as it would be and what changes, then asks. */
	private void show(
		String title,
		Map<String, Object> after,
		View more,
		String left,
		final Change change,
		final String said
	) {
		LinearLayout l = new LinearLayout(ui.a);
		l.setOrientation(LinearLayout.VERTICAL);
		l.setPadding(ui.px(16), ui.px(12), ui.px(16), 0);
		picture(l, after);
		List<String> changes = Changes.between(ui.prefs.getAll(), after);
		StringBuilder b = new StringBuilder(changes.isEmpty() ? Shared.Texts.BACKUP_SAME : "");
		for (int i = 0; i < Math.min(SHOWN, changes.size()); i++) b.append(i == 0 ? "" : "\n").append(changes.get(i));
		int rest = changes.size() - SHOWN;
		if (rest > 0) b.append(
			rest == 1
				? "\n" + Shared.Texts.BACKUP_ONE_MORE
				: "\n" + Shared.Texts.BACKUP_MORE.replace("{count}", String.valueOf(rest))
		);
		TextView t = ui.text(b.toString(), 15, ui.ink, false);
		t.setLineSpacing(ui.px(5), 1);
		t.setPadding(ui.px(4), ui.px(14), ui.px(4), ui.px(8));
		l.addView(t);
		if (!left.isEmpty()) {
			TextView u = ui.text(left, 14, ui.dim, false);
			u.setPadding(ui.px(4), 0, ui.px(4), ui.px(8));
			l.addView(u);
		}
		if (more != null) l.addView(more, new LinearLayout.LayoutParams(-1, -2));
		ScrollView s = new ScrollView(ui.a);
		s.addView(l);
		new AlertDialog.Builder(ui.a)
			.setTitle(title)
			.setView(s)
			.setNegativeButton("Annuler", null)
			.setPositiveButton(
				"Appliquer",
				new DialogInterface.OnClickListener() {
					public void onClick(DialogInterface d, int w) {
						replace(change, said);
					}
				}
			)
			.show();
	}

	/** The keyboard these settings give, drawn small enough to leave room for the words. */
	private void picture(LinearLayout into, Map<String, Object> settings) {
		Worn c = new Worn(ui.a, settings);
		Layout layout;
		try {
			layout = Store.layout(c);
		} catch (IllegalStateException e) {
			// A layout the file brings is not on this phone yet.
			layout = Store.layout(ui.a);
		}
		KeyboardView v = new KeyboardView(c, host.picture());
		v.preview(host.mode());
		v.setLayout(layout);
		v.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
		android.widget.FrameLayout f = new android.widget.FrameLayout(ui.a);
		f.setBackground(Ui.shape(Palette.of(c).back, ui.px(14)));
		f.setClipToOutline(true);
		f.addView(v, new ViewGroup.LayoutParams(-1, -2));
		into.addView(f, new LinearLayout.LayoutParams(-1, -2));
	}

	/** Keeps the settings of now, then makes the change; the page is made again with its new colors. */
	private void replace(Change change, String said) {
		try {
			String now = Backup.write(ui.a, true);
			change.make();
			Store.write(before(ui.a), now);
		} catch (IOException e) {
			ui.say("Rien n’a changé : " + e.getMessage());
			return;
		} catch (JSONException e) {
			ui.say("Rien n’a changé : " + e.getMessage());
			return;
		}
		done = said;
		host.again();
	}

	/** Puts back the settings kept before the last replacement; those of now take their place, so it can be undone too. */
	private void back() {
		replace(
			new Change() {
				public void make() throws IOException, JSONException {
					Backup.Plan was = Backup.plan(ui.a, Store.text(before(ui.a)));
					was.apply(ui.a);
					Learned.put(ui.a, was.learned == null ? "" : was.learned.toString());
					relearn();
				}
			},
			Shared.Texts.BACKUP_BACK_DONE
		);
	}

	private void relearn() {
		ui.prefs.edit().putLong(Clavier.LEARNED, System.currentTimeMillis()).apply();
	}

	private void reset() {
		new AlertDialog.Builder(ui.a)
			.setTitle("Tout remettre d’origine ?")
			.setMessage(
				"Les réglages, les touches changées et les hotstrings personnelles seront effacés, et pourront revenir. " +
					"L’image de fond, les clés des sites et les zones apprises ne reviendront pas."
			)
			.setNegativeButton("Annuler", null)
			.setPositiveButton(
				"Effacer",
				new DialogInterface.OnClickListener() {
					public void onClick(DialogInterface d, int w) {
						replace(
							new Change() {
								public void make() {
									ui.prefs.edit().clear().apply();
									ConfigFile.write(ui.a, "");
									Memes.recount(ui.a);
									Aims.forget(ui.a);
									Fond.file(ui.a).delete();
								}
							},
							Shared.Texts.BACKUP_RESET_DONE
						);
					}
				}
			)
			.show();
	}

	/** Writes or reads the file the user chose; whether the request was one of this page. */
	boolean chosen(int request, Uri u) throws IOException, JSONException {
		if (request == RESTORE) bring(new String(host.read(u), "UTF-8"));
		else if (request == SAVE || request == SAVE_CONFIG) {
			OutputStream o = ui.a.getContentResolver().openOutputStream(u);
			if (o == null) throw new IOException("fichier inaccessible");
			try {
				String s =
					request == SAVE ? Backup.write(ui.a, ui.prefs.getBoolean(Backup.WORDS, false)) : ConfigFile.text(ui.a);
				o.write(s.getBytes("UTF-8"));
			} finally {
				o.close();
			}
			ui.say("Réglages exportés");
		} else return false;
		return true;
	}
}

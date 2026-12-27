package keyboard;

import android.app.Activity;
import android.app.AlertDialog;
import android.widget.LinearLayout;
import java.io.File;
import java.text.NumberFormat;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;

/** The rows of the settings that say what the history holds, and empty it. */
final class ClipSafe {

	/** What is read or removed: the copies of the keyboard that lives, or those of the files. */
	private static final Clips.Place NOWHERE = new Clips.Place() {
		public String app() {
			return "";
		}

		public boolean secret() {
			return false;
		}

		public boolean password() {
			return false;
		}

		public boolean locked() {
			return false;
		}
	};
	private static final long KILO = 1000,
		MEGA = 1000 * KILO,
		GIGA = 1000 * MEGA;

	private interface Kind {
		boolean is(Clips.Clip k);
	}

	private final Activity a;
	private final Ui ui;
	private final Act again;

	ClipSafe(Activity a, Ui ui, Act again) {
		this.a = a;
		this.ui = ui;
		this.again = again;
	}

	/** The copies to act on; `done` gives them back. */
	private static Clips open(Activity a) {
		return Clips.live() != null ? Clips.live() : new Clips(a, NOWHERE);
	}

	private static void done(Clips c) {
		if (c != Clips.live()) c.stop();
	}

	/** The bytes the history takes on the phone. */
	static long weight(Activity a) {
		long all = Clips.file(a).length() + new Vault(a, Vault.COPIES).file.length();
		File[] files = Clips.pictures(a).listFiles();
		if (files != null) for (File f : files) all += f.length();
		return all;
	}

	/** A weight as people read it. */
	static String shown(long bytes) {
		NumberFormat f = NumberFormat.getInstance(Locale.FRANCE);
		f.setMaximumFractionDigits(1);
		if (bytes >= GIGA) return f.format(bytes / (double) GIGA) + " Go";
		if (bytes >= MEGA) return f.format(bytes / (double) MEGA) + " Mo";
		return f.format(Math.ceil(bytes / (double) KILO)) + " ko";
	}

	void storage() {
		Clips c = open(a);
		c.tidy();
		int texts = 0,
			pictures = 0;
		for (Clips.Clip k : c.all)
			if (k.picture.isEmpty()) texts++;
			else pictures++;
		done(c);
		ui.link(
			"Place utilisée",
			texts +
				(texts > 1 ? " textes" : " texte") +
				" et " +
				pictures +
				(pictures > 1 ? " images" : " image") +
				". Toucher pour libérer",
			shown(weight(a)),
			new Act() {
				void run() {
					free();
				}
			}
		);
	}

	private void free() {
		final String[] what = { "Les images, sauf les épinglées", "Tout, sauf ce qui est épinglé", "Tout" };
		final Kind[] kinds = {
			new Kind() {
				public boolean is(Clips.Clip k) {
					return !k.pinned && !k.picture.isEmpty();
				}
			},
			new Kind() {
				public boolean is(Clips.Clip k) {
					return !k.pinned;
				}
			},
			new Kind() {
				public boolean is(Clips.Clip k) {
					return true;
				}
			},
		};
		LinearLayout v = new LinearLayout(a);
		v.setOrientation(LinearLayout.VERTICAL);
		v.setPadding(ui.px(20), ui.px(8), ui.px(20), 0);
		ui.begin(v);
		final AlertDialog[] d = new AlertDialog[1];
		for (int i = 0; i < what.length; i++) {
			final Kind kind = kinds[i];
			ui.button(
				what[i],
				false,
				new Act() {
					void run() {
						d[0].dismiss();
						remove(kind);
					}
				}
			);
		}
		d[0] = new AlertDialog.Builder(a).setTitle("Que retirer ?").setView(v).setNegativeButton("Annuler", null).show();
	}

	private void remove(Kind kind) {
		Clips c = open(a);
		c.ready();
		List<Clips.Clip> l = new ArrayList<Clips.Clip>();
		for (Clips.Clip k : c.all) if (kind.is(k)) l.add(k);
		c.remove(l);
		c.tidy();
		done(c);
		ui.say(l.size() > 1 ? l.size() + " copies retirées" : l.size() + " copie retirée");
		again.run();
	}

	void sensitive() {
		ui.link(
			"Oublier les copies sensibles",
			"Tout de suite, même épinglées",
			"",
			new Act() {
				void run() {
					remove(
						new Kind() {
							public boolean is(Clips.Clip k) {
								return k.sensitive;
							}
						}
					);
				}
			}
		);
	}

	void typed() {
		ui.link(
			"Oublier les mots de passe tapés",
			"Tout de suite",
			"",
			new Act() {
				void run() {
					Typed.forgetAll(a);
					ui.say("Mots de passe oubliés");
				}
			}
		);
	}
}

package keyboard;

import android.app.AlertDialog;
import android.content.DialogInterface;
import android.content.Intent;
import android.net.Uri;
import android.text.InputType;
import android.view.Gravity;
import android.view.inputmethod.EditorInfo;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;
import ergopti.dictionary.LearnedCore;
import java.io.IOException;
import java.io.OutputStream;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.List;

/**
 * The page of the learned words: every one of them, found by a few letters, added, written another way, forgotten, or
 * put in a file. Each change reads the file again first, since the keyboard writes in it too, and can be taken back.
 */
final class WordsPage {

	/** What the page asks of the application around it. */
	interface Host {
		/** The learned words changed: the keyboard reads them again, and the page is drawn again. */
		void relearn();

		/** The bytes of a file the user chose. */
		byte[] read(Uri u) throws IOException;
	}

	/** The requests for a file, apart from those of the other pages. */
	static final int EXPORT = 20,
		IMPORT = 21;
	/** The rows made at once: thousands of them would hold the page still. */
	static final int SHOWN = Shared.Tuning.WORDS_SHOWN;
	private static final long DAY_MS = 86400000L;
	private static final String[] ORDERS = { "Fréquents", "Récents", "De A à Z" };

	private final Ui ui;
	private final UndoBar undo;
	private final Host host;
	private String asked = "";
	private int order, shown;
	private List<LearnedCore.Entry> all;
	private LinearLayout list;
	private TextView count;

	WordsPage(Ui ui, UndoBar undo, Host host) {
		this.ui = ui;
		this.undo = undo;
		this.host = host;
	}

	/** Draws the page in the column that was begun. */
	void draw() {
		Learned learned = new Learned(ui.a);
		all = learned.all();
		shown = SHOWN;
		ui.note("Ce qui est tapé souvent est proposé ensuite. Cette liste reste sur le téléphone.");
		if (!ui.prefs.getBoolean(Learned.ON, true)) ui.note(Shared.Texts.WORDS_OFF);
		if (Damaged.any(Learned.file(ui.a))) ui.note(Shared.Texts.WORDS_DAMAGED);
		ui.card("Chercher");
		EditText q = ui.field(Shared.Texts.WORDS_SEARCH, false);
		quiet(q);
		q.setText(asked);
		q.addTextChangedListener(
			new Dialogues.Typed() {
				void typed(String s) {
					asked = s;
					shown = SHOWN;
					fill();
				}
			}
		);
		LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(-1, -2);
		p.topMargin = ui.px(8);
		p.bottomMargin = ui.px(8);
		ui.column().addView(
			ui.segments(
				ORDERS,
				order,
				new DialogInterface.OnClickListener() {
					public void onClick(DialogInterface d, int i) {
						order = i;
						fill();
					}
				}
			),
			p
		);
		ui.card("Mots");
		count = ui.note("");
		count.setAccessibilityLiveRegion(android.view.View.ACCESSIBILITY_LIVE_REGION_POLITE);
		list = new LinearLayout(ui.a);
		list.setOrientation(LinearLayout.VERTICAL);
		list.setDividerDrawable(ui.rule());
		list.setShowDividers(LinearLayout.SHOW_DIVIDER_MIDDLE);
		ui.put(list);
		LinearLayout card = ui.column();
		fill();
		ui.into(card);
		ui.button(
			Shared.Texts.WORDS_ADD,
			true,
			new Act() {
				void run() {
					ask(null);
				}
			}
		);
		banned(learned.banned());
		files();
	}

	/** Neither suggestions nor learning in the fields of this page: a word looked for is not one more use of it. */
	private static void quiet(EditText t) {
		t.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);
		t.setImeOptions(EditorInfo.IME_ACTION_DONE | EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING);
	}

	/** The words that hold what is asked, in the order asked. */
	private List<LearnedCore.Entry> found() {
		String k = Words.fold(asked.trim());
		List<LearnedCore.Entry> r = new ArrayList<LearnedCore.Entry>();
		for (LearnedCore.Entry e : all) if (Words.fold(e.word).contains(k)) r.add(e);
		if (order == 0) return r;
		Collections.sort(
			r,
			new Comparator<LearnedCore.Entry>() {
				public int compare(LearnedCore.Entry a, LearnedCore.Entry b) {
					int by = order == 1 ? b.day - a.day : 0;
					if (by == 0) by = Words.fold(a.word).compareTo(Words.fold(b.word));
					return by == 0 ? a.word.compareTo(b.word) : by;
				}
			}
		);
		return r;
	}

	private void fill() {
		final List<LearnedCore.Entry> l = found();
		list.removeAllViews();
		ui.into(list);
		// The words are not settings: the search of the settings leaves them alone.
		Finder.Listener lines = ui.lines;
		ui.lines = null;
		int least = ui.prefs.getInt(Learned.TIMES, Learned.TWICE);
		for (int i = 0; i < Math.min(shown, l.size()); i++) word(l.get(i), least);
		if (l.size() > shown) ui.button(
			Shared.Texts.KEYBOARD_MORE_ROWS,
			false,
			new Act() {
				void run() {
					shown += SHOWN;
					fill();
				}
			}
		);
		ui.lines = lines;
		count.setText(
			all.isEmpty()
				? Shared.Texts.WORDS_NONE
				: l.isEmpty()
					? Shared.Texts.WORDS_NONE_WITH.replace("{asked}", asked.trim())
					: l.size() + (l.size() > 1 ? " mots" : " mot")
		);
	}

	private void word(final LearnedCore.Entry e, int least) {
		FrameLayout bin = new FrameLayout(ui.a);
		bin.addView(
			new Ui.Picture(ui.a, Icons.TRASH, ui.dim, ui.px(22)),
			new FrameLayout.LayoutParams(-2, -2, Gravity.CENTER)
		);
		bin.setContentDescription("Oublier « " + e.word + " »");
		ui.press(bin, 0, ui.px(Ui.TARGET / 2));
		LinearLayout r = ui.row(e.word, used(e, least, today()), bin);
		bin.setLayoutParams(new LinearLayout.LayoutParams(ui.px(Ui.TARGET), ui.px(Ui.TARGET)));
		Ui.tap(
			bin,
			new Act() {
				void run() {
					String was = Learned.text(ui.a);
					new Learned(ui.a).forget(e.word);
					done(Shared.Texts.WORDS_FORGOTTEN.replace("{word}", e.word), was);
				}
			}
		);
		Ui.tap(
			r,
			new Act() {
				void run() {
					ask(e.word);
				}
			}
		);
	}

	private static int today() {
		return (int) (System.currentTimeMillis() / DAY_MS);
	}

	/** How often a word was typed, when last, and whether it is offered yet. */
	static String used(LearnedCore.Entry e, int least, int today) {
		int ago = today - e.day;
		return (
			"Écrit " +
			e.times +
			" fois, " +
			(ago <= 0 ? "aujourd’hui" : ago == 1 ? "hier" : "il y a " + ago + " jours") +
			(e.times < least ? Shared.Texts.WORDS_NOT_YET : "")
		);
	}

	/** Asks for a new word, or for another way to write this one. */
	private void ask(final String word) {
		LinearLayout v = new LinearLayout(ui.a),
			column = ui.column();
		v.setOrientation(LinearLayout.VERTICAL);
		v.setPadding(ui.px(20), ui.px(8), ui.px(20), 0);
		ui.into(v);
		final EditText t = ui.field("Mot, par exemple un nom ou un terme de métier", false);
		quiet(t);
		if (word != null) {
			t.setText(word);
			t.setSelection(word.length());
		}
		ui.into(column);
		AlertDialog.Builder d = new AlertDialog.Builder(ui.a)
			.setTitle(word == null ? Shared.Texts.WORDS_ADD : "Corriger « " + word + " »")
			.setView(v)
			.setNegativeButton("Annuler", null)
			.setPositiveButton(
				"Enregistrer",
				new DialogInterface.OnClickListener() {
					public void onClick(DialogInterface x, int w) {
						write(word, t.getText().toString().trim());
					}
				}
			);
		if (word != null) d.setNeutralButton(
			Shared.Texts.WORDS_BAN,
			new DialogInterface.OnClickListener() {
				public void onClick(DialogInterface x, int w) {
					String was = Learned.text(ui.a);
					new Learned(ui.a).ban(word);
					done("« " + word + " » ne sera plus proposé", was);
				}
			}
		);
		d.show();
	}

	private void write(String word, String now) {
		String why = Learned.refusal(now);
		if (why != null) {
			ui.say(why);
			return;
		}
		if (now.equals(word)) return;
		String was = Learned.text(ui.a);
		Learned l = new Learned(ui.a);
		if (word == null) l.add(now, Learned.ADDED);
		else l.rename(word, now);
		l.save();
		done(
			word == null
				? Shared.Texts.WORDS_ADDED.replace("{word}", now)
				: Shared.Texts.WORDS_CHANGED.replace("{word}", word).replace("{now}", now),
			was
		);
	}

	/** The words changed: `was` is what the file held before. */
	private void done(String what, final String was) {
		undo.offer(
			what,
			new Act() {
				void run() {
					try {
						Learned.put(ui.a, was);
					} catch (IOException e) {
						ui.say("Rien n’a changé : " + e.getMessage());
						return;
					}
					host.relearn();
				}
			}
		);
		host.relearn();
	}

	/** The words sent away by a long press. */
	private void banned(List<String> away) {
		if (away.isEmpty()) return;
		ui.card("Jamais proposés", Shared.Texts.WORDS_BANNED_HINT);
		for (final String s : away)
			ui.link(
				s,
				"",
				"Proposer",
				new Act() {
					void run() {
						String was = Learned.text(ui.a);
						new Learned(ui.a).allow(s);
						done(Shared.Texts.WORDS_BACK.replace("{word}", s), was);
					}
				}
			);
	}

	private void files() {
		ui.card("Fichier", "Un mot par ligne, suivi du nombre de fois où il a été écrit.");
		if (!all.isEmpty()) ui.link(
			Shared.Texts.WORDS_EXPORT,
			"Le fichier va là où il est enregistré, hors de l’application",
			"",
			new Act() {
				void run() {
					ui.a.startActivityForResult(
						new Intent(Intent.ACTION_CREATE_DOCUMENT)
							.addCategory(Intent.CATEGORY_OPENABLE)
							.setType("text/plain")
							.putExtra(Intent.EXTRA_TITLE, "mots-appris.txt"),
						EXPORT
					);
				}
			}
		);
		ui.link(
			Shared.Texts.WORDS_READ,
			"Texte simple ; les mots déjà connus restent",
			"",
			new Act() {
				void run() {
					ui.a.startActivityForResult(
						new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("text/*"),
						IMPORT
					);
				}
			}
		);
		if (!all.isEmpty() || Damaged.any(Learned.file(ui.a))) ui.button(
			"Tout oublier",
			false,
			new Act() {
				void run() {
					forgetAll();
				}
			}
		);
	}

	/** Forgets every word, those sent away too. */
	void forgetAll() {
		String was = Learned.text(ui.a);
		if (was.isEmpty() && !Damaged.any(Learned.file(ui.a))) {
			ui.say("Aucun mot appris pour l’instant");
			return;
		}
		Learned.clear(ui.a);
		done("Tous les mots appris sont oubliés", was);
	}

	/** Writes or reads the file the user chose; whether the request was one of this page. */
	boolean chosen(int request, Uri u) throws IOException {
		if (request == EXPORT) {
			OutputStream o = ui.a.getContentResolver().openOutputStream(u);
			if (o == null) throw new IOException("fichier inaccessible");
			try {
				o.write(lines(new Learned(ui.a).all()).getBytes("UTF-8"));
			} finally {
				o.close();
			}
			ui.say("Mots exportés");
		} else if (request == IMPORT) bring(new String(host.read(u), "UTF-8"));
		else return false;
		return true;
	}

	static String lines(List<LearnedCore.Entry> words) {
		StringBuilder b = new StringBuilder();
		for (LearnedCore.Entry e : words) b.append(e.word).append('\t').append(e.times).append('\n');
		return b.toString();
	}

	private void bring(String text) {
		String was = Learned.text(ui.a);
		Learned l = new Learned(ui.a);
		int added = 0,
			left = 0;
		for (String line : text.split("\\r?\\n")) {
			if (line.trim().isEmpty()) continue;
			String[] f = line.split("\t");
			String w = f[0].trim();
			if (added == Learned.MOST_WORDS || Learned.refusal(w) != null) {
				left++;
				continue;
			}
			l.add(w, f.length > 1 ? times(f[1].trim()) : Learned.ADDED);
			added++;
		}
		if (added == 0) {
			ui.say(Shared.Texts.WORDS_READ_NONE);
			return;
		}
		l.save();
		done(
			(added > 1
				? Shared.Texts.WORDS_BROUGHT.replace("{count}", String.valueOf(added))
				: Shared.Texts.WORDS_ONE_BROUGHT) +
				(left == 0
					? ""
					: left == 1
						? Shared.Texts.WORDS_ONE_LEFT
						: Shared.Texts.WORDS_LEFT.replace("{count}", String.valueOf(left))),
			was
		);
	}

	/** A count written by hand may be anything. */
	private static int times(String s) {
		return s.matches("[1-9][0-9]{0,5}") ? Integer.parseInt(s) : Learned.ADDED;
	}
}

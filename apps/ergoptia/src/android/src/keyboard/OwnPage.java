package keyboard;

import android.app.AlertDialog;
import android.content.DialogInterface;
import android.content.Intent;
import android.net.Uri;
import android.text.InputType;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.Switch;
import android.widget.TextView;
import ergopti.hotstrings.Exchange;
import ergopti.hotstrings.Merge;
import ergopti.hotstrings.Outputs;
import ergopti.hotstrings.PersonalFile;
import java.io.IOException;
import java.io.OutputStream;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;

/** The hotstrings of the user: the list, the editor, and the file that goes to a computer or comes from one. */
final class OwnPage {

	/** The requests for a file, apart from those of the other pages. */
	static final int EXPORT = 30, // system-api: a request code is a number of the application's own choice
		IMPORT = 31;
	private static final String ANY = "*/*",
		FILE = "application/octet-stream",
		UTF = "UTF-8";
	/** The answers about an abbreviation that both have, in the order of Merge.Choice. */
	private static final String[] ANSWERS = { Shared.Texts.OWN_KEEP, Shared.Texts.OWN_REPLACE, Shared.Texts.OWN_NEITHER };

	private final Ui ui;
	/** Draws the page again. */
	private final Act again;
	private final BackupPage.Host host;

	OwnPage(Ui ui, Act again, BackupPage.Host host) {
		this.ui = ui;
		this.again = again;
		this.host = host;
	}

	void draw() {
		ui.card(Shared.Texts.OWN_TITLE, Shared.Texts.OWN_INTRO);
		final List<Exchange.Entry> all = Mine.read(Store.mine(ui.a));
		for (int i = 0; i < all.size(); i++) {
			final int n = i;
			ui.link(
				all.get(i).trigger,
				line(all.get(i).output),
				"",
				new Act() {
					void run() {
						edit(n);
					}
				}
			);
		}
		ui.button(
			Shared.Texts.OWN_ADD,
			true,
			new Act() {
				void run() {
					edit(-1);
				}
			}
		);
		ui.link(
			Shared.Texts.OWN_READ,
			Shared.Texts.OWN_READ_HINT,
			"",
			new Act() {
				void run() {
					ui.a.startActivityForResult(
						new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType(ANY),
						IMPORT
					);
				}
			}
		);
		if (!all.isEmpty()) ui.link(
			Shared.Texts.OWN_WRITE,
			Shared.Texts.OWN_WRITE_HINT,
			"",
			new Act() {
				void run() {
					ui.a.startActivityForResult(
						new Intent(Intent.ACTION_CREATE_DOCUMENT)
							.addCategory(Intent.CATEGORY_OPENABLE)
							.setType(FILE)
							.putExtra(Intent.EXTRA_TITLE, Shared.Tuning.EXCHANGE_FILE),
						EXPORT
					);
				}
			}
		);
	}

	/** A text on one line. */
	private static String line(String text) {
		return text.replace("\n", " ⏎ ");
	}

	private void keep(List<Exchange.Entry> all) {
		ui.prefs.edit().putString("mine", Mine.write(all)).apply();
		again.run();
	}

	private LinearLayout column() {
		LinearLayout v = new LinearLayout(ui.a);
		v.setOrientation(LinearLayout.VERTICAL);
		v.setPadding(ui.px(20), ui.px(8), ui.px(20), 0);
		ui.begin(v);
		return v;
	}

	// ----- The editor -----

	/** Adds a hotstring, or changes the one at `n`. */
	private void edit(final int n) {
		final List<Exchange.Entry> all = Mine.read(Store.mine(ui.a));
		final Exchange.Entry before = n < 0 ? new Exchange.Entry("", "") : all.get(n);
		LinearLayout v = column();
		final EditText trigger = ui.field(Shared.Texts.OWN_TRIGGER, false),
			output = ui.field(Shared.Texts.OWN_OUTPUT, true);
		trigger.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);
		trigger.setText(before.trigger);
		output.setText(before.output);
		final Switch last = ui.toggle(Shared.Texts.OWN_FINAL, Shared.Texts.OWN_FINAL_HINT, before.isFinal(), null);
		AlertDialog.Builder d = new AlertDialog.Builder(ui.a)
			.setTitle(n < 0 ? Shared.Texts.OWN_NEW : Shared.Texts.OWN_CHANGE)
			.setView(v)
			.setNegativeButton("Annuler", null)
			.setPositiveButton(
				"Enregistrer",
				new DialogInterface.OnClickListener() {
					public void onClick(DialogInterface x, int w) {
						Exchange.Entry now = before.changed(
							trigger.getText().toString(),
							output.getText().toString(),
							last.isChecked()
						);
						if (now == null) {
							ui.say(Shared.Texts.OWN_NEEDS_BOTH);
							return;
						}
						if (n < 0) all.add(now);
						else all.set(n, now);
						keep(all);
					}
				}
			);
		if (n >= 0) d.setNeutralButton(
			"Supprimer",
			new DialogInterface.OnClickListener() {
				public void onClick(DialogInterface x, int w) {
					all.remove(n);
					keep(all);
				}
			}
		);
		d.show();
	}

	// ----- The file -----

	/** Writes or reads the file the user chose; whether the request was one of this page. */
	boolean chosen(int request, Uri u) {
		if (request == IMPORT) bring(u);
		else if (request == EXPORT) give(u);
		else return false;
		return true;
	}

	private void give(Uri u) {
		try {
			OutputStream o = ui.a.getContentResolver().openOutputStream(u);
			if (o == null) throw new IOException("fichier inaccessible");
			try {
				o.write(Exchange.write(Mine.read(Store.mine(ui.a)), Shared.Tuning.EXCHANGE_HEADER).getBytes(UTF));
			} finally {
				o.close();
			}
			ui.say(Shared.Texts.OWN_WRITTEN);
		} catch (IOException e) {
			ui.say(Shared.Texts.OWN_UNWRITTEN.replace("{why}", String.valueOf(e.getMessage())));
		}
	}

	private void bring(Uri u) {
		Exchange file;
		try {
			file = Exchange.read(
				new String(host.read(u), UTF),
				Shared.Tuning.EXCHANGE_USUAL_PRIORITY,
				Shared.Tuning.EXCHANGE_MOST_PRIORITY,
				new Outputs(
					Shared.Tuning.EXCHANGE_KEY_NAMES,
					Shared.Tuning.EXCHANGE_KEY_TEXTS,
					Shared.Tuning.EXCHANGE_MOST_TIMES,
					Shared.Tuning.EXCHANGE_CODE_DIGITS
				)
			);
		} catch (IOException e) {
			ui.say(Shared.Texts.OWN_UNREAD.replace("{why}", String.valueOf(e.getMessage())));
			return;
		} catch (PersonalFile.Damaged e) {
			ui.say(Shared.Texts.OWN_DAMAGED.replace("{line}", e.getMessage()));
			return;
		}
		ask(new Merge(Mine.read(Store.mine(ui.a)), file.entries), file.left);
	}

	/** Shows what the file brings and what it leaves, and asks about what both have, before anything changes. */
	private void ask(final Merge merge, List<Exchange.Left> left) {
		LinearLayout v = column();
		ui.note(
			counted(merge.added.size(), Shared.Texts.OWN_ADDED_NONE, Shared.Texts.OWN_ADDED_ONE, Shared.Texts.OWN_ADDED)
		);
		if (merge.same > 0) ui.note(counted(merge.same, "", Shared.Texts.OWN_SAME_ONE, Shared.Texts.OWN_SAME));
		final List<Merge.Choice> answers = new ArrayList<Merge.Choice>(
			Collections.nCopies(merge.asked.size(), Merge.Choice.KEEP)
		);
		if (!answers.isEmpty()) questions(merge, answers);
		if (!left.isEmpty()) {
			ui.card(Shared.Texts.OWN_LEFT);
			StringBuilder b = new StringBuilder();
			for (Exchange.Left l : left) b.append(b.length() == 0 ? "" : "\n").append(why(l.why).replace("{name}", l.name));
			ui.note(b.toString());
		}
		ScrollView s = new ScrollView(ui.a);
		s.addView(v);
		AlertDialog.Builder d = new AlertDialog.Builder(ui.a).setTitle(Shared.Texts.OWN_READ_TITLE).setView(s);
		if (merge.added.isEmpty() && answers.isEmpty()) d.setPositiveButton("Fermer", null);
		else d.setNegativeButton("Annuler", null).setPositiveButton(
			Shared.Texts.OWN_TAKE,
			new DialogInterface.OnClickListener() {
				public void onClick(DialogInterface x, int w) {
					keep(merge.result(answers));
					ui.say(Shared.Texts.OWN_DONE);
				}
			}
		);
		d.show();
	}

	/** One line for each abbreviation both have, with its answer, and one that answers for all. */
	private void questions(Merge merge, final List<Merge.Choice> answers) {
		ui.card(Shared.Texts.OWN_ASKED, Shared.Texts.OWN_ASKED_HINT);
		final List<TextView> shown = new ArrayList<TextView>();
		if (answers.size() > 1) ui.link(
			Shared.Texts.OWN_ALL,
			"",
			"",
			new Act() {
				void run() {
					choose(Shared.Texts.OWN_ALL, shown, answers, 0, answers.size());
				}
			}
		);
		for (int i = 0; i < answers.size(); i++) {
			final int n = i;
			final Merge.Clash clash = merge.asked.get(i);
			shown.add(
				ui.link(
					clash.mine.trigger,
					clash.mine.output.equals(clash.theirs.output)
						? Shared.Texts.OWN_BOTH_ALIKE
						: Shared.Texts.OWN_ON_PHONE.replace("{text}", line(clash.mine.output)) +
								"\n" +
								Shared.Texts.OWN_ON_COMPUTER.replace("{text}", line(clash.theirs.output)),
					ANSWERS[0],
					new Act() {
						void run() {
							choose(clash.mine.trigger, shown, answers, n, n + 1);
						}
					}
				)
			);
		}
	}

	/** Asks for one answer, which the questions from `from` to `end` take. */
	private void choose(
		String title,
		final List<TextView> shown,
		final List<Merge.Choice> answers,
		final int from,
		final int end
	) {
		ui.pick(
			title,
			ANSWERS,
			end - from == 1 ? answers.get(from).ordinal() : -1,
			new DialogInterface.OnClickListener() {
				public void onClick(DialogInterface d, int at) {
					for (int i = from; i < end; i++) {
						answers.set(i, Merge.Choice.values()[at]);
						shown.get(i).setText(ANSWERS[at]);
					}
					d.dismiss();
				}
			}
		);
	}

	private static String counted(int count, String none, String one, String several) {
		return count == 0 ? none : count == 1 ? one : several.replace("{count}", String.valueOf(count));
	}

	private static String why(Exchange.Why why) {
		switch (why) {
			case ACTION:
				return Shared.Texts.OWN_LEFT_ACTION;
			case KEY:
				return Shared.Texts.OWN_LEFT_KEY;
			case TEMPLATE:
				return Shared.Texts.OWN_LEFT_TEMPLATE;
			case OFF:
				return Shared.Texts.OWN_LEFT_OFF;
			case EMPTY:
				return Shared.Texts.OWN_LEFT_EMPTY;
			case TWICE:
				return Shared.Texts.OWN_LEFT_TWICE;
			default:
				return Shared.Texts.OWN_LEFT_LINE;
		}
	}
}

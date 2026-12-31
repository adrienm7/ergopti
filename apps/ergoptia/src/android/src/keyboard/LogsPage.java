package keyboard;

import android.app.Activity;
import android.content.ActivityNotFoundException;
import android.content.ClipData;
import android.content.Intent;
import android.net.Uri;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.time.Instant;
import java.time.LocalDateTime;
import java.time.ZoneId;
import java.time.format.DateTimeFormatter;
import java.util.Locale;

/** The page of the logs: what is kept, the button that gives them to an application the user picks, and the one that erases them. */
final class LogsPage {

	static final String MIME = "application/gzip";
	/** The name the computers give to their logs too, in their own archive. */
	private static final String NAME = "Ergopti-logs_";
	private static final DateTimeFormatter STAMP = DateTimeFormatter.ofPattern("yyyy-MM-dd_HH-mm-ss", Locale.ROOT),
		DAY = DateTimeFormatter.ofPattern("EEEE d MMMM", Locale.FRANCE);

	private LogsPage() {}

	/** Whether this is the name of a file of logs ready to leave. */
	static boolean names(String file) {
		return file.matches(NAME + "[0-9_-]+\\.jsonl\\.gz");
	}

	/** What the menu says of them. */
	static String summary() {
		return Trace.now == null ? Shared.Texts.LOGS_SUMMARY_OFF : Shared.Texts.LOGS_SUMMARY_ON.replace("{day}", last());
	}

	/** What the menu and the page say while the detailed logs are on. */
	static String sign() {
		return Shared.Texts.LOGS_ON.replace("{day}", last());
	}

	private static String last() {
		return LocalDateTime.ofInstant(Instant.ofEpochMilli(Logger.now().until()), ZoneId.systemDefault()).format(DAY);
	}

	static void rows(final Ui ui, final Act again) {
		final LogFiles files = Logger.now().files;
		if (Trace.now != null) ui.note(sign());
		long all = 0;
		for (LogFiles.Kind k : LogFiles.Kind.values()) all += files.size(k);
		ui.row(
			Shared.Texts.LOGS_SIZE,
			"",
			ui.text(all == 0 ? Shared.Texts.LOGS_EMPTY : ClipSafe.shown(all), Shared.Tuning.STATS_VALUE, ui.ink, false)
		);
		if (files.size(LogFiles.Kind.DETAILED) > 0) ui.note(Shared.Texts.LOGS_WARNING);
		ui.button(
			Shared.Texts.LOGS_SEND,
			true,
			new Act() {
				void run() {
					send(ui);
				}
			}
		);
		ui.button(
			Shared.Texts.LOGS_FORGET,
			false,
			new Act() {
				void run() {
					forget(ui, again);
				}
			}
		);
		ui.card(Shared.Texts.LOGS_KEPT);
		ui.note(Shared.Texts.LOGS_PLAIN.replace("{days}", String.valueOf(Shared.Tuning.LOGS_DAYS)));
		ui.note(Shared.Texts.LOGS_DETAILED);
		ui.note(Shared.Texts.LOGS_STAYS);
	}

	/** Makes one file of them away from the screen, then lets the user choose who gets it. */
	private static void send(final Ui ui) {
		final Logger j = Logger.now();
		j.later(
			new Runnable() {
				public void run() {
					final File to = new File(ui.a.getCacheDir(), NAME + LocalDateTime.now().format(STAMP) + LogFiles.END);
					try {
						old(ui.a);
						try (FileOutputStream out = new FileOutputStream(to)) {
							j.export(out);
						}
					} catch (IOException e) {
						Logger.warn("logs", "Logs not gathered", e);
						said(ui, Shared.Texts.LOGS_FAILED);
						return;
					}
					ui.a.runOnUiThread(
						new Runnable() {
							public void run() {
								give(ui.a, to);
							}
						}
					);
				}
			}
		);
	}

	private static void give(Activity a, File f) {
		Uri u = Partage.uri(a, f);
		Intent i = new Intent(Intent.ACTION_SEND)
			.setType(MIME)
			.putExtra(Intent.EXTRA_STREAM, u)
			.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
		// The right to read goes with the clip data through the page that chooses the application.
		i.setClipData(ClipData.newRawUri("", u));
		try {
			a.startActivity(Intent.createChooser(i, Shared.Texts.LOGS_SEND));
		} catch (ActivityNotFoundException e) {
			Logger.warn("logs", "No application takes the logs", e);
		}
	}

	private static void forget(final Ui ui, final Act again) {
		final Logger j = Logger.now();
		j.later(
			new Runnable() {
				public void run() {
					try {
						j.forget();
						old(ui.a);
					} catch (IOException e) {
						Logger.warn("logs", "Logs not erased", e);
						said(ui, Shared.Texts.LOGS_FAILED);
						return;
					}
					said(ui, Shared.Texts.LOGS_FORGOTTEN);
					ui.a.runOnUiThread(
						new Runnable() {
							public void run() {
								again.run();
							}
						}
					);
				}
			}
		);
	}

	private static void said(final Ui ui, final String what) {
		ui.a.runOnUiThread(
			new Runnable() {
				public void run() {
					ui.say(what);
				}
			}
		);
	}

	/** Erases the files given before: each held a copy of the logs. */
	private static void old(Activity a) throws IOException {
		File[] files = a.getCacheDir().listFiles();
		if (files == null) return;
		for (File f : files) if (names(f.getName()) && !f.delete()) throw new IOException(f.getName() + " not deleted");
	}
}

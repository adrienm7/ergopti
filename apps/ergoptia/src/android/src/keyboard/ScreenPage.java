package keyboard;

import android.app.AlertDialog;
import android.content.ActivityNotFoundException;
import android.content.DialogInterface;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.net.Uri;
import android.provider.Settings;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.TimeUnit;

/** The time in each application, in the settings: Android's permission in one touch, then today and the last days. */
final class ScreenPage {

	private static final long MINUTE_MS = TimeUnit.MINUTES.toMillis(1),
		HOUR_MIN = TimeUnit.HOURS.toMinutes(1);

	private ScreenPage() {}

	static void rows(final Ui ui, long now, final Act again) {
		if (!ScreenLog.allowed(ui.a)) {
			ui.note(Shared.Texts.SCREEN_TIME_ABOUT);
			ui.button(
				Shared.Texts.SCREEN_TIME_ALLOW,
				true,
				new Act() {
					void run() {
						allow(ui);
					}
				}
			);
			ui.note(Shared.Texts.SCREEN_TIME_ALLOW_HOW);
			return;
		}
		if (ScreenLog.due(ui.a, now)) ScreenJob.soon(
			ui.a,
			new Runnable() {
				public void run() {
					ui.a.runOnUiThread(
						new Runnable() {
							public void run() {
								if (!ui.a.isDestroyed()) again.run();
							}
						}
					);
				}
			}
		);
		period(ui, Shared.Texts.SCREEN_TIME_TODAY, Shared.ScreenTime.TODAY, now, again);
		period(ui, Shared.Texts.SCREEN_TIME_WEEK, Shared.ScreenTime.WEEK_DAYS, now, again);
		hidden(ui, again);
		forget(ui, now, again);
	}

	/** Android's own page for this application, or its list where a maker's phone does not open one. */
	private static void allow(Ui ui) {
		Intent list = new Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS);
		try {
			ui.a.startActivity(new Intent(list).setData(Uri.fromParts("package", ui.a.getPackageName(), null)));
		} catch (ActivityNotFoundException e) {
			ui.a.startActivity(list);
		}
	}

	private static void period(final Ui ui, String title, int days, long now, final Act again) {
		Map<String, Long> sums = ScreenLog.sums(ui.a, days, now);
		long all = 0;
		for (long ms : sums.values()) all += ms;
		ui.card(title + " : " + time(all));
		if (sums.isEmpty()) ui.note(Shared.Texts.SCREEN_TIME_NONE);
		PackageManager p = ui.a.getPackageManager();
		int left = Shared.ScreenTime.LISTED;
		for (Map.Entry<String, Long> e : sums.entrySet()) {
			if (left-- == 0) break;
			final String app = e.getKey(),
				name = ScreenLog.name(p, app);
			ui.link(
				name,
				"",
				time(e.getValue()),
				new Act() {
					void run() {
						hide(ui, app, name, again);
					}
				}
			);
		}
	}

	private static void hide(final Ui ui, final String app, String name, final Act again) {
		sure(
			ui,
			Shared.Texts.SCREEN_TIME_HIDE.replace("{app}", name),
			Shared.Texts.SCREEN_TIME_HIDE_HOW,
			Shared.Texts.SCREEN_TIME_HIDE_YES,
			new Act() {
				void run() {
					ScreenLog.hide(ui.a, app, true);
					again.run();
				}
			}
		);
	}

	private static void hidden(final Ui ui, final Act again) {
		Set<String> hidden = ScreenLog.hidden(ui.a);
		if (hidden.isEmpty()) return;
		ui.card(Shared.Texts.SCREEN_TIME_HIDDEN);
		for (final String app : hidden)
			ui.link(
				ScreenLog.name(ui.a.getPackageManager(), app),
				"",
				Shared.Texts.SCREEN_TIME_COUNT_AGAIN,
				new Act() {
					void run() {
						ScreenLog.hide(ui.a, app, false);
						again.run();
					}
				}
			);
	}

	private static void forget(final Ui ui, final long now, final Act again) {
		ui.button(
			Shared.Texts.SCREEN_TIME_FORGET,
			false,
			new Act() {
				void run() {
					sure(
						ui,
						Shared.Texts.SCREEN_TIME_FORGET,
						Shared.Texts.SCREEN_TIME_FORGET_HOW,
						Shared.Texts.SCREEN_TIME_FORGET_YES,
						new Act() {
							void run() {
								ScreenLog.forget(ui.a, now);
								again.run();
							}
						}
					);
				}
			}
		);
	}

	/** Asks before what cannot be undone. */
	private static void sure(Ui ui, String title, String what, String yes, final Act then) {
		new AlertDialog.Builder(ui.a)
			.setTitle(title)
			.setMessage(what)
			.setNegativeButton("Annuler", null)
			.setPositiveButton(
				yes,
				new DialogInterface.OnClickListener() {
					public void onClick(DialogInterface d, int i) {
						then.run();
					}
				}
			)
			.show();
	}

	/** « 2 h 05 min », « 12 min », « < 1 min ». */
	static String time(long ms) {
		long min = ms / MINUTE_MS;
		if (min >= HOUR_MIN) return min / HOUR_MIN + " h " + (min % HOUR_MIN < 10 ? "0" : "") + (min % HOUR_MIN) + " min";
		return min == 0 && ms > 0 ? "< 1 min" : min + " min";
	}
}

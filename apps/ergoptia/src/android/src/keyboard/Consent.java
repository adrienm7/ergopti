package keyboard;

import android.app.Activity;
import android.app.AlertDialog;
import android.app.NotificationManager;
import android.content.Context;
import android.content.DialogInterface;
import android.content.Intent;
import android.content.SharedPreferences;
import android.os.Build;
import android.provider.Settings;

/**
 * The permission to notify: asked when the user turns on the first thing that needs it, after a sentence that says why. A
 * refusal turns that thing off again and is remembered: from then on, only the page of Android itself can change it.
 */
final class Consent {

	static final String PERMISSION = "android.permission.POST_NOTIFICATIONS"; // system-api: a name of Android 13
	/** The request, apart from those of the other pages. */
	static final int ASKED = 30; // system-api: the number of a request, for Android
	/** Whether the user refused; this phone's alone. */
	static final String REFUSED = "noticeRefused"; // local-state: an answer given to this phone

	/** What the page does around it. */
	interface Page {
		/** The switches are drawn again. */
		void again();

		/** Whether a file of settings is being read: it turns things on that nobody touched. */
		boolean imports();
	}

	private final Activity a;
	private final SharedPreferences prefs;
	private final Page page;
	/** What was just turned on and waits for the answer. */
	private String waits;

	Consent(Activity a, Page page) {
		this.a = a;
		this.page = page;
		prefs = Store.prefs(a);
	}

	static boolean given(Context c) {
		return ((NotificationManager) c.getSystemService(Context.NOTIFICATION_SERVICE)).areNotificationsEnabled();
	}

	/** Whether this setting shows notifications. */
	static boolean concerns(String key) {
		if (StatusSpeed.ON.equals(key)) return true;
		for (String id : Shared.Notices.KINDS_ID) if (id.equals(key)) return true;
		return false;
	}

	/** A setting changed: asks for the permission when it needs it. */
	void changed(String key) {
		if (key == null || !concerns(key) || !prefs.getBoolean(key, false)) return;
		if (StatusSpeed.ON.equals(key)) StatusSpeed.dismissed = false;
		if (given(a) || page.imports()) return;
		if (Build.VERSION.SDK_INT < 33 || prefs.getBoolean(REFUSED, false)) {
			// Android would not even ask: the page says so, with the way to its own settings.
			back(key);
			return;
		}
		ask(key);
	}

	/** Says why, then has Android ask. */
	private void ask(String key) {
		waits = key;
		new AlertDialog.Builder(a)
			.setMessage(Shared.Texts.NOTICES_WHY)
			.setPositiveButton(
				Shared.Texts.NOTICES_GO,
				new DialogInterface.OnClickListener() {
					public void onClick(DialogInterface d, int which) {
						a.requestPermissions(new String[] { PERMISSION }, ASKED);
					}
				}
			)
			.setNegativeButton(
				Shared.Texts.NOTICES_LATER,
				new DialogInterface.OnClickListener() {
					public void onClick(DialogInterface d, int which) {
						back(waits);
					}
				}
			)
			.setOnCancelListener(
				new DialogInterface.OnCancelListener() {
					public void onCancel(DialogInterface d) {
						back(waits);
					}
				}
			)
			.show();
	}

	private void back(String key) {
		if (key != null) prefs.edit().putBoolean(key, false).apply();
		waits = null;
		page.again();
	}

	/** The answer of Android. */
	void answered() {
		if (given(a)) {
			prefs.edit().remove(REFUSED).apply();
			waits = null;
			return;
		}
		prefs.edit().putBoolean(REFUSED, true).apply();
		back(waits);
	}

	/** Whether something that shows notifications is on. */
	private boolean wanted() {
		if (prefs.getBoolean(StatusSpeed.ON, Shared.Defaults.STATUS_SPEED)) return true;
		return !Told.on(a).isEmpty();
	}

	/**
	 * What the page says when nothing can show, with the way to change it: Android refuses, or a file of settings turned
	 * something on and nobody was asked.
	 */
	void rows(Ui ui) {
		if (given(a)) return;
		if (Build.VERSION.SDK_INT >= 33 && !prefs.getBoolean(REFUSED, false)) {
			if (wanted()) ui.link(
				Shared.Texts.NOTICES_ACCESS,
				Shared.Texts.NOTICES_MISSING,
				"",
				new Act() {
					void run() {
						ask(null);
					}
				}
			);
			return;
		}
		ui.link(
			Shared.Texts.NOTICES_ALLOW,
			Shared.Texts.NOTICES_REFUSED,
			"",
			new Act() {
				void run() {
					a.startActivity(
						new Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(
							Settings.EXTRA_APP_PACKAGE,
							a.getPackageName()
						)
					);
				}
			}
		);
	}
}

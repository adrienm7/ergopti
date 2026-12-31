package keyboard;

import android.Manifest;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.content.pm.ResolveInfo;
import android.database.Cursor;
import android.os.SystemClock;
import android.provider.ContactsContract;
import android.util.Log;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;

/**
 * The names of the contacts and of the installed applications, as words the keyboard knows: offered from their first
 * letters, and never called a mistake. The contacts are off until the user turns them on, for Android asks first. They
 * are read from Android into the memory of the keyboard and written nowhere: turned off, they are gone.
 */
final class Names {

	static final String CONTACTS = "nameContacts",
		APPS = "nameApps",
		/** Whether the user was asked for the contacts once, and answered. */
		ASKED = "nameContactsAsked",
		PERMISSION = Manifest.permission.READ_CONTACTS;
	/** The letters from which a name is offered. */
	private static final int SHORTEST = 2;
	/** More contacts than anyone has: a shared address book may hold a whole company. */
	private static final int MOST = 20000;
	/** A contact added meanwhile is known after this long at most. */
	private static final long FRESH_MS = 3600000;
	private static final char LAST = '\uffff';

	/** Each name by its letters without case or accents, and how many contacts or applications bear it. */
	private final TreeMap<String, Map<String, Integer>> all = new TreeMap<String, Map<String, Integer>>();

	/** Whether the contacts may be read: the user asked for it, and Android agreed. */
	static boolean contacts(Context c) {
		return (
			Store.prefs(c).getBoolean(CONTACTS, Shared.Defaults.NAME_CONTACTS) &&
			c.checkSelfPermission(PERMISSION) == PackageManager.PERMISSION_GRANTED
		);
	}

	private static boolean apps(Context c) {
		return Store.prefs(c).getBoolean(APPS, Shared.Defaults.NAME_APPS);
	}

	boolean isEmpty() {
		return all.isEmpty();
	}

	/** Keeps each word of a name, as it is written there; numbers and initials are none. */
	void add(String name) {
		int i = 0;
		while (i < name.length()) {
			int from = i;
			while (i < name.length() && Learned.inside(name.charAt(i))) i++;
			if (i > from) word(Learned.last(name.substring(from, i)));
			i++;
		}
	}

	private void word(String w) {
		while (!w.isEmpty() && !Character.isLetterOrDigit(w.charAt(w.length() - 1))) w = w.substring(0, w.length() - 1);
		if (w.length() < SHORTEST) return;
		for (int i = 0; i < w.length(); i++) if (Character.isDigit(w.charAt(i))) return;
		String k = Words.fold(w);
		Map<String, Integer> as = all.get(k);
		if (as == null) all.put(k, (as = new HashMap<String, Integer>()));
		Integer n = as.get(w);
		as.put(w, n == null ? 1 : n + 1);
	}

	/** Every name, those that most contacts bear first among the same letters. */
	List<String> each() {
		List<String> r = new ArrayList<String>();
		for (final Map<String, Integer> as : all.values()) {
			List<String> same = new ArrayList<String>(as.keySet());
			Collections.sort(
				same,
				new Comparator<String>() {
					public int compare(String a, String b) {
						return as.get(b).compareTo(as.get(a));
					}
				}
			);
			r.addAll(same);
		}
		return r;
	}

	/** Whether this is a name, whatever its case and its accents. */
	boolean has(String word) {
		return !all.isEmpty() && all.containsKey(Words.fold(word));
	}

	/** The names that begin like this, those that most contacts bear first, then the shortest. */
	List<String> suggest(String typed) {
		if (all.isEmpty() || typed.length() < SHORTEST) return Collections.emptyList();
		String k = Words.fold(typed);
		final Map<String, Integer> found = new HashMap<String, Integer>();
		for (Map<String, Integer> as : all.subMap(k, k + LAST).values()) found.putAll(as);
		found.remove(typed);
		List<String> r = new ArrayList<String>(found.keySet());
		Collections.sort(
			r,
			new Comparator<String>() {
				public int compare(String a, String b) {
					int by = found.get(b).compareTo(found.get(a));
					if (by == 0) by = a.length() - b.length();
					return by == 0 ? a.compareTo(b) : by;
				}
			}
		);
		return r;
	}

	/** Reads what the user chose. Never called on the main thread. */
	static Names read(Context c) {
		Names n = new Names();
		if (contacts(c)) n.readContacts(c);
		if (apps(c)) n.readApps(c);
		return n;
	}

	private void readContacts(Context c) {
		Cursor q = null;
		try {
			q = c
				.getContentResolver()
				.query(
					ContactsContract.Contacts.CONTENT_URI,
					new String[] { ContactsContract.Contacts.DISPLAY_NAME_PRIMARY },
					null,
					null,
					null
				);
			for (int i = 0; q != null && i < MOST && q.moveToNext(); i++) {
				String name = q.getString(0);
				// Without a name, a contact is shown by its address or its number.
				if (name != null && name.indexOf('@') < 0) add(name);
			}
		} catch (SecurityException e) {
			// The right was taken back meanwhile. The message may name a contact: only the fact is written.
			Log.w("Clavier", "contacts not readable");
		} finally {
			if (q != null) q.close();
		}
	}

	private void readApps(Context c) {
		PackageManager p = c.getPackageManager();
		Intent opened = new Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER);
		for (ResolveInfo i : p.queryIntentActivities(opened, 0)) add(String.valueOf(i.loadLabel(p)));
	}

	/** Holds the names of a keyboard, read again on a thread of their own when they are too old. */
	static final class Reader {

		private final Context c;
		private volatile Names names = new Names();
		private long at;
		/** The reading whose names count, or null while none is wanted: one that ends too late brings nothing back. */
		private Object last;

		Reader(Context c) {
			this.c = c;
		}

		Names names() {
			return names;
		}

		/** Reads them if they are wanted and not fresh; a setting that changed asks for it at once. */
		synchronized void refresh(boolean changed) {
			SharedPreferences p = Store.prefs(c);
			if (!p.getBoolean(CONTACTS, Shared.Defaults.NAME_CONTACTS) && !p.getBoolean(APPS, Shared.Defaults.NAME_APPS)) {
				names = new Names();
				last = null;
				return;
			}
			long now = SystemClock.elapsedRealtime();
			if (last != null && !changed && now - at < FRESH_MS) return;
			at = now;
			final Object mine = (last = new Object());
			new Thread("names") {
				@Override
				public void run() {
					ended(mine, read(c));
				}
			}.start();
		}

		synchronized void ended(Object reading, Names found) {
			if (reading == last) names = found;
		}
	}
}

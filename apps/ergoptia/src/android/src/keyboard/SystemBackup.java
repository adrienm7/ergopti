package keyboard;

import android.app.backup.BackupAgent;
import android.app.backup.BackupDataInput;
import android.app.backup.BackupDataOutput;
import android.app.backup.FullBackupDataOutput;
import android.content.Context;
import android.content.SharedPreferences;
import android.os.Build;
import android.os.ParcelFileDescriptor;
import android.util.Log;
import java.io.File;
import java.io.IOException;
import java.util.ArrayList;
import java.util.Iterator;
import java.util.List;
import java.util.Map;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * What the backups of Android take, to the cloud or straight to another phone. Android sends nothing at all past its limit,
 * so the files go in the order of what cannot be made again, and the first that does not fit stays. What was typed or
 * copied goes to the cloud only when the phone encrypts it. Private copies never go: their key lives in this phone alone.
 */
public final class SystemBackup extends BackupAgent {

	/** The setting; without it, a backup holds that choice and nothing else. */
	static final String ON = "systemBackup";
	/** Where the settings travel: their own file also holds the keys of the sites, which are secrets. */
	private static final String FILE = "sauvegarde.json",
		SETTINGS = "settings",
		SCREEN = "temps-ecran.db";
	/** The other files of numbers, each text by its name. */
	private static final String[] NUMBERS = { Stats.FILE, Aims.FILE };
	/** Where Android does not tell how much it takes, the limit its documentation gives. */
	private static final long USUAL_LIMIT = 25L << 20; // system-api: Auto Backup keeps 25 MB per app and user
	/** What Android writes around a file and at the start of a backup, both rounded up. */
	private static final int AROUND = 4096, // system-api: the headers and the filling of a tar entry
		START = 256 << 10;

	private FullBackupDataOutput out;
	private long left;

	@Override
	public void onBackup(ParcelFileDescriptor before, BackupDataOutput to, ParcelFileDescriptor after) {
		throw new UnsupportedOperationException("whole files only");
	}

	@Override
	public void onRestore(BackupDataInput from, int version, ParcelFileDescriptor after) {
		throw new UnsupportedOperationException("whole files only");
	}

	/** Called twice for each backup: Android measures first, then takes. */
	@Override
	public void onFullBackup(FullBackupDataOutput to) throws IOException {
		int how = Build.VERSION.SDK_INT < Build.VERSION_CODES.P ? 0 : to.getTransportFlags();
		boolean near = (how & FLAG_DEVICE_TO_DEVICE_TRANSFER) != 0;
		out = to;
		left = (to.getQuota() > 0 ? to.getQuota() : near ? Long.MAX_VALUE : USUAL_LIMIT) - START;
		boolean on = Store.prefs(this).getBoolean(ON, Shared.Defaults.SYSTEM_BACKUP);
		boolean safe = near || (how & FLAG_CLIENT_SIDE_ENCRYPTION_ENABLED) != 0;
		File settings = staged(this);
		try {
			Store.write(settings, write(this, on, safe));
			take(settings);
		} catch (JSONException e) {
			throw new IOException("settings", e);
		} finally {
			if (!settings.delete()) Log.w("Clavier", "settings of the backup not deleted");
		}
		if (!on) return;
		for (File f : Store.imported(this).listFiles()) if (f.getName().endsWith(".json")) take(f);
		if (safe) typed();
		take(EmojiStyle.own(this));
	}

	/** What the user wrote, copied or chose among their pictures, the smallest and the dearest first. */
	private void typed() {
		take(Learned.file(this));
		screen();
		boolean copies = take(Clips.file(this));
		take(Fond.file(this));
		if (take(Memes.list(this))) for (Memes.Meme m : Memes.all(this)) take(Memes.file(this, m), Memes.small(this, m));
		if (copies) try {
			for (Clips.Clip k : ClipFile.read(Clips.file(this)))
				if (!k.picture.isEmpty()) take(Clips.picture(this, k), Clips.thumbnail(this, k));
		} catch (IOException e) {
			Log.w("Clavier", "pictures left out of the backup: " + e.getClass().getSimpleName());
		}
	}

	/** The time in each application, which says as much about someone as what they write. */
	private void screen() {
		File copy = new File(getFilesDir(), SCREEN);
		try {
			if (ScreenLog.copy(this, copy)) take(copy);
		} catch (IOException e) {
			Log.w("Clavier", "screen time left out of the backup: " + e.getClass().getSimpleName());
		} finally {
			if (copy.exists() && !copy.delete()) Log.w("Clavier", "screen time of the backup not deleted");
		}
	}

	/** Gives these files to Android together, or none when they do not fit; whether they went. */
	private boolean take(File... files) {
		long all = 0;
		for (File f : files) all += f.length() + AROUND;
		if (!files[0].isFile() || Sealed.is(files[0]) || all > left) return false;
		left -= all;
		for (File f : files) if (f.isFile()) fullBackupFile(f, out);
		return true;
	}

	/** A limit lower than the one it told: the backup made before stays, and Android tries again. */
	@Override
	public void onQuotaExceeded(long held, long limit) {
		Log.w("Clavier", "backup of " + held + " bytes refused, limit " + limit);
	}

	// ----- The settings -----

	private static File staged(Context c) {
		return new File(c.getFilesDir(), FILE);
	}

	/** The settings and the numbers in one text; the choice alone when the backup is refused. */
	private static String write(Context c, boolean on, boolean safe) throws JSONException {
		JSONObject o = new JSONObject(),
			kept = new JSONObject();
		if (on) {
			for (Map.Entry<String, ?> e : Store.prefs(c).getAll().entrySet())
				if (follows(e.getKey(), e.getValue(), safe)) kept.put(e.getKey(), e.getValue());
			for (String n : NUMBERS) o.put(n, new JSONObject(c.getSharedPreferences(n, MODE_PRIVATE).getAll()));
		} else kept.put(ON, false);
		return o.put(SETTINGS, kept).toString();
	}

	/** Whether a setting goes to another phone: not the keys of the sites, nor the moments of this one. */
	private static boolean follows(String name, Object value, boolean safe) {
		return (
			!name.startsWith(Web.KEY) &&
			!(value instanceof Long) &&
			(safe || !name.equals(Mails.KNOWN)) &&
			Known.takes(name, value)
		);
	}

	/** Puts what came where the keyboard reads it. No keyboard is open yet: Android restores before the first opening. */
	@Override
	public void onRestoreFinished() {
		File came = staged(this);
		if (came.isFile()) {
			try {
				read(this, Store.json(Store.text(came)));
			} catch (JSONException e) {
				Log.e("Clavier", "settings of the backup unreadable");
			} catch (IOException e) {
				Log.e("Clavier", "settings of the backup unreadable", e);
			}
			if (!came.delete()) Log.w("Clavier", "settings of the backup not deleted");
		}
		File screen = new File(getFilesDir(), SCREEN);
		if (screen.isFile()) try {
			ScreenLog.takes(this, screen, System.currentTimeMillis());
		} catch (IOException e) {
			Log.e("Clavier", "screen time of the backup not kept", e);
		}
		mend(this);
	}

	private static void read(Context c, JSONObject o) throws JSONException {
		SharedPreferences.Editor e = Store.prefs(c).edit();
		JSONObject kept = o.getJSONObject(SETTINGS);
		for (Iterator<String> i = kept.keys(); i.hasNext(); ) {
			String k = i.next();
			Object v = kept.get(k);
			if (!follows(k, v, true)) continue;
			if (v instanceof Boolean) e.putBoolean(k, (Boolean) v);
			else if (v instanceof Integer) e.putInt(k, (Integer) v);
			else e.putString(k, (String) v);
		}
		keep(e);
		for (String n : NUMBERS) {
			JSONObject all = o.optJSONObject(n);
			if (all == null) continue;
			SharedPreferences.Editor to = c.getSharedPreferences(n, MODE_PRIVATE).edit();
			for (Iterator<String> i = all.keys(); i.hasNext(); ) {
				String k = i.next();
				to.putString(k, all.getString(k));
			}
			keep(to);
		}
	}

	/** Writes at once: Android stops this process as soon as it answers, and what waits would be lost. */
	private static void keep(SharedPreferences.Editor e) {
		if (!e.commit()) Log.e("Clavier", "settings of the backup not kept");
	}

	/** Forgets what names a file that did not come. */
	private static void mend(Context c) {
		SharedPreferences.Editor e = Store.prefs(c).edit();
		if (!Fond.file(c).isFile()) e.remove("back");
		keep(e.putInt(Memes.COUNT, Memes.all(c).size()));
		File copies = Clips.file(c);
		if (!copies.isFile()) return;
		try {
			List<Clips.Clip> here = new ArrayList<Clips.Clip>();
			for (Clips.Clip k : ClipFile.read(copies)) if (k.picture.isEmpty() || Clips.picture(c, k).isFile()) here.add(k);
			ClipFile.write(copies, here);
		} catch (IOException x) {
			Log.w("Clavier", "copies of the backup: " + x.getClass().getSimpleName());
		}
	}
}

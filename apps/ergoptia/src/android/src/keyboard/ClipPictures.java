package keyboard;

import android.content.ClipData;
import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.net.Uri;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;
import java.io.BufferedInputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.ThreadFactory;

/**
 * The pictures copied in other applications, kept beside the texts unless the user turns it off. They are copied whole, so
 * that a GIF still moves, off the thread that draws; what is too heavy or is no picture is left where it was.
 */
final class ClipPictures {

	static final String ON = "clipPictures",
		MOST = "clipPicturesMost",
		DAYS = "clipPicturesDays",
		/** The most one weighs and the most they weigh together, in megabytes; 0 for no limit but the room of the phone. */
		EACH = "clipPicturesEach",
		TOTAL = "clipPicturesTotal",
		/** How the files of these begin; those of the screenshots begin otherwise. */
		NAME = "image-";
	private static final String PART = ".part";
	/** The first bytes, which tell what a picture is. */
	private static final int FIRST = 12;
	private static final int COMING_MS = 60000;
	private static final int SIDE = Shared.Clipboard.PICTURES_THUMBNAIL_SIDE,
		MEGA = 20;
	/** The files Android reads as pictures and that applications take: the end of their name, and their type. */
	private static final String[][] TYPES = {
		{ "png", "image/png" },
		{ "jpg", "image/jpeg" },
		{ "jpeg", "image/jpeg" },
		{ "webp", "image/webp" },
		{ "gif", "image/gif" },
		{ "heic", "image/heic" },
		{ "avif", "image/avif" },
	};
	private static final ThreadFactory NAMED = new ThreadFactory() {
		public Thread newThread(Runnable r) {
			return new Thread(r, "copied pictures");
		}
	};

	/** What is told on the thread that draws. */
	interface Done {
		/** @param same The line of the same picture copied before, or null. */
		void kept(Clips.Clip k, Clips.Clip same, Bitmap small);
	}

	private final Context c;
	private final Clips clips;
	private final Handler hand = new Handler(Looper.getMainLooper());
	private final ExecutorService work = Executors.newSingleThreadExecutor(NAMED);

	ClipPictures(Context c, Clips clips) {
		this.c = c;
		this.clips = clips;
	}

	void close() {
		work.shutdown();
	}

	static boolean on(Context c) {
		return Store.prefs(c).getBoolean(ON, Shared.Defaults.CLIP_PICTURES);
	}

	/** The type of a file by the end of its name. */
	static String mime(String name) {
		for (String[] t : TYPES) if (name.endsWith("." + t[0])) return t[1];
		return TYPES[0][1];
	}

	/** Whether this is a picture copied elsewhere, and no screenshot. */
	static boolean is(Clips.Clip k) {
		return k.picture.startsWith(NAME) || k.picture.startsWith(Sealed.NAME);
	}

	/** The room always left on the phone, in bytes: a history must not be what fills it. */
	private static final long ROOM = 200L << MEGA;

	/** A limit in bytes, of a setting in megabytes. */
	private static long bytes(int megas) {
		return megas == 0 ? Long.MAX_VALUE : (long) megas << MEGA;
	}

	/** How many days one is kept, beside the limit of every copy; 0 for no limit of its own. */
	static int days(Context c) {
		return Store.prefs(c).getInt(DAYS, Shared.Defaults.CLIP_PICTURES_DAYS);
	}

	/**
	 * The pictures to forget, so that those left are neither too many nor too heavy; the list has the last copy first. The
	 * screenshots weigh with them: the days of the copies may have no end, and the room of a phone has one.
	 */
	List<Clips.Clip> extra(List<Clips.Clip> all) {
		int most = Store.prefs(c).getInt(MOST, Shared.Defaults.CLIP_PICTURES_MOST),
			count = 0;
		long together = bytes(Store.prefs(c).getInt(TOTAL, Shared.Defaults.CLIP_PICTURES_TOTAL)),
			heavy = 0;
		List<Clips.Clip> l = new ArrayList<Clips.Clip>();
		for (Clips.Clip k : all) {
			if (k.picture.isEmpty() || k.pinned) continue;
			heavy += clips.picture(k).length();
			if (is(k)) count++;
			if ((is(k) && count > most && most > 0) || heavy > together) l.add(k);
		}
		return l;
	}

	/** Keeps the pictures of a copy, if they are any; the line of each is made now, where the user is. */
	void copied(ClipData d, final boolean sensitive, final Done then) {
		if (!on(c) || work.isShutdown()) return;
		boolean said = d.getDescription() != null && d.getDescription().hasMimeType("image/*");
		final List<Clips.Clip> known = new ArrayList<Clips.Clip>();
		for (Clips.Clip k : clips.all) if (is(k) && k.sensitive == sensitive) known.add(k);
		for (int i = 0; i < d.getItemCount(); i++) {
			final Uri u = d.getItemAt(i).getUri();
			// What this keyboard gave itself is in the history already.
			if (u == null || !"content".equals(u.getScheme()) || Partage.authority(c).equals(u.getAuthority())) continue;
			final Clips.Clip k = clips.begin();
			k.sensitive = sensitive;
			final boolean sure = said;
			// Two of one copy would have the same name.
			final long at = k.at + i;
			work.execute(
				new Runnable() {
					public void run() {
						if (sensitive) seal(u, sure, k, at, known, then);
						else keep(u, sure, k, at, known, then);
					}
				}
			);
		}
	}

	/** Whether this address says that it leads to a picture. */
	private boolean picture(Uri u) {
		String type = c.getContentResolver().getType(u);
		return type != null && type.startsWith("image/");
	}

	/** The most a picture may weigh now, by the setting and by the room of the phone. */
	private long heaviest() {
		Clips.pictures(c).mkdirs();
		long room = new android.os.StatFs(c.getFilesDir().getPath()).getAvailableBytes() - ROOM;
		return Math.min(bytes(Store.prefs(c).getInt(EACH, Shared.Defaults.CLIP_PICTURES_EACH)), room);
	}

	/** Gives the files their names with their line, or a cleaning in between would find files that no line names. */
	private void named(
		final File part,
		final File tiny,
		final Clips.Clip k,
		final Clips.Clip same,
		final Bitmap small,
		final Done then
	) {
		hand.post(
			new Runnable() {
				public void run() {
					if (part.renameTo(clips.picture(k)) && tiny.renameTo(clips.thumbnail(k))) then.kept(k, same, small);
					else Log.w("Clavier", "copied picture not kept");
				}
			}
		);
	}

	/** The same for one marked as sensitive: it goes from the application to memory, and only encrypted to the disk. */
	private void seal(Uri u, boolean sure, Clips.Clip k, long at, List<Clips.Clip> known, Done then) {
		File part = new File(Clips.pictures(c), Sealed.NAME + at + PART),
			tiny = new File(Clips.pictures(c), Sealed.NAME + at + PART + PART);
		try {
			if (!sure && !picture(u)) return;
			byte[] all = Sealed.read(Captures.open(c.getContentResolver(), u), Math.min(heaviest(), Sealed.HEAVIEST));
			String end = end(all);
			Bitmap b = end == null ? null : Sealed.small(all, SIDE);
			if (b == null) throw new IOException("no picture");
			k.picture = Sealed.NAME + at + "." + end;
			k.mime = mime(k.picture);
			Clips.Clip same = null;
			for (Clips.Clip o : known)
				if (same == null && java.util.Arrays.equals(all, Sealed.read(clips.picture(o)))) same = o;
			java.io.ByteArrayOutputStream small = new java.io.ByteArrayOutputStream();
			write(b, small);
			Sealed.write(part, all);
			Sealed.write(tiny, small.toByteArray());
			named(part, tiny, k, same, b, then);
		} catch (IOException e) {
			Log.w("Clavier", "sensitive picture not kept: " + e.getMessage());
			part.delete();
			tiny.delete();
		} catch (SecurityException e) {
			Log.w("Clavier", "copied picture out of reach");
		}
	}

	private void keep(Uri u, boolean sure, final Clips.Clip k, long at, List<Clips.Clip> known, final Done then) {
		final File part = new File(Clips.pictures(c), NAME + at + PART),
			tiny = new File(Clips.pictures(c), NAME + at + PART + PART);
		try {
			if (!sure && !picture(u)) return;
			copy(Captures.open(c.getContentResolver(), u), part, heaviest(), "too heavy");
			String end = end(part);
			Bitmap b = end == null ? null : small(part, SIDE);
			if (b == null) throw new IOException("no picture");
			k.picture = NAME + at + "." + end;
			k.mime = mime(k.picture);
			final Clips.Clip same = same(part, known);
			write(b, tiny);
			final Bitmap small = b;
			named(part, tiny, k, same, small, then);
		} catch (IOException e) {
			Log.w("Clavier", "copied picture not kept: " + e.getMessage());
			if (part.exists() && !part.delete()) Log.w("Clavier", "part of a picture not deleted");
		} catch (SecurityException e) {
			Log.w("Clavier", "copied picture out of reach");
		}
	}

	/** Whether this file is on its way: it has no line yet, and no cleaning may take it. One a stopped keyboard left is old. */
	static boolean coming(File f) {
		return f.getName().endsWith(PART) && System.currentTimeMillis() - f.lastModified() < COMING_MS;
	}

	/** Copies a stream to a file, up to a weight; too heavy, it says so with these words. */
	static void copy(InputStream in, File to, long heaviest, String refusal) throws IOException {
		try {
			to.getParentFile().mkdirs();
			OutputStream out = new FileOutputStream(to);
			try {
				byte[] b = new byte[65536];
				int n;
				long all = 0;
				while ((n = in.read(b)) > 0) {
					if ((all += n) > heaviest) throw new IOException(refusal);
					out.write(b, 0, n);
				}
			} finally {
				out.close();
			}
		} finally {
			in.close();
		}
	}

	/** Writes a small picture. One with holes keeps them, or they would turn black. */
	static void write(Bitmap b, File to) throws IOException {
		OutputStream out = new FileOutputStream(to);
		try {
			write(b, out);
		} finally {
			out.close();
		}
	}

	private static void write(Bitmap b, OutputStream out) {
		b.compress(
			b.hasAlpha() ? Bitmap.CompressFormat.PNG : Bitmap.CompressFormat.JPEG,
			Shared.Clipboard.THUMBNAIL_JPEG_QUALITY,
			out
		);
	}

	/** What a picture is by its first bytes, whatever its application said: the end of its name, or null for another file. */
	static String end(File f) throws IOException {
		byte[] b = new byte[FIRST];
		InputStream in = new FileInputStream(f);
		try {
			if (in.read(b) < b.length) return null;
		} finally {
			in.close();
		}
		return end(b);
	}

	private static String end(byte[] b) throws IOException {
		if (b.length < FIRST) return null;
		String s = new String(b, 0, FIRST, "ISO-8859-1");
		if (s.startsWith("\u0089PNG")) return "png";
		if (s.startsWith("\u00ff\u00d8\u00ff")) return "jpg";
		if (s.startsWith("GIF8")) return "gif";
		if (s.startsWith("RIFF") && s.endsWith("WEBP")) return "webp";
		if (s.startsWith("ftypavi", 4)) return "avif";
		return s.startsWith("ftyphei", 4) || s.startsWith("ftypmif1", 4) ? "heic" : null;
	}

	/** A picture read so that its longest side is near this one, or null when Android cannot read it. */
	static Bitmap small(File f, int side) throws IOException {
		BitmapFactory.Options o = new BitmapFactory.Options();
		o.inJustDecodeBounds = true;
		BitmapFactory.decodeFile(f.getPath(), o);
		return Captures.small(new FileInputStream(f), Math.max(1, Math.max(o.outWidth, o.outHeight) / side));
	}

	/** The line whose file holds the same bytes, or null. */
	private Clips.Clip same(File f, List<Clips.Clip> known) throws IOException {
		for (Clips.Clip k : known) if (clips.picture(k).length() == f.length() && equal(f, clips.picture(k))) return k;
		return null;
	}

	private static boolean equal(File a, File b) throws IOException {
		InputStream x = new BufferedInputStream(new FileInputStream(a));
		try {
			InputStream y = new BufferedInputStream(new FileInputStream(b));
			try {
				int n;
				while ((n = x.read()) == y.read()) if (n < 0) return true;
				return false;
			} finally {
				y.close();
			}
		} finally {
			x.close();
		}
	}
}

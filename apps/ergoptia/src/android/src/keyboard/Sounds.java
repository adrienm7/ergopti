package keyboard;

import android.content.Context;
import android.media.AudioAttributes;
import android.media.AudioFormat;
import android.media.AudioTrack;
import android.media.MediaMetadataRetriever;
import android.media.SoundPool;
import android.util.Log;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Random;
import java.util.Set;
import java.util.TreeSet;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * Plays the voices (Timbre). Each take is written once in the cache, and the player of short sounds of Android keeps
 * those in use ready. A sound is named by its voice and by what it is for: « wood/enter ».
 */
final class Sounds {

	/** Rewrites the files of the cache when the sounds change. */
	private static final int VERSION = 2;
	private static final String CACHED = "sound-",
		FILE = "sound-own";
	/** The slowest and the fastest a sound of Android is played. */
	private static final float SLOWEST = .5f,
		FASTEST = 2;
	private static final int STREAMS = 6;
	private static final int BUFFER = 8192;

	private static Sounds only;
	private static JSONObject recipes;
	private final Context c;
	private SoundPool pool;
	/** The sounds that are ready or on their way, and the number of each of their takes in the player, 0 until it is there. */
	private Set<String> wanted = new TreeSet<String>();
	private final Map<String, int[]> there = new HashMap<String, int[]>();
	private final Map<Integer, String> coming = new HashMap<Integer, String>();
	private final Map<Integer, Integer> takes = new HashMap<Integer, Integer>();
	private final Map<String, Integer> before = new HashMap<String, Integer>();
	/** The sounds whose notes climb with the word. */
	private final Set<String> climbing = new TreeSet<String>();
	/** What the settings asked to hear before it was there. */
	private String waited;
	private float loud, high;
	private final Random varies = new Random();

	private Sounds(Context c) {
		this.c = c.getApplicationContext();
	}

	static synchronized Sounds of(Context c) {
		if (only == null) only = new Sounds(c);
		return only;
	}

	static String key(String voice, String role) {
		return voice + "/" + (voice.equals(Feel.OWN) ? Shared.Feedback.ROLES_ID[0] : role);
	}

	/** Whether a voice can be heard: one of the shared data, or that of the user once there is one. */
	static boolean exists(Context c, String voice) {
		return voice.equals(Feel.OWN) ? own(c).isFile() : Arrays.asList(Shared.Feedback.VOICES_ID).contains(voice);
	}

	/** Makes these sounds ready off the thread that draws, and lets the former ones go. */
	synchronized void use(Set<String> names) {
		if (names.equals(wanted)) return;
		wanted = names;
		there.clear();
		coming.clear();
		takes.clear();
		waited = null;
		if (pool != null) pool.release();
		pool = null;
		if (names.isEmpty()) return;
		pool = player();
		start(pool, new ArrayList<String>(names), true);
	}

	/** Makes one more ready, for who only listens to it. */
	synchronized void also(String name) {
		if (wanted.contains(name)) return;
		Set<String> all = new TreeSet<String>(wanted);
		all.add(name);
		wanted = all;
		if (pool == null) pool = player();
		start(pool, java.util.Collections.singletonList(name), false);
	}

	private SoundPool player() {
		SoundPool p = new SoundPool.Builder()
			.setMaxStreams(STREAMS)
			.setAudioAttributes(
				new AudioAttributes.Builder()
					.setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION)
					.setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
					.build()
			)
			.build();
		p.setOnLoadCompleteListener(
			new SoundPool.OnLoadCompleteListener() {
				@Override
				public void onLoadComplete(SoundPool from, int id, int status) {
					came(from, id, status);
				}
			}
		);
		return p;
	}

	private void start(final SoundPool now, final List<String> names, final boolean cleans) {
		new Thread("sounds") {
			@Override
			public void run() {
				if (cleans) clean(names);
				for (String name : names) load(now, name);
			}
		}.start();
	}

	/** The sounds nobody uses any more leave the cache. */
	private void clean(List<String> names) {
		File[] all = c.getCacheDir().listFiles();
		if (all == null) return;
		for (File f : all) {
			boolean used = !f.getName().startsWith(CACHED);
			for (String name : names) used |= f.getName().startsWith(begins(name));
			if (!used && !f.delete()) Log.w("Clavier", f + " not deleted");
		}
	}

	private static String begins(String name) {
		return CACHED + VERSION + "-" + name.replace('/', '-') + "-";
	}

	private void load(SoundPool now, String name) {
		try {
			File[] files = files(name);
			synchronized (this) {
				// Others were chosen meanwhile, and this player is closed.
				if (now != pool) return;
				there.put(name, new int[files.length]);
				if (climbs(name)) climbing.add(name);
				for (int i = 0; i < files.length; i++) {
					int id = now.load(files[i].getPath(), 1);
					coming.put(id, name);
					takes.put(id, i);
				}
			}
		} catch (IOException e) {
			// The keys stay silent, which harms nothing they write.
			Log.w("Clavier", "sound " + name, e);
		}
	}

	private synchronized void came(SoundPool from, int id, int status) {
		if (from != pool || status != 0 || !coming.containsKey(id)) return;
		String name = coming.remove(id);
		there.get(name)[takes.remove(id)] = id;
		if (name.equals(waited)) {
			waited = null;
			from.play(id, loud, loud, 1, 0, high);
		}
	}

	/**
	 * Plays a sound that is ready; one that is not yet is heard late when it `waits`, else never.
	 * @param place Where the key is on its row, which chooses the note of a voice that sings.
	 * @param step How many letters the word has before this one, for a voice that climbs with it.
	 */
	synchronized void play(String name, float place, int step, float volume, float pitch, float varied, boolean waits) {
		int[] ids = there.get(name);
		// A note stays in tune with the others.
		float moved =
			ids != null && ids.length > Shared.Feedback.SYNTHESIS_TAKES ? 0 : varied * (2 * varies.nextFloat() - 1);
		float rate = Math.max(SLOWEST, Math.min(FASTEST, pitch * (1 + moved)));
		int take = ids == null ? 0 : take(name, place, step, ids.length);
		if (ids != null && ids[take] != 0) pool.play(ids[take], volume, volume, 1, 0, rate);
		else if (waits) {
			waited = name;
			loud = volume;
			high = rate;
		}
	}

	/** The note of the key, or a take that is not the last one heard. */
	private int take(String name, float place, int step, int count) {
		if (count == 1) return 0;
		if (climbing.contains(name)) return step % count;
		if (count > Shared.Feedback.SYNTHESIS_TAKES) return Timbre.note(place, count);
		Integer last = before.get(name);
		int next = last == null ? 0 : (last + 1 + varies.nextInt(count - 1)) % count;
		before.put(name, next);
		return next;
	}

	/** Plays one sound now, whatever the keys have, and keeps nothing of it. */
	static void once(Context c, String voice, String role, float volume) {
		float[] all = voice(c, voice).made(role, 0);
		short[] s = new short[all.length];
		for (int i = 0; i < s.length; i++) s[i] = (short) Math.round(all[i] * volume * Short.MAX_VALUE);
		AudioTrack a = new AudioTrack.Builder()
			.setAudioAttributes(new AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION).build())
			.setAudioFormat(
				new AudioFormat.Builder()
					.setEncoding(AudioFormat.ENCODING_PCM_16BIT)
					.setSampleRate(Timbre.RATE)
					.setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
					.build()
			)
			.setTransferMode(AudioTrack.MODE_STATIC)
			.setBufferSizeInBytes(2 * s.length)
			.build();
		a.write(s, 0, s.length);
		// Android gives a limited number of players to all applications together.
		if (a.getState() != AudioTrack.STATE_INITIALIZED) {
			a.release();
			return;
		}
		a.setNotificationMarkerPosition(s.length - 1);
		a.setPlaybackPositionUpdateListener(
			new AudioTrack.OnPlaybackPositionUpdateListener() {
				@Override
				public void onMarkerReached(AudioTrack a) {
					a.release();
				}

				@Override
				public void onPeriodicNotification(AudioTrack a) {}
			}
		);
		a.play();
	}

	/** The recipe of a voice, read from the file that holds them all once one of them is asked for. */
	static synchronized Timbre voice(Context c, String id) {
		try {
			if (recipes == null) recipes = new JSONObject(Store.asset(c, "voices.json"));
			return new Timbre(recipes.getJSONObject(id));
		} catch (IOException | JSONException e) {
			throw new IllegalStateException("voices", e);
		}
	}

	/** Every take of a sound, written now for those the cache does not have. */
	private File[] files(String name) throws IOException {
		String[] n = name.split("/");
		if (n[0].equals(Feel.OWN)) return new File[] { own(c) };
		Timbre v = voice(c, n[0]);
		File[] r = new File[v.takes(n[1])];
		for (int i = 0; i < r.length; i++) {
			r[i] = new File(c.getCacheDir(), begins(name) + i + ".wav");
			if (!r[i].exists()) keep(r[i], Timbre.wav(v.made(n[1], i)));
		}
		return r;
	}

	/** Whether the letters of this sound follow the word. */
	private boolean climbs(String name) {
		String[] n = name.split("/");
		return !n[0].equals(Feel.OWN) && n[1].equals(Shared.Feedback.ROLES_ID[0]) && voice(c, n[0]).climbs;
	}

	private static void keep(File f, byte[] bytes) throws IOException {
		File part = new File(f.getPath() + ".part");
		FileOutputStream o = new FileOutputStream(part);
		try {
			o.write(bytes);
		} finally {
			o.close();
		}
		// Whole or absent: the application may be stopped while it writes.
		if (!part.renameTo(f)) throw new IOException("cannot name " + f);
	}

	// ----- The user's own -----

	static File own(Context c) {
		return new File(c.getFilesDir(), FILE);
	}

	/** Keeps a sound of the user's own, once it is known to be one, short and light; else says why not. */
	static void own(Context c, InputStream in) throws IOException {
		byte[] all = whole(in, Shared.Feedback.LIMITS_SOUND_BYTES, Shared.Texts.FEEDBACK_HEAVY);
		File tried = new File(c.getCacheDir(), FILE);
		keep(tried, all);
		try {
			long ms = lasts(tried);
			if (ms <= 0) throw new IOException(Shared.Texts.FEEDBACK_NO_SOUND);
			if (ms > Shared.Feedback.LIMITS_SOUND_MS) throw new IOException(Shared.Texts.FEEDBACK_LONG);
			keep(own(c), all);
		} finally {
			if (!tried.delete()) Log.w("Clavier", tried + " not deleted");
		}
		of(c).use(new TreeSet<String>());
	}

	/** A file whole, refused with this text as soon as it is heavier than it may. */
	static byte[] whole(InputStream in, int heaviest, String refusal) throws IOException {
		ByteArrayOutputStream all = new ByteArrayOutputStream();
		byte[] b = new byte[BUFFER];
		for (int n = in.read(b); n > 0; n = in.read(b)) {
			all.write(b, 0, n);
			if (all.size() > heaviest) throw new IOException(refusal);
		}
		return all.toByteArray();
	}

	/** How long a sound is, in milliseconds; 0 for a file that is none. */
	private static long lasts(File f) throws IOException {
		MediaMetadataRetriever m = new MediaMetadataRetriever();
		try {
			m.setDataSource(f.getPath());
			String ms = m.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION),
				heard = m.extractMetadata(MediaMetadataRetriever.METADATA_KEY_HAS_AUDIO);
			return ms == null || heard == null ? 0 : Long.parseLong(ms);
		} catch (RuntimeException e) {
			// What Android answers for a file it cannot read.
			Log.w("Clavier", "own sound", e);
			return 0;
		} finally {
			m.release();
		}
	}
}

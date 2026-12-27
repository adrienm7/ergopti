package keyboard;

import android.content.Context;
import android.media.AudioAttributes;
import android.media.AudioFormat;
import android.media.AudioTrack;
import android.media.SoundPool;
import android.util.Log;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.util.EnumMap;
import java.util.HashMap;
import java.util.Map;
import java.util.Random;

/**
 * The sounds of the keys, each one computed here from a few tones and a breath of noise: no recording, so nothing to
 * license nor to carry. A set is written once in the cache, and the player of short sounds of Android keeps it ready.
 */
final class Sounds {

	/** One part of a sound: a tone that goes from one pitch to another, or noise when it has none; how fast it dies. */
	private static final class Part {

		final float from, to, fades, level;

		Part(float from, float to, float fades, float level) {
			this.from = from;
			this.to = to;
			this.fades = fades;
			this.level = level;
		}
	}

	private static final Map<String, Part[]> SETS = new HashMap<String, Part[]>();
	private static final int RATE = 44100;
	/** A part is over once it is this many times its fading long. */
	private static final float OVER = 6;
	/** The first instants rise, or the speaker would crack. */
	private static final float RISE_MS = .6f;
	/** The highest point of every sound, under what clips. */
	private static final float PEAK = .8f;
	/** Rewrites the files of the cache when the sounds change. */
	private static final int VERSION = 1;
	private static final int HEAD = 44;
	/** What a finger never does twice alike: each key is this much higher or lower than the last. */
	private static final float VARIES = .04f;

	static {
		SETS.put("soft", new Part[] { new Part(210, 170, 11, 1), new Part(0, 0, 2.5f, .12f) });
		SETS.put("click", new Part[] { new Part(2300, 1900, 2.2f, .7f), new Part(0, 0, 1.6f, .8f) });
		SETS.put("wood", new Part[] { new Part(820, 780, 9, 1), new Part(1510, 1480, 5, .5f), new Part(0, 0, 1.2f, .3f) });
		SETS.put("typewriter", new Part[] {
			new Part(150, 120, 12, .7f),
			new Part(3150, 3150, 6, .25f),
			new Part(4720, 4720, 4, .2f),
			new Part(0, 0, 4, 1),
		});
		SETS.put("drop", new Part[] { new Part(480, 1250, 14, 1) });
	}

	private static Sounds only;
	private final Context c;
	private SoundPool pool;
	/** The set that is ready or on its way, and the number of each of its sounds in the player once it is there. */
	private String set = Feel.ANDROID;
	private final Map<Feel.Touch, Integer> there = new EnumMap<Feel.Touch, Integer>(Feel.Touch.class);
	private final Map<Integer, Feel.Touch> coming = new HashMap<Integer, Feel.Touch>();
	/** What the settings asked to hear before it was there. */
	private Feel.Touch waited;
	private float loud;
	private final Random varies = new Random();

	private Sounds(Context c) {
		this.c = c.getApplicationContext();
	}

	static synchronized Sounds of(Context c) {
		if (only == null) only = new Sounds(c);
		return only;
	}

	/** Makes a set ready off the thread that draws, and lets the former one go. */
	synchronized void use(final String name) {
		if (name.equals(set)) return;
		set = name;
		there.clear();
		coming.clear();
		waited = null;
		if (pool != null) pool.release();
		pool = null;
		if (!SETS.containsKey(name)) return;
		pool = new SoundPool.Builder()
			.setMaxStreams(4)
			.setAudioAttributes(
				new AudioAttributes.Builder()
					.setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION)
					.setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
					.build()
			)
			.build();
		pool.setOnLoadCompleteListener(
			new SoundPool.OnLoadCompleteListener() {
				@Override
				public void onLoadComplete(SoundPool from, int id, int status) {
					came(from, id, status);
				}
			}
		);
		final SoundPool now = pool;
		new Thread("sounds") {
			@Override
			public void run() {
				load(now, name);
			}
		}.start();
	}

	private void load(SoundPool now, String name) {
		for (Feel.Touch t : Feel.Touch.values()) {
			if (t.effect == 0) continue;
			try {
				File f = file(name, t);
				synchronized (this) {
					// Another set was chosen meanwhile, and this player is closed.
					if (now != pool) return;
					coming.put(now.load(f.getPath(), 1), t);
				}
			} catch (IOException e) {
				// The keys stay silent, which harms nothing they write.
				Log.w("Clavier", "sound " + name, e);
				return;
			}
		}
	}

	private synchronized void came(SoundPool from, int id, int status) {
		if (from != pool || status != 0 || !coming.containsKey(id)) return;
		Feel.Touch t = coming.remove(id);
		there.put(t, id);
		if (t == waited) {
			waited = null;
			play(set, t, loud, false);
		}
	}

	/** Plays a sound of the set that is ready; one that is not yet is heard late when it `waits`, else never. */
	synchronized void play(String name, Feel.Touch t, float volume, boolean waits) {
		use(name);
		Integer id = there.get(t);
		if (id != null) pool.play(id, volume, volume, 1, 0, 1 + VARIES * (2 * varies.nextFloat() - 1));
		else if (waits) {
			waited = t;
			loud = volume;
		}
	}

	/** Plays one sound now, whatever set the keys have, and keeps nothing of it. */
	static void once(String name, Feel.Touch t, float volume) {
		float[] all = made(name, t);
		short[] s = new short[all.length];
		for (int i = 0; i < s.length; i++) s[i] = (short) Math.round(all[i] * volume * Short.MAX_VALUE);
		AudioTrack a = new AudioTrack.Builder()
			.setAudioAttributes(new AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION).build())
			.setAudioFormat(
				new AudioFormat.Builder()
					.setEncoding(AudioFormat.ENCODING_PCM_16BIT)
					.setSampleRate(RATE)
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

	private File file(String name, Feel.Touch t) throws IOException {
		File f = new File(c.getCacheDir(), "sound-" + VERSION + "-" + name + "-" + t.name() + ".wav");
		if (f.exists()) return f;
		File part = new File(f.getPath() + ".part");
		FileOutputStream o = new FileOutputStream(part);
		try {
			o.write(wav(made(name, t)));
		} finally {
			o.close();
		}
		// Whole or absent: the application may be stopped while it writes.
		if (!part.renameTo(f)) throw new IOException("cannot name " + f);
		return f;
	}

	/** How much lower or higher this key sounds than a letter. */
	private static float pitch(Feel.Touch t) {
		return t == Feel.Touch.SPACE ? .74f : t == Feel.Touch.BACK ? 1.22f : t == Feel.Touch.ENTER ? .6f : 1;
	}

	/** The samples of a sound, from -1 to 1. */
	static float[] made(String name, Feel.Touch t) {
		Part[] parts = SETS.get(name);
		float pitch = pitch(t),
			longest = 0;
		for (Part p : parts) longest = Math.max(longest, p.fades);
		int n = (int) (((longest * OVER) / pitch / 1000) * RATE);
		float[] r = new float[n];
		// The same noise each time: a sound is a value like another.
		Random noise = new Random(1);
		for (Part p : parts) {
			double turn = 0,
				fades = (p.fades / pitch / 1000) * RATE;
			for (int i = 0; i < n; i++) {
				double far = 1 - Math.exp(-i / fades);
				turn += (2 * Math.PI * pitch * (p.from + (p.to - p.from) * far)) / RATE;
				r[i] += (float) (p.level * Math.exp(-i / fades) * (p.from == 0 ? 2 * noise.nextDouble() - 1 : Math.sin(turn)));
			}
		}
		float most = 0;
		int rise = (int) ((RISE_MS / 1000) * RATE);
		for (int i = 0; i < n; i++) {
			r[i] *= Math.min(1, (float) i / rise) * Math.min(1, (float) (n - 1 - i) / rise);
			most = Math.max(most, Math.abs(r[i]));
		}
		for (int i = 0; i < n; i++) r[i] *= PEAK / most;
		return r;
	}

	/** These samples as a file: one channel of 16 bits. */
	static byte[] wav(float[] samples) {
		int bytes = 2 * samples.length;
		ByteBuffer b = ByteBuffer.allocate(HEAD + bytes).order(ByteOrder.LITTLE_ENDIAN);
		b.put(new byte[] { 'R', 'I', 'F', 'F' }).putInt(HEAD - 8 + bytes);
		b.put(new byte[] { 'W', 'A', 'V', 'E', 'f', 'm', 't', ' ' });
		b.putInt(16)
			.putShort((short) 1)
			.putShort((short) 1);
		b.putInt(RATE)
			.putInt(2 * RATE)
			.putShort((short) 2)
			.putShort((short) 16);
		b.put(new byte[] { 'd', 'a', 't', 'a' }).putInt(bytes);
		for (float s : samples) b.putShort((short) Math.round(s * Short.MAX_VALUE));
		return b.array();
	}

	static java.util.Set<String> sets() {
		return SETS.keySet();
	}
}

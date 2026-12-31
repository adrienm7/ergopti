package keyboard;

import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.util.HashMap;
import java.util.Map;
import java.util.Random;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * A style of sounds, each computed from a few tones and breaths of noise that the shared data lists: no recording, so
 * nothing to license nor to carry. The same recipe gives the same samples on every phone.
 */
final class Timbre {

	/** One part of a sound: a tone that goes from one pitch to another, or noise when it has none, around a band or not. */
	private static final class Part {

		final double from, to, fades, level, at, band, narrow;
		final boolean square;

		Part(JSONObject o) throws JSONException {
			from = o.optDouble("from", 0);
			to = o.optDouble("to", 0);
			fades = o.getDouble("fades");
			level = o.getDouble("level");
			at = o.optDouble("at", 0);
			band = o.optDouble("band", 0);
			narrow = o.optDouble("narrow", 1);
			square = o.optString("wave").equals("square");
		}
	}

	static final int RATE = Shared.Feedback.SYNTHESIS_RATE;
	private static final double OCTAVE = Shared.Feedback.SYNTHESIS_OCTAVE;
	private static final double MS = Shared.Feedback.SYNTHESIS_SECOND;
	private static final int HEAD = 44; // system-api: the header of a WAV file

	final int[] scale;
	private final double gain;
	private final JSONObject gains;
	private final Part[] parts;
	private final Map<String, Part[]> roles = new HashMap<String, Part[]>();

	Timbre(JSONObject o) throws JSONException {
		parts = parts(o.getJSONArray("parts"));
		gain = o.optDouble("gain", 1);
		gains = o.has("gains") ? o.getJSONObject("gains") : new JSONObject();
		JSONArray notes = o.optJSONArray("scale");
		scale = new int[notes == null ? 0 : notes.length()];
		for (int i = 0; i < scale.length; i++) scale[i] = notes.getInt(i);
		JSONObject own = o.optJSONObject("roles");
		if (own != null) for (String role : Shared.Feedback.ROLES_ID)
			if (own.has(role)) roles.put(role, parts(own.getJSONArray(role)));
	}

	private static Part[] parts(JSONArray a) throws JSONException {
		Part[] r = new Part[a.length()];
		for (int i = 0; i < r.length; i++) r[i] = new Part(a.getJSONObject(i));
		return r;
	}

	/** How many ways a key has to sound: the notes of a scale for a letter, else a few that no ear takes for a machine. */
	int takes(String role) {
		boolean letter = role.equals(Shared.Feedback.ROLES_ID[0]);
		return letter && scale.length > 0
			? scale.length
			: letter
				? Shared.Feedback.SYNTHESIS_TAKES
				: Shared.Feedback.SYNTHESIS_OTHER_TAKES;
	}

	private static double pitch(String role) {
		for (int i = 0; i < Shared.Feedback.ROLES_ID.length; i++) if (
			Shared.Feedback.ROLES_ID[i].equals(role)
		) return Shared.Feedback.ROLES_PITCH[i];
		throw new IllegalArgumentException("role " + role);
	}

	/** The samples of one take, from -1 to 1. The first take is the recipe itself, the others are a little beside it. */
	float[] made(String role, int take) {
		boolean own = roles.containsKey(role),
			sings = scale.length > 0 && role.equals(Shared.Feedback.ROLES_ID[0]);
		Part[] all = own ? roles.get(role) : parts;
		double pitch = own ? 1 : pitch(role);
		if (sings) pitch *= Math.pow(2, scale[take] / OCTAVE);
		double longest = 0;
		for (Part p : all)
			longest = Math.max(
				longest,
				p.at * (1 + Shared.Feedback.SYNTHESIS_MOMENT) + (p.fades * Shared.Feedback.SYNTHESIS_OVER) / pitch
			);
		double[] r = new double[(int) ((longest / MS) * RATE)];
		Random noise = new Random(1 + take),
			beside = new Random(Shared.Feedback.SYNTHESIS_BESIDE + take);
		boolean varies = take > 0 && !sings;
		for (Part p : all) {
			double tone = varies ? near(beside, Shared.Feedback.SYNTHESIS_TONE) : 1,
				force = varies ? near(beside, Shared.Feedback.SYNTHESIS_FORCE) : 1,
				moment = varies ? near(beside, Shared.Feedback.SYNTHESIS_MOMENT) : 1;
			add(
				r,
				p,
				pitch * tone,
				p.level * force,
				(int) (((p.at * moment) / MS) * RATE),
				(p.fades / pitch / MS) * RATE,
				noise
			);
		}
		return level(r, gain * gains.optDouble(role, 1));
	}

	private static double near(Random r, double most) {
		return 1 + most * (2 * r.nextDouble() - 1);
	}

	private static void add(double[] r, Part p, double pitch, double level, int start, double fades, Random noise) {
		Band band = p.band > 0 ? new Band(p.band * pitch, p.narrow) : null;
		double turn = 0;
		for (int i = 0; i + start < r.length; i++) {
			double left = Math.exp(-i / fades),
				v;
			if (p.from == 0) {
				v = 2 * noise.nextDouble() - 1;
				if (band != null) v = band.through(v);
			} else {
				turn += (2 * Math.PI * pitch * (p.from + (p.to - p.from) * (1 - left))) / RATE;
				v = Math.sin(turn);
				if (p.square) {
					v = 0;
					for (int k : Shared.Feedback.SYNTHESIS_SQUARE) v += Math.sin(k * turn) / k;
				}
			}
			r[i + start] += level * left * v;
		}
	}

	/** Lets one part of the noise through, made as loud as the whole again. */
	private static final class Band {

		private final double gain, a1, a2;
		private double x1, x2, y1, y2;

		Band(double middle, double narrow) {
			double w = (2 * Math.PI * middle) / RATE,
				alpha = Math.sin(w) / (2 * narrow),
				a0 = 1 + alpha;
			a1 = (-2 * Math.cos(w)) / a0;
			a2 = (1 - alpha) / a0;
			gain = (alpha / a0) * Math.min(Shared.Feedback.SYNTHESIS_MOST_GAIN, Math.sqrt((RATE * narrow) / (2 * middle)));
		}

		double through(double x) {
			double y = gain * (x - x2) - a1 * y1 - a2 * y2;
			x2 = x1;
			x1 = x;
			y2 = y1;
			y1 = y;
			return y;
		}
	}

	/** Rises and ends without a crack, and is as loud as every other. */
	private float[] level(double[] r, double gain) {
		double most = 0,
			rise = (Shared.Feedback.SYNTHESIS_RISE / MS) * RATE;
		for (int i = 0; i < r.length; i++) {
			r[i] *= Math.min(1, i / rise) * Math.min(1, (r.length - 1 - i) / rise);
			most = Math.max(most, Math.abs(r[i]));
		}
		float[] all = new float[r.length];
		for (int i = 0; i < all.length; i++) all[i] = (float) ((r[i] * Shared.Feedback.SYNTHESIS_PEAK * gain) / most);
		return all;
	}

	/** The note of a key by its place on the row, from 0 at the left to 1 at the right. */
	static int note(float place, int notes) {
		return Math.max(0, Math.min(notes - 1, (int) (place * notes)));
	}

	private static byte[] tag(String name) {
		return name.getBytes(java.nio.charset.StandardCharsets.US_ASCII);
	}

	/** These samples as a file: one channel of 16 bits. */
	static byte[] wav(float[] samples) {
		int bytes = 2 * samples.length;
		ByteBuffer b = ByteBuffer.allocate(HEAD + bytes).order(ByteOrder.LITTLE_ENDIAN);
		b.put(tag("RIFF")).putInt(HEAD - 8 + bytes);
		b.put(tag("WAVEfmt "));
		b.putInt(16)
			.putShort((short) 1)
			.putShort((short) 1);
		b.putInt(RATE)
			.putInt(2 * RATE)
			.putShort((short) 2)
			.putShort((short) 16);
		b.put(tag("data")).putInt(bytes);
		for (float s : samples) b.putShort((short) Math.round(s * Short.MAX_VALUE));
		return b.array();
	}
}

// packages/features/handwriting/src/android/engine/Net.java
package ergopti.handwriting;

import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.charset.StandardCharsets;

/**
 * The network that says, for each frame of the ink, how likely each sign is: convolutions along the frames, each block
 * looking farther than the one before. The file (train_handwriting.py writes it) keeps each weight on a byte.
 */
final class Net {

	/** « EHW1 »: changes with the layers, so that a file of another version is refused. */
	private static final int FORMAT = Figures.NET_FORMAT;
	private static final int NEAR = Figures.NET_NEAR,
		WIDE = Figures.NET_WIDE;

	/** One matrix of weights: what each input adds to each output, input after input, then what each output starts from. */
	private static final class Layer {

		final int inputs, outputs;
		final float[] weights, start;

		Layer(ByteBuffer file, int inputs, int outputs) {
			this.inputs = inputs;
			this.outputs = outputs;
			float[] scales = new float[outputs];
			start = new float[outputs];
			for (int o = 0; o < outputs; o++) scales[o] = file.getFloat();
			for (int o = 0; o < outputs; o++) start[o] = file.getFloat();
			weights = new float[inputs * outputs];
			for (int i = 0, at = 0; i < inputs; i++) for (int o = 0; o < outputs; o++) weights[at++] = file.get() * scales[o];
		}

		/** Adds what `count` numbers give, those of the inputs from `first` on. */
		void add(float[] from, int at, int count, int first, float[] to, int out) {
			for (int i = 0; i < count; i++) {
				float v = from[at + i];
				if (v == 0) continue;
				int w = (first + i) * outputs;
				for (int o = 0; o < outputs; o++) to[out + o] += v * weights[w + o];
			}
		}
	}

	/** The sign of each output, the first being none. */
	final String signs;
	private final int width;
	private final int[] steps;
	private final Layer first, last;
	private final Layer[] sides, wider, back;

	Net(byte[] bytes) {
		ByteBuffer file = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN);
		if (bytes.length < 4 || file.getInt() != FORMAT) throw new IllegalArgumentException("handwriting model: another format");
		int inputs = file.getInt();
		if (inputs != Frames.NUMBERS) throw new IllegalArgumentException("handwriting model: made for other frames");
		width = file.getInt();
		steps = new int[file.getInt()];
		for (int b = 0; b < steps.length; b++) steps[b] = file.getInt();
		byte[] text = new byte[file.getInt()];
		file.get(text);
		signs = "\0" + new String(text, StandardCharsets.UTF_8);
		first = new Layer(file, NEAR * inputs, width);
		sides = new Layer[steps.length];
		wider = new Layer[steps.length];
		back = new Layer[steps.length];
		for (int b = 0; b < steps.length; b++) {
			sides[b] = new Layer(file, WIDE, width);
			wider[b] = new Layer(file, width, 2 * width);
			back[b] = new Layer(file, 2 * width, width);
		}
		last = new Layer(file, width, signs.length());
		if (file.hasRemaining()) throw new IllegalArgumentException("handwriting model: more than its layers");
	}

	/** For each frame, the logarithm of the share of each sign. */
	float[] read(Frames frames) {
		int n = frames.count,
			inputs = Frames.NUMBERS,
			outputs = signs.length();
		float[] x = new float[n * width];
		for (int t = 0; t < n; t++) {
			int at = t * width;
			System.arraycopy(first.start, 0, x, at, width);
			for (int k = 0; k < NEAR; k++) {
				int from = t + k - NEAR / 2;
				if (from >= 0 && from < n) first.add(frames.values, from * inputs, inputs, k * inputs, x, at);
			}
			positive(x, at, width);
		}
		float[] side = new float[width],
			wide = new float[2 * width],
			next = new float[n * width];
		for (int b = 0; b < steps.length; b++) {
			float[] weights = sides[b].weights;
			for (int t = 0; t < n; t++) {
				System.arraycopy(sides[b].start, 0, side, 0, width);
				for (int k = 0; k < WIDE; k++) {
					int from = t + (k - WIDE / 2) * steps[b];
					if (from < 0 || from >= n) continue;
					for (int c = 0, w = k * width, at = from * width; c < width; c++) side[c] += weights[w + c] * x[at + c];
				}
				System.arraycopy(wider[b].start, 0, wide, 0, 2 * width);
				wider[b].add(side, 0, width, 0, wide, 0);
				positive(wide, 0, 2 * width);
				int at = t * width;
				for (int c = 0; c < width; c++) next[at + c] = x[at + c] + back[b].start[c];
				back[b].add(wide, 0, 2 * width, 0, next, at);
			}
			float[] old = x;
			x = next;
			next = old;
		}
		float[] r = new float[n * outputs];
		for (int t = 0; t < n; t++) {
			int at = t * outputs;
			System.arraycopy(last.start, 0, r, at, outputs);
			last.add(x, t * width, width, 0, r, at);
			share(r, at, outputs);
		}
		return r;
	}

	private static void positive(float[] x, int at, int n) {
		for (int i = at; i < at + n; i++) x[i] = Math.max(0, x[i]);
	}

	/** Makes scores the logarithms of shares. */
	private static void share(float[] x, int at, int n) {
		float most = x[at];
		for (int i = at; i < at + n; i++) most = Math.max(most, x[i]);
		double sum = 0;
		for (int i = at; i < at + n; i++) sum += Math.exp(x[i] - most);
		float all = most + (float) Math.log(sum);
		for (int i = at; i < at + n; i++) x[i] -= all;
	}
}

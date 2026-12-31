package keyboard;

import android.os.Debug;
import android.os.SystemClock;
import android.text.InputType;
import android.util.JsonWriter;
import android.view.inputmethod.EditorInfo;
import java.io.IOException;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.List;

/**
 * The detailed logs: each touch with its place, what it wrote, what was offered and corrected, and how long all of it
 * took. They exist only while the user asked for them, for a few days, and only in the fields where the keyboard may
 * learn. A key gives its numbers to a list and goes on; the thread of the log makes text of them.
 */
final class Trace {

	/** The one that listens, or null while the detailed logs are off: a key then costs one look at this. */
	static volatile Trace now;

	/** What wrote a text. */
	enum By {
		KEY,
		BAR,
		CORRECTION,
		HOTSTRING,
		SLIDE,
		UNDO,
		OTHER;

		/** Whether the text itself may be kept: what a hotstring or a copy writes is only counted. */
		boolean tells() {
			return this != HOTSTRING && this != OTHER;
		}

		String id() {
			return LogLine.id(this);
		}
	}

	/** What a finger did. */
	enum Did {
		KEY,
		HOLD,
		SLIDE,
		DRAWN,
		PALM,
		NONE;

		String id() {
			return LogLine.id(this);
		}
	}

	private static final int BATCH = Shared.Tuning.LOGS_BATCH,
		POINTS = Shared.Tuning.LOGS_PATH,
		NEAR = Shared.Tuning.LOGS_NEAR,
		/** The numbers of a point: when, where, how hard and how wide. */
		FIELDS = 5;
	private static final long BOARD_MS = Shared.Tuning.LOGS_BOARD_MS,
		KB = 1024,
		/** The nanoseconds of a microsecond. */
		US = 1000;

	/** What a field takes, as its own flags say it. */
	enum Kind {
		TEXT,
		MESSAGE,
		SUBJECT,
		WEB,
		FILTER,
		SEARCH,
		/** A name or the address of somebody: nothing of it is kept. */
		PERSON;

		static Kind of(EditorInfo a) {
			switch (a.inputType & InputType.TYPE_MASK_VARIATION) {
				case InputType.TYPE_TEXT_VARIATION_SHORT_MESSAGE:
				case InputType.TYPE_TEXT_VARIATION_LONG_MESSAGE:
					return MESSAGE;
				case InputType.TYPE_TEXT_VARIATION_EMAIL_SUBJECT:
					return SUBJECT;
				case InputType.TYPE_TEXT_VARIATION_PERSON_NAME:
				case InputType.TYPE_TEXT_VARIATION_POSTAL_ADDRESS:
					return PERSON;
				case InputType.TYPE_TEXT_VARIATION_FILTER:
					return FILTER;
				default:
					return Enter.action(a) == EditorInfo.IME_ACTION_SEARCH
						? SEARCH
						: (a.inputType & InputType.TYPE_MASK_VARIATION) == InputType.TYPE_TEXT_VARIATION_WEB_EDIT_TEXT
							? WEB
							: TEXT;
			}
		}
	}

	/** What Enter does there. */
	enum Ends {
		LINE,
		SEARCH,
		SEND,
		OPEN,
		NEXT,
		PREVIOUS,
		DONE;

		static Ends of(EditorInfo a) {
			switch (Enter.action(a)) {
				case EditorInfo.IME_ACTION_SEARCH:
					return SEARCH;
				case EditorInfo.IME_ACTION_SEND:
					return SEND;
				case EditorInfo.IME_ACTION_GO:
					return OPEN;
				case EditorInfo.IME_ACTION_NEXT:
					return NEXT;
				case EditorInfo.IME_ACTION_PREVIOUS:
					return PREVIOUS;
				case EditorInfo.IME_ACTION_DONE:
					return DONE;
				default:
					return LINE;
			}
		}
	}

	/** One finger, from its landing to its lifting. */
	static final class Touch {

		/** The logs it began in, which tell of it even once the setting went off. */
		final Trace from;
		final int number;
		/** When it landed and lifted, on the clock of the touches; how late the keyboard heard of the landing. */
		final long down;
		long up, late;
		int board;
		String key = "";
		int level;
		Did did = Did.NONE;
		/** How long its key took to write, and then to offer words, in nanoseconds. */
		long text, offers;
		private float[] path = new float[8 * FIELDS];
		private int points;
		/** The keys it may have meant, each with the logarithm of its chance. */
		final List<String> near = new ArrayList<String>();
		final List<Double> chances = new ArrayList<Double>();

		Touch(Trace from, int number, long down) {
			this.from = from;
			this.number = number;
			this.down = up = down;
		}

		void went(long at, float x, float y, float pressure, float size) {
			if (points * FIELDS == path.length) path = java.util.Arrays.copyOf(path, 2 * path.length);
			int i = points++ * FIELDS;
			path[i] = at - down;
			path[i + 1] = x;
			path[i + 2] = y;
			path[i + 3] = pressure;
			path[i + 4] = size;
		}

		void may(String key, double chance) {
			near.add(key);
			chances.add(chance);
		}
	}

	private final Logger logger;
	private final long until;
	/** What tells one count of the touches from the next, which begins at one again. */
	private final long run = SystemClock.uptimeMillis();
	private List<LogLine> waiting = new ArrayList<LogLine>();
	private boolean asked;
	/** Whether what is typed in this field may be kept, and whether the keys write in a page of ours meanwhile. */
	private boolean open, aside;
	/** Whether the setting went off: a finger still down then leaves nothing. */
	private boolean over;
	private int touches, boards;
	private String board = "";
	private long boardAt;
	private String offered = "";
	private final WordIds words = new WordIds();
	/** The touch whose key does its work now, or null. */
	private Touch acting;
	/** The frames drawn since the keys came on the screen. */
	private int frames, slow;
	private long drawing, worst;

	Trace(Logger logger, long until) {
		this.logger = logger;
		this.until = until;
	}

	/** A field begins; it ties the clock of the touches, which stops while the phone sleeps, to the calendar. */
	private void session(EditorInfo a) {
		final long ms = SystemClock.uptimeMillis();
		final String at = Logger.stamp(System.currentTimeMillis()),
			field = LogLine.id(Kind.of(a)),
			enter = LogLine.id(Ends.of(a));
		add(
			new LogLine("session") {
				void fields(JsonWriter j) throws IOException {
					j.name("ms").value(ms).name("at").value(at).name("run").value(run);
					j.name("field").value(field).name("enter").value(enter);
				}
			}
		);
	}

	/** Whether its last day has passed. */
	boolean over(long today) {
		return today >= until;
	}

	// ----- The field -----

	/** Another field: whether what is typed there may be kept. */
	void field(boolean open, EditorInfo a) {
		this.open = open && Kind.of(a) != Kind.PERSON;
		words.forget();
		offered = "";
		acting = null;
		if (over(System.currentTimeMillis())) {
			this.open = false;
			logger.expires();
			return;
		}
		if (this.open) session(a);
	}

	/** The field is left: nothing is kept until the next one is known. */
	void closes() {
		open = false;
		acting = null;
	}

	/** The keys write in a page of ours, or in the application again. */
	void aside(boolean ours) {
		aside = ours;
	}

	boolean open() {
		return open && !aside;
	}

	/** Whether a text may be kept in this field: not in one of a password, of an address, of digits, nor a private one. */
	static boolean takes(boolean learns, boolean secret, boolean plain, boolean numbers, boolean ours) {
		return learns && plain && !secret && !numbers && !ours;
	}

	// ----- What happens there -----

	/** A line that says only that something happened. */
	private static class Moment extends LogLine {

		final long ms = SystemClock.uptimeMillis();

		Moment(String kind) {
			super(kind);
		}

		void fields(JsonWriter j) throws IOException {
			j.name("ms").value(ms);
		}
	}

	/** Begins to follow a finger; null in a field that keeps nothing. */
	Touch lands(long at) {
		return open() ? new Touch(this, ++touches, at) : null;
	}

	/** The keys as they stand: said when they change, and now and then, since the oldest files go. */
	int board(final String id, final float[] frame, final List<Object[]> keys) {
		long ms = SystemClock.uptimeMillis();
		String now = id + java.util.Arrays.toString(frame) + keys.size();
		if (now.equals(board) && ms - boardAt < BOARD_MS) return boards;
		board = now;
		boardAt = ms;
		final int number = ++boards;
		add(
			new LogLine("board") {
				void fields(JsonWriter j) throws IOException {
					board(j, number, id, frame, keys);
				}
			}
		);
		return number;
	}

	/**
	 * @param frame The width and the height of the view, where its keys begin, and the width and the height of one.
	 * @param keys Each with its code, its sign, its left and top edges, its width and its height, in keys and rows.
	 */
	static void board(JsonWriter j, int number, String id, float[] frame, List<Object[]> keys) throws IOException {
		j.name("board").value(number).name("id").value(id).name("frame").beginArray();
		for (float f : frame) LogLine.rounded(j, f, 1);
		j.endArray().name("keys").beginArray();
		for (Object[] k : keys) {
			j.beginArray()
				.value((String) k[0])
				.value((String) k[1]);
			for (int i = 2; i < k.length; i++) LogLine.rounded(j, ((Number) k[i]).doubleValue(), 3);
			j.endArray();
		}
		j.endArray();
	}

	/** Whose key works now: what is written meanwhile is its own. */
	void acts(Touch t) {
		acting = t;
	}

	/** How long the words of the bar took, in nanoseconds: a part of the work of the key. */
	void offered(long ns) {
		if (acting != null) acting.offers += ns;
	}

	/** The key has done its work, in so many nanoseconds. */
	void acted(long ns) {
		acting.text = ns - acting.offers;
		acting = null;
	}

	void lifts(final Touch t) {
		if (over) return;
		add(
			new LogLine("touch") {
				void fields(JsonWriter j) throws IOException {
					touch(j, t);
				}
			}
		);
	}

	static void touch(JsonWriter j, Touch t) throws IOException {
		j.name("n")
			.value(t.number)
			.name("ms")
			.value(t.down)
			.name("up")
			.value(t.up - t.down);
		j.name("late").value(t.late).name("board").value(t.board).name("key").value(t.key);
		j.name("level").value(t.level).name("did").value(t.did.id());
		if (t.text > 0) j.name("us")
			.beginArray()
			.value(t.text / US)
			.value(t.offers / US)
			.endArray();
		j.name("path").beginArray();
		int shown = Math.min(t.points, POINTS);
		for (int i = 0; i < shown; i++) {
			int at = FIELDS * kept(i, shown, t.points);
			j.beginArray().value((long) t.path[at]);
			LogLine.rounded(j, t.path[at + 1], 1);
			LogLine.rounded(j, t.path[at + 2], 1);
			LogLine.rounded(j, t.path[at + 3], 3);
			LogLine.rounded(j, t.path[at + 4], 3);
			j.endArray();
		}
		j.endArray();
		near(j, t);
	}

	/** Which point a long path keeps in this place: the first, the last, and others evenly between them. */
	private static int kept(int i, int shown, int all) {
		return shown < 2 ? i : (int) ((i * (all - 1L)) / (shown - 1));
	}

	/** The likeliest keys, each with its share of all the chances. */
	private static void near(JsonWriter j, final Touch t) throws IOException {
		if (t.near.isEmpty()) return;
		List<Integer> order = new ArrayList<Integer>();
		for (int i = 0; i < t.near.size(); i++) order.add(i);
		Collections.sort(
			order,
			new Comparator<Integer>() {
				public int compare(Integer a, Integer b) {
					return Double.compare(t.chances.get(b), t.chances.get(a));
				}
			}
		);
		double most = t.chances.get(order.get(0)),
			all = 0;
		for (double c : t.chances) all += Math.exp(c - most);
		j.name("near").beginArray();
		for (int i : order.subList(0, Math.min(NEAR, order.size()))) {
			j.beginArray().value(t.near.get(i));
			LogLine.rounded(j, Math.exp(t.chances.get(i) - most) / all, 3);
			j.endArray();
		}
		j.endArray();
	}

	/** A text written before the cursor, in the place of so many characters. */
	void writes(final By by, final int gone, final String text) {
		if (!open()) return;
		final int touch = acting == null ? 0 : acting.number,
			word = by.tells() ? words.write(gone, text) : 0;
		if (!by.tells()) words.forget();
		add(
			new Moment("write") {
				void fields(JsonWriter j) throws IOException {
					super.fields(j);
					if (touch > 0) j.name("touch").value(touch);
					word(j, word);
					write(j, by, gone, text);
				}
			}
		);
	}

	/** The word it belongs to, when it is known. */
	private static void word(JsonWriter j, int word) throws IOException {
		if (word > 0) j.name("word").value(word);
	}

	static void write(JsonWriter j, By by, int gone, String text) throws IOException {
		j.name("by").value(by.id()).name("gone").value(gone);
		if (by.tells()) j.name("text").value(text);
		else j.name("length").value(text.codePointCount(0, text.length()));
	}

	/** What the bar offers now, each with its kind, its text and its score, or null for one without. */
	void offers(final List<Object[]> tips) {
		if (!open()) return;
		StringBuilder all = new StringBuilder();
		for (Object[] t : tips) all.append(t[0]).append(t[1]).append('\n');
		String now = all.toString();
		if (now.equals(offered)) return;
		offered = now;
		add(
			new Moment("offer") {
				void fields(JsonWriter j) throws IOException {
					super.fields(j);
					offer(j, tips);
				}
			}
		);
	}

	static void offer(JsonWriter j, List<Object[]> tips) throws IOException {
		j.name("tips").beginArray();
		for (Object[] t : tips) {
			j.beginArray()
				.value((String) t[0])
				.value((String) t[1]);
			if (t[2] != null) j.value((Number) t[2]);
			j.endArray();
		}
		j.endArray();
	}

	/** A word the keyboard changed. */
	void mends(String typed, String good) {
		judged("mend", typed, good);
	}

	/** A change the user took back. */
	void refuses(String typed, String good) {
		judged("refuse", typed, good);
	}

	private void judged(String kind, final String typed, final String good) {
		if (!open()) return;
		add(
			new Moment(kind) {
				void fields(JsonWriter j) throws IOException {
					super.fields(j);
					j.name("typed").value(typed).name("good").value(good);
				}
			}
		);
	}

	/** One character erased. */
	void erases() {
		if (!open()) return;
		final int word = words.erase();
		add(
			new Moment("erase") {
				void fields(JsonWriter j) throws IOException {
					super.fields(j);
					word(j, word);
				}
			}
		);
	}

	// ----- How long it takes -----

	/** One frame of the keyboard, in nanoseconds, and whether the screen waited for it. */
	void frame(long ns, boolean late) {
		frames++;
		if (late) slow++;
		drawing += ns;
		worst = Math.max(worst, ns);
	}

	/** The keys leave the screen: what was drawn, what the process holds, and all of it to the files. */
	void hides() {
		if (frames > 0) {
			final int n = frames,
				late = slow;
			final long mean = drawing / frames / US,
				most = worst / US;
			frames = slow = 0;
			drawing = worst = 0;
			add(
				new Moment("frames") {
					void fields(JsonWriter j) throws IOException {
						super.fields(j);
						j.name("n").value(n).name("slow").value(late).name("mean").value(mean).name("worst").value(most);
					}
				}
			);
			final Runtime r = Runtime.getRuntime();
			add(
				new Moment("memory") {
					void fields(JsonWriter j) throws IOException {
						super.fields(j);
						j.name("java").value((r.totalMemory() - r.freeMemory()) / KB);
						j.name("native").value(Debug.getNativeHeapAllocatedSize() / KB);
					}
				}
			);
		}
		flush();
	}

	// ----- The writing -----

	private void add(LogLine l) {
		boolean full, first;
		synchronized (this) {
			waiting.add(l);
			full = waiting.size() == BATCH;
			first = !asked;
			asked = true;
		}
		if (full) flush();
		else if (first) logger.soon(saving);
	}

	private final Runnable saving = new Runnable() {
		public void run() {
			save();
		}
	};

	private void flush() {
		logger.later(saving);
	}

	/** Makes text of what waits, and writes it. */
	void save() {
		List<LogLine> lines;
		synchronized (this) {
			asked = false;
			if (waiting.isEmpty()) return;
			lines = waiting;
			waiting = new ArrayList<LogLine>();
		}
		StringBuilder b = new StringBuilder();
		for (LogLine l : lines) b.append(l);
		logger.write(LogFiles.Kind.DETAILED, b.toString());
	}

	/** The setting went off. */
	void ends() {
		open = false;
		over = true;
		flush();
	}
}

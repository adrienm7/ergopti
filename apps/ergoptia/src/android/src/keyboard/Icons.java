package keyboard;

import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.RectF;
import java.util.HashMap;
import java.util.Map;

/**
 * The drawings of the keys that type nothing, as strokes on a 24 × 24 grid. The notation is that of SVG paths
 * (M, L, H, V, Q, C, Z, absolute), with three additions: O cx cy r for a circle, R x y w h r for a rounded
 * rectangle, and a bar, after which the strokes are paler.
 */
final class Icons {

	static final String SETTINGS = Layers.sign("settings"),
		CLIPS = Layers.sign("clips"),
		SPEAK = Layers.sign("speak"),
		VOICE = Layers.sign("voice"),
		EMOJI = Layers.sign("emoji"),
		BACK = Layers.sign("back"),
		DELETE = Layers.sign("delete"),
		ARROW_UP = Layers.sign("lineup"),
		ARROW_DOWN = Layers.sign("linedown"),
		SHIFT = "M12 4L20 12.5H15.5V19.5H8.5V12.5H4Z",
		ENTER = Layers.sign("enter"),
		GLOBE = "R2.5 6 19 12 2M6.5 10H6.6M10.2 10H10.3M13.8 10H13.9M17.4 10H17.5M8 14H16",
		WORLD = Layers.sign("globe"),
		LEFT = Layers.sign("left"),
		RIGHT = Layers.sign("right"),
		HIDE = Layers.sign("hide"),
		FILTER = "M4 6H20M7 12H17M10 18H14",
		SORT = "M8 5V19M4.5 15.5L8 19L11.5 15.5M16 19V5M12.5 8.5L16 5L19.5 8.5",
		TAB = Layers.sign("tab"),
		UNDO = Layers.sign("undo"),
		COPY = Layers.sign("copy"),
		PASTE = Layers.sign("paste"),
		ALL = Layers.sign("all"),
		NEXT = "M9 6L15 12L9 18",
		HOME = "M4 11.5L12 4L20 11.5M6 10V20H18V10M10 20V14H14V20",
		GRID = Layers.sign("layouts"),
		COLORS =
			"M12 3C8 8 6 11 6 14.5C6 18 8.7 20.5 12 20.5C15.3 20.5 18 18 18 14.5C18 11 16 8 12 3ZM9.5 15C9.8 16.5 10.8 17.3 12 17.5",
		MOVES = "O7 7 2.4O7 17 2.4M12 7H20M17 4L20 7L17 10M12 17H20M17 14L20 17L17 20",
		SPARK = "M12 3L14.2 9.8L21 12L14.2 14.2L12 21L9.8 14.2L3 12L9.8 9.8Z",
		LOCK = "R5 11 14 9 2M8 11V8Q8 4 12 4Q16 4 16 8V11",
		SAVE = "M12 4V15M7 10L12 15L17 10M5 20H19",
		TOP = "R3 5 18 14 2M3 10H21",
		MIDDLE = "R3 5 18 14 2M9 5V19M15 5V19",
		LAYERS = "M12 3.5L20.5 8L12 12.5L3.5 8ZM3.5 12L12 16.5L20.5 12M3.5 16L12 20.5L20.5 16",
		HANDS = Layers.sign("hands"),
		FAR_LEFT = Layers.sign("word"),
		FAR_RIGHT = Layers.sign("deleteword"),
		WORD_LEFT = Layers.sign("wordleft"),
		WORD_RIGHT = Layers.sign("wordright"),
		TO_START = Layers.sign("start"),
		TO_END = Layers.sign("end"),
		HOLLOW_BACK = "M9 5H20Q22 5 22 7V17Q22 19 20 19H9L2.5 12Z",
		HOLLOW_DELETE = "M15 5H4Q2 5 2 7V17Q2 19 4 19H15L21.5 12Z",
		CAPS = Layers.sign("lock"),
		CUT = Layers.sign("cut"),
		SELECT = "M5 4V20M3 4H7M3 20H7M19 4V20M17 4H21M17 20H21M9 12H15",
		// The hash stands where a letter would, so its signs go below the grid.
		SIGNS =
			"M10.65 5L8.35 19M15.65 5L13.35 19M6.84 9.62H17.84M6.16 14.38H17.16|M7.5 21.8V26.6M5.1 24.2H9.9M13.9 22.8H18.9M13.9 25.6H18.9",
		SIGNS_CENTERED =
			"M10.8 2.4L8.8 14.6M15.2 2.4L13.2 14.6M7.55 6.43H17.05M6.95 10.57H16.45|M7.2 17.5V22.5M4.7 20H9.7M14 18.5H19.2M14 21.5H19.2",
		SPACE = "M4 10V16H20V10",
		DIALS = "M6 5H6.1M12 5H12.1M18 5H18.1M6 11H6.1M12 11H12.1M18 11H18.1M6 17H6.1M12 17H12.1M18 17H18.1M12 21.5H12.1",
		GIF =
			"R2.5 5 19 14 3M10 10Q9.3 9.2 8.2 9.2Q5.8 9.2 5.8 12Q5.8 14.8 8.2 14.8Q9.5 14.8 10 14V12.4H8.6M12.8 9.4V14.6M18.4 9.4H15.6V14.6M15.6 12H17.8",
		PASSWORDS = "O7.5 12 4M11.5 12H21V15.5M17 12V15",
		KEYS = "R2.5 6 19 12 2M6 10H6.1M10 10H10.1M14 10H14.1M18 10H18.1M8 14H16",
		HASH = "M9.5 4L7.5 20M16.5 4L14.5 20M4.5 9H20M4 15H19.5",
		DIAMOND = "M12 3.5L20.5 12L12 20.5L3.5 12Z",
		BRACES =
			"M9 4Q6.5 4 6.5 6.5V9.5Q6.5 12 4 12Q6.5 12 6.5 14.5V17.5Q6.5 20 9 20M15 4Q17.5 4 17.5 6.5V9.5Q17.5 12 20 12Q17.5 12 17.5 14.5V17.5Q17.5 20 15 20M12 12H12.1",
		TWO_LAYERS = "M12 4.5L20.5 10L12 15.5L3.5 10ZM3.5 14.5L12 20L20.5 14.5",
		OPTION = "M3.5 6.5H8.5L15.5 17.5H20.5M14 6.5H20.5",
		CORNER = "R4 4 16 16 2M15 15H16",
		TWO_UP = "M6 11.5L12 5.5L18 11.5M6 18.5L12 12.5L18 18.5",
		REDO = Layers.sign("redo"),
		LESS = "M15 6L9 12L15 18",
		STAND = Layers.sign("stand"),
		SPREAD = "M3 12H21M7 8L3 12L7 16M17 8L21 12L17 16",
		HANDLE = "M4 10H20M4 14H20",
		CORNERED = "M4 4L20 20M4 10V4H10M14 20H20V14",
		LOW = "R3 5 18 14 2M3 14H21",
		SIZE = "M4 20L20 4M4 14V20H10M14 4H20V10",
		TYPE = Layers.sign("text"),
		BOLT = "M13 3L5 14H11L10 21L19 10H13Z",
		/** A letter behind a shield: the text is left as it is typed. */
		QUIET = "M12 3L19 5.5V11Q19 17.5 12 21Q5 17.5 5 11V5.5ZM9 15L12 7.5L15 15M10.2 12.5H13.8",
		CLOCK = "O12 12 9M12 7V12L15.5 14",
		PERSON = "O12 8 4M4.5 20.5C4.5 16.5 8 14.5 12 14.5C16 14.5 19.5 16.5 19.5 20.5",
		LEAF = "M5 19C3 10 9 4 20 4C20 15 14 21 5 19ZM4 20.5L13 11",
		CUP = "M4 9H16V15Q16 19 12 19H8Q4 19 4 15ZM16 10.5H18Q20.5 10.5 20.5 13Q20.5 15.5 18 15.5H16M8 3V5.5M12 3V5.5",
		CAR = "M3.5 17V12.5L6 6.5H18L20.5 12.5V17ZM3.5 12H20.5M7 14.5H7.1M17 14.5H17.1M6 17V19.5M18 17V19.5",
		BALL = "O12 12 9M12 3V21M3 12H21M5.6 5.6C9 9 9 15 5.6 18.4M18.4 5.6C15 9 15 15 18.4 18.4",
		BULB = "M9 17C9 14.5 6 13.5 6 9.5C6 6 8.7 3.5 12 3.5C15.3 3.5 18 6 18 9.5C18 13.5 15 14.5 15 17ZM9.5 20.5H14.5",
		HEART =
			"M12 20C5 15 3 12 3 8.8C3 6 5 4 7.6 4C9.5 4 11 5 12 6.8C13 5 14.5 4 16.4 4C19 4 21 6 21 8.8C21 12 19 15 12 20Z",
		FLAG = "M5 21V4M5 4.5C9 2.5 13 7 19 4.5V13.5C13 16 9 11.5 5 13.5",
		SEND = "M3.5 12L20.5 4L15 20.5L11.5 13.5ZM11.5 13.5L20.5 4",
		GO = "M4 12H20M14 6L20 12L14 18",
		DONE = "M4.5 12.5L10 18L20 6.5",
		SEARCH = "O10.5 10.5 6.5M15.5 15.5L20.5 20.5",
		CROSS = "M6 6L18 18M18 6L6 18",
		MINUS = "M5 12H19",
		PLUS = "M5 12H19M12 5V19",
		PIN = "M9 4H15L14.5 10L17.5 13.5H6.5L9.5 10ZM12 13.5V20.5",
		SHARE = "O6 12 2.6O17.5 5.5 2.6O17.5 18.5 2.6M8.3 10.7L15.2 6.8M8.3 13.3L15.2 17.2",
		EDIT = "M4.5 19.5L5.5 15L15.5 5L19 8.5L9 18.5ZM13 7.5L16.5 11",
		TRASH = "M4.5 6.5H19.5M9.5 6.5V4H14.5V6.5M6.5 6.5L7.5 20H16.5L17.5 6.5M10 10V16.5M14 10V16.5",
		LINK = "M10 14L14 10M8.5 11.5L6 14C3 17 7 21 10 18L12.5 15.5M11.5 8.5L14 6C17 3 21 7 18 10L15.5 12.5",
		MAIL = "R3 5.5 18 13 2M3.5 7L12 13L20.5 7",
		CODE = "M9 4L7 20M17 4L15 20M4.5 9H20M4 15H19.5",
		PICTURE = "R3.5 4.5 17 15 2M4 17L9.5 11.5L13.5 15.5L16 13L20 17O15.5 9 .8",
		BOOK = "M5 18V6Q5 4 7 4H19V20H7Q5 20 5 18ZM5 18Q5 16 7 16H19M9 8H15M9 11.5H13",
		CHART = "M4 20H20M7 20V13M12 20V5M17 20V9",
		CARDS = "R3.5 4 7.5 9 1.5R13 4 7.5 6 1.5R3.5 15 7.5 5 1.5R13 12 7.5 8 1.5",
		ROWS = "M4 6H20M4 12H20M4 18H20",
		PHONE = "M5 4H8.5L10.5 8.5L8 10.5Q10 14 13.5 16L15.5 13.5L20 15.5V19Q20 20.5 18.5 20.5Q4 19.5 3.5 5.5Q3.5 4 5 4Z",
		MONEY = "M17.5 6.5Q15.5 4.5 13 4.5Q7.5 4.5 7.5 12Q7.5 19.5 13 19.5Q15.5 19.5 17.5 17.5M4.5 10H14M4.5 14H13",
		DATES = "R3.5 5.5 17 15 2M3.5 10H20.5M8 3V7M16 3V7";

	/** The share of the ink kept by the strokes that follow a bar. */
	private static final float PALER = .55f;
	/** The side of the grid. */
	private static final float SIDE = Shared.Tuning.SIGNS_SIDE;
	private static final Map<String, Path> READ = new HashMap<String, Path>();
	private static final Paint PEN = new Paint(Paint.ANTI_ALIAS_FLAG);

	private Icons() {}

	/** Draws an icon centered on x, y; `full` fills it, for a key that is on. */
	static void draw(Canvas c, String icon, float x, float y, float size, int color, boolean full) {
		int cut = icon.indexOf('|');
		if (cut >= 0) {
			draw(c, icon.substring(0, cut), x, y, size, color, full);
			int alpha = Math.round((color >>> 24) * PALER);
			draw(c, icon.substring(cut + 1), x, y, size, (color & 0xffffff) | (alpha << 24), full);
			return;
		}
		Path p = READ.get(icon);
		if (p == null) {
			p = read(icon);
			READ.put(icon, p);
		}
		PEN.setStyle(full ? Paint.Style.FILL_AND_STROKE : Paint.Style.STROKE);
		PEN.setStrokeWidth((float) Shared.Tuning.SIGNS_LINE);
		PEN.setStrokeCap(Paint.Cap.ROUND);
		PEN.setStrokeJoin(Paint.Join.ROUND);
		PEN.setColor(color);
		c.save();
		c.translate(x - size / 2, y - size / 2);
		c.scale(size / SIDE, size / SIDE);
		c.drawPath(p, PEN);
		c.restore();
	}

	private static Path read(String s) {
		Path p = new Path();
		float x = 0,
			y = 0;
		for (int i = 0; i < s.length(); ) {
			char op = s.charAt(i++);
			int j = i;
			while (j < s.length() && !Character.isLetter(s.charAt(j))) j++;
			String[] t = s.substring(i, j).trim().split(" ");
			float[] n = new float[t.length];
			if (op != 'Z') for (int k = 0; k < n.length; k++) n[k] = Float.parseFloat(t[k]);
			i = j;
			switch (op) {
				case 'M':
					p.moveTo((x = n[0]), (y = n[1]));
					break;
				case 'L':
					p.lineTo((x = n[0]), (y = n[1]));
					break;
				case 'H':
					p.lineTo((x = n[0]), y);
					break;
				case 'V':
					p.lineTo(x, (y = n[0]));
					break;
				case 'Q':
					p.quadTo(n[0], n[1], (x = n[2]), (y = n[3]));
					break;
				case 'C':
					p.cubicTo(n[0], n[1], n[2], n[3], (x = n[4]), (y = n[5]));
					break;
				case 'O':
					p.addCircle(n[0], n[1], n[2], Path.Direction.CW);
					break;
				case 'R':
					p.addRoundRect(new RectF(n[0], n[1], n[0] + n[2], n[1] + n[3]), n[4], n[4], Path.Direction.CW);
					break;
				case 'Z':
					p.close();
					break;
				default:
					throw new IllegalArgumentException("icon: " + op);
			}
		}
		return p;
	}
}

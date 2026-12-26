package keyboard;

import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.List;

/**
 * The keys between the two hands, on a keyboard cut in two. Written as rows from top to bottom, separated by « / »: the
 * cells of Bottom, then « * » and the height when the row is not one key high. An empty text keeps the place free.
 */
final class Center {

	/** Ready-made centers: name, why, rows. */
	static final String[][] MODELS = {
		{
			"Effacer et se déplacer",
			"À gauche vers la gauche, à droite vers la droite ; ce qui sert le plus est en bas",
			"undo:1,all:1,redo:1/left:1,updown:1,right:1/wordleft:1.5,wordright:1.5/word:1.5,deleteword:1.5/back:1.5,delete:1.5",
		},
		{
			"Flèches et suppressions",
			"En bas, sous les pouces ; le haut reste libre",
			"-/-/-/delete:1.5,deleteword:1.5/left:1,updown:1,right:1",
		},
		{ "Rien", "La place reste libre", "" },
		{ "Une colonne", "Effacer et supprimer, une lettre ou un mot", "back:1.4/word:1.4/delete:1.4/deleteword:1.4" },
		{ "Un grand Effacer", "Une seule grosse touche", "back:1.6*3" },
		{
			"Grandes et petites",
			"Effacer en grand, les autres dessous",
			"back:2/word:1,deleteword:1/enter:1.5/left:1,right:1",
		},
		{
			"Deux colonnes",
			"À gauche ce qui efface avant, à droite ce qui efface après",
			"back:1,delete:1/word:1,deleteword:1/undo:1,paste:1/left:1,right:1",
		},
		{
			"Flèches",
			"Les quatre flèches et de quoi effacer",
			"back:1.5,delete:1.5/word:1.5,deleteword:1.5/left:1,updown:1,right:1",
		},
		{
			"Pavé numérique",
			"Trois colonnes de chiffres",
			"text=7=:1,text=8=:1,text=9=:1/text=4=:1,text=5=:1,text=6=:1/text=1=:1,text=2=:1,text=3=:1/text=0=:1,text=%2C=:1,back:1",
		},
	};
	/** A row left free. */
	private static final String NOTHING = "-";
	/** Free space around the keys, and the least width worth drawing, in key units. */
	private static final float LEAST = .5f;
	static final float LOWEST = .5f,
		HIGHEST = 3;

	static final class Row {

		List<Bottom.Cell> cells;
		float h;

		Row(List<Bottom.Cell> cells, float h) {
			this.cells = cells;
			this.h = h;
		}

		float width() {
			float w = 0;
			for (Bottom.Cell c : cells) w += c.w;
			return w;
		}
	}

	private Center() {}

	static List<Row> parse(String s) {
		List<Row> r = new ArrayList<Row>();
		for (String t : s.split("/")) {
			int i = t.lastIndexOf('*');
			float h = 1;
			if (i >= 0) try {
				h = Math.max(LOWEST, Math.min(HIGHEST, Float.parseFloat(t.substring(i + 1))));
				t = t.substring(0, i);
			} catch (NumberFormatException e) {
				continue;
			}
			if (t.equals(NOTHING)) {
				r.add(new Row(new ArrayList<Bottom.Cell>(), h));
				continue;
			}
			List<Bottom.Cell> l = Bottom.parse(t);
			for (int k = l.size() - 1; k >= 0; k--) if (l.get(k).id.equals("|")) l.remove(k);
			if (!l.isEmpty()) r.add(new Row(l, h));
		}
		return r;
	}

	static String write(List<Row> rows) {
		StringBuilder b = new StringBuilder();
		for (Row r : rows) {
			if (b.length() > 0) b.append('/');
			b.append(r.cells.isEmpty() ? NOTHING : Bottom.write(r.cells));
			if (r.h != 1) b.append('*').append(Math.round(r.h * 100) / 100f);
		}
		return b.toString();
	}

	/** How far apart the two halves must stand to hold these rows. */
	/** The width of its rows, in keys; 0 when there is none. */
	static float width(String s) {
		float w = 0;
		for (Row r : parse(s)) w = Math.max(w, r.width());
		return w;
	}

	/** Draws the rows from the top of the keyboard, each centered in the space its neighbors leave. */
	static void draw(Board b, String s, float apart) {
		List<Row> rows = parse(s);
		float all = 0,
			y = 0;
		for (Row r : rows) all += r.h;
		// Free rows at the top give way first, so that the others keep their place beside the letters.
		while (all > b.height() + .01f && !rows.isEmpty() && rows.get(0).cells.isEmpty()) all -= rows.remove(0).h;
		float scale = Math.min(1, b.height() / Math.max(all, 1));
		List<Board.Key> halves = new ArrayList<Board.Key>(b.keys);
		for (Row r : rows) {
			float h = r.h * scale;
			float[] free = free(halves, y, y + h);
			float room = free[1] - free[0] - 2 * apart,
				u = Math.min(1, room / r.width()),
				x = (free[0] + free[1] - u * r.width()) / 2;
			if (room >= LEAST) for (Bottom.Cell c : r.cells) {
				if (c.id.equals(Bottom.UP_DOWN)) {
					Board.Key up = new Board.Key(Board.ARROW_UP, null, x, y, c.w * u),
						down = new Board.Key(Board.ARROW_DOWN, null, x, y, c.w * u);
					Board.halves(up, down, h);
					b.keys.add(up);
					b.keys.add(down);
					x += c.w * u;
					continue;
				}
				Board.Key k = new Board.Key(Bottom.kind(c.id), c.text, x, y, c.w * u);
				k.label = c.label;
				k.h = h;
				b.keys.add(k);
				x += c.w * u;
			}
			y += h;
		}
	}

	/** The widest space without a key between these two heights: from, to. */
	private static float[] free(List<Board.Key> keys, float top, float bottom) {
		List<Board.Key> l = new ArrayList<Board.Key>();
		for (Board.Key k : keys) if (k.y < bottom - .01f && k.y + k.h > top + .01f) l.add(k);
		Collections.sort(
			l,
			new Comparator<Board.Key>() {
				public int compare(Board.Key a, Board.Key b) {
					return Float.compare(a.x, b.x);
				}
			}
		);
		float[] best = { 0, 0 };
		float end = l.isEmpty() ? 0 : l.get(0).x + l.get(0).w;
		for (Board.Key k : l) {
			if (k.x - end > best[1] - best[0]) best = new float[] { end, k.x };
			end = Math.max(end, k.x + k.w);
		}
		return best;
	}

	/** The first model, without the key that stands beside the digits when they are hidden. */
	static String usual(boolean digits) {
		String s = MODELS[0][2];
		return digits ? s : s.substring(s.indexOf('/') + 1);
	}

	/** Whether these rows remove a letter and a word, so that the last row need not. */
	static boolean erases(String s) {
		boolean back = false,
			word = false;
		for (Row r : parse(s))
			for (Bottom.Cell c : r.cells) {
				back |= c.id.equals("back");
				word |= c.id.equals("word");
			}
		return back && word;
	}

	/** The model these rows are, or -1 when the user changed them. */
	static int model(String s) {
		for (int i = 0; i < MODELS.length; i++) if (MODELS[i][2].equals(s)) return i;
		return -1;
	}

	static String name(String s) {
		int i = model(s);
		return i < 0 ? "Personnalisé" : MODELS[i][0];
	}
}

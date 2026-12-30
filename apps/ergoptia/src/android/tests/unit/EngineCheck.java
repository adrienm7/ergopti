package keyboard;

import java.nio.file.*;
import java.util.*;

public class EngineCheck {

	/** The first problems are enough to find the fault. */
	static final int SHOWN = 40;
	static int problems;

	static void problem(String what) {
		if (problems++ < SHOWN) System.out.println(what);
	}

	private static Layout layout(String id) throws Exception {
		return Packs.parsed(id, Packs.line(Files.newInputStream(Paths.get("out/files/layouts.txt")), id));
	}

	public static void main(String[] a) throws Exception {
		Hotstrings h = new Hotstrings();
		for (String f : new String[] {
			"distances_reduction.qu",
			"french_autocorrection",
			"french_magickey",
			"autocorrection",
			"magic_key",
		})
			Store.read(
				h,
				new String(
					Files.readAllBytes(
						Paths.get("out", Store.language(f) == null ? "assets" : "files", "hotstrings", f + ".tsv")
					),
					"UTF-8"
				)
			);
		int n = 0,
			bad = 0;
		long t = System.nanoTime();
		for (String s : new String(Files.readAllBytes(Paths.get("out/cases.tsv")), "UTF-8").split("\n")) {
			String[] c = s.split("\t", -1);
			for (int i = 0; i < c.length; i++) c[i] = c[i].replace("\\n", "\n").replace("\\t", "\t");
			Hotstrings.Edit e = h.match(c[0], c[1]);
			String g = e == null ? "-1||" : e.remove + "|" + e.insert + "|" + e.restore,
				w = c[2] + "|" + c[3] + "|" + c[4];
			n++;
			if (!g.equals(w) && bad++ < 8) problem("DIFF [" + c[0] + "][" + c[1] + "] js=" + w + " java=" + g);
		}
		System.out.println(n + " cases, " + bad + " different, " + (System.nanoTime() - t) / n + " ns each");
		int lay = 0;
		org.json.JSONObject BOARDS = new org.json.JSONObject(
			new String(Files.readAllBytes(Paths.get("out/assets/boards.json")), "UTF-8")
		);
		org.json.JSONArray index = new org.json.JSONArray(
			new String(Files.readAllBytes(Paths.get("out/files/index.json")), "UTF-8")
		);
		for (int at = 0; at < index.length(); at++) {
			String name = index.getJSONArray(at).getString(0);
			Layout l = layout(name);
			lay++;
			// A layout of big keys comes with its own board, which BigTest and the package's boards.test.js hold.
			if (l.big != null) continue;
			for (String d : l.dead.keySet())
				if (
					l.show("\u0001" + d).equals("★") != d.matches(".*(1dk|odk|star).*") && (d.matches("1dk|odk") || l.layer(d))
				) problem("STAR " + l.id + " " + d);
			java.util.List<Board> bl = new ArrayList<>();
			for (boolean ansi : new boolean[] { false, true })
				for (boolean d : new boolean[] { true, false })
					for (float g : new float[] { 0, 2.4f }) bl.add(Board.iso(l, g, d, Bottom.HANDS, ansi, false));
			for (boolean d : new boolean[] { true, false }) {
				bl.add(Board.compact(l, 0, d, Bottom.COMPACT, "show", "right"));
				for (String id : BOARDS.keySet()) {
					org.json.JSONArray q = BOARDS.getJSONArray(id);
					String[][] k = new String[q.length()][];
					for (int i = 0; i < k.length; i++) k[i] = q.getString(i).split(" ");
					for (float g : new float[] { 0, 2.4f }) bl.add(Board.columns(l, k, g, d, Bottom.HANDS, false));
				}
			}
			java.util.Set<Board> small = new HashSet<>();
			small.add(bl.get(8));
			small.add(bl.get(8 + (bl.size() - 8) / 2));
			int kept = bl.size();
			for (String la : Board.LAST)
				for (String mi : Board.MIDDLE)
					for (boolean d : new boolean[] { true, false }) {
						for (float g : new float[] { 0, 3 }) {
							Board x = Board.compact(l, g, d, g > 0 ? Bottom.HANDS : Bottom.COMPACT, la, mi);
							small.add(x);
							if (la.equals("hide") || mi.equals("hide")) bl.add(x);
							else bl.add(kept++, x);
						}
					}
			for (boolean ansi : new boolean[] { false, true })
				for (boolean d : new boolean[] { true, false })
					for (float g : new float[] { 0, 2.4f }) bl.add(Board.iso(l, g, d, Bottom.HANDS, ansi, true));
			bl.add(Board.signs());
			Board[] bs = bl.toArray(new Board[0]);
			for (int bi = 0; bi < kept; bi++) for (String c : l.rows.keySet())
				if (
					!c.equals("Space") &&
					Layout.letter(l.rows.get(c)[0]) &&
					!(small.contains(bs[bi]) && c.matches("Digit.|Backquote|Minus|Equal"))
				) {
					boolean in = false;
					for (Board.Key k : bs[bi].keys) in |= c.equals(k.code);
					if (!in) problem("LOST " + l.id + " " + c + " board " + bi);
				}
			for (int q = 0; q < bs.length; q++) {
				Board b = bs[q];
				for (int i = 0; i < b.keys.size(); i++) {
					Board.Key x = b.keys.get(i);
					if (x.x < -.01 || x.x + x.w > b.width + .01 || x.y + x.h > b.height() + .01 || x.y < -.01) problem(
						"OUT " + l.id + q + x.code
					);
					for (int j = i + 1; j < b.keys.size(); j++) {
						Board.Key y = b.keys.get(j);
						if (x.x + x.w > y.x + .01 && y.x + y.w > x.x + .01 && x.y + x.h > y.y + .01 && y.y + y.h > x.y + .01) {
							problem("OVERLAP " + l.id + " " + q + " " + x.code + x.kind + " " + y.code + y.kind);
							i = 999;
							break;
						}
					}
				}
			}
			for (Board b : bs) {
				int en = 0,
					st = 0,
					sp = 0,
					bk = 0;
				for (Board.Key k : b.keys) {
					if (k.kind == Board.ENTER) en++;
					if (k.kind == Board.STAR) st++;
					if (k.kind == Board.SPACE) sp++;
					if (k.kind == Board.BACK) bk++;
				}
				if (en == 0 || sp == 0 || bk == 0 || (st == 0 && b != bs[bs.length - 1])) problem(
					"MISSING " + l.id + " " + Arrays.asList(bs).indexOf(b)
				);
			}
			if (l.id.equals("ergopti")) System.out.println(bs.length + " boards each");
		}
		for (String id : new String[] { "ergopti", "ergol", "bepo", "optimot" }) {
			Layout w = layout(id),
				g = Layout.parse(
					id,
					Keylayout.read(Files.readAllBytes(Paths.get(a[0] + "/" + id + "/" + id + ".keylayout"))).toString()
				);
			int same = 0,
				dif = 0,
				ds = 0,
				dd = 0;
			StringBuilder ex = new StringBuilder();
			for (String c : w.rows.keySet())
				for (int q = 0; q < 4; q++) {
					String x = w.rows.get(c)[q],
						y = g.rows.containsKey(c) ? g.rows.get(c)[q] : null;
					if (Objects.equals(x, y) || (Layout.isDead(x) && Layout.isDead(y))) same++;
					else {
						dif++;
						if (dif < 6) ex.append(" ").append(c).append(q).append("[").append(x).append("|").append(y).append("]");
					}
				}
			for (String d : w.dead.keySet())
				for (String k : w.dead.get(d).keySet()) {
					String y = g.dead.containsKey(d) ? g.dead.get(d).get(k) : null;
					if (Objects.equals(w.dead.get(d).get(k), y)) ds++;
					else {
						dd++;
						if (dd < 4) ex.append(" ")
							.append(d)
							.append("+")
							.append(k)
							.append("[")
							.append(w.dead.get(d).get(k))
							.append("|")
							.append(y)
							.append("]");
					}
				}
			System.out.println(
				"import " + id + ": " + same + " same, " + dif + " different, dead " + ds + " same, " + dd + " different" + ex
			);
		}
		System.out.println(lay + " layouts");
		if (n == 0 || lay == 0) problem("NOTHING: no case or no layout was read");
		if (problems > 0) {
			System.out.println(problems + " problems");
			System.exit(1);
		}
	}
}

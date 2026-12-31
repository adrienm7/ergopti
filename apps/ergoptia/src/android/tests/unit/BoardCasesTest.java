package keyboard;

import java.io.File;
import java.nio.file.Files;
import java.util.ArrayList;
import java.util.Iterator;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Assert;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.annotation.Config;

/** Where every key of a board stands, on every phone alike (boards.cases.json, which says how a case reads). */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34)
public class BoardCasesTest {

	private static Board board(JSONObject one) throws Exception {
		android.content.Context c = RuntimeEnvironment.getApplication();
		Layout l = Store.layout(c, one.getString("layout"));
		float gap = (float) one.getDouble("gap");
		boolean digits = one.getBoolean("digits"),
			hidden = one.getString("last").equals("hide");
		String shape = one.getString("shape"),
			center = one.getString("center"),
			row = (Center.hasBack(center) ? Bottom.BETWEEN : "") + one.getString("row");
		if (shape.equals("iso") || shape.equals("ansi")) return Board.iso(
			l,
			gap,
			digits,
			row,
			shape.equals("ansi"),
			hidden
		);
		if (!shape.equals("compact")) return Board.columns(l, Store.board(c, shape), gap, digits, row, hidden);
		String last = one.getString("last"),
			middle = one.getString("middle"),
			before = one.getString("before");
		return Board.compact(l, gap, digits, row, last, middle, before, one.getString("zero"), one.getString("beyond"));
	}

	/** A thousandth of a key, a half always up: each language rounds a half its own way. */
	private static String number(float n) {
		return new java.math.BigDecimal(Math.floor(n * 1000d + .5) / 1000)
			.setScale(3, java.math.RoundingMode.HALF_EVEN)
			.stripTrailingZeros()
			.toPlainString();
	}

	private static String named(Board.Key k) {
		String name = k.kind == Board.CHAR ? k.code : k.kind == Board.TEXT ? "=" + k.code : Bottom.id(k.kind),
			width = number(k.w),
			height = number(k.h);
		if (!height.equals("1")) width += " " + height;
		return name + " " + number(k.x) + (width.equals("1") ? "" : " " + width);
	}

	/** The size of a board, then what stands at each height, from left to right. */
	private static List<String> shown(Board b) {
		List<Board.Key> keys = new ArrayList<>(b.keys);
		keys.sort((one, other) -> one.y != other.y ? Float.compare(one.y, other.y) : Float.compare(one.x, other.x));
		List<String> rows = new ArrayList<>();
		rows.add(number(b.width) + " x " + number(b.height()));
		String height = "";
		for (Board.Key k : keys) {
			String y = number(k.y);
			if (y.equals(height)) rows.set(rows.size() - 1, rows.get(rows.size() - 1) + ", " + named(k));
			else rows.add(y + " | " + named(k));
			height = y;
		}
		return rows;
	}

	@Test
	public void everyBoard() throws Exception {
		File cases = new File(System.getProperty("ergopti.touch"), "boards.cases.json");
		JSONObject all = new JSONObject(new String(Files.readAllBytes(cases.toPath()), "UTF-8")),
			usual = all.getJSONObject("defaults");
		JSONArray list = all.getJSONArray("cases");
		Assert.assertTrue(list.length() > 100);
		for (int i = 0; i < list.length(); i++) {
			JSONObject one = list.getJSONObject(i);
			String asked = one.toString();
			for (Iterator<String> n = usual.keys(); n.hasNext(); ) {
				String name = n.next();
				if (!one.has(name)) one.put(name, usual.get(name));
			}
			Board b = board(one);
			Center.draw(b, one.getString("center"), 0);
			if (one.getBoolean("sunk")) b.sinkDigits();
			List<String> expected = new ArrayList<>();
			for (int j = 0; j < one.getJSONArray("keys").length(); j++) expected.add(one.getJSONArray("keys").getString(j));
			Assert.assertEquals(asked, String.join("\n", expected), String.join("\n", shown(b)));
		}
	}

	@Test
	public void everyRow() throws Exception {
		File cases = new File(System.getProperty("ergopti.touch"), "boards.cases.json");
		JSONArray rows = new JSONObject(new String(Files.readAllBytes(cases.toPath()), "UTF-8")).getJSONArray("rows");
		Assert.assertTrue(rows.length() > 9);
		for (int i = 0; i < rows.length(); i++) {
			String row = rows.getJSONArray(i).getString(0);
			List<String> keys = new ArrayList<>();
			for (Bottom.Cell c : Bottom.parse(row)) {
				String text = c.text == null ? "" : " « " + c.text + " »" + (c.label.isEmpty() ? "" : " " + c.label);
				keys.add(c.id + " " + number(c.w) + text);
			}
			Assert.assertEquals(row, rows.getJSONArray(i).getString(1), String.join(", ", keys));
		}
	}
}

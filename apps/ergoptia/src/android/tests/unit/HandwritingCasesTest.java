package keyboard;

import ergopti.handwriting.Gesture;
import ergopti.handwriting.Ink;
import ergopti.handwriting.Reader;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;
import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Assert;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;

/**
 * The cases of the handwriting that both phones answer (reading.cases.json, which says how each reads): which words an ink
 * is, and what a stroke orders. HandwritingCasesTests.swift replays the same.
 */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34)
public class HandwritingCasesTest {

	static final Path PACKAGE = Paths.get(System.getProperty("ergopti.packages"), "features", "handwriting");
	/** What two machines may add up differently. */
	private static final double NEAR = .05;

	static JSONObject cases() throws Exception {
		Path file = PACKAGE.resolve("tests").resolve("common").resolve("unit").resolve("reading.cases.json");
		return new JSONObject(new String(Files.readAllBytes(file), StandardCharsets.UTF_8));
	}

	static Reader reader() throws Exception {
		return new Reader(Files.readAllBytes(PACKAGE.resolve("catalog").resolve("common").resolve("model.bin")));
	}

	static Ink.Stroke stroke(String points) {
		Ink.Stroke r = new Ink.Stroke(true);
		for (String p : points.split(" ")) {
			String[] at = p.split(",");
			r.add(Float.parseFloat(at[0]), Float.parseFloat(at[1]));
		}
		return r;
	}

	static Ink ink(String strokes) {
		Ink r = new Ink();
		for (String s : strokes.split(";")) r.add(stroke(s));
		return r;
	}

	private static Glide.Tree words(JSONObject from, JSONArray elisions) throws Exception {
		Map<String, Integer> all = new TreeMap<String, Integer>();
		for (java.util.Iterator<String> i = from.keys(); i.hasNext(); ) {
			String w = i.next();
			all.put(w, from.getInt(w));
		}
		byte[] scores = new byte[all.size()];
		int n = 0;
		for (int score : all.values()) scores[n++] = (byte) score;
		List<String> cut = new ArrayList<String>();
		for (int i = 0; i < elisions.length(); i++) cut.add(elisions.getString(i));
		return new Glide.Tree(all.keySet().toArray(new String[0]), scores).after(cut);
	}

	/** The readings as the cases write them, and what each costs apart. */
	private static String said(List<Reader.Word> words, List<Double> costs) {
		StringBuilder b = new StringBuilder();
		for (Reader.Word w : words) {
			if (b.length() > 0) b.append(" / ");
			if (w.apart) b.append('␣');
			String between = "";
			for (Reader.Reading r : w.readings) {
				b.append(between).append(r.text);
				between = " | ";
				costs.add((double) r.cost);
			}
		}
		return b.toString();
	}

	@Test
	public void eachInkIsItsWords() throws Exception {
		JSONObject all = cases();
		Reader reader = reader();
		Glide.Tree tree = words(all.getJSONObject("words"), all.getJSONArray("elisions"));
		JSONArray inks = all.getJSONArray("reading");
		Assert.assertTrue(inks.length() > 20);
		for (int i = 0; i < inks.length(); i++) {
			JSONArray one = inks.getJSONArray(i);
			List<Double> costs = new ArrayList<Double>();
			String said = said(reader.read(ink(one.getString(1)), all.getDouble("least"), all.getInt("most"), tree), costs);
			Assert.assertEquals(one.getString(0), one.getString(2).replaceAll(" -?\\d+\\.\\d\\d(?= [|/]|$)", ""), said);
			java.util.regex.Matcher m = java.util.regex.Pattern.compile("(-?\\d+\\.\\d\\d)(?= [|/]|$)").matcher(
				one.getString(2)
			);
			for (double cost : costs) {
				Assert.assertTrue(m.find());
				Assert.assertEquals(one.getString(0), Double.parseDouble(m.group(1)), cost, NEAR);
			}
		}
	}

	@Test
	public void eachOrderIsItsOwn() throws Exception {
		JSONArray all = cases().getJSONArray("gestures");
		Assert.assertTrue(all.length() > 10);
		for (int i = 0; i < all.length(); i++) {
			JSONArray one = all.getJSONArray(i);
			Assert.assertEquals(
				one.getString(0),
				Gesture.valueOf(one.getString(4).toUpperCase(java.util.Locale.ROOT)),
				Gesture.of(stroke(one.getString(1)), one.getDouble(2), one.getDouble(3))
			);
		}
	}

	@Test
	public void noInkIsNoWord() throws Exception {
		Assert.assertTrue(reader().read(new Ink(), 1, 3).isEmpty());
	}

	/** A long text of an unknown word is still read as its letters, and a stroke needs a point. */
	@Test
	public void whatNoWordHoldsIsReadAsItsLetters() throws Exception {
		JSONArray first = cases().getJSONArray("reading").getJSONArray(0);
		List<Reader.Word> words = reader().read(ink(first.getString(1)), .5, 3);
		Assert.assertEquals(1, words.size());
		Assert.assertEquals(1, words.get(0).readings.size());
		Assert.assertTrue(words.get(0).right > words.get(0).left);
		try {
			new Ink().add(new Ink.Stroke(true));
			Assert.fail();
		} catch (IllegalArgumentException e) {
			Assert.assertNotNull(e.getMessage());
		}
	}

	/** A whole page of dots: more than the room that is first made. */
	@Test
	public void aFullPaperIsRead() throws Exception {
		Ink ink = new Ink();
		for (int i = 0; i < 3000; i++) {
			Ink.Stroke dot = new Ink.Stroke(true);
			dot.add((i % 100) * 3, (i / 100) * 3);
			ink.add(dot);
		}
		Assert.assertNotNull(reader().read(ink, 1, 3));
	}

	/** Another format, other frames, or a length that is not its own. */
	@Test
	public void anotherFileIsRefused() throws Exception {
		byte[] model = Files.readAllBytes(PACKAGE.resolve("catalog").resolve("common").resolve("model.bin"));
		byte[] format = model.clone(),
			frames = model.clone();
		format[0]++;
		frames[4]++;
		for (byte[] wrong : new byte[][] {
			format,
			frames,
			java.util.Arrays.copyOf(model, 2),
			java.util.Arrays.copyOf(model, model.length + 1),
		}) {
			try {
				new Reader(wrong);
				Assert.fail();
			} catch (IllegalArgumentException e) {
				Assert.assertNotNull(e.getMessage());
			}
		}
	}
}

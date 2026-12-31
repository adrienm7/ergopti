package keyboard;

import ergopti.hotstrings.*;
import java.nio.file.*;
import java.util.*;
import org.json.*;
import org.junit.*;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;

/** The personal hotstrings of a computer, read and written as the iPhone and the computers do. */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34)
public class ExchangeTest {

	private static JSONObject read(String folder, String... file) throws Exception {
		return new JSONObject(new String(Files.readAllBytes(Paths.get(System.getProperty(folder), file)), "UTF-8"));
	}

	private static JSONObject cases() throws Exception {
		return read("ergopti.typing", "phone_exchange.cases.json");
	}

	static Exchange read(String text) throws PersonalFile.Damaged {
		return Exchange.read(
			text,
			Shared.Tuning.EXCHANGE_USUAL_PRIORITY,
			Shared.Tuning.EXCHANGE_MOST_PRIORITY,
			new Outputs(
				Shared.Tuning.EXCHANGE_KEY_NAMES,
				Shared.Tuning.EXCHANGE_KEY_TEXTS,
				Shared.Tuning.EXCHANGE_MOST_TIMES,
				Shared.Tuning.EXCHANGE_CODE_DIGITS
			)
		);
	}

	private static Exchange.Entry entry(JSONObject o) throws JSONException {
		return new Exchange.Entry(o.getString("trigger"), o.getString("output"), o.getInt("flags"));
	}

	private static List<Exchange.Entry> entries(JSONArray a) throws JSONException {
		List<Exchange.Entry> l = new ArrayList<>();
		for (int i = 0; i < a.length(); i++) l.add(entry(a.getJSONObject(i)));
		return l;
	}

	private static String said(Exchange.Entry e) {
		return e.trigger + " → " + e.output + " (" + e.flags + ")";
	}

	private static List<String> said(List<Exchange.Entry> all) {
		List<String> l = new ArrayList<>();
		for (Exchange.Entry e : all) l.add(said(e));
		return l;
	}

	@Test
	public void everySharedCase() throws Exception {
		JSONArray all = cases().getJSONArray("vectors");
		Assert.assertTrue(all.length() > 19);
		for (int i = 0; i < all.length(); i++) {
			JSONObject x = all.getJSONObject(i);
			String id = x.getString("id");
			Exchange read;
			try {
				read = read(x.getString("text"));
			} catch (PersonalFile.Damaged e) {
				Assert.assertTrue(id, x.optBoolean("damaged"));
				continue;
			}
			Assert.assertFalse(id, x.optBoolean("damaged"));
			Assert.assertEquals(id, said(entries(x.getJSONArray("entries"))), said(read.entries));
			List<String> left = new ArrayList<>(),
				told = new ArrayList<>();
			for (Exchange.Left l : read.left) left.add(l.name + " " + l.why.name().toLowerCase(Locale.ROOT));
			JSONArray l = x.getJSONArray("left");
			for (int j = 0; j < l.length(); j++) told.add(
				l.getJSONObject(j).getString("name") + " " + l.getJSONObject(j).getString("why")
			);
			Assert.assertEquals(id, told, left);
		}
	}

	@Test
	public void aFileOfThePhoneComesBackWhole() throws Exception {
		JSONObject written = cases().getJSONObject("written");
		List<Exchange.Entry> all = entries(written.getJSONArray("entries"));
		String file = Exchange.write(all, Shared.Tuning.EXCHANGE_HEADER);
		Assert.assertEquals(written.getString("file"), file);
		Assert.assertEquals(said(all), said(read(file).entries));
		Assert.assertTrue(read(file).left.isEmpty());
	}

	/** One line more, and every other sign of the file stays. */
	@Test
	public void oneMoreInTheFileOfAComputer() throws Exception {
		JSONArray all = cases().getJSONArray("adds");
		Assert.assertTrue(all.length() > 19);
		for (int i = 0; i < all.length(); i++) {
			JSONObject x = all.getJSONObject(i);
			String id = x.getString("id"),
				file;
			Exchange.Entry e = entry(x.getJSONObject("entry"));
			try {
				file = Exchange.add(
					x.getString("text"),
					e,
					Shared.Tuning.EXCHANGE_HEADER,
					Shared.Tuning.EXCHANGE_MOST_PRIORITY
				);
			} catch (PersonalFile.Damaged damaged) {
				Assert.assertTrue(id, x.optBoolean("damaged"));
				continue;
			}
			Assert.assertFalse(id, x.optBoolean("damaged"));
			Assert.assertEquals(id, x.optBoolean("taken"), file == null);
			if (file == null) continue;
			Assert.assertEquals(id, x.getString("file"), file);
			Assert.assertTrue(id, said(read(file).entries).contains(said(e)));
		}
	}

	@Test
	public void whatBothHaveIsAsked() throws Exception {
		JSONArray all = cases().getJSONArray("merges");
		Assert.assertTrue(all.length() > 7);
		for (int i = 0; i < all.length(); i++) {
			JSONObject x = all.getJSONObject(i);
			String id = x.getString("id");
			Merge merge = new Merge(entries(x.getJSONArray("mine")), entries(x.getJSONArray("theirs")));
			Assert.assertEquals(id, x.getInt("added"), merge.added.size());
			Assert.assertEquals(id, x.getInt("same"), merge.same);
			JSONArray asked = new JSONArray(),
				given = x.getJSONArray("answers");
			for (Merge.Clash c : merge.asked) asked.put(c.theirs.trigger);
			Assert.assertEquals(id, x.getJSONArray("asked").toString(), asked.toString());
			List<Merge.Choice> answers = new ArrayList<>();
			for (int j = 0; j < given.length(); j++) answers.add(
				Merge.Choice.valueOf(given.getString(j).toUpperCase(Locale.ROOT))
			);
			Assert.assertEquals(id, said(entries(x.getJSONArray("result"))), said(merge.result(answers)));
		}
	}

	@Test
	public void whatTheEditorKeeps() throws Exception {
		JSONArray all = cases().getJSONArray("changes");
		Assert.assertTrue(all.length() > 10);
		for (int i = 0; i < all.length(); i++) {
			JSONObject x = all.getJSONObject(i);
			Exchange.Entry before = x.has("from") ? entry(x.getJSONObject("from")) : new Exchange.Entry("", ""),
				after = before.changed(x.getString("trigger"), x.getString("output"), x.getBoolean("final"));
			Assert.assertEquals(x.getString("id"), x.has("to"), after != null);
			if (after == null) continue;
			Assert.assertEquals(x.getString("id"), said(entry(x.getJSONObject("to"))), said(after));
			Assert.assertEquals(x.getString("id"), x.getBoolean("final"), after.isFinal());
		}
	}

	/** The files the computers refuse are refused here, and the others hold the same. */
	@Test
	public void theFilesOfTheReaderOfTheComputers() throws Exception {
		JSONArray all = read("ergopti.corpus", "toml", "hotstring_reader_vectors.json").getJSONArray("vectors");
		Assert.assertTrue(all.length() > 59);
		for (int i = 0; i < all.length(); i++) {
			JSONObject x = all.getJSONObject(i),
				told = x.getJSONObject("expect");
			String id = x.getString("id");
			PersonalFile.Read file;
			try {
				file = PersonalFile.read(x.getString("text"), 50, Shared.Tuning.EXCHANGE_MOST_PRIORITY);
			} catch (PersonalFile.Damaged e) {
				Assert.assertFalse(id, told.getBoolean("committed"));
				continue;
			}
			Assert.assertTrue(id, told.getBoolean("committed"));
			if (told.has("source_entries")) Assert.assertEquals(id, told.getInt("source_entries"), file.rows.size());
			if (told.has("first_section")) Assert.assertEquals(id, told.getString("first_section"), file.sections.get(0));
			JSONArray sections = told.optJSONArray("sections");
			for (int j = 0; sections != null && j < sections.length(); j++) {
				Assert.assertTrue(id, file.sections.contains(sections.getJSONObject(j).getString("name")));
				boolean held = false;
				for (PersonalFile.Row r : file.rows) held |= r.output.equals(sections.getJSONObject(j).getString("output"));
				Assert.assertTrue(id, held);
			}
		}
	}
}

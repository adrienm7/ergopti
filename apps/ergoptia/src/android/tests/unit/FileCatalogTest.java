package keyboard;

import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Base64;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;
import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Assert;
import org.junit.Test;

/** The cases of both phone keyboards: what a catalog is worth, and what follows from it (FileCatalog, FileKeeper). */
public class FileCatalogTest extends Bench {

	private static final Path CASES = Paths.get(
		System.getProperty("ergopti.packages"),
		"features/touch-keyboard/tests/common/unit/language_files.cases.json"
	);
	private final JSONObject all = read();

	private static JSONObject read() {
		try {
			return new JSONObject(new String(Files.readAllBytes(CASES), "UTF-8"));
		} catch (Exception e) {
			throw new IllegalStateException(CASES.toString(), e);
		}
	}

	private List<JSONObject> cases(String list, int least) throws Exception {
		List<JSONObject> r = new ArrayList<JSONObject>();
		JSONArray a = all.getJSONArray(list);
		for (int i = 0; i < a.length(); i++) r.add(a.getJSONObject(i));
		Assert.assertTrue(list + ": " + r.size(), r.size() >= least);
		return r;
	}

	private static List<String> strings(JSONArray a) throws Exception {
		List<String> r = new ArrayList<String>();
		for (int i = 0; i < a.length(); i++) r.add(a.getString(i));
		return r;
	}

	private static List<String> names(List<FileCatalog.Entry> entries) {
		List<String> r = new ArrayList<String>();
		for (FileCatalog.Entry e : entries) r.add(e.file);
		return r;
	}

	private static Map<String, String> map(JSONObject o) throws Exception {
		Map<String, String> r = new TreeMap<String, String>();
		for (java.util.Iterator<String> k = o.keys(); k.hasNext(); ) {
			String name = k.next();
			r.put(name, o.getString(name));
		}
		return r;
	}

	@Test
	public void whatACatalogIsWorth() throws Exception {
		for (JSONObject one : cases("catalogs", 35)) {
			byte[] text = one.getString("text").getBytes("UTF-8");
			int size = one.optInt("pad_to", 0);
			if (size > text.length) {
				int from = text.length;
				text = Arrays.copyOf(text, size);
				Arrays.fill(text, from, size, (byte) ' ');
			}
			FileCatalog.Opened o = FileCatalog.open(text, all.getString("public_key"), one.getInt("known"));
			Assert.assertEquals(one.getString("id"), one.getString("verdict"), o.verdict);
			Assert.assertEquals(one.getString("id"), one.optInt("sequence", 0), o.catalog == null ? 0 : o.catalog.sequence);
		}
	}

	/** The application accepts the key of the updates alone: a build of the tests is compiled with another one. */
	@Test
	public void anotherKeySignsNothing() throws Exception {
		byte[] text = new LanguageSite().signed;
		Assert.assertEquals(FileCatalog.NEWER, FileCatalog.open(text, Shared.LanguageFiles.KEY, 0).verdict);
		Assert.assertEquals(FileCatalog.UNSIGNED, FileCatalog.open(text, all.getString("public_key"), 0).verdict);
	}

	/** Entries of a case, which come without a signature: what a keyboard that read them would hold. */
	private static List<FileCatalog.Entry> entries(JSONArray files) throws Exception {
		return FileCatalog.read(
			new JSONObject().put("sequence", 1).put("published", "2026-12-29T20:00:00Z").put("files", files)
		).files;
	}

	@Test
	public void whatToDoWithTheFiles() throws Exception {
		for (JSONObject one : cases("plans", 14)) {
			String id = one.getString("id");
			JSONObject catalog = one.optJSONObject("catalog");
			FileKeeper.Plan p = FileKeeper.plan(
				catalog == null ? null : new FileCatalog(catalog.getInt("sequence"), entries(catalog.getJSONArray("files"))),
				strings(one.getJSONArray("held")),
				wanted(one.get("languages")),
				entries(one.getJSONArray("inside"))
			);
			Assert.assertEquals(id, strings(one.getJSONArray("take")), names(p.take));
			Assert.assertEquals(id, strings(one.getJSONArray("fetch")), names(p.fetch));
			Assert.assertEquals(id, strings(one.getJSONArray("remove")), p.remove);
			Assert.assertEquals(id, map(one.getJSONObject("serve")), new TreeMap<String, String>(p.serve));
			Assert.assertEquals(id, map(one.getJSONObject("lacks")), new TreeMap<String, String>(p.lacks));
		}
	}

	@Test
	public void whenToLook() throws Exception {
		for (JSONObject one : cases("looks", 12)) {
			FileKeeper.Looks l = new FileKeeper.Looks();
			l.looked = one.optLong("looked", FileKeeper.NEVER);
			l.tried = one.optLong("tried", FileKeeper.NEVER);
			l.failures = one.getInt("failures");
			l.automatic = one.getBoolean("automatic");
			l.held = one.getBoolean("held");
			Assert.assertEquals(one.getString("id"), one.optLong("wait", FileKeeper.NEVER), l.before(one.getLong("now")));
		}
	}

	/** What the languages of a case need: those of every kind, or some for each. */
	private static List<String> wanted(Object languages) throws Exception {
		Map<String, List<String>> r = new TreeMap<String, List<String>>();
		for (String kind : Shared.LanguageFiles.KINDS_ID) {
			JSONArray of =
				languages instanceof JSONArray ? (JSONArray) languages : ((JSONObject) languages).optJSONArray(kind);
			if (of != null) r.put(kind, strings(of));
		}
		return FileKeeper.wanted(r);
	}

	private static FileKeeper.Network network(JSONObject n) throws Exception {
		return new FileKeeper.Network(n.getBoolean("asked"), n.getBoolean("saving"), n.getBoolean("metered"));
	}

	@Test
	public void onWhichNetwork() throws Exception {
		for (JSONObject one : cases("networks", 6))
			Assert.assertEquals(one.getString("id"), one.getBoolean("may"), network(one).lets(one.getBoolean("serves")));
	}

	private FileKeeper keeper;
	/** What was installed last, which an application that starts again reads again. */
	private byte[] installed;
	private List<String> inside, wanted;
	private boolean catalog;

	private FileKeeper opened() throws Exception {
		return new FileKeeper(all.getString("public_key"), wanted);
	}

	/** Does what a step says, and tells what became of it. */
	private String done(JSONObject step) throws Exception {
		if (step.has("inside")) {
			installed = step.isNull("install") ? null : step.getString("install").getBytes("UTF-8");
			return keeper.install(installed, (inside = strings(step.getJSONArray("inside"))));
		}
		if (step.has("choose")) {
			keeper.choose((wanted = wanted(step.get("choose"))));
			return "chosen";
		}
		if (step.has("restart")) {
			FileKeeper before = keeper;
			keeper = opened();
			keeper.catalog = before.catalog;
			keeper.held = new ArrayList<String>(before.held);
			if (inside != null) keeper.install(installed, inside);
			return "restarted";
		}
		if (step.has("begin")) return begun(step.getString("begin"), step.optJSONObject("network"));
		if (step.has("fails")) {
			keeper.lost();
			return step.getString("fails");
		}
		byte[] came = Base64.getDecoder().decode(step.getString("end"));
		return catalog
			? keeper.looked(came)
			: keeper.came(FileKeeper.judge(keeper.running, came.length, FileCatalog.digest(came)));
	}

	private String begun(String what, JSONObject network) throws Exception {
		if (keeper.busy()) {
			Assert.assertFalse("two at once", keeper.look());
			Assert.assertNull("two at once", keeper.copy());
			return "busy";
		}
		if ((catalog = what.equals("catalog"))) return keeper.look() ? what : "nothing";
		FileCatalog.Entry e = what.equals("carried") ? keeper.copy() : keeper.fetch(network(network));
		return e == null ? "nothing" : e.file;
	}

	@Test
	public void whatHappensStepByStep() throws Exception {
		for (JSONObject one : cases("stories", 23)) {
			installed = null;
			inside = null;
			wanted = wanted(one.get("languages"));
			keeper = opened();
			JSONArray steps = one.getJSONArray("steps");
			for (int i = 0; i < steps.length(); i++) {
				JSONObject step = steps.getJSONObject(i);
				String at = one.getString("id") + ", step " + (i + 1);
				Assert.assertEquals(at, step.getString("answer"), done(step));
				if (!step.has("held")) continue;
				Assert.assertEquals(at, strings(step.getJSONArray("held")), keeper.held);
				Assert.assertEquals(at, strings(step.getJSONArray("missing")), names(keeper.plan().fetch));
			}
		}
	}

	/** Every file failed: the keeper says so, and one that did not fail yet goes first. */
	@Test
	public void theNextTryWaitsOnceAllFailed() throws Exception {
		List<String> french = wanted(new JSONArray("[\"fr\"]"));
		keeper = new FileKeeper(Shared.LanguageFiles.KEY, french);
		FileKeeper.Network free = new FileKeeper.Network(false, false, false);
		Assert.assertFalse("nothing is known yet", keeper.tired(free));
		keeper.look();
		keeper.looked(new LanguageSite().signed);
		List<String> tried = new ArrayList<String>();
		while (!keeper.tired(free)) {
			tried.add(keeper.fetch(free).slot());
			keeper.lost();
		}
		Assert.assertEquals("[words.fr, hotstrings.fr, emoji-names.all, layouts.all]", tried.toString());
		keeper.again(french);
		Assert.assertFalse(keeper.tired(free));
		Assert.assertTrue("no network lets anything", !keeper.tired(new FileKeeper.Network(false, true, true)));
	}
}

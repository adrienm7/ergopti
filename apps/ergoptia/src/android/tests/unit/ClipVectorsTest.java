package keyboard;

import android.content.*;
import android.content.pm.*;
import android.graphics.Bitmap;
import android.net.Uri;
import android.os.*;
import java.io.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.util.*;
import org.json.*;
import org.junit.*;
import org.junit.runner.RunWith;
import org.robolectric.*;
import org.robolectric.annotation.Config;
import org.robolectric.shadows.*;

/**
 * The vectors every history of copies answers, replayed by this one: each story copies through the clipboard of Android,
 * on a clock set to its times. A case marked as different here must still be.
 */
@RunWith(ParameterizedRobolectricTestRunner.class)
@Config(sdk = 34)
public class ClipVectorsTest {

	private static final String KINDS = "kinds",
		PARTS = "parts",
		LINKS = "links",
		US = "android";

	/** The name of each setting of the vectors here. */
	private static final Map<String, String> SETTINGS = new HashMap<>();

	static {
		SETTINGS.put("days", "clipDays");
		SETTINGS.put("longest", Clips.LONGEST);
		SETTINGS.put("most", Clips.KEEP);
		SETTINGS.put("heaviest", Clips.WEIGHT);
		SETTINGS.put("codeMinutes", ClipLimits.CODES);
		SETTINGS.put("sensitiveMinutes", ClipLimits.SENSITIVE);
		SETTINGS.put("private", Clips.PRIVATE);
		SETTINGS.put("pictureDays", ClipPictures.DAYS);
	}

	private static JSONObject vectors() throws Exception {
		Path file = Paths.get(
			System.getProperty("ergopti.packages"),
			"services/clipboard/tests/common/unit/history_vectors.json"
		);
		return new JSONObject(new String(Files.readAllBytes(file), StandardCharsets.UTF_8));
	}

	/** The three lists, then each story, which starts from an empty history. */
	@ParameterizedRobolectricTestRunner.Parameters(name = "{0}")
	public static Collection<Object[]> cases() throws Exception {
		List<Object[]> l = new ArrayList<>();
		for (String list : new String[] { KINDS, PARTS, LINKS }) l.add(new Object[] { list, -1 });
		JSONArray stories = vectors().getJSONArray("stories");
		for (int i = 0; i < stories.length(); i++) l.add(new Object[] { stories.getJSONObject(i).getString("name"), i });
		return l;
	}

	private final String name;
	private final int story;
	private final Vault.Box usual = Vault.box;
	private final ClipTimes.Clock real = ClipTimes.clock;
	private final TimeZone zone = TimeZone.getDefault();
	/** The moment the story is at. */
	private long at;
	private Context c;
	private Clips clips;
	/** Where the user is during a copy. */
	private JSONObject here = new JSONObject();
	private List<Clips.Clip> removed;

	public ClipVectorsTest(String name, int story) {
		this.name = name;
		this.story = story;
	}

	@Before
	public void open() throws Exception {
		RuntimeEnvironment.setQualifiers("+fr");
		TimeZone.setDefault(TimeZone.getTimeZone("UTC"));
		Vault.box = SecretsTest.box();
		ClipTimes.clock = () -> at;
		c = RuntimeEnvironment.getApplication();
		int blocks = 1 << 20;
		ShadowStatFs.registerStats(c.getFilesDir().getPath(), blocks, 0, blocks);
	}

	@After
	public void close() {
		if (clips != null) clips.stop();
		Vault.box = usual;
		ClipTimes.clock = real;
		TimeZone.setDefault(zone);
	}

	@Test
	public void replayed() throws Exception {
		JSONObject v = vectors();
		if (story < 0) list(v.getJSONArray(name));
		else story(v.getJSONArray("stories").getJSONObject(story));
	}

	/** Checks an answer, or that it still differs where the vectors say so. */
	private static void answers(String where, JSONObject of, Object expected, Object found) {
		JSONObject differs = of.optJSONObject("differs");
		if (differs != null && differs.has(US)) Assert.assertNotEquals(
			where + ": the same now, its mark can go",
			expected,
			found
		);
		else Assert.assertEquals(where, expected, found);
	}

	private void list(JSONArray all) throws Exception {
		Assert.assertTrue(all.length() > 20);
		for (int i = 0; i < all.length(); i++) {
			JSONObject x = all.getJSONObject(i);
			String text = x.getString("text");
			if (name.equals(KINDS)) answers(text, x, x.getString("kind"), ClipKind.of(text).name().toLowerCase(Locale.ROOT));
			else if (name.equals(LINKS)) answers(text, x, x.getString("clean"), ClipLinks.clean(text));
			else {
				List<String> expected = new ArrayList<>(),
					found = new ArrayList<>();
				JSONArray parts = x.getJSONArray("parts");
				for (int p = 0; p < parts.length(); p++) expected.add(
					parts.getJSONObject(p).getString("kind") + " " + parts.getJSONObject(p).getString("text")
				);
				for (ClipParts.Part p : ClipParts.of(text)) found.add(p.kind.name().toLowerCase(Locale.ROOT) + " " + p.text);
				answers(text, x, expected, found);
			}
		}
	}

	private static List<String> strings(JSONArray a) throws Exception {
		List<String> l = new ArrayList<>();
		for (int i = 0; i < a.length(); i++) l.add(a.getString(i));
		return l;
	}

	private static String shown(Clips.Clip k) {
		return k.picture.isEmpty() ? k.text : "[" + k.picture + "]";
	}

	private void story(JSONObject s) throws Exception {
		if (s.has("settings")) set(s.getJSONObject("settings"));
		JSONArray steps = s.getJSONArray("steps");
		for (int i = 0; i < steps.length(); i++) {
			JSONObject x = steps.getJSONObject(i);
			String where = name + ", step " + (i + 1) + " " + x;
			if (x.has("at")) at = x.getLong("at");
			if (clips == null) begin();
			run(x, where);
			if (!x.has("kept")) continue;
			List<String> kept = new ArrayList<>();
			for (Clips.Clip k : clips.all) kept.add((k.pinned ? "*" : "") + shown(k));
			answers(where, x, strings(x.getJSONArray("kept")), kept);
		}
	}

	private void begin() {
		clips = new Clips(
			c,
			new Clips.Place() {
				public String app() {
					return here.optString("app");
				}

				public boolean secret() {
					return password() || here.optBoolean("private");
				}

				public boolean password() {
					return here.optBoolean("password");
				}

				public boolean locked() {
					return here.optBoolean("locked");
				}
			}
		);
	}

	private void set(JSONObject settings) throws Exception {
		SharedPreferences.Editor e = Store.prefs(c).edit();
		for (Iterator<String> i = settings.keys(); i.hasNext(); ) {
			String key = i.next(),
				ours = SETTINGS.get(key);
			Assert.assertNotNull(key, ours);
			Object value = settings.get(key);
			if (value instanceof Boolean) e.putBoolean(ours, (Boolean) value);
			else e.putInt(ours, (Integer) value);
		}
		e.commit();
	}

	private Clips.Clip of(String text) {
		for (Clips.Clip k : clips.all) if (k.text.equals(text)) return k;
		throw new AssertionError(name + ": no copy " + text);
	}

	private void run(JSONObject x, String where) throws Exception {
		switch (x.getString("do")) {
			case "copy":
				copy(x);
				break;
			case "picture":
				picture(x);
				break;
			case "pin":
				of(x.getString("text")).pinned = x.getBoolean("pinned");
				clips.save();
				break;
			case "sort":
				of(x.getString("text")).sort(x.getString("name"), x.getString("group"));
				clips.save();
				break;
			case "rank":
				of(x.getString("text")).rank = x.getInt("rank");
				clips.save();
				break;
			case "remove":
				removed = new ArrayList<>(Collections.singletonList(of(x.getString("text"))));
				clips.remove(removed);
				break;
			case "clear":
				removed = clips.clear(false);
				break;
			case "restore":
				clips.restore(removed);
				break;
			case "tidy":
				clips.tidy();
				break;
			case "settings":
				set(x.getJSONObject("settings"));
				break;
			case "search":
				answers(where, x, strings(x.getJSONArray("found")), found(x));
				break;
			case "apps":
				Set<String> apps = new TreeSet<>();
				for (Clips.Clip k : ClipFilter.apps(clips.all)) apps.add(k.app);
				answers(where, x, new TreeSet<>(strings(x.getJSONArray("apps"))), apps);
				break;
			case "groups":
				answers(where, x, strings(x.getJSONArray("groups")), clips.groups());
				break;
			default:
				throw new AssertionError(where);
		}
	}

	private List<String> found(JSONObject x) throws Exception {
		ClipFilter f = new ClipFilter();
		f.typed(x.getString("words"));
		if (x.has("app")) f.app = x.getString("app");
		if (x.has("group")) f.group = x.getString("group");
		if (x.has("to")) {
			f.from = x.getLong("from");
			f.to = x.getLong("to");
		}
		List<String> l = new ArrayList<>();
		for (Clips.Clip k : f.of(clips.all)) l.add(shown(k));
		return l;
	}

	private void put(ClipData d) {
		c.getSystemService(ClipboardManager.class).setPrimaryClip(d);
		ShadowLooper.idleMainLooper();
	}

	private void copy(JSONObject x) throws Exception {
		if (x.has("label")) install(x.getString("app"), x.getString("label"));
		String text = x.getString("text");
		ClipData d = ClipData.newPlainText("", text);
		if (x.optBoolean("sensitive")) {
			PersistableBundle mark = new PersistableBundle();
			mark.putBoolean(Clips.SENSITIVE, true);
			d.getDescription().setExtras(mark);
		}
		here = x;
		put(d);
		here = new JSONObject();
	}

	/** An application whose name the history can ask Android for. */
	private void install(String app, String label) {
		PackageInfo p = new PackageInfo();
		p.packageName = app;
		p.applicationInfo = new ApplicationInfo();
		p.applicationInfo.packageName = app;
		p.applicationInfo.nonLocalizedLabel = label;
		Shadows.shadowOf(c.getPackageManager()).installPackage(p);
	}

	/** The file of a picture is named by the moment of its copy: the names of the vectors tell that moment. */
	private void picture(JSONObject x) throws Exception {
		Bitmap b = Bitmap.createBitmap(8, 8, Bitmap.Config.ARGB_8888);
		b.eraseColor((int) x.getLong("at"));
		ByteArrayOutputStream o = new ByteArrayOutputStream();
		b.compress(Bitmap.CompressFormat.PNG, 100, o);
		// Two pictures with the same bytes are one.
		o.write(x.getString("name").getBytes(StandardCharsets.UTF_8));
		Uri u = Uri.parse("content://org.photos/" + x.getString("name"));
		Shadows.shadowOf(c.getContentResolver()).registerInputStreamSupplier(u, () ->
			new ByteArrayInputStream(o.toByteArray())
		);
		put(new ClipData(new ClipDescription("", new String[] { "image/png" }), new ClipData.Item(u)));
		java.lang.reflect.Field copied = Clips.class.getDeclaredField("copied"),
			work = ClipPictures.class.getDeclaredField("work");
		copied.setAccessible(true);
		work.setAccessible(true);
		((java.util.concurrent.ExecutorService) work.get(copied.get(clips))).submit(() -> {}).get();
		ShadowLooper.idleMainLooper();
	}
}

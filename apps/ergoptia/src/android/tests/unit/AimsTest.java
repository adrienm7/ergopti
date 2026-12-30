package keyboard;

import android.content.SharedPreferences;
import android.graphics.RectF;
import android.text.InputType;
import android.view.View;
import android.view.ViewGroup;
import java.util.Random;
import org.junit.Assert;
import org.junit.Before;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;
import org.robolectric.annotation.GraphicsMode;
import org.robolectric.shadows.ShadowLooper;

/** The areas that follow the fingers: what is learned, what never is, and what it changes. */
@RunWith(RobolectricTestRunner.class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = 34)
public class AimsTest {

	private static final String PHONE = "w390dp-h860dp-night-480dpi",
		DAY = "w390dp-h860dp-notnight-480dpi",
		OPEN = "w700dp-h780dp-night-420dpi";
	private static final String[] SAID = {
		"je voudrais savoir si tu viens demain soir avec nous",
		"nous avons pris le train pour aller voir la mer",
		"il faut que je te parle de quelque chose",
		"elle a perdu son sac dans la rue hier matin",
		"merci pour ton message je te rappelle plus tard",
		"on se retrouve devant la gare vers midi",
	};

	private final Bench t = new Bench() {};

	@Before
	public void french() {
		t.french();
	}

	private void start(int width) throws Exception {
		t.start(width);
		Aims.forget(t.k);
		// Without the help of the words, only the areas count.
		set(Store.prefs(t.k).edit().putBoolean("caps", false).putInt("reach", 0).putString(Clavier.CORRECT, "off"));
		field();
	}

	private void set(SharedPreferences.Editor e) {
		e.commit();
		ShadowLooper.idleMainLooper();
		t.lay();
	}

	private void field() {
		t.k.f.e.clear();
		t.k.onStartInput(t.k.i, false);
		t.k.onStartInputView(t.k.i, false);
		t.v.shift = 0;
	}

	private float[] key(char x) throws Exception {
		if (x == ' ') return t.at(Board.SPACE, null);
		Layout l = (Layout) t.g("layout");
		for (Board.Key q : t.v.placed())
			if (q.kind == Board.CHAR && String.valueOf(x).equals(l.at(q.code, 0))) return t.at(q.kind, q.code);
		throw new AssertionError("no key for " + x);
	}

	private String code(char x) {
		for (Board.Key q : t.v.placed())
			if (q.kind == Board.CHAR && String.valueOf(x).equals(layout().at(q.code, 0))) return q.code;
		throw new AssertionError("no key for " + x);
	}

	private Layout layout() {
		try {
			return (Layout) t.g("layout");
		} catch (Exception e) {
			throw new AssertionError(e);
		}
	}

	/** Touches a letter this far from the middle of its key, in keys and in rows. */
	private void touch(char x, float dx, float dy) throws Exception {
		float[] at = key(x);
		if (x == ' ') dx = dy = 0;
		t.ev(0, at[0] + dx * (float) t.g("unit"), at[1] + dy * (float) t.g("rowH"));
		t.ev(1, at[0] + dx * (float) t.g("unit"), at[1] + dy * (float) t.g("rowH"));
	}

	/** Types the sentences with fingers that fall to the right and below; the share of wrong letters. */
	private float type(int seed, float right, float below) throws Exception {
		Random random = new Random(seed);
		int all = 0,
			bad = 0;
		for (String s : SAID) {
			field();
			for (char x : (s + " ").toCharArray())
				touch(x, right + (float) random.nextGaussian() * .16f, below + (float) random.nextGaussian() * .12f);
			String written = t.k.f.e.toString();
			for (int i = 0; i < s.length(); i++) {
				all++;
				if (i >= written.length() || written.charAt(i) != s.charAt(i)) bad++;
			}
		}
		return (100f * bad) / all;
	}

	/** The point of it all: the same clumsy fingers write far better once the areas follow them. */
	@Test
	@Config(qualifiers = PHONE)
	public void clumsyFingersWriteBetter() throws Exception {
		start(1170);
		float before = type(1, .32f, .1f);
		for (int i = 2; i < 6; i++) type(i, .32f, .1f);
		Assert.assertTrue(t.v.aims.ready());
		float after = type(1, .32f, .1f);
		set(Store.prefs(t.k).edit().putBoolean(Aims.ON, false));
		float off = type(1, .32f, .1f);
		System.out.println(
			"AimsTest letters wrong: " + before + " %, once learned " + after + " %, switched off " + off + " %"
		);
		Assert.assertTrue(before + " " + after, after < before / 2);
		Assert.assertTrue(off > after);
	}

	/** Fingers that already fall in the middle are left alone. */
	@Test
	@Config(qualifiers = PHONE)
	public void carefulFingersKeepTheirAreas() throws Exception {
		start(1170);
		float before = type(1, 0, 0);
		type(2, 0, 0);
		float after = type(1, 0, 0);
		Assert.assertTrue(before + " " + after, after <= before + .5f);
		for (Board.Key k : t.v.placed())
			Assert.assertTrue(k.code, Math.abs(t.v.aims.shift(k)[0]) < .08f && Math.abs(t.v.aims.shift(k)[1]) < .08f);
	}

	@Test
	@Config(qualifiers = PHONE)
	public void nothingMovesBeforeEnough() throws Exception {
		start(1170);
		for (int i = 0; i < Aims.LEAST - 1; i++) touch('e', .3f, .2f);
		field();
		Assert.assertEquals(Aims.LEAST - 1, t.v.aims.touches());
		for (Board.Key k : t.v.placed()) Assert.assertEquals(0, t.v.aims.shift(k)[0], 0);
		touch('e', .3f, .2f);
		field();
		for (Board.Key k : t.v.placed()) {
			float[] m = t.v.aims.shift(k);
			Assert.assertTrue(k.code, k.kind == Board.CHAR ? m[0] > .1f && m[0] <= Aims.MOST : m[0] == 0);
		}
		// The drawn middle of a key stays its own, however far its neighbor goes.
		for (char x : "auvsntrq".toCharArray()) {
			field();
			touch(x, -.22f, 0);
			t.eq(String.valueOf(x));
		}
	}

	/** Both phones move the same areas for the same touches. */
	@Test
	@Config(qualifiers = PHONE)
	public void everyAreaOfTheSharedCases() throws Exception {
		start(1170);
		org.json.JSONArray all = ExtrasTest.shared("aims_vectors.json", "cases");
		Assert.assertTrue(all.length() > 4);
		for (int i = 0; i < all.length(); i++) {
			org.json.JSONObject one = all.getJSONObject(i);
			Aims aims = new Aims(t.k);
			aims.at("shared " + i);
			aims.field(true);
			org.json.JSONArray touches = one.getJSONArray("touches");
			for (int j = 0; j < touches.length(); j++) {
				org.json.JSONObject touch = touches.getJSONObject(j);
				for (int n = 0; n < touch.getInt("times"); n++) aims.touch(
					touch.getString("code"),
					"e",
					0,
					0,
					(float) touch.getDouble("dx"),
					(float) touch.getDouble("dy")
				);
			}
			aims.field(true);
			org.json.JSONObject areas = one.getJSONObject("areas");
			for (java.util.Iterator<String> codes = areas.keys(); codes.hasNext(); ) {
				String code = codes.next();
				float[] moved = aims.shift(new Board.Key(Board.CHAR, code, 0, 0, 1));
				Assert.assertEquals(one.getString("name") + " " + code, areas.getJSONArray(code).getDouble(0), moved[0], .01);
				Assert.assertEquals(one.getString("name") + " " + code, areas.getJSONArray(code).getDouble(1), moved[1], .01);
			}
		}
	}

	/** The drawing never follows. */
	@Test
	@Config(qualifiers = PHONE)
	public void theDrawingStays() throws Exception {
		start(1170);
		android.graphics.Bitmap before = drawn();
		for (int i = 0; i < 2 * Aims.LEAST; i++) touch('e', .3f, .2f);
		field();
		Assert.assertTrue(t.v.aims.ready());
		Assert.assertTrue(before.sameAs(drawn()));
	}

	private android.graphics.Bitmap drawn() {
		android.graphics.Bitmap b = android.graphics.Bitmap.createBitmap(
			t.v.getWidth(),
			t.v.getHeight(),
			android.graphics.Bitmap.Config.ARGB_8888
		);
		t.v.draw(new android.graphics.Canvas(b));
		return b;
	}

	/** Nothing is learned from a password, from a field that asks for privacy, or once switched off. */
	@Test
	@Config(qualifiers = PHONE)
	public void neverFromAPassword() throws Exception {
		start(1170);
		int usual = t.k.i.inputType;
		t.k.i.inputType = InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD;
		field();
		for (char x : "secret".toCharArray()) touch(x, .2f, 0);
		t.eq("secret");
		t.k.onFinishInputView(true);
		Assert.assertEquals(0, t.v.aims.touches());
		t.k.i.inputType = usual;
		t.k.i.imeOptions |= android.view.inputmethod.EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING;
		field();
		for (char x : "secret".toCharArray()) touch(x, .2f, 0);
		t.k.onFinishInputView(true);
		Assert.assertEquals(0, t.v.aims.touches());
		t.k.i.imeOptions &= ~android.view.inputmethod.EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING;
		set(Store.prefs(t.k).edit().putBoolean(Aims.ON, false));
		field();
		for (char x : "secret".toCharArray()) touch(x, .2f, 0);
		t.k.onFinishInputView(true);
		Assert.assertEquals(0, t.v.aims.touches());
		Assert.assertTrue(t.k.getSharedPreferences(Aims.FILE, 0).getAll().isEmpty());
	}

	/** An erased letter is no proof, and a corrected one is a proof for the key that was meant. */
	@Test
	@Config(qualifiers = PHONE)
	public void learnsWhatWasMeant() throws Exception {
		start(1170);
		touch('e', .1f, 0);
		touch('u', .1f, 0);
		t.tap(Board.BACK, null);
		touch(' ', 0, 0);
		Assert.assertEquals(1, t.v.aims.touches());
		Assert.assertNull(t.v.aims.spot(code('u')));

		Aims.forget(t.k);
		field();
		set(Store.prefs(t.k).edit().remove(Clavier.CORRECT));
		t.ready();
		// « maison » whose « s », touched far to the right, fell on « n ».
		for (char x : "la mai".toCharArray()) touch(x, 0, 0);
		touch('s', .6f, 0);
		for (char x : "on ".toCharArray()) touch(x, 0, 0);
		t.eq("la maison ");
		Assert.assertEquals(.6f, t.v.aims.spot(code('s')).x, .02f);
		Assert.assertEquals(1, t.v.aims.spot(code('n')).n);
		// Two letters swapped are two touches of the right keys.
		field();
		for (char x : "la maisno ".toCharArray()) touch(x, 0, 0);
		t.eq("la maison ");
		Assert.assertEquals(2, t.v.aims.spot(code('n')).n);
		Assert.assertEquals(0, t.v.aims.spot(code('n')).x, .02f);
	}

	/** What is kept: numbers per key, in a file of its own that no exported setting holds. */
	@Test
	@Config(qualifiers = PHONE)
	public void keptOnTheDeviceOnly() throws Exception {
		start(1170);
		for (int i = 0; i < Aims.LEAST; i++) touch('e', .3f, .2f);
		t.k.onFinishInputView(true);
		String kept = t.k.getSharedPreferences(Aims.FILE, 0).getAll().toString();
		Assert.assertTrue(kept, kept.contains(code('e') + ":" + Aims.LEAST));
		Assert.assertFalse(Backup.write(t.k).contains(code('e') + ":"));
		String place = t.k.getSharedPreferences(Aims.FILE, 0).getAll().values().iterator().next().toString();
		Aims.Place read = Aims.Place.read(place);
		Assert.assertEquals(place, read.write());
		Assert.assertEquals(.3f, read.keys.get(code('e')).x, .02f);
		Aims.forget(t.k);
		Assert.assertEquals(0, t.v.aims.touches());
		t.k.onFinishInputView(true);
		Assert.assertTrue(t.k.getSharedPreferences(Aims.FILE, 0).getAll().isEmpty());
	}

	/** One hand does not touch as two do: each place learns apart. */
	@Test
	@Config(qualifiers = PHONE)
	public void eachPlaceLearnsApart() throws Exception {
		start(1170);
		for (int i = 0; i < Aims.LEAST; i++) touch('e', .3f, 0);
		field();
		Assert.assertTrue(t.v.aims.ready());
		t.v.stand(Stand.LEFT, 1);
		t.lay();
		field();
		Assert.assertFalse(t.v.aims.ready());
		t.v.stand(Stand.FULL, 1);
		t.lay();
		field();
		Assert.assertTrue(t.v.aims.ready());
	}

	/** Two areas that overlap share, and what lies between two goes to the nearer. */
	@Test
	public void sharedEdges() {
		RectF a = new RectF(10, 0, 110, 100),
			b = new RectF(90, 0, 190, 100);
		Assert.assertTrue(Aims.away(a, 95, 5) < Aims.away(b, 95, 5));
		Assert.assertTrue(Aims.away(a, 105, 5) > Aims.away(b, 105, 5));
		b.offset(40, 0);
		Assert.assertTrue(Aims.away(a, 117, 50) < Aims.away(b, 117, 50));
		Assert.assertTrue(Aims.away(a, 123, 50) > Aims.away(b, 123, 50));
		Assert.assertTrue(Aims.away(a, 11, 1) <= 0 && Aims.away(a, 9, 1) > 0);
	}

	private static String said(float x, float y) {
		RectF drawn = new RectF(0, 0, 100, 100);
		Aims.Spot spot = new Aims.Spot();
		spot.add(x, y);
		return AimsPicture.said(
			java.util.Arrays.asList(
				new AimsPicture.Area(drawn, new float[] { 0, 0 }, spot, 1, 1),
				new AimsPicture.Area(drawn, new float[] { 0, 0 }, null, 1, 1)
			)
		);
	}

	/** A screen reader hears where the fingers land, on each side of the middle. */
	@Test
	public void thePictureIsSaidInWords() {
		String start = "Image du clavier et de ses zones : ",
			fingers = start + "les doigts se posent ";
		Assert.assertEquals(fingers + "au milieu des touches", said(0, 0));
		Assert.assertEquals(fingers + "plutôt à droite des touches", said(.2f, 0));
		Assert.assertEquals(fingers + "plutôt à gauche des touches", said(-.2f, 0));
		Assert.assertEquals(fingers + "plutôt en bas des touches", said(0, .2f));
		Assert.assertEquals(fingers + "plutôt en haut des touches", said(0, -.2f));
		Assert.assertEquals(fingers + "plutôt en haut, à gauche des touches", said(-.2f, -.2f));
		Assert.assertEquals(
			start + "aucun appui appris",
			AimsPicture.said(java.util.Collections.<AimsPicture.Area>emptyList())
		);
	}

	private void settings(int width, String name) throws Exception {
		start(width);
		if (width > 1500) set(Store.prefs(t.k).edit().putString("theme", "light"));
		Random random = new Random(3);
		for (int i = 0; i < 3 * Aims.LEAST; i++) {
			char x = "eaisnturlodcpmvq".charAt(random.nextInt(16));
			touch(x, .18f + .1f * (float) random.nextGaussian(), .15f + .08f * (float) random.nextGaussian());
		}
		t.k.onFinishInputView(true);
		Reglages a = t.page();
		a.show(Reglages.TYPING);
		ViewGroup all = (ViewGroup) ((ViewGroup) a.findViewById(android.R.id.content)).getChildAt(0);
		for (int i = 0; i < 2; i++) {
			ShadowLooper.idleMainLooper();
			all.measure(
				View.MeasureSpec.makeMeasureSpec(all.getWidth(), View.MeasureSpec.EXACTLY),
				View.MeasureSpec.makeMeasureSpec(3 * all.getHeight(), View.MeasureSpec.EXACTLY)
			);
			all.layout(0, 0, all.getMeasuredWidth(), all.getMeasuredHeight());
		}
		t.shot(all, name);
		View picture = t.named(
			all,
			"Image du clavier et de ses zones : les doigts se posent plutôt en bas, à droite des touches"
		);
		Assert.assertNotNull(picture);
		t.shot(picture, name + "_picture");
		press(all, "Oublier ces appuis");
		ShadowLooper.idleMainLooper();
		Assert.assertEquals(0, t.v.aims.touches());
		Assert.assertNotNull(t.named(all, "Image du clavier et de ses zones : aucun appui appris"));
		Store.prefs(a).edit().putBoolean(Aims.ON, false).commit();
		a.show(Reglages.TYPING);
		Assert.assertNull(t.named(all, "Image du clavier et de ses zones : aucun appui appris"));
	}

	private boolean press(View w, String text) {
		if (
			w instanceof android.widget.TextView && text.contentEquals(((android.widget.TextView) w).getText())
		) return w.performClick();
		if (w instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) w).getChildCount(); i++) if (
			press(((ViewGroup) w).getChildAt(i), text)
		) return true;
		return false;
	}

	@Test
	@Config(qualifiers = DAY)
	public void settingsFolded() throws Exception {
		settings(1170, "aims_settings");
	}

	@Test
	@Config(qualifiers = OPEN)
	public void settingsUnfolded() throws Exception {
		settings(1838, "aims_settings_open");
	}
}

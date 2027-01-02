package keyboard;

import android.content.*;
import android.graphics.*;
import android.os.*;
import android.text.*;
import android.view.*;
import android.view.inputmethod.*;
import android.widget.*;
import java.io.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import org.json.*;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/** The layers of Shift and AltGr, and the gestures of several fingers. */
public class LayersTest extends Bench {

	void lift(int n, float dx, int ms) throws Exception {
		for (int i = n - 1; i > 0; i--) {
			many(6 | (i << 8), i + 1, dx);
			SystemClock.setCurrentTimeMillis(SystemClock.uptimeMillis() + ms);
		}
		many(1, 1, dx);
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void gestures() throws Exception {
		start(1170);
		Store.prefs(k)
			.edit()
			.putBoolean("caps", false)
			.putBoolean("words_fr", false)
			.putBoolean("words_en", false)
			.commit();
		ShadowLooper.idleMainLooper();
		v.shift = 0;
		Layout l = (Layout) g("layout");
		String two = l.at("KeyF", 0) + l.at("KeyG", 0);
		press(2);
		lift(2, 0, 10);
		eq(two);
		chars(" mot");
		press(2);
		many(2, 2, -200);
		lift(2, -200, 10);
		eq(two + " ");
		Store.prefs(k)
			.edit()
			.putString(Gestes.key(2, Gestes.TAP), "text=Salut !")
			.putString(Gestes.key(3, Gestes.RIGHT), "back")
			.putString(Gestes.key(3, Gestes.TAP), "lock")
			.commit();
		ShadowLooper.idleMainLooper();
		lay();
		k.f.e.clear();
		press(2);
		lift(2, 0, 10);
		eq("Salut !");
		press(3);
		many(2, 3, 200);
		lift(3, 200, 10);
		eq("Salut ");
		press(3);
		lift(3, 0, 10);
		Assert.assertEquals(2, v.shift);
		eq("Salut ");
		v.shift = 0;
		press(2);
		lift(2, 0, 200);
		eq("Salut " + two);
		for (String a : Gestes.IDS)
			if (!a.equals(Gestes.NONE) && !a.equals(Bottom.TEXT) && !a.equals("speak") && !a.equals("globe")) k.act(a);
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void layers() throws Exception {
		start(1170);
		// The capital of a sentence came by itself: Backspace stays Backspace.
		k.value("a");
		k.value(".");
		k.value(" ");
		Assert.assertEquals(1, v.shift);
		tap(Board.BACK, null);
		eq("a.");

		SharedPreferences p = Store.prefs(k);
		p.edit().putBoolean("caps", false).commit();
		ShadowLooper.idleMainLooper();
		lay();
		k.f.e.replace(0, k.f.e.length(), "un deux trois");
		Selection.setSelection(k.f.e, 2);
		v.shift = 0;
		tap(Board.SHIFT, null);
		shot(fr, "layer_shift");
		tap(Board.BACK, null);
		tap(Board.BACK, null);
		eq("uneux trois");
		Assert.assertEquals("the layer waits for a letter", 1, v.shift);
		tap(Board.WORD, null);
		eq("un trois");
		tap(0, "KeyA");
		Assert.assertEquals(0, v.shift);
		Assert.assertTrue(Character.isUpperCase(k.f.e.charAt(2)));
		tap(Board.BACK, null);
		eq("un trois");

		// Locked, Backspace corrects what is typed in capitals, unless the user wants the layer there too.
		v.shift = 2;
		tap(Board.BACK, null);
		eq("u trois");
		p.edit().putBoolean(Layers.LOCKED, true).commit();
		tap(Board.BACK, null);
		eq("utrois");
		Assert.assertEquals(2, v.shift);

		// A key of the user's own choice, then none at all.
		v.shift = 0;
		p.edit().putString(Layers.key(Layers.SHIFT, "back"), "text=!").commit();
		tap(Board.SHIFT, null);
		tap(Board.BACK, null);
		eq("u!trois");
		Assert.assertEquals(0, v.shift);
		p.edit().putString(Layers.key(Layers.SHIFT, "back"), Gestes.NONE).commit();
		tap(Board.SHIFT, null);
		tap(Board.BACK, null);
		eq("utrois");
	}

	/** AltGr takes away the capital that came by itself, and no other: the cases that iOS answers too. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void altGrTakesTheCapitalAway() throws Exception {
		start(1170);
		JSONArray cases = new JSONObject(
			new String(
				Files.readAllBytes(Paths.get(System.getProperty("ergopti.touch"), "capital_vectors.json")),
				StandardCharsets.UTF_8
			)
		).getJSONArray("altgr");
		Assert.assertTrue(cases.length() > 8);
		for (int i = 0; i < cases.length(); i++) {
			JSONObject x = cases.getJSONObject(i);
			Store.prefs(k).edit().putBoolean("capsAlt", x.optBoolean("capsAlt", true)).commit();
			ShadowLooper.idleMainLooper();
			k.f.e.replace(0, k.f.e.length(), x.getString("before"));
			Selection.setSelection(k.f.e, k.f.e.length());
			v.shift = v.alt = 0;
			v.byHand = false;
			k.layer();
			JSONArray keys = x.getJSONArray("keys");
			SystemClock.setCurrentTimeMillis(SystemClock.uptimeMillis() + 1000);
			for (int n = 0; n < keys.length(); n++) tap(keys.getString(n).equals("alt") ? Board.ALT : Board.SHIFT, null);
			Assert.assertEquals(x.toString(), x.getBoolean("shift"), v.shift > 0);
			Assert.assertEquals(x.toString(), x.getBoolean("alt"), v.alt > 0);
		}

		// The signs close the layer of AltGr: the capital is there again when the letters come back.
		Store.prefs(k).edit().remove("capsAlt").putString("rowFold", "alt,page,shift,space,back").commit();
		ShadowLooper.idleMainLooper();
		lay();
		k.f.e.clear();
		v.shift = v.alt = 0;
		v.byHand = false;
		tap(Board.ALT, null);
		Assert.assertEquals(0, v.shift);
		tap(Board.PAGE, null);
		tap(Board.PAGE, null);
		Assert.assertEquals(0, v.alt);
		Assert.assertEquals(1, v.shift);
	}

	@Test
	@Config(qualifiers = "w700dp-h780dp-night-420dpi")
	public void layersOpen() throws Exception {
		start(1838);
		SharedPreferences p = Store.prefs(k);
		p.edit().putBoolean("caps", false).putString("rowOpen", Bottom.WIDE).commit();
		ShadowLooper.idleMainLooper();
		v.shift = 0;
		lay();
		tap(Board.SHIFT, null);
		shot(fr, "layer_shift_open");
		tap(Board.SHIFT, null);
		v.shift = 0;
		tap(Board.ALT, null);
		shot(fr, "layer_alt_open");
	}

	@Test
	public void layerActions() {
		for (String[] q : Layers.KEYS) {
			Assert.assertTrue(q[0], Bottom.has(q[0]));
			for (int i = 1; i < q.length; i++) Assert.assertTrue(q[i], java.util.Arrays.asList(Gestes.IDS).contains(q[i]));
		}
		Assert.assertEquals(Gestes.IDS.length, Gestes.NAMES.length);
	}

	/** Every drawing of the AltGr key. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void altGrSigns() throws Exception {
		start(1170);
		tap(Board.ALT, null);
		shot(fr, "altgr_layer");
		tap(Board.ALT, null);
		for (String s : KeyboardView.THIRDS) {
			Store.prefs(k).edit().putString("third", s).commit();
			ShadowLooper.idleMainLooper();
			lay();
			shot(fr, "altgr_" + java.util.Arrays.asList(KeyboardView.THIRDS).indexOf(s));
		}
	}
}

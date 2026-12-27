package keyboard;

import android.content.*;
import android.graphics.*;
import android.os.*;
import android.text.*;
import android.view.*;
import android.view.inputmethod.*;
import android.widget.*;
import java.io.*;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/** The list of layouts and the pages opened over the keys. */
public class PanelsTest extends Bench {

	/** The phone turns while a search is open: the keys write in the application again, and Enter works. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void turnedDuringSearch() throws Exception {
		start(1170);
		k.emojis();
		k.typing(
			new PageInput(
				v,
				new Runnable() {
					public void run() {}
				}
			)
		);
		fr = (FrameLayout) k.onCreateInputView();
		lay();
		v = (KeyboardView) fr.getChildAt(1);
		k.f.e.clear();
		k.value("a");
		eq("a");
		k.enter();
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void pagesRead() throws Exception {
		start(1170);
		((Clips) f(k, "clips")).add("un texte");
		for (int i = 0; i < Palette.THEMES.length; i++) {
			Store.prefs(k).edit().putString("theme", Palette.THEMES[i]).commit();
			ShadowLooper.idleMainLooper();
			lay();
			for (int page = 0; page < 3; page++) {
				if (page == 0) k.clips();
				else if (page == 1) k.emojis();
				else k.list();
				lay();
				ShadowLooper.idleMainLooper();
				lay();
				if (i == 0) shot(fr, "page_" + page);
				reads(fr.getChildAt(2), v.colors.back, Palette.THEMES[i] + page);
				k.close();
			}
		}
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void chooser() throws Exception {
		start(1170);
		SharedPreferences p = Store.prefs(k);
		k.list();
		lay();
		Chooser c = (Chooser) fr.getChildAt(2);
		int all = c.listed().size();
		Assert.assertTrue(all > 800);
		Assert.assertEquals("ergopti", c.listed().get(0).id);
		k.close();
		p.edit().putInt("pickFilter", 1).putInt("pickOrder", 2).commit();
		k.list();
		lay();
		ShadowLooper.idleMainLooper();
		lay();
		c = (Chooser) fr.getChildAt(2);
		shot(fr, "chooser");
		Assert.assertTrue(c.listed().size() < all);
		Scores s = Scores.of(k);
		float last = Float.POSITIVE_INFINITY;
		for (Store.Item t : c.listed()) {
			Assert.assertEquals("fr", t.lang);
			float v = s.value(t.id, "fr", Scores.TOTAL);
			if (Float.isNaN(v)) continue;
			Assert.assertTrue(t.id, v <= last);
			last = v;
		}
		Assert.assertTrue(s.value("ergopti", "fr", Scores.TOTAL) > s.value("azerty", "fr", Scores.TOTAL));
		k.close();
		p.edit().putInt("pickFilter", 3).putInt("pickOrder", 3).commit();
		k.list();
		c = (Chooser) fr.getChildAt(2);
		Assert.assertTrue(c.listed().size() > 20);
		Assert.assertTrue(s.value(c.listed().get(0).id, "", 1) <= s.value(c.listed().get(1).id, "", 1));
	}
}

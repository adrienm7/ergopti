package keyboard;

import android.content.SharedPreferences;
import android.view.*;
import android.widget.*;
import java.util.*;
import org.junit.*;
import org.robolectric.annotation.*;
import org.robolectric.shadow.api.Shadow;
import org.robolectric.shadows.*;

/** Every setting the application reads stands in the table of Known, which would else forget it or let a bad value in. */
@Config(shadows = KnownTest.Read.class)
public class KnownTest extends Bench {

	/** The settings read, each with the value it has until the user chooses. */
	static final Map<String, Object> READ = new TreeMap<>();

	/** The preferences of Android, which also write down what they are asked. */
	@Implements(className = "android.app.SharedPreferencesImpl")
	public static class Read {

		@RealObject
		SharedPreferences real;

		/** The touches of the fingers have a file of their own, which holds no setting. */
		private void note(String name, Object usual) {
			java.io.File file = org.robolectric.util.ReflectionHelpers.getField(real, "mFile");
			if (!file.getName().equals("clavier.xml")) return;
			synchronized (READ) {
				if (usual != null) READ.put(name, usual);
			}
		}

		private <T> T ask(String method, Class<T> kind, String name, T usual) {
			note(name, usual);
			return Shadow.directlyOn(
				real,
				"android.app.SharedPreferencesImpl",
				method,
				org.robolectric.util.ReflectionHelpers.ClassParameter.from(String.class, name),
				org.robolectric.util.ReflectionHelpers.ClassParameter.from(kind, usual)
			);
		}

		@Implementation
		protected boolean getBoolean(String name, boolean usual) {
			note(name, usual);
			return this.<Boolean>primitive("getBoolean", boolean.class, name, usual);
		}

		@Implementation
		protected int getInt(String name, int usual) {
			note(name, usual);
			return this.<Integer>primitive("getInt", int.class, name, usual);
		}

		@Implementation
		protected long getLong(String name, long usual) {
			note(name, usual);
			return this.<Long>primitive("getLong", long.class, name, usual);
		}

		@Implementation
		protected String getString(String name, String usual) {
			return ask("getString", String.class, name, usual);
		}

		@SuppressWarnings("unchecked")
		private <T> T primitive(String method, Class<?> kind, String name, Object usual) {
			return (T) Shadow.directlyOn(
				real,
				"android.app.SharedPreferencesImpl",
				method,
				org.robolectric.util.ReflectionHelpers.ClassParameter.from(String.class, name),
				new org.robolectric.util.ReflectionHelpers.ClassParameter(kind, usual)
			);
		}
	}

	/** Uses the keyboard on this screen, its pages and those of the settings. */
	void used(int width) throws Exception {
		start(width);
		ready();
		for (String theme : new String[] { "custom", "system" }) {
			Store.prefs(k).edit().putString("theme", theme).putBoolean("gifs", true).putInt("cHot", 0xff00aa00).commit();
			settle();
			fr.draw(
				new android.graphics.Canvas(
					android.graphics.Bitmap.createBitmap(100, 100, android.graphics.Bitmap.Config.ARGB_8888)
				)
			);
		}
		k.i.inputType = android.text.InputType.TYPE_CLASS_TEXT;
		write("bjr★ etait  moi@exemple.fr zor ");
		for (String a : Gestes.IDS) if (!a.equals(Gestes.NONE) && !a.equals(Bottom.TEXT)) k.act(a);
		k.back();
		ev(0, 300, 400);
		ShadowLooper.idleMainLooper(600, java.util.concurrent.TimeUnit.MILLISECONDS);
		ev(1, 300, 400);
		k.speak();
		k.onFinishInputView(true);
		k.i.inputType = android.text.InputType.TYPE_CLASS_NUMBER;
		k.onStartInput(k.i, false);
		k.onStartInputView(k.i, false);
		settle();
		fr.draw(
			new android.graphics.Canvas(
				android.graphics.Bitmap.createBitmap(100, 100, android.graphics.Bitmap.Config.ARGB_8888)
			)
		);
		Reglages a = page();
		for (int i = Reglages.MENU; i < Reglages.PAGES.length; i++) {
			a.show(i);
			ShadowLooper.idleMainLooper();
		}
	}

	@Test
	public void everyRead() throws Exception {
		READ.clear();
		org.robolectric.RuntimeEnvironment.setQualifiers("fr-w390dp-h860dp-notnight-480dpi");
		used(1170);
		org.robolectric.RuntimeEnvironment.setQualifiers("fr-w700dp-h780dp-night-420dpi");
		used(1838);
		List<String> unknown = new ArrayList<>();
		synchronized (READ) {
			for (Map.Entry<String, Object> x : READ.entrySet())
				if (!Known.takes(x.getKey(), x.getValue())) unknown.add(x.getKey() + " = " + x.getValue());
			Assert.assertTrue(READ.size() + " read: " + READ.keySet(), READ.size() > 150);
		}
		Assert.assertEquals("read, but not in Known with that value", "[]", unknown.toString());
	}
}

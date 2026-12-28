package keyboard;

import android.content.Context;
import android.text.InputType;
import android.view.autofill.AutofillManager;
import java.util.Arrays;
import org.junit.*;
import org.robolectric.Shadows;
import org.robolectric.annotation.*;
import org.robolectric.shadow.api.Shadow;
import org.robolectric.shadows.*;

/** The keys that follow the field, the digits and the key of the password manager. */
public class FieldKeysTest extends Bench {

	private static final int TEXT = InputType.TYPE_CLASS_TEXT,
		SITE = TEXT | InputType.TYPE_TEXT_VARIATION_URI,
		MAIL = TEXT | InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS;

	/** Holds a key, then slides to the choice of this number. */
	private void hold(String code, int choice) throws Exception {
		float[] p = at(Board.TEXT, code);
		ev(0, p[0], p[1]);
		ShadowLooper.idleMainLooper(400, java.util.concurrent.TimeUnit.MILLISECONDS);
		float cell = 46 * k.getResources().getDisplayMetrics().density;
		ev(2, p[0] + (choice - 1) * cell, p[1]);
		ev(1, p[0] + (choice - 1) * cell, p[1]);
		lay();
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-port-480dpi")
	public void besideSpace() throws Exception {
		start(1170);
		Assert.assertFalse(has(".com"));
		field(SITE);
		shot(fr, "field-site");
		tap(Board.TEXT, "/");
		tap(Board.TEXT, ".com");
		eq("/.com");
		hold(".com", 1);
		eq("/.com.fr");
		field(MAIL);
		shot(fr, "field-mail");
		write("moi");
		tap(Board.TEXT, "@");
		write("exemple");
		tap(Board.TEXT, ".com");
		eq("moi@exemple.com");
		field(TEXT);
		Assert.assertFalse("a text like another", has(".com"));
		Store.prefs(k).edit().putBoolean(FieldKeys.ON, false).commit();
		field(SITE);
		Assert.assertFalse("off", has(".com"));
	}

	/** On every shape no key lies over another, and none but Space moves. */
	@Test
	public void noOtherKeyMoves() throws Exception {
		start(1170);
		for (String shape : Store.SHAPES) {
			Store.prefs(k).edit().putString("shape", shape).commit();
			ShadowLooper.idleMainLooper();
			field(TEXT);
			java.util.List<String> before = places();
			field(SITE);
			java.util.List<String> now = places();
			Assert.assertTrue(shape, now.containsAll(before));
			Board b = (Board) g("board");
			for (Board.Key p : b.keys)
				for (Board.Key q : b.keys)
					Assert.assertFalse(
						shape,
						p != q &&
							(p.kind == Board.TEXT || p.kind == Board.SPACE) &&
							p.x < q.x + q.w - .01f &&
							q.x < p.x + p.w - .01f &&
							p.y < q.y + q.h - .01f &&
							q.y < p.y + p.h - .01f
					);
		}
	}

	private java.util.List<String> places() throws Exception {
		java.util.List<String> l = new java.util.ArrayList<>();
		for (Board.Key q : ((Board) g("board")).keys)
			if (q.kind != Board.SPACE) l.add(q.kind + " " + q.code + " " + q.x + " " + q.y + " " + q.w);
		return l;
	}

	/** Under the fingers in the digits: what a telephone has there, and what an amount asks for. */
	@Test
	public void digits() throws Exception {
		start(1170);
		field(InputType.TYPE_CLASS_PHONE);
		hold("0", 1);
		hold("*", 1);
		eq("+,");
		field(InputType.TYPE_CLASS_NUMBER | InputType.TYPE_NUMBER_FLAG_DECIMAL);
		write("5");
		hold("0", 2);
		eq("5000");
		Assert.assertTrue(FieldKeys.more("0", Pad.Kind.SECRET).isEmpty());
		Assert.assertEquals(Arrays.asList("-", "."), FieldKeys.more("/", Pad.Kind.DATE));
		Assert.assertEquals(1, FieldKeys.more("-", Pad.Kind.AMOUNT).size());
	}

	@Implements(AutofillManager.class)
	public static class Filler {

		static boolean on;

		@Implementation
		protected boolean isEnabled() {
			return on;
		}
	}

	/** The key asks Android to fill the field, or says that nobody can. */
	@Test
	@Config(shadows = FieldKeysTest.Filler.class)
	public void passwords() throws Exception {
		start(1170);
		Assert.assertFalse("off at first", KeyboardView.TOOLS_ON.contains(KeyboardView.PASSWORDS_TOOL));
		FieldsTest.Asked f = new FieldsTest.Asked(new android.view.View(k));
		k.f = f;
		Filler.on = false;
		k.tool(KeyboardView.PASSWORDS_TOOL);
		Assert.assertTrue(bar(), bar().contains("Aucun gestionnaire"));
		Assert.assertEquals("[]", f.did.toString());
		Filler.on = true;
		k.tool(KeyboardView.PASSWORDS_TOOL);
		Assert.assertEquals("[menu " + android.R.id.autofill + "]", f.did.toString());
	}
}

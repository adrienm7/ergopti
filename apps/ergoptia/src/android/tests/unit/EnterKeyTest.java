package keyboard;

import android.text.InputType;
import android.view.View;
import android.view.accessibility.AccessibilityNodeProvider;
import android.view.inputmethod.EditorInfo;
import java.util.*;
import org.junit.*;
import org.robolectric.annotation.Config;
import org.robolectric.shadows.ShadowLooper;

/** Enter shows, says and does what the field asks. */
public class EnterKeyTest extends Bench {

	private static final int LINES = InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_MULTI_LINE;
	private FieldsTest.Asked f;

	@Before
	public void open() {
		start(1170);
		k.f = f = new FieldsTest.Asked(new View(k));
	}

	private boolean named(String name) {
		AccessibilityNodeProvider n = v.getAccessibilityNodeProvider();
		int all = n.createAccessibilityNodeInfo(View.NO_ID).getChildCount();
		for (int i = 0; i < all; i++) if (
			name.contentEquals("" + n.createAccessibilityNodeInfo(i).getContentDescription())
		) return true;
		return false;
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-port-480dpi")
	public void saysWhatItDoes() throws Exception {
		Map<Integer, String> names = new LinkedHashMap<>();
		names.put(EditorInfo.IME_ACTION_SEND, "Envoyer");
		names.put(EditorInfo.IME_ACTION_SEARCH, "Rechercher");
		names.put(EditorInfo.IME_ACTION_NEXT, "Champ suivant");
		names.put(EditorInfo.IME_ACTION_PREVIOUS, "Champ précédent");
		names.put(EditorInfo.IME_ACTION_DONE, "Terminer");
		names.put(EditorInfo.IME_ACTION_GO, "Aller");
		names.put(EditorInfo.IME_ACTION_NONE, "Entrée");
		names.put(EditorInfo.IME_ACTION_SEND | EditorInfo.IME_FLAG_NO_ENTER_ACTION, "Entrée");
		Set<String> icons = new HashSet<>();
		for (Map.Entry<Integer, String> e : names.entrySet()) {
			k.i.imeOptions = e.getKey();
			field(InputType.TYPE_CLASS_TEXT);
			Assert.assertTrue(e.getValue(), named(e.getValue()));
			icons.add(EnterKey.of(k.i, Store.prefs(k)).icon);
			shot(fr, "enter-" + e.getKey());
		}
		Assert.assertEquals("a sign for each", 7, icons.size());
		Store.prefs(k).edit().putBoolean(EnterKey.SIGN, false).commit();
		k.i.imeOptions = EditorInfo.IME_ACTION_SEND;
		field(InputType.TYPE_CLASS_TEXT);
		Assert.assertTrue(named("Entrée"));
	}

	private void hold() throws Exception {
		float[] p = at(Board.ENTER, null);
		ev(0, p[0], p[1]);
		ShadowLooper.idleMainLooper(500, java.util.concurrent.TimeUnit.MILLISECONDS);
		ev(1, p[0], p[1]);
	}

	/** Held where it sends, it writes a new line and sends nothing; in a field of one line it stays itself. */
	@Test
	public void heldWritesALine() throws Exception {
		k.i.imeOptions = EditorInfo.IME_ACTION_SEND;
		field(LINES);
		hold();
		eq("\n");
		Assert.assertEquals("[]", f.did.toString());
		tap(Board.ENTER, null);
		Assert.assertEquals("[action " + EditorInfo.IME_ACTION_SEND + "]", f.did.toString());
		field(InputType.TYPE_CLASS_TEXT);
		hold();
		Assert.assertEquals("one line", 2, f.did.size());
		Store.prefs(k).edit().putBoolean(EnterKey.HOLD, false).commit();
		field(LINES);
		hold();
		Assert.assertEquals("off", 3, f.did.size());
	}
}

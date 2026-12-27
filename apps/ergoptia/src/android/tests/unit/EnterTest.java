package keyboard;

import android.text.InputType;
import android.view.accessibility.AccessibilityNodeInfo;
import android.view.inputmethod.EditorInfo;
import java.util.concurrent.TimeUnit;
import org.junit.Assert;
import org.junit.Test;
import org.robolectric.shadows.ShadowLooper;

/** Enter shows what it does in the field, and a long press goes to the next line where it sends. */
public class EnterTest extends Bench {

	private static final int LINE = InputType.TYPE_CLASS_TEXT,
		LINES = LINE | InputType.TYPE_TEXT_FLAG_MULTI_LINE;

	private void open(int type, int options) throws Exception {
		if (k == null) {
			start(1170);
			ready();
		}
		k.i.imeOptions = options;
		field(type);
	}

	private String sign() throws Exception {
		return ((Enter) g("enter")).icon;
	}

	private boolean said(String name) {
		for (int i = 0; ; i++) {
			AccessibilityNodeInfo n = v.getAccessibilityNodeProvider().createAccessibilityNodeInfo(i);
			if (n == null) return false;
			if (name.contentEquals(n.getContentDescription())) return true;
		}
	}

	private void hold(long ms) throws Exception {
		float[] p = at(Board.ENTER, null);
		ev(0, p[0], p[1]);
		ShadowLooper.idleMainLooper(ms, TimeUnit.MILLISECONDS);
		ev(1, p[0], p[1]);
	}

	@Test
	public void itShowsAndSaysWhatItDoes() throws Exception {
		Object[][] all = {
			{ EditorInfo.IME_ACTION_SEND, Icons.SEND, "Envoyer" },
			{ EditorInfo.IME_ACTION_SEARCH, Icons.SEARCH, "Rechercher" },
			{ EditorInfo.IME_ACTION_GO, Icons.GO, "Ouvrir" },
			{ EditorInfo.IME_ACTION_NEXT, Icons.TO_END, "Champ suivant" },
			{ EditorInfo.IME_ACTION_PREVIOUS, Icons.TO_START, "Champ précédent" },
			{ EditorInfo.IME_ACTION_DONE, Icons.DONE, "Terminer" },
			{ EditorInfo.IME_ACTION_NONE, Icons.ENTER, "Entrée" },
			{ EditorInfo.IME_ACTION_UNSPECIFIED, Icons.ENTER, "Entrée" },
			{ EditorInfo.IME_ACTION_SEND | EditorInfo.IME_FLAG_NO_ENTER_ACTION, Icons.ENTER, "Entrée" },
		};
		for (Object[] a : all) {
			open(LINE, (Integer) a[0]);
			shot(fr, "enter_" + a[2].toString().replace(' ', '_') + a[0]);
			Assert.assertEquals(a[2].toString(), a[1], sign());
			Assert.assertTrue(a[2].toString(), said((String) a[2]));
		}
	}

	@Test
	public void heldItGoesToTheNextLineWhereItSends() throws Exception {
		open(LINES, EditorInfo.IME_ACTION_SEND);
		write("a");
		hold(600);
		eq("a\n");
		// Short, it still sends, and writes nothing.
		hold(50);
		eq("a\n");
		// A field of one line has no other.
		open(LINE, EditorInfo.IME_ACTION_SEND);
		write("a");
		hold(600);
		eq("a");
		// Where Enter writes the line itself, once is enough.
		open(LINES, EditorInfo.IME_ACTION_NONE);
		hold(600);
		eq("\n");
	}

	@Test
	public void onAnotherPageOrTurnedOffItIsPlain() throws Exception {
		open(LINES, EditorInfo.IME_ACTION_SEND);
		k.aside(new PageInput(v, () -> {}));
		Assert.assertEquals(Icons.ENTER, sign());
		k.aside(null);
		Assert.assertEquals(Icons.SEND, sign());
		Store.prefs(k).edit().putBoolean(Enter.ON, false).commit();
		open(LINES, EditorInfo.IME_ACTION_SEND);
		Assert.assertEquals(Icons.ENTER, sign());
	}
}

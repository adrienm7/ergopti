package keyboard;

import android.widget.*;
import java.util.*;
import org.junit.*;
import org.robolectric.annotation.*;

/**
 * A page of settings is read at a glance or nobody reads it: about two screens at most until « Plus de réglages » is
 * pressed. One that grows past it needs a page or a « more » of its own.
 */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class PageLengthTest extends Options {

	/** In hundredths of a screen: two, and the end of the last card. */
	private static final int MOST = 230;
	/** Pages that end with a list to look through and not with settings: the keys, the themes and the figures. */
	private static final Set<Integer> LISTS = new HashSet<Integer>(
		Arrays.asList(Reglages.HELD, Reglages.THEME, Reglages.STATS)
	);

	@Test
	public void twoScreens() throws Exception {
		open(1170);
		p.edit().remove(Reglages.ALL).commit();
		java.lang.reflect.Field f = Reglages.class.getDeclaredField("scroll");
		f.setAccessible(true);
		List<String> longer = new ArrayList<String>();
		for (int i = 0; i < Reglages.PAGES.length; i++) {
			a.show(i);
			settle(a);
			ScrollView s = (ScrollView) f.get(a);
			int length = (s.getChildAt(0).getHeight() * 100) / s.getHeight();
			if (length > MOST != LISTS.contains(i)) longer.add(Reglages.PAGES[i] + " " + length);
		}
		Assert.assertEquals("[]", longer.toString());
	}
}

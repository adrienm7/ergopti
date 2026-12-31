package keyboard;

import java.util.List;
import org.junit.*;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;

/** The row of keys as a file written by hand may hold it: nothing there closes the keyboard, and every key has a size. */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34)
public class RowLimitsTest {

	private static String read(String row) {
		StringBuilder b = new StringBuilder();
		for (Bottom.Cell c : Bottom.parse(row)) b.append(c.id).append(' ').append(c.w).append(' ');
		return b.toString().trim();
	}

	@Test
	public void whatIsNoKeyIsLeftOut() {
		Assert.assertEquals("space 4.0", read(" : , space:4 ,,:2,nothing:1, "));
		Assert.assertEquals("", read(""));
		Assert.assertEquals("a text without its two parts", "", read("text:1,text=61:1,space=61=61:1"));
		Assert.assertEquals("a code that is none", "enter 1.0", read("text=%zz=61:1,enter"));
	}

	@Test
	public void everyKeyHasASize() {
		Assert.assertEquals("space 0.6 back 0.6 enter 9.0", read("space:-3,back:0,enter:900"));
		Assert.assertEquals("space 1.0 back 1.0 enter 9.0", read("space:NaN,back:wide,enter:Infinity"));
		Assert.assertEquals("space 1.0", read("space:"));
	}
}

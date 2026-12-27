package keyboard;

import org.junit.*;
import org.robolectric.annotation.*;

/** Every option of what the keyboard writes, and of its tools. */
public class WritingOptionsTest extends Options {

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void typing() throws Exception {
		open(1170);
		pages(Reglages.TYPING, Reglages.GESTURES);
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void tools() throws Exception {
		open(1170);
		pages(Reglages.HOTSTRINGS, Reglages.PAGES.length);
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void oneApplication() throws Exception {
		open(1170);
		inner = "org.mail";
		pages(Reglages.APPS, Reglages.APPS + 1);
	}
}

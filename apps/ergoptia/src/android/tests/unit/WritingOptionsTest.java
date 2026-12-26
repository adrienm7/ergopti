package keyboard;

import org.junit.*;
import org.robolectric.annotation.*;

/** Every option of what the keyboard writes, and of its tools. */
public class WritingOptionsTest extends Options {

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void phoneWriting() throws Exception {
		open(1170);
		pages(Reglages.TYPING, Reglages.GESTURES);
		pages(Reglages.LAYERS, Reglages.PAGES.length);
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void phoneGestures() throws Exception {
		open(1170);
		pages(Reglages.GESTURES, Reglages.LAYERS);
	}
}

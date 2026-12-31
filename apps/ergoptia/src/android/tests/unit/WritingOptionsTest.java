package keyboard;

import org.junit.*;
import org.robolectric.annotation.*;

/** Every option of what the keyboard writes, and of its tools. */
public class WritingOptionsTest extends Options {

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void typing() throws Exception {
		open(1170);
		pages(Reglages.TYPING, Reglages.AIMING, Reglages.ACCESS, Reglages.SELECTION, Reglages.FEEL);
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void tools() throws Exception {
		open(1170);
		pagesBut(
			Reglages.GESTURES,
			Reglages.LAYERS,
			Reglages.LAYOUTS,
			Reglages.SHAPE,
			Reglages.ROW,
			Reglages.CENTER,
			Reglages.BAR,
			Reglages.SIZE,
			Reglages.THEME,
			Reglages.STYLE,
			Reglages.TYPING,
			Reglages.AIMING,
			Reglages.ACCESS,
			Reglages.SELECTION,
			Reglages.FEEL
		);
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void oneApplication() throws Exception {
		open(1170);
		inner = "org.mail";
		page(Reglages.APPS);
	}
}

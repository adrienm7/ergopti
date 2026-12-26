package keyboard;

import org.junit.*;
import org.robolectric.annotation.*;

/** Every option of the shape and the look of the keyboard. */
public class ShapeOptionsTest extends Options {

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void phoneShapes() throws Exception {
		open(1170);
		pages(Reglages.LAYOUTS, Reglages.THEME);
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void phoneLooks() throws Exception {
		open(1170);
		pages(Reglages.THEME, Reglages.TYPING);
	}

	@Test
	@Config(qualifiers = "w700dp-h780dp-night-420dpi")
	public void unfoldedShapes() throws Exception {
		open(1838);
		pages(Reglages.SHAPE, Reglages.BAR);
	}
}

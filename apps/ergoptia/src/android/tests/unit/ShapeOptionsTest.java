package keyboard;

import org.junit.*;
import org.robolectric.annotation.*;

/** Every option of the shape and the look of the keyboard. */
public class ShapeOptionsTest extends Options {

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void phoneShapes() throws Exception {
		open(1170);
		pages(Reglages.LAYOUTS, Reglages.SHAPE, Reglages.ROW, Reglages.CENTER, Reglages.BAR, Reglages.SIZE);
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void phoneLooks() throws Exception {
		open(1170);
		pages(Reglages.THEME, Reglages.STYLE);
	}

	/** Colors and a picture of the user's own bring their lines, and layouts used before theirs. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void ownTheme() throws Exception {
		open(1170);
		p.edit()
			.putString("theme", "custom")
			.putString("back", "image")
			.putString("last", "ergopti,azerty,bepo")
			.putString("own_ergopti", "{\"KeyJ\":[\"x\",null,null,null]}")
			.commit();
		pages(Reglages.THEME, Reglages.COLORS, Reglages.LAYOUTS);
	}
}

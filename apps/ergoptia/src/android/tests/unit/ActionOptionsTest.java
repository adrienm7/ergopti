package keyboard;

import org.junit.*;
import org.robolectric.annotation.*;

/** Every action a gesture or a key of another layer may do. */
public class ActionOptionsTest extends Options {

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void gestures() throws Exception {
		open(1170);
		pages(Reglages.GESTURES, Reglages.LAYERS);
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void layers() throws Exception {
		open(1170);
		pages(Reglages.LAYERS, Reglages.HOTSTRINGS);
	}
}

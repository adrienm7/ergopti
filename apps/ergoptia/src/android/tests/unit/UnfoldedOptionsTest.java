package keyboard;

import org.junit.*;
import org.robolectric.annotation.*;

/** The same options on a wide screen, where the hands part and keys stand between them. */
public class UnfoldedOptionsTest extends Options {

	@Test
	@Config(qualifiers = "w700dp-h780dp-night-420dpi")
	public void shapes() throws Exception {
		open(1838);
		p.edit()
			.putString("rowOpen", Bottom.write(Bottom.parse("shift,space,back")))
			.commit();
		pages(Reglages.SHAPE, Reglages.ROW);
	}

	@Test
	@Config(qualifiers = "w700dp-h780dp-night-420dpi")
	public void rows() throws Exception {
		open(1838);
		p.edit()
			.putString("rowOpen", Bottom.write(Bottom.parse("shift,space,back")))
			.commit();
		pages(Reglages.ROW, Reglages.BAR);
	}
}

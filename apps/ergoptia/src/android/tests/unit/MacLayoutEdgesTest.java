package keyboard;

import static org.junit.Assert.*;

import java.io.IOException;
import java.util.Collections;
import org.junit.Test;

/** A Mac layout file whose elements are out of place: what stands nowhere is left out, and what stands well is read. */
public class MacLayoutEdgesTest {

	private static final String LAYOUTS =
		"<layouts><layout first='0' last='17' modifiers='m' mapSet='s'/></layouts>" +
		"<modifierMap id='m' defaultIndex='0'><keyMapSelect mapIndex='0'><modifier keys=''/></keyMapSelect></modifierMap>";

	private static MacLayout read(String more) throws IOException {
		return MacLayout.read("<keyboard name='n'>" + LAYOUTS + more + "</keyboard>");
	}

	private static String output(MacLayout l, long index, long code) {
		MacLayout.Key k = l.key(index, code);
		return k == null ? null : k.output;
	}

	@Test
	public void whatStandsNowhereIsLeftOut() throws Exception {
		MacLayout l = read(
			// A choice of map and a modifier outside of their list.
			"<keyMapSelect mapIndex='7'><modifier keys='anyShift'/></keyMapSelect><modifier keys='anyShift'/>" +
				// A map outside of a set, a key outside of a map.
				"<keyMap index='0'><key code='1' output='x'/></keyMap><key code='1' output='x'/>" +
				"<keyMapSet id='s'><key code='1' output='x'/><keyMap index='0'><key code='0' output='a'/></keyMap>" +
				"<key code='2' output='x'/></keyMapSet>" +
				// A key after the end of its set, its map never closed.
				"<keyMapSet id='t'><keyMap index='0'></keyMapSet><key code='1' output='x'/>" +
				"<when state='none' output='x'/>"
		);
		assertEquals("a", output(l, 0, 0));
		assertNull(output(l, 0, 1));
		assertNull(output(l, 0, 2));
		assertEquals(0, l.map(Collections.singleton("shift")));
		assertTrue(l.actions.isEmpty());
		assertTrue(l.terminators.isEmpty());
	}

	/** A set written twice is one, and the first word on a key, an action or an ending is the one that counts. */
	@Test
	public void theFirstOneCounts() throws Exception {
		MacLayout l = read(
			"<keyMapSet id='s'><keyMap index='0'><key code='0' output='a'/><key code='0' output='b'/></keyMap></keyMapSet>" +
				"<keyMapSet id='s'><keyMap index='0'><key code='0' output='c'/><key code='1' output='d'/><key code='2'/></keyMap>" +
				"</keyMapSet>" +
				"<terminators><when state='t' output='1'/><when state='t' output='2'/><when output='3'/><when state='u'/>" +
				"</terminators>"
		);
		assertEquals("a", output(l, 0, 0));
		assertEquals("d", output(l, 0, 1));
		assertNull(output(l, 0, 2));
		assertEquals("1", l.terminators.get("t"));
		assertEquals("", l.terminators.get("u"));
		assertEquals(2, l.terminators.size());
	}

	/** A map that borrows from a set, or from a map, that the file does not have. */
	@Test
	public void whatIsBorrowedMayBeMissing() throws Exception {
		MacLayout l = read(
			"<keyMapSet id='s'><keyMap index='0' baseMapSet='gone' baseIndex='0'><key code='0' output='a'/></keyMap>" +
				"<keyMap index='1' baseIndex='9'><key code='0' output='b'/></keyMap>" +
				"<keyMap index='2' baseIndex='0'/></keyMapSet>"
		);
		assertEquals("a", output(l, 0, 0));
		assertNull(output(l, 0, 5));
		assertEquals("b", output(l, 1, 0));
		assertNull(output(l, 1, 5));
		assertEquals("a", output(l, 2, 0));
	}
}

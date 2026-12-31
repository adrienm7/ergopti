package keyboard;

import static org.junit.Assert.*;

import android.graphics.*;
import java.io.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.*;
import java.util.zip.GZIPOutputStream;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.ShadowLooper;

/** Files and texts at the edge of what the keyboard reads. */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34)
public class ReadingEdgesTest {

	/** A trigger with more signs than Shift may change is written with its own signs alone. */
	@Test
	public void aTriggerOfManySigns() {
		Hotstrings h = new Hotstrings();
		h.add("a''''',", "far", Hotstrings.AUTO, 0);
		h.add("b,", "near", Hotstrings.AUTO, 0);
		assertEquals("NEAR", h.match("B\u202f;", "").insert);
		assertNull(h.match("A'''''\u202f;", ""));
	}

	/** A length that the last bytes of a file give below zero is that of a file too large. */
	@Test
	public void aLengthBelowZero() throws Exception {
		ByteArrayOutputStream out = new ByteArrayOutputStream();
		OutputStream zip = new GZIPOutputStream(out);
		zip.write("3\nabcdefg".getBytes(StandardCharsets.UTF_8));
		zip.close();
		byte[] all = out.toByteArray();
		File f = File.createTempFile("words", ".gz");
		try {
			Files.write(f.toPath(), all);
			assertEquals("abc", new String(Languages.read(f)[0], StandardCharsets.UTF_8));
			all[all.length - 1] = -1;
			Files.write(f.toPath(), all);
			assertEquals("too large", assertThrows(IOException.class, () -> Languages.read(f)).getMessage());
		} finally {
			assertTrue(f.delete());
		}
	}

	/** Before its dictionaries are read, no letter is likelier than another. */
	@Test
	public void nothingIsLikelyBeforeTheWords() {
		assertEquals(0, new Predictor(RuntimeEnvironment.getApplication()).likely("maison"), 0);
	}

	/** A layout in the keyboard's own form is read as it is, whatever blanks stand before it. */
	@Test
	public void aLayoutInItsOwnForm() throws Exception {
		android.content.Context c = RuntimeEnvironment.getApplication();
		StringBuilder rows = new StringBuilder();
		for (String code : (
			"KeyQ KeyW KeyE KeyR KeyT KeyY KeyU KeyI KeyO KeyP KeyA KeyS KeyD KeyF KeyG KeyH KeyJ KeyK KeyL " + "KeyZ KeyX"
		).split(" "))
			rows
				.append(rows.length() == 0 ? "" : ",")
				.append("\"" + code + "\":[\"" + code.substring(3).toLowerCase(java.util.Locale.ROOT) + "\",\"é\",\"\",\"\"]");
		String own = "\n {\"name\":\"À moi\",\"rows\":{" + rows + "},\"dead\":{}}",
			id = Store.importLayout(c, "x.json", own.getBytes(StandardCharsets.UTF_8));
		assertTrue(id, id.startsWith("own-a-moi"));
		assertEquals("q", Store.layout(c, id).at("KeyQ", 0));
		assertEquals("é", Store.layout(c, id).at("KeyX", 1));
	}

	/** A Mac layout is imported from its own file. */
	@Test
	public void aMacLayout() throws Exception {
		android.content.Context c = RuntimeEnvironment.getApplication();
		StringBuilder keys = new StringBuilder();
		for (int i = 0; i <= 25; i++) keys.append("<key code='" + i + "' output='" + (char) ('a' + i) + "'/>");
		String mac =
				"<?xml version='1.0' encoding='UTF-8'?><keyboard group='0' id='-1' name='Du Mac'>" +
				"<layouts><layout first='0' last='17' modifiers='m' mapSet='s'/></layouts>" +
				"<modifierMap id='m' defaultIndex='0'><keyMapSelect mapIndex='0'><modifier keys=''/></keyMapSelect></modifierMap>" +
				"<keyMapSet id='s'><keyMap index='0'>" +
				keys +
				"</keyMap></keyMapSet></keyboard>",
			id = Store.importLayout(c, "x.keylayout", mac.getBytes(StandardCharsets.UTF_8));
		assertTrue(id, id.startsWith("own-du-mac"));
		assertEquals("the first key of a Mac is A", "a", Store.layout(c, id).at("KeyA", 0));
	}

	/** Of two pictures, only the one that the field does not take is turned into another form. */
	@Test
	@GraphicsMode(GraphicsMode.Mode.NATIVE)
	public void onlyThePictureThatDoesNotFit() throws Exception {
		android.content.Context c = RuntimeEnvironment.getApplication();
		List<Fit.Ready> all = new ArrayList<>();
		for (String kind : new String[] { "jpeg", "png" }) {
			File f = new File(c.getFilesDir(), "a." + kind);
			Bitmap b = Bitmap.createBitmap(9, 9, Bitmap.Config.ARGB_8888);
			b.eraseColor(0xffcc6622);
			OutputStream o = new FileOutputStream(f);
			b.compress(kind.equals("png") ? Bitmap.CompressFormat.PNG : Bitmap.CompressFormat.JPEG, 100, o);
			o.close();
			all.add(new Fit.Ready(f, "image/" + kind));
		}
		File first = all.get(0).file,
			second = all.get(1).file;
		boolean[] told = { false };
		Fit.ready(c, new Jpeg(), all, () -> told[0] = true);
		for (Thread t : Thread.getAllStackTraces().keySet()) if (t.getName().equals("picture")) t.join();
		ShadowLooper.idleMainLooper();
		assertTrue(told[0]);
		assertEquals(first, all.get(0).file);
		assertNotEquals(second, all.get(1).file);
		for (Fit.Ready r : all) {
			assertTrue(r.taken);
			assertEquals("image/jpeg", r.mime);
			assertNotNull(BitmapFactory.decodeFile(r.file.getPath()));
		}
	}

	/** A field that takes one form of pictures. */
	private static final class Jpeg implements ClipTips.To {

		public void paste(String text) {}

		public boolean takes(String mime) {
			return mime.equals("image/jpeg");
		}

		public void picture(Clips.Clip k) {}

		public void instead(int letters, String text) {}

		@Override
		public void held(String text) {}
	}
}

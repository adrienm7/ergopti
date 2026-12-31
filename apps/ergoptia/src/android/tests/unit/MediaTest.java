package keyboard;

import android.content.*;
import android.database.*;
import android.graphics.*;
import android.media.MediaPlayer;
import android.net.Uri;
import android.provider.MediaStore;
import android.view.*;
import java.io.*;
import java.util.*;
import org.json.*;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;
import org.robolectric.shadows.util.DataSource;

/** Films behind the keys, the screenshots Android tells of, and the forms a layout file of a Mac takes. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class MediaTest extends Bench {

	Fond ground() throws Exception {
		return (Fond) fr.getChildAt(0);
	}

	/** A film plays while the keyboard is open, waits while it is closed, and stops with its picture. */
	@Test
	public void film() throws Exception {
		start(1170);
		List<MediaPlayer> players = new ArrayList<>();
		ShadowMediaPlayer.setCreateListener((p, s) -> players.add(p));
		ShadowMediaPlayer.addMediaInfo(
			DataSource.toDataSource(Fond.file(k).getPath()),
			new ShadowMediaPlayer.MediaInfo(5000, 0)
		);
		Store.write(Fond.file(k), "film");
		Store.prefs(k).edit().putString("back", "video").putLong("backAt", 1).commit();
		settle();
		Fond f = ground();
		TextureView screen = (TextureView) f.getChildAt(0);
		SurfaceTexture t = new SurfaceTexture(0);
		f.onSurfaceTextureAvailable(t, 100, 100);
		ShadowLooper.idleMainLooper(1, java.util.concurrent.TimeUnit.SECONDS);
		Assert.assertEquals(1, players.size());
		MediaPlayer p = players.get(0);
		ShadowMediaPlayer s = Shadows.shadowOf(p);
		Assert.assertTrue(p.isPlaying() && p.isLooping());
		k.onFinishInputView(false);
		Assert.assertFalse(p.isPlaying());
		k.onStartInputView(k.i, false);
		Assert.assertTrue(p.isPlaying());
		f.onSurfaceTextureSizeChanged(t, 200, 100);
		f.onSurfaceTextureUpdated(t);
		Assert.assertTrue(f.onSurfaceTextureDestroyed(t));
		Assert.assertEquals(ShadowMediaPlayer.State.END, s.getState());
		f.onSurfaceTextureAvailable(t, 100, 100);
		Store.prefs(k).edit().putString("back", "").commit();
		settle();
		Assert.assertEquals(ShadowMediaPlayer.State.END, Shadows.shadowOf(players.get(1)).getState());
		Assert.assertNotSame("the film left", screen, f.getChildAt(0));
		// A file that is no film.
		ShadowMediaPlayer.addException(DataSource.toDataSource(Fond.file(k).getPath()), new IOException("no film"));
		Store.prefs(k).edit().putString("back", "video").putLong("backAt", 2).commit();
		settle();
		f.onSurfaceTextureAvailable(t, 100, 100);
		Assert.assertEquals(ShadowMediaPlayer.State.END, Shadows.shadowOf(players.get(2)).getState());
		k.onFinishInputView(false);
		k.onStartInputView(k.i, false);
		k.value("a");
	}

	/** The pictures of the phone, the last first: { number, path, type }. */
	static class Photos extends ContentProvider {

		final List<Object[]> all = new ArrayList<>();
		boolean closed, none;
		volatile int asked;

		public boolean onCreate() {
			return true;
		}

		public Cursor query(Uri u, String[] p, String s, String[] a, String o) {
			asked++;
			if (closed) throw new SecurityException("photos");
			if (none) return null;
			MatrixCursor c = new MatrixCursor(p);
			for (Object[] x : all) {
				Object[] row = dated(x, p.length);
				if (((Number) row[3]).longValue() > Long.parseLong(a[0])) c.addRow(row);
			}
			return c;
		}

		/** What a provider with nothing to give answers; the test gives the pictures by their number. */
		@Override
		public android.content.res.AssetFileDescriptor openTypedAssetFile(
			Uri u,
			String type,
			android.os.Bundle b,
			android.os.CancellationSignal s
		) {
			return null;
		}

		public String getType(Uri u) {
			return null;
		}

		public Uri insert(Uri u, ContentValues c) {
			return null;
		}

		public int delete(Uri u, String s, String[] a) {
			return 0;
		}

		public int update(Uri u, ContentValues c, String s, String[] a) {
			return 0;
		}
	}

	private static final Map<Object, Long> TAKEN = new HashMap<>();

	/** The same picture with its time in seconds: the one it says, else that of the first time it was seen, a second after the one before. */
	static Object[] dated(Object[] picture, int columns) {
		Object[] row = Arrays.copyOf(picture, columns);
		if (row[3] == null) row[3] = TAKEN.computeIfAbsent(
			picture[0] + " " + picture[1],
			id -> ClipTimes.now() / 1000 + TAKEN.size()
		);
		return row;
	}

	static Uri photo(long id) {
		return ContentUris.withAppendedId(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, id);
	}

	/** What nothing caught, which ends the application on a phone. */
	final List<Throwable> stopped = Collections.synchronizedList(new ArrayList<>());

	/** Waits for the search, which has its own thread. */
	void looked() throws Exception {
		java.lang.reflect.Field work = Captures.class.getDeclaredField("work");
		work.setAccessible(true);
		((java.util.concurrent.ExecutorService) work.get(f(k, "captures"))).submit(() -> {}).get();
		ShadowLooper.idleMainLooper();
		Assert.assertEquals("the search stopped the keyboard", "[]", stopped.toString());
	}

	/** The keyboard closes, which ends its message, and opens again. */
	void reopened() throws Exception {
		k.onFinishInputView(false);
		k.onStartInputView(k.i, false);
		looked();
	}

	void taken() throws Exception {
		k.getContentResolver().notifyChange(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, null);
		ShadowLooper.idleMainLooper();
		looked();
	}

	/** Only a screenshot is offered, once, and one that cannot be read never stops the keyboard. */
	@Test
	public void screenshots() throws Exception {
		start(1170);
		Thread.setDefaultUncaughtExceptionHandler((t, e) -> stopped.add(e));
		Photos photos = new Photos();
		ShadowContentResolver.registerProviderInternal("media", photos);
		ByteArrayOutputStream png = new ByteArrayOutputStream();
		Bitmap.createBitmap(600, 900, Bitmap.Config.ARGB_8888).compress(Bitmap.CompressFormat.PNG, 100, png);
		for (long id : new long[] { 1, 2, 3, 5 })
			Shadows.shadowOf(k.getContentResolver()).registerInputStreamSupplier(photo(id), () ->
				new ByteArrayInputStream(png.toByteArray())
			);
		Shadows.shadowOf(k.getContentResolver()).registerInputStreamSupplier(photo(4), () ->
			new InputStream() {
				public int read() throws IOException {
					throw new FileNotFoundException("still being written");
				}
			}
		);
		photos.all.add(new Object[] { 1L, "/sdcard/DCIM/Camera/moi.jpg", "image/jpeg" });
		k.onStartInputView(k.i, false);
		looked();
		Assert.assertEquals("without the permission", "", bar());
		Shadows.shadowOf(RuntimeEnvironment.getApplication()).grantPermissions(Captures.PERMISSION);
		k.onStartInputView(k.i, false);
		looked();
		Assert.assertEquals("a photo is no screenshot", "", bar());
		photos.all.add(0, new Object[] { 2L, "/sdcard/Pictures/Screenshots/a.jpg", "image/jpeg" });
		taken();
		Assert.assertTrue(bar(), bar().contains("Copier la capture"));
		v.tips.get(0).run();
		looked();
		Clips c = (Clips) f(k, "clips");
		Assert.assertTrue(c.all.get(0).picture, c.all.get(0).picture.endsWith(".jpg"));
		reopened();
		Assert.assertFalse("offered once", bar().contains("Copier la capture"));
		photos.all.add(0, new Object[] { 3L, "/sdcard/Pictures/Screenshots/b.webp", "image/webp" });
		reopened();
		Assert.assertTrue(bar(), bar().contains("Copier la capture"));
		// Deleted meanwhile.
		Shadows.shadowOf(k.getContentResolver()).registerInputStreamSupplier(photo(3), () ->
			new InputStream() {
				public int read() throws IOException {
					throw new FileNotFoundException("deleted");
				}
			}
		);
		v.tips.get(0).run();
		looked();
		Assert.assertTrue(bar(), bar().contains("Capture illisible"));
		photos.all.add(0, new Object[] { 4L, "/sdcard/Pictures/Screenshots/c.png", null });
		k.onStartInputView(k.i, false);
		taken();
		Assert.assertFalse(bar(), bar().contains("Copier la capture"));
		photos.closed = true;
		taken();
		photos.closed = false;
		photos.all.add(0, new Object[] { 5L, "/sdcard/screen_shot-5.png", "image/png" });
		reopened();
		Assert.assertTrue(bar(), bar().contains("Copier la capture"));
		k.onFinishInputView(true);
		photos.all.clear();
		k.onStartInputView(k.i, false);
		looked();
		Assert.assertFalse(bar(), bar().contains("Copier la capture"));
	}

	/** Every way a search or a copy can end, whatever the speed of the thread that does it. */
	@Test
	public void searches() throws Exception {
		start(1170);
		Thread.setDefaultUncaughtExceptionHandler((t, e) -> stopped.add(e));
		Photos photos = Robolectric.buildContentProvider(Photos.class).create("media").get();
		Shadows.shadowOf(RuntimeEnvironment.getApplication()).grantPermissions(Captures.PERMISSION);
		looked();
		Captures c = (Captures) f(k, "captures");
		java.lang.reflect.Method look = Captures.class.getDeclaredMethod("look");
		look.setAccessible(true);
		c.done();
		Assert.assertFalse("nothing was offered", Store.prefs(k).contains(Offered.UNTIL));

		java.lang.reflect.Field work = Captures.class.getDeclaredField("work");
		work.setAccessible(true);
		java.util.concurrent.CountDownLatch free = new java.util.concurrent.CountDownLatch(1);
		((java.util.concurrent.ExecutorService) work.get(c)).submit(() -> {
			free.await();
			return null;
		});
		int before = photos.asked;
		for (int i = 0; i < 3; i++) look.invoke(c);
		free.countDown();
		looked();
		Assert.assertEquals("one search for all that wait", before + 1, photos.asked);

		ByteArrayOutputStream png = new ByteArrayOutputStream();
		Bitmap.createBitmap(600, 900, Bitmap.Config.ARGB_8888).compress(Bitmap.CompressFormat.PNG, 100, png);
		ShadowContentResolver files = Shadows.shadowOf(k.getContentResolver());
		files.registerInputStreamSupplier(photo(7), () -> new ByteArrayInputStream(png.toByteArray()));
		photos.all.add(new Object[] { 7L, "/sdcard/DCIM/Captures/a.png", "image/png" });
		look.invoke(c);
		looked();
		Bitmap seen = c.picture;
		Assert.assertEquals(photo(7), c.uri);
		look.invoke(c);
		looked();
		Assert.assertSame("read once", seen, c.picture);
		photos.none = true;
		look.invoke(c);
		looked();
		Assert.assertNull("no answer", c.uri);
		photos.none = false;
		photos.all.add(0, new Object[] { 8L, "/sdcard/DCIM/Captures/b.png", "image/png" });
		look.invoke(c);
		looked();
		Assert.assertNull("no content", c.uri);
		photos.all.remove(0);

		Clips clips = (Clips) f(k, "clips");
		List<String> given = new ArrayList<>();
		Captures.Given then = new Captures.Given() {
			public void got(File f, String mime) {
				given.add(mime);
			}

			public void lost() {
				given.add("lost");
			}
		};
		look.invoke(c);
		looked();
		// It is no picture any more once the user asks for it: the application gets it, the history does not.
		files.registerInputStreamSupplier(photo(7), () -> new ByteArrayInputStream("text".getBytes()));
		c.take(clips, then);
		looked();
		Assert.assertEquals("[image/png]", given.toString());
		Assert.assertEquals(0, clips.all.size());
		files.registerInputStreamSupplier(photo(9), () -> new ByteArrayInputStream(png.toByteArray()));
		photos.all.add(0, new Object[] { 9L, "/sdcard/DCIM/Captures/c.png", "image/png" });
		Store.prefs(k).edit().putInt("clipDays", -1).commit();
		look.invoke(c);
		looked();
		c.take(clips, then);
		looked();
		Assert.assertEquals("[image/png, image/png]", given.toString());
		Assert.assertEquals("no history is kept", 0, clips.all.size());

		before = photos.asked;
		c.close();
		look.invoke(c);
		Assert.assertEquals("closed for good", before, photos.asked);
	}

	static String keys(String body) {
		StringBuilder b = new StringBuilder();
		for (int i = 0; i < 25; i++) b.append("<key code='")
			.append(i)
			.append("' output='")
			.append((char) ('a' + i))
			.append("'/>");
		return b + body;
	}

	/** Keys that borrow from another map, write through actions, wait, or say nothing. */
	@Test
	public void layoutsOfMac() throws Exception {
		String file =
			"<keyboard name='Mac'><layouts><layout first='0' last='17' modifiers='other' mapSet='none'/>" +
			"<layout first='0' last='18' modifiers='m' mapSet='small'/></layouts>" +
			"<modifierMap id='m' defaultIndex='0'><keyMapSelect mapIndex='0'><modifier keys=''/><modifier keys='command anyShift?'/></keyMapSelect>" +
			"<keyMapSelect mapIndex='1'><modifier keys='anyShift caps?'/></keyMapSelect>" +
			"<keyMapSelect mapIndex='2'><modifier keys='anyOption'/></keyMapSelect></modifierMap>" +
			"<keyMapSet id='base'><keyMap index='0'>" +
			keys(
				"<key code='32' action='u'/><key code='34' action='gone'/><key code='31' output=''/><key code='35' action='p'/>"
			) +
			"</keyMap><keyMap index='1'><key code='0' output='A'/></keyMap><keyMap index='2'><key code='0' action='dead'/></keyMap></keyMapSet>" +
			"<keyMapSet id='small'><keyMap index='0' baseMapSet='base' baseIndex='0'><key code='1' output='S!'/></keyMap>" +
			"<keyMap index='1' baseMapSet='base' baseIndex='1'><key code='1' output='Z'/></keyMap>" +
			"<keyMap index='2' baseMapSet='base' baseIndex='2'><key code='1' output='z'/></keyMap></keyMapSet>" +
			"<actions><action id='u'><when state='none' output='u'/><when state='trema' output='ü'/><when state='trema2' next='chain'/><when state='x'/></action>" +
			"<action id='p'><when output='p'/></action><action id='dead'><when state='none' next='trema'/></action><action id='empty'><when state='trema' output='x'/></action></actions>" +
			"<terminators><when state='trema' output='¨'/><when state='mute' output=''/><when state='lone' output='~'/></terminators></keyboard>";
		String first = file.replace("<layout first='0' last='17' modifiers='other' mapSet='none'/>", "");
		for (byte[] bytes : new byte[][] {
			first.getBytes("UTF-8"),
			("\ufeff" + first).getBytes("UTF-8"),
			("\ufeff" + first).getBytes("UTF-16LE"),
			("\ufeff" + first).getBytes("UTF-16BE"),
		}) {
			Layout l = Layout.parse("x", Keylayout.read(bytes).toString());
			Assert.assertEquals("a", l.at("KeyA", 0));
			Assert.assertEquals("A", l.at("KeyA", 1));
			Assert.assertEquals("\u0001trema", l.at("KeyA", 2));
			Assert.assertEquals("S!", l.at("KeyS", 0));
			Assert.assertEquals("u", l.at("KeyU", 0));
			Assert.assertEquals("p", l.at("KeyP", 0));
			Assert.assertNull(l.at("KeyI", 0));
			Assert.assertNull(l.at("KeyO", 0));
			Assert.assertEquals("ü", l.dead.get("trema").get("u"));
			Assert.assertEquals("¨", l.dead.get("trema").get(" "));
			Assert.assertEquals("\u0001chain", l.dead.get("trema2").get("u"));
			Assert.assertEquals("~", l.dead.get("lone").get(" "));
			Assert.assertFalse(l.dead.containsKey("mute") || l.dead.containsKey("x") || l.dead.containsKey("none"));
		}
		try {
			Keylayout.read(file.getBytes("UTF-8"));
			Assert.fail("its first layout has no keys");
		} catch (IOException e) {
			Assert.assertTrue(e.getMessage(), e.getMessage().contains("Touches"));
		}
		// Two maps that borrow from each other end.
		String loop = first.replace(
			"<keyMap index='1'><key code='0' output='A'/></keyMap>",
			"<keyMap index='1' baseMapSet='small' baseIndex='1'><key code='9' output='A'/></keyMap>"
		);
		Assert.assertEquals("A", Layout.parse("x", Keylayout.read(loop.getBytes("UTF-8")).toString()).at("KeyA", 1));
	}
}

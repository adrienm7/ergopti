package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Canvas;
import android.graphics.Matrix;
import android.graphics.Movie;
import android.graphics.Paint;
import android.graphics.SurfaceTexture;
import android.media.MediaPlayer;
import android.os.SystemClock;
import android.util.Log;
import android.view.Surface;
import android.view.TextureView;
import android.view.View;
import android.widget.FrameLayout;
import java.io.File;
import java.io.IOException;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/** The picture, GIF or video behind the keys. It only moves while the keyboard is on screen. */
final class Fond extends FrameLayout implements TextureView.SurfaceTextureListener {

	/** Android refuses to draw more than 100 MB at once, four bytes a pixel, and a tall picture hides how large it is. */
	private static final long PIXELS_MOST = 12000000;
	private Bitmap still;
	private Movie gif;
	private Bitmap frame;
	private MediaPlayer player;
	private TextureView video;
	private Surface surface;
	private String kind = "",
		stamp = "";
	private boolean live;
	/** Draws the pictures and reads how dark they are, which a key pressed meanwhile never waits for. */
	static final ExecutorService WORK = Executors.newSingleThreadExecutor();
	/** The last picture drawn, for the next keyboard that opens at the same size. */
	private static Drawn last;
	/** The keyboard over it, which learns what stands behind its keys. */
	private final KeyboardView over;
	/** The scene of the theme, or nothing. */
	private String scene = "";
	private String asked = "";
	/** The colors of the background as it is. */
	private int above, under;
	private final Paint p = new Paint(Paint.FILTER_BITMAP_FLAG);
	private final View veil;

	/** A scene at one size, with how dark and how bright it is behind each key. */
	private static final class Drawn {

		final String key;
		final Bitmap picture;
		final Behind behind;

		Drawn(String key, Bitmap picture, Behind behind) {
			this.key = key;
			this.picture = picture;
			this.behind = behind;
		}
	}

	Fond(Context c, KeyboardView over) {
		super(c);
		this.over = over;
		setWillNotDraw(false);
		veil = new View(c);
		addView(veil, new LayoutParams(-1, -1));
	}

	static File file(Context c) {
		return new File(c.getFilesDir(), "fond");
	}

	/** The background of the theme, plain or from one color to the other, then what the user put on it. */
	void refresh(Palette colors) {
		SharedPreferences s = Store.prefs(getContext());
		String k = s.getString("back", Shared.Defaults.BACK),
			t =
				k +
				s.getLong("backAt", 0) +
				(k.isEmpty() ? colors.scene : s.getInt("veil", Shared.Defaults.VEIL) + Wallpaper.laid(s));
		if (colors.top == colors.back) setBackgroundColor(colors.back);
		else if (colors.top != above || colors.back != under) setBackground(
			new android.graphics.drawable.GradientDrawable(
				android.graphics.drawable.GradientDrawable.Orientation.TOP_BOTTOM,
				new int[] { colors.top, colors.back }
			)
		);
		above = colors.top;
		under = colors.back;
		veil.setBackgroundColor(k.isEmpty() ? 0 : (int) (s.getInt("veil", Shared.Defaults.VEIL) * 2.55f) << 24);
		if (!t.equals(stamp)) {
			clear();
			stamp = t;
			kind = k;
			scene = k.isEmpty() ? colors.scene : "";
			open();
			read();
		}
		invalidate();
	}

	/** Lets go of the picture or the video; the next refresh() reads it again. */
	void release() {
		clear();
		stamp = "";
	}

	private void clear() {
		stopVideo();
		if (video != null) {
			removeView(video);
			video = null;
		}
		still = null;
		gif = null;
		frame = null;
		kind = "";
		scene = "";
		asked = "";
		over.behind(null);
	}

	private void open() {
		String f = file(getContext()).getPath();
		if (kind.equals("image")) {
			BitmapFactory.Options o = new BitmapFactory.Options();
			o.inJustDecodeBounds = true;
			BitmapFactory.decodeFile(f, o);
			int max = getResources().getDisplayMetrics().widthPixels,
				n = 1;
			while (o.outWidth / (n * 2) >= max || (long) (o.outWidth / n) * (o.outHeight / n) > PIXELS_MOST) n *= 2;
			o.inJustDecodeBounds = false;
			o.inSampleSize = n;
			still = BitmapFactory.decodeFile(f, o);
		} else if (kind.equals("gif")) {
			gif = Movie.decodeFile(f);
			if (gif == null || gif.width() == 0) {
				gif = null;
				still = BitmapFactory.decodeFile(f);
			} else frame = Bitmap.createBitmap(gif.width(), gif.height(), Bitmap.Config.ARGB_8888);
		} else if (kind.equals("video")) {
			video = new TextureView(getContext());
			video.setSurfaceTextureListener(this);
			addView(video, 0, new LayoutParams(-1, -1));
		}
	}

	/** Draws the scene at this size, or reads the photo, away from the keys. */
	private void read() {
		final int w = getWidth(),
			h = getHeight();
		final Bitmap photo = kind.equals("image") ? still : null;
		final boolean wall = kind.equals(Wallpaper.KIND);
		if (w * h == 0 || (scene.isEmpty() && photo == null && !wall)) return;
		final String key = stamp + " " + w + " " + h;
		asked = key;
		if (last != null && last.key.equals(key)) {
			show(last);
			return;
		}
		final String name = scene;
		final android.graphics.Point screen = Wallpaper.screen(getContext(), w, h);
		final int shade = ((android.graphics.drawable.ColorDrawable) veil.getBackground()).getColor();
		final android.os.Handler main = new android.os.Handler(android.os.Looper.getMainLooper());
		WORK.execute(
			new Runnable() {
				public void run() {
					final Drawn made;
					try {
						made = wall
							? wallpaper(key, shade, screen, w, h)
							: photo == null
								? scene(key, name, w, h)
								: photo(key, photo, shade, w, h);
					} catch (IOException e) {
						Log.e("Clavier", "the picture of the wallpaper", e);
						return;
					}
					main.post(
						new Runnable() {
							public void run() {
								if (key.equals(asked)) show(made);
							}
						}
					);
				}
			}
		);
	}

	private Drawn scene(String key, String name, int w, int h) {
		Bitmap b = Scene.drawn(Scene.read(getContext(), name), w, h);
		return new Drawn(key, b, Behind.of(b));
	}

	/** The part of the wallpaper behind the keys: read here, away from the keys, it makes the opening no longer. */
	private Drawn wallpaper(String key, int shade, android.graphics.Point screen, int w, int h) throws IOException {
		Bitmap b = Wallpaper.behind(getContext(), screen, w, h);
		return new Drawn(key, b, photo(key, b, shade, w, h).behind);
	}

	/** The photo as it is seen, cut to this size and darkened. */
	private static Drawn photo(String key, Bitmap photo, int shade, int w, int h) {
		Bitmap seen = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888);
		Canvas c = new Canvas(seen);
		c.drawBitmap(photo, covering(photo, w, h), new Paint(Paint.FILTER_BITMAP_FLAG));
		c.drawColor(shade);
		return new Drawn(key, null, Behind.of(seen));
	}

	private void show(Drawn made) {
		last = made;
		if (made.picture != null) still = made.picture;
		over.behind(made.behind);
		invalidate();
	}

	/** How a picture covers this size whole, its middle in the middle. */
	private static Matrix covering(Bitmap b, int w, int h) {
		float s = Math.max(w / (float) b.getWidth(), h / (float) b.getHeight());
		Matrix m = new Matrix();
		m.setScale(s, s);
		m.postTranslate((w - b.getWidth() * s) / 2, (h - b.getHeight() * s) / 2);
		return m;
	}

	void live(boolean on) {
		live = on;
		if (on) invalidate();
		if (player != null) try {
			if (on) player.start();
			else player.pause();
		} catch (IllegalStateException e) {
			Log.w("Clavier", "background video", e);
		}
	}

	@Override
	protected void onDraw(Canvas c) {
		super.onDraw(c);
		Bitmap b = still;
		if (gif != null) {
			int d = gif.duration();
			gif.setTime(d > 0 ? (int) (SystemClock.uptimeMillis() % d) : 0);
			frame.eraseColor(0);
			gif.draw(new Canvas(frame), 0, 0);
			b = frame;
			if (live) postInvalidateDelayed(50);
		}
		if (b == null) return;
		c.drawBitmap(b, covering(b, getWidth(), getHeight()), p);
	}

	private void stopVideo() {
		if (player != null) {
			player.release();
			player = null;
		}
		if (surface != null) {
			surface.release();
			surface = null;
		}
	}

	private void fit() {
		if (player == null || video == null || player.getVideoWidth() == 0 || getWidth() == 0) return;
		float w = getWidth(),
			h = getHeight(),
			s = Math.max(w / player.getVideoWidth(), h / player.getVideoHeight());
		Matrix m = new Matrix();
		m.setScale((player.getVideoWidth() * s) / w, (player.getVideoHeight() * s) / h, w / 2, h / 2);
		video.setTransform(m);
	}

	@Override
	protected void onSizeChanged(int w, int h, int ow, int oh) {
		super.onSizeChanged(w, h, ow, oh);
		fit();
		read();
	}

	@Override
	public void onSurfaceTextureAvailable(SurfaceTexture t, int w, int h) {
		stopVideo();
		surface = new Surface(t);
		player = new MediaPlayer();
		try {
			player.setDataSource(file(getContext()).getPath());
			player.setSurface(surface);
			player.setLooping(true);
			player.setVolume(0, 0);
			player.setOnPreparedListener(
				new MediaPlayer.OnPreparedListener() {
					public void onPrepared(MediaPlayer m) {
						fit();
						if (live) m.start();
					}
				}
			);
			player.prepareAsync();
		} catch (IOException e) {
			Log.w("Clavier", "background video", e);
			stopVideo();
		}
	}

	@Override
	public void onSurfaceTextureSizeChanged(SurfaceTexture t, int w, int h) {
		fit();
	}

	@Override
	public boolean onSurfaceTextureDestroyed(SurfaceTexture t) {
		stopVideo();
		return true;
	}

	@Override
	public void onSurfaceTextureUpdated(SurfaceTexture t) {}
}

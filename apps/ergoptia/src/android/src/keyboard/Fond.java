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
	/** The colors of the background as it is. */
	private int above, under;
	private final Paint p = new Paint(Paint.FILTER_BITMAP_FLAG);
	private final View veil;

	Fond(Context c) {
		super(c);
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
			t = k + s.getLong("backAt", 0);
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
			open();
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
		float s = Math.max(getWidth() / (float) b.getWidth(), getHeight() / (float) b.getHeight());
		Matrix m = new Matrix();
		m.setScale(s, s);
		m.postTranslate((getWidth() - b.getWidth() * s) / 2, (getHeight() - b.getHeight() * s) / 2);
		c.drawBitmap(b, m, p);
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

package keyboard;

import android.os.Handler;
import android.os.Looper;
import android.view.FrameMetrics;
import android.view.Window;

/** Counts the frames of the keyboard and those the screen waited for, while the detailed logs are on. */
final class Frames implements Window.OnFrameMetricsAvailableListener {

	private static final double SECOND_NS = 1e9;
	private boolean follows;
	/** How long the screen gives to one frame. */
	private long turn;

	/** The keys come on the screen. */
	void follows(Window w) {
		if (follows || Trace.now == null) return;
		follows = true;
		turn = (long) (SECOND_NS / w.getWindowManager().getDefaultDisplay().getRefreshRate());
		w.addOnFrameMetricsAvailableListener(this, new Handler(Looper.getMainLooper()));
	}

	/** The keys leave it. */
	void leaves(Window w) {
		if (follows) w.removeOnFrameMetricsAvailableListener(this);
		follows = false;
		if (Trace.now != null) Trace.now.hides();
	}

	@Override
	public void onFrameMetricsAvailable(Window w, FrameMetrics m, int lost) {
		// The first frame of a window is long by nature.
		if (Trace.now == null || m.getMetric(FrameMetrics.FIRST_DRAW_FRAME) != 0) return;
		long ns = m.getMetric(FrameMetrics.TOTAL_DURATION);
		Trace.now.frame(ns, ns > turn);
	}
}

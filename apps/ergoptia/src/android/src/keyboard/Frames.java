package keyboard;

import android.os.Handler;
import android.os.Looper;
import android.view.FrameMetrics;
import android.view.Window;

/** Counts the frames of the keyboard and those the screen waited for, while the detailed logs are on. */
final class Frames implements Window.OnFrameMetricsAvailableListener {

	private static final double SECOND_NS = 1e9;
	/** The logs that count them, while the keys are on the screen; null while they are off. */
	private Trace trace;
	/** How long the screen gives to one frame. */
	private long turn;

	/** The keys come on the screen. */
	void follows(Window w) {
		if (trace != null) return;
		trace = Trace.now;
		if (trace == null) return;
		turn = (long) (SECOND_NS / w.getWindowManager().getDefaultDisplay().getRefreshRate());
		w.addOnFrameMetricsAvailableListener(this, new Handler(Looper.getMainLooper()));
	}

	/** The keys leave it. */
	void leaves(Window w) {
		if (trace == null) return;
		w.removeOnFrameMetricsAvailableListener(this);
		trace.hides();
		trace = null;
	}

	@Override
	public void onFrameMetricsAvailable(Window w, FrameMetrics m, int lost) {
		// One drawn before the keys left may be told after; the first of a window is long by nature.
		if (trace == null || m.getMetric(FrameMetrics.FIRST_DRAW_FRAME) != 0) return;
		long ns = m.getMetric(FrameMetrics.TOTAL_DURATION);
		trace.frame(ns, ns > turn);
	}
}

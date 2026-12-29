package keyboard;

import android.os.Handler;
import android.os.Looper;
import java.util.List;

/** Runs a workflow of the user step by step. One runs at a time, and none goes on once the keyboard is hidden. */
final class WorkflowRun {

	private final Clavier k;
	private final Handler hand = new Handler(Looper.getMainLooper());
	private Runnable next;

	WorkflowRun(Clavier k) {
		this.k = k;
	}

	void start(String id) {
		stop();
		Workflows.Workflow w = Workflows.get(Store.prefs(k), id);
		if (w == null) k.said("Ce workflow n’existe plus");
		else go(w.steps, 0);
	}

	void stop() {
		if (next != null) hand.removeCallbacks(next);
		next = null;
	}

	private void go(final List<String> steps, int from) {
		next = null;
		for (int i = from; i < steps.size(); i++) {
			int wait = Workflows.wait(steps.get(i));
			if (wait < 0) {
				k.act(steps.get(i));
				continue;
			}
			final int then = i + 1;
			next = new Runnable() {
				public void run() {
					go(steps, then);
				}
			};
			hand.postDelayed(next, wait);
			return;
		}
	}
}

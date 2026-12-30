package keyboard;

import android.content.Context;
import android.graphics.Rect;
import android.media.AudioDeviceInfo;
import android.media.AudioManager;
import android.os.Bundle;
import android.view.View;
import android.view.accessibility.AccessibilityEvent;
import android.view.accessibility.AccessibilityManager;
import android.view.accessibility.AccessibilityNodeInfo;
import android.view.accessibility.AccessibilityNodeProvider;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.List;

/** Tells a screen reader about the keys, which are drawn and not views: each one is a button with its own name. */
final class Spoken extends AccessibilityNodeProvider {

	/** One thing to press on the keyboard. */
	static final class Part {

		final String name;
		final Rect place;
		/** What a press does, or null for what is only read. */
		final Runnable press;
		/** What a long press opens, or null; and what else this key gives, each with its name. */
		Runnable hold;
		final List<Part> more = new ArrayList<Part>(),
			/** What it does instead of writing, as erasing a word. */
			does = new ArrayList<Part>();

		Part(String name, Rect place, Runnable press) {
			this.name = name;
			this.place = place;
			this.press = press;
		}
	}

	interface Parts {
		List<Part> parts();
	}

	private static final int NOTHING = -1;
	private final View view;
	private final Parts source;
	private final android.content.SharedPreferences prefs;
	/** A finger that explores and stays this long on a key opens what a long press does: longer than a name takes. */
	static final int STAY_MS = 1200;
	/** The accents of a key as actions of its menu: Android keeps the smaller numbers, and Android 8 refuses them. */
	static final int MORE = 0x1000000;
	/** What a key does instead of writing: after every accent a key may have. */
	static final int DOES = MORE + 0x100;
	/** Between two keys, the nearest one is under the finger, as for any touch; in dp. */
	private static final int NEAR = 10;
	private int focus = NOTHING,
		under = NOTHING;

	Spoken(View view, Parts source) {
		this.view = view;
		this.source = source;
		prefs = Store.prefs(view.getContext());
	}

	@Override
	public AccessibilityNodeInfo createAccessibilityNodeInfo(int id) {
		List<Part> all = source.parts();
		if (id == HOST_VIEW_ID) {
			AccessibilityNodeInfo n = AccessibilityNodeInfo.obtain(view);
			view.onInitializeAccessibilityNodeInfo(n);
			for (int i : order(all)) n.addChild(view, i);
			return n;
		}
		if (id < 0 || id >= all.size()) return null;
		Part p = all.get(id);
		AccessibilityNodeInfo n = AccessibilityNodeInfo.obtain(view, id);
		int[] at = new int[2];
		view.getLocationOnScreen(at);
		Rect r = new Rect(p.place);
		n.setBoundsInParent(r);
		r.offset(at[0], at[1]);
		n.setBoundsInScreen(r);
		n.setPackageName(view.getContext().getPackageName());
		n.setClassName(p.press == null ? "android.widget.TextView" : "android.widget.Button");
		n.setContentDescription(p.name);
		n.setParent(view);
		n.setEnabled(true);
		n.setClickable(p.press != null);
		n.setVisibleToUser(true);
		n.setAccessibilityFocused(id == focus);
		if (p.press != null) n.addAction(AccessibilityNodeInfo.AccessibilityAction.ACTION_CLICK);
		if (p.hold != null) {
			n.setLongClickable(true);
			n.addAction(
				new AccessibilityNodeInfo.AccessibilityAction(AccessibilityNodeInfo.ACTION_LONG_CLICK, "choisir un autre signe")
			);
		}
		for (int i = 0; i < p.more.size(); i++) n.addAction(
			new AccessibilityNodeInfo.AccessibilityAction(MORE + i, p.more.get(i).name)
		);
		for (int i = 0; i < p.does.size(); i++) n.addAction(
			new AccessibilityNodeInfo.AccessibilityAction(DOES + i, p.does.get(i).name)
		);
		n.addAction(
			id == focus
				? AccessibilityNodeInfo.AccessibilityAction.ACTION_CLEAR_ACCESSIBILITY_FOCUS
				: AccessibilityNodeInfo.AccessibilityAction.ACTION_ACCESSIBILITY_FOCUS
		);
		return n;
	}

	/** The numbers of the parts as they are read: row after row, each from the left. */
	private static List<Integer> order(final List<Part> all) {
		List<Integer> l = new ArrayList<Integer>();
		for (int i = 0; i < all.size(); i++) l.add(i);
		Collections.sort(
			l,
			new Comparator<Integer>() {
				public int compare(Integer a, Integer b) {
					return all.get(a).place.top - all.get(b).place.top;
				}
			}
		);
		Comparator<Integer> left = new Comparator<Integer>() {
			public int compare(Integer a, Integer b) {
				return all.get(a).place.left - all.get(b).place.left;
			}
		};
		// Keys whose middle is beside the first of a row belong to it, though their columns are shifted.
		for (int from = 0, to; from < l.size(); from = to) {
			int end = all.get(l.get(from)).place.bottom;
			for (to = from + 1; to < l.size() && all.get(l.get(to)).place.centerY() < end; ) to++;
			Collections.sort(l.subList(from, to), left);
		}
		return l;
	}

	@Override
	public boolean performAction(int id, int action, Bundle b) {
		List<Part> all = source.parts();
		if (id < 0 || id >= all.size()) return view.performAccessibilityAction(action, b);
		if (action == AccessibilityNodeInfo.ACTION_CLICK) {
			if (all.get(id).press == null) return false;
			all.get(id).press.run();
			send(id, AccessibilityEvent.TYPE_VIEW_CLICKED);
			return true;
		}
		Part p = all.get(id);
		if (action == AccessibilityNodeInfo.ACTION_LONG_CLICK && p.hold != null) {
			p.hold.run();
			return true;
		}
		if (action >= MORE) {
			List<Part> l = action < DOES ? p.more : p.does;
			int i = action - (action < DOES ? MORE : DOES);
			if (i >= l.size()) return false;
			l.get(i).press.run();
			return true;
		}
		if (action == AccessibilityNodeInfo.ACTION_ACCESSIBILITY_FOCUS && focus != id) {
			focus = id;
			send(id, AccessibilityEvent.TYPE_VIEW_ACCESSIBILITY_FOCUSED);
			return true;
		}
		if (action == AccessibilityNodeInfo.ACTION_CLEAR_ACCESSIBILITY_FOCUS && focus == id) {
			focus = NOTHING;
			send(id, AccessibilityEvent.TYPE_VIEW_ACCESSIBILITY_FOCUS_CLEARED);
			return true;
		}
		return false;
	}

	/** The finger explores: each key is announced, and lifting the finger presses the last one. */
	void hover(int x, int y, boolean end) {
		List<Part> all = source.parts();
		int now = at(all, x, y);
		if (end) {
			view.removeCallbacks(stays);
			under = NOTHING;
			boolean lifts = prefs.getBoolean(LIFT, Shared.Defaults.SPOKEN_LIFT);
			if (now != NOTHING && lifts) all.get(now).press.run();
			return;
		}
		if (now == under) return;
		view.removeCallbacks(stays);
		if (now != NOTHING && all.get(now).hold != null) view.postDelayed(stays, STAY_MS);
		if (under != NOTHING) send(under, AccessibilityEvent.TYPE_VIEW_HOVER_EXIT);
		under = now;
		if (now != NOTHING) send(now, AccessibilityEvent.TYPE_VIEW_HOVER_ENTER);
	}

	/** Whether a finger that explores writes when it lifts, rather than after two taps. */
	static final String LIFT = "spokenLift",
		/** Whether Shift, the page and the layout are told when they change; and passwords without headphones. */
		STATE = "spokenState",
		SECRET = "spokenSecret";

	private final Runnable stays = new Runnable() {
		@Override
		public void run() {
			List<Part> all = source.parts();
			if (under == NOTHING || under >= all.size() || all.get(under).hold == null) return;
			Runnable hold = all.get(under).hold;
			// The parts are others from now on.
			under = NOTHING;
			hold.run();
		}
	};

	/** The part there, or the nearest one when the finger is in a gap; none beyond the edges of the keyboard. */
	private int at(List<Part> all, int x, int y) {
		int best = NOTHING;
		float near = NEAR * view.getResources().getDisplayMetrics().density,
			least = near * near;
		if (x < 0 || y < 0 || x >= view.getWidth() || y >= view.getHeight()) return NOTHING;
		// The last one: the sides of a big key lie over it.
		for (int i = all.size() - 1; i >= 0; i--) {
			if (all.get(i).place.contains(x, y)) return i;
			float d = Aims.away(new android.graphics.RectF(all.get(i).place), x, y);
			if (d < least) {
				least = d;
				best = i;
			}
		}
		return best;
	}

	private AccessibilityManager reader() {
		return (AccessibilityManager) view.getContext().getSystemService(Context.ACCESSIBILITY_SERVICE);
	}

	/** What the keyboard is, part by part: Shift, the page, the layout. */
	private String[] state;

	/** Tells what changed since the last time; at first, all there is to know. */
	void state(String... now) {
		if (!prefs.getBoolean(STATE, Shared.Defaults.SPOKEN_STATE)) {
			state = null;
			return;
		}
		StringBuilder b = new StringBuilder();
		for (int i = 0; i < now.length; i++) if (!now[i].isEmpty() && (state == null || !now[i].equals(state[i]))) b.append(
			b.length() == 0 ? "" : ", "
		).append(now[i]);
		state = now;
		if (b.length() > 0) view.announceForAccessibility(b);
	}

	/** Whether only the user hears what is said: with headphones, or hearing aids. */
	static boolean alone(Context c) {
		if (Store.prefs(c).getBoolean(SECRET, Shared.Defaults.SPOKEN_SECRET)) return true;
		AudioManager m = (AudioManager) c.getSystemService(Context.AUDIO_SERVICE);
		for (AudioDeviceInfo d : m.getDevices(AudioManager.GET_DEVICES_OUTPUTS))
			switch (d.getType()) {
				case AudioDeviceInfo.TYPE_WIRED_HEADPHONES:
				case AudioDeviceInfo.TYPE_WIRED_HEADSET:
				case AudioDeviceInfo.TYPE_USB_HEADSET:
				case AudioDeviceInfo.TYPE_HEARING_AID:
				case AudioDeviceInfo.TYPE_BLE_HEADSET:
					return true;
				default:
					break;
			}
		return false;
	}

	/** What was last there for a screen reader, or null when none listens. */
	private String said;

	/** Tells a screen reader that the keys or the suggestions are others: it keeps what it read until then. Says whether one listens. */
	boolean told() {
		boolean listens = reader().isEnabled();
		if (!listens) state = null;
		if (!listens || view.getParent() == null) {
			said = null;
			return listens;
		}
		StringBuilder b = new StringBuilder();
		for (Part p : source.parts()) b.append(p.name).append('\n').append(p.place.flattenToString()).append('\n');
		String now = b.toString();
		if (now.equals(said)) return true;
		said = now;
		AccessibilityEvent e = AccessibilityEvent.obtain(AccessibilityEvent.TYPE_WINDOW_CONTENT_CHANGED);
		e.setPackageName(view.getContext().getPackageName());
		e.setContentChangeTypes(AccessibilityEvent.CONTENT_CHANGE_TYPE_SUBTREE);
		e.setSource(view);
		view.getParent().requestSendAccessibilityEvent(view, e);
		return true;
	}

	private void send(int id, int type) {
		List<Part> all = source.parts();
		if (view.getParent() == null || id >= all.size()) return;
		AccessibilityEvent e = AccessibilityEvent.obtain(type);
		e.setPackageName(view.getContext().getPackageName());
		e.setClassName("android.widget.Button");
		e.setContentDescription(all.get(id).name);
		e.setSource(view, id);
		view.getParent().requestSendAccessibilityEvent(view, e);
	}
}

package keyboard;

import android.graphics.Rect;
import android.os.Bundle;
import android.view.View;
import android.view.accessibility.AccessibilityEvent;
import android.view.accessibility.AccessibilityNodeInfo;
import android.view.accessibility.AccessibilityNodeProvider;
import java.util.List;

/** Tells a screen reader about the keys, which are drawn and not views: each one is a button with its own name. */
final class Spoken extends AccessibilityNodeProvider {

	/** One thing to press on the keyboard. */
	static final class Part {

		final String name;
		final Rect place;
		final Runnable press;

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
	private int focus = NOTHING,
		under = NOTHING;

	Spoken(View view, Parts source) {
		this.view = view;
		this.source = source;
	}

	@Override
	public AccessibilityNodeInfo createAccessibilityNodeInfo(int id) {
		List<Part> all = source.parts();
		if (id == HOST_VIEW_ID) {
			AccessibilityNodeInfo n = AccessibilityNodeInfo.obtain(view);
			view.onInitializeAccessibilityNodeInfo(n);
			for (int i = 0; i < all.size(); i++) n.addChild(view, i);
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
		n.setClassName("android.widget.Button");
		n.setContentDescription(p.name);
		n.setParent(view);
		n.setEnabled(true);
		n.setClickable(true);
		n.setVisibleToUser(true);
		n.setAccessibilityFocused(id == focus);
		n.addAction(AccessibilityNodeInfo.AccessibilityAction.ACTION_CLICK);
		n.addAction(
			id == focus
				? AccessibilityNodeInfo.AccessibilityAction.ACTION_CLEAR_ACCESSIBILITY_FOCUS
				: AccessibilityNodeInfo.AccessibilityAction.ACTION_ACCESSIBILITY_FOCUS
		);
		return n;
	}

	@Override
	public boolean performAction(int id, int action, Bundle b) {
		List<Part> all = source.parts();
		if (id < 0 || id >= all.size()) return view.performAccessibilityAction(action, b);
		if (action == AccessibilityNodeInfo.ACTION_CLICK) {
			all.get(id).press.run();
			send(id, AccessibilityEvent.TYPE_VIEW_CLICKED);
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
		int now = NOTHING;
		for (int i = 0; i < all.size(); i++) if (all.get(i).place.contains(x, y)) now = i;
		if (end) {
			under = NOTHING;
			if (now != NOTHING) all.get(now).press.run();
			return;
		}
		if (now == under) return;
		if (under != NOTHING) send(under, AccessibilityEvent.TYPE_VIEW_HOVER_EXIT);
		under = now;
		if (now != NOTHING) send(now, AccessibilityEvent.TYPE_VIEW_HOVER_ENTER);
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

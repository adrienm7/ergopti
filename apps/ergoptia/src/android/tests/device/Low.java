package probe;

/** The same, which never takes the whole screen of a phone on its side: Android then shows the page beside it. */
public final class Low extends Plain {

	@Override
	public boolean onEvaluateFullscreenMode() {
		return false;
	}
}

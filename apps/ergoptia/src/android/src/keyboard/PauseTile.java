package keyboard;

/** While it is on, the keyboard counts and learns nothing of what is typed; everything it knows stays in use. */
public class PauseTile extends OnTile {

	static final String ON = "paused";

	@Override
	boolean on() {
		return Store.prefs(this).getBoolean(ON, Shared.Defaults.PAUSED);
	}

	@Override
	public void onClick() {
		Store.prefs(this).edit().putBoolean(ON, !on()).apply();
		draw();
	}
}

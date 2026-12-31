package keyboard;

import android.service.quicksettings.Tile;
import android.service.quicksettings.TileService;

/** A tile of the quick settings of Android that says whether something is on. */
abstract class OnTile extends TileService {

	abstract boolean on();

	@Override
	public void onStartListening() {
		draw();
	}

	void draw() {
		Tile t = getQsTile();
		// Android takes it away when the user removes the tile meanwhile.
		if (t == null) return;
		t.setState(on() ? Tile.STATE_ACTIVE : Tile.STATE_INACTIVE);
		t.updateTile();
	}
}

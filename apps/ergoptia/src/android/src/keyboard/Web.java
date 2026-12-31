package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.net.URLEncoder;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * The only code of the application that goes on the Internet: the search of GIFs and memes. It is off until the user turns
 * it on, and then speaks only when the page of GIFs is open, to the sources the user chose. A search sends the words
 * searched, the user's own key of the site and the language of the phone, with its country for Klipy. Imgflip gets none
 * of them: its hundred memes are searched here.
 */
final class Web {

	static final String ON = "gifs",
		KEY = "gifKey_",
		SAFE = "gifSafe",
		SOURCE = "gifSource";
	private static final int TIMEOUT_MS = 8000,
		JSON_MOST = 2 << 20,
		PICTURE_MOST = 12 << 20,
		COUNT = 30,
		/** The width of a preview, in pixels: the nearest one is shown. */
		PREVIEW = 220,
		FULL = 480;

	/** A place to search. Those with a key ask for it on their own site; it is free for one person. */
	enum Source {
		KLIPY_GIF("Klipy", "GIF", "klipy", "https://partner.klipy.com", "Powered by KLIPY", "https://klipy.com"),
		KLIPY_MEME("Klipy", "Mèmes", "klipy", "https://partner.klipy.com", "Powered by KLIPY", "https://klipy.com"),
		GIPHY("GIPHY", "GIF", "giphy", "https://developers.giphy.com/dashboard", "Powered By GIPHY", "https://giphy.com"),
		IMGFLIP("Imgflip", "Mèmes célèbres", null, null, "imgflip.com", "https://imgflip.com"),
		/** The user's own pictures: nothing of this one goes on the Internet (Memes). */
		MINE("Mes images", "", null, null, "", null);

		/** The credit is in the words each site asks for, and opens its page. */
		final String name, kind, key, site, credit, home;

		Source(String name, String kind, String key, String site, String credit, String home) {
			this.name = name;
			this.kind = kind;
			this.key = key;
			this.site = site;
			this.credit = credit;
			this.home = home;
		}

		/** Whether it can be asked: it needs no key, or the user gave it. */
		boolean ready(SharedPreferences p) {
			return key == null || !p.getString(KEY + key, "").isEmpty();
		}
	}

	static final class Item {

		final String title, preview, full;

		Item(String title, String preview, String full) {
			this.title = title;
			this.preview = preview;
			this.full = full;
		}
	}

	/** Reads an address; a test gives its own. */
	interface Net {
		byte[] read(String address, int most) throws IOException;

		/** The same, telling how much came. */
		default byte[] read(String address, int most, Progress told) throws IOException {
			return read(address, most);
		}

		/** The same, written as it comes. */
		default void save(String address, int most, OutputStream to, Progress told) throws IOException {
			to.write(read(address, most, told));
		}
	}

	/** Told on the thread that reads. */
	interface Progress {
		/** @param bytes How many came until now. */
		void read(int bytes);
	}

	static Net net = new Net() {
		public byte[] read(String address, int most) throws IOException {
			return read(address, most, null);
		}

		public byte[] read(String address, int most, Progress told) throws IOException {
			ByteArrayOutputStream out = new ByteArrayOutputStream();
			save(address, most, out, told);
			return out.toByteArray();
		}

		public void save(String address, int most, OutputStream to, Progress told) throws IOException {
			URL u = new URL(address);
			if (!u.getProtocol().equals("https")) throw new IOException("not https");
			HttpURLConnection c = (HttpURLConnection) u.openConnection();
			try {
				c.setConnectTimeout(TIMEOUT_MS);
				c.setReadTimeout(TIMEOUT_MS);
				c.setRequestProperty("User-Agent", "keyboard");
				int code = c.getResponseCode();
				if (code != 200) throw new Refused(code);
				InputStream in = c.getInputStream();
				byte[] b = new byte[16384];
				int n,
					all = 0;
				while ((n = in.read(b)) > 0) {
					all += n;
					if (all > most) throw new IOException("too large");
					to.write(b, 0, n);
					if (told != null) told.read(all);
				}
			} finally {
				c.disconnect();
			}
		}
	};

	/** The answer of a site that does not want to answer: a wrong key, or too many searches. */
	static final class Refused extends IOException {

		final int code;

		Refused(int code) {
			super("HTTP " + code);
			this.code = code;
		}
	}

	private Web() {}

	static boolean on(SharedPreferences p) {
		return p.getBoolean(ON, Shared.Defaults.GIFS);
	}

	/** Whether the page of pictures has something to show: a site, or a picture of the user's own. */
	static boolean shown(SharedPreferences p) {
		return on(p) || Memes.any(p);
	}

	/** The sources that can be asked. */
	static List<Source> sources(SharedPreferences p) {
		List<Source> r = new ArrayList<Source>();
		if (Memes.any(p)) r.add(Source.MINE);
		if (on(p)) for (Source s : Source.values())
			if (s != Source.MINE && s.ready(p) && p.getBoolean("gif_" + s.name(), true)) r.add(s);
		return r;
	}

	/** The address of a search, or of what is liked now when nothing is asked. */
	static String address(Source s, SharedPreferences p, String asked) throws IOException {
		String q = URLEncoder.encode(asked, "UTF-8"),
			key = s.key == null ? "" : URLEncoder.encode(p.getString(KEY + s.key, ""), "UTF-8");
		boolean safe = p.getBoolean(SAFE, Shared.Defaults.GIF_SAFE);
		Locale l = Locale.getDefault();
		if (s == Source.IMGFLIP) return "https://api.imgflip.com/get_memes?type=image,gif";
		if (s == Source.GIPHY) return (
			"https://api.giphy.com/v1/gifs/" +
			(asked.isEmpty() ? "trending?" : "search?q=" + q + "&lang=" + l.getLanguage() + "&") +
			"api_key=" +
			key +
			"&limit=" +
			COUNT +
			"&rating=" +
			(safe ? "g" : "pg-13")
		);
		return (
			"https://api.klipy.com/api/v1/" +
			key +
			(s == Source.KLIPY_GIF ? "/gifs/" : "/memes/") +
			(asked.isEmpty() ? "trending?" : "search?q=" + q + "&") +
			"per_page=" +
			COUNT +
			(l.getCountry().isEmpty() ? "" : "&locale=" + l.getLanguage() + "_" + l.getCountry()) +
			"&content_filter=" +
			(safe ? "high" : "low")
		);
	}

	/** What a source answers to these words. Never called on the main thread. */
	static List<Item> search(Source s, SharedPreferences p, String asked) throws IOException {
		List<Item> all = parse(new String(net.read(address(s, p, asked), JSON_MOST), "UTF-8"));
		if (s != Source.IMGFLIP || asked.isEmpty()) return all;
		// Its search is not free: the names of its hundred memes are searched here.
		List<Item> r = new ArrayList<Item>();
		String[] words = Words.fold(asked).trim().split("\\s+");
		for (Item i : all) {
			boolean has = true;
			for (String w : words) has &= Words.fold(i.title).contains(w);
			if (has) r.add(i);
		}
		return r;
	}

	/** The pictures of an answer. Each site has its own form; all give a list of objects that hold addresses with a width. */
	static List<Item> parse(String json) throws IOException {
		try {
			Object data = Store.json(json).get("data");
			while (data instanceof JSONObject) {
				JSONObject o = (JSONObject) data;
				data = o.has("data") ? o.get("data") : o.get("memes");
			}
			JSONArray list = (JSONArray) data;
			List<Item> r = new ArrayList<Item>();
			for (int i = 0; i < list.length(); i++) {
				JSONObject o = list.getJSONObject(i);
				List<Object[]> found = new ArrayList<Object[]>();
				pictures(o, found);
				String small = nearest(found, PREVIEW),
					full = nearest(found, FULL);
				if (small != null) r.add(new Item(o.optString("title", o.optString("name", "")), small, full));
			}
			return r;
		} catch (JSONException e) {
			throw new IOException(e);
		} catch (ClassCastException e) {
			throw new IOException(e);
		}
	}

	private static void pictures(JSONObject o, List<Object[]> to) throws JSONException {
		String u = o.optString("url", "");
		String path = u.replaceAll("[?#].*", "").toLowerCase(Locale.ROOT);
		if (u.startsWith("https://") && path.matches(".*\\.(gif|webp|png|jpe?g)")) to.add(new Object[] {
			u,
			o.optInt("width", FULL),
			path.endsWith(".gif"),
		});
		java.util.Iterator<String> keys = o.keys();
		while (keys.hasNext()) {
			Object v = o.get(keys.next());
			if (v instanceof JSONObject) pictures((JSONObject) v, to);
		}
	}

	/** The picture whose width is nearest; a GIF before another form, as every application takes one. */
	private static String nearest(List<Object[]> all, int width) {
		String best = null;
		int least = Integer.MAX_VALUE;
		boolean moves = false;
		for (Object[] f : all) moves |= (Boolean) f[2];
		for (Object[] f : all) {
			int away = Math.abs((Integer) f[1] - width);
			if ((Boolean) f[2] != moves || away >= least) continue;
			least = away;
			best = (String) f[0];
		}
		return best;
	}

	static String mime(byte[] b) {
		if (b.length > 12 && b[0] == 'G' && b[1] == 'I') return "image/gif";
		if (b.length > 12 && b[8] == 'W' && b[9] == 'E' && b[10] == 'B') return "image/webp";
		if (b.length > 12 && (b[0] & 255) == 0x89 && b[1] == 'P') return "image/png";
		return "image/jpeg";
	}

	/** Where the versions up to 0.32 kept the pictures; the sites allow no copy to be kept. */
	private static File folder(Context c) {
		return new File(c.getCacheDir(), "web");
	}

	/** The bytes of a picture. Never called on the main thread. */
	static byte[] picture(String address) throws IOException {
		return net.read(address, PICTURE_MOST);
	}

	/** The picture as a file that an application may read (Partage). */
	static File ready(Context c, byte[] b) throws IOException {
		File f = Partage.fresh(c, mime(b).substring("image/".length()));
		write(f, b);
		return f;
	}

	private static void write(File f, byte[] b) throws IOException {
		FileOutputStream out = new FileOutputStream(f);
		try {
			out.write(b);
		} finally {
			out.close();
		}
	}

	/** Removes the pictures an older version kept. */
	static void clear(Context c) {
		File[] l = folder(c).listFiles();
		if (l == null) return;
		for (File f : l) if (!f.delete()) android.util.Log.w("Clavier", "old picture not deleted");
		if (!folder(c).delete()) android.util.Log.w("Clavier", "old folder not deleted");
	}

	/** The words to search for a text: those that end it, four at most, without crossing a stop. */
	static String asked(String before) {
		String[] parts = before.trim().split("[.!?…,;:\\n]", -1);
		String[] w = parts[parts.length - 1].trim().split("\\s+");
		StringBuilder b = new StringBuilder();
		for (int i = Math.max(0, w.length - 4); i < w.length; i++) b.append(b.length() == 0 ? "" : " ").append(w[i]);
		return b.toString();
	}
}

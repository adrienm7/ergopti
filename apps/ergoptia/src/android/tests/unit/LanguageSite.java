package keyboard;

import java.io.*;
import java.nio.file.*;
import java.security.*;
import java.security.spec.*;
import java.util.*;
import java.util.concurrent.CountDownLatch;
import java.util.zip.GZIPOutputStream;
import org.json.*;

/**
 * The site that publishes the files of the languages, as this build made them: carried-files.cjs signs them with a key
 * thrown away with the build, whose private half signs here what a test publishes next.
 */
final class LanguageSite implements Web.Net {

	private static final Path MADE = Paths.get(System.getProperty("ergopti.words"));
	private static final String CATALOG = Shared.LanguageFiles.CATALOG_FILE;

	/** What was asked, by the end of its address. */
	final List<String> asked = Collections.synchronizedList(new ArrayList<String>());
	final Map<String, byte[]> files = new HashMap<String, byte[]>();
	private JSONObject catalog;
	byte[] signed;
	/** What the signature begins with: another application than this one has its own. */
	String header = Shared.LanguageFiles.CATALOG_RECORD_HEADER;
	/** What the site does instead of answering, for every address or for those that hold this text. */
	IOException refusal;
	String refused = "";
	/** Holds back the files, not the catalog, until it is let go. */
	CountDownLatch go = new CountDownLatch(0);
	/** Let go once half of a file came. */
	CountDownLatch half = new CountDownLatch(1);

	LanguageSite() {
		try {
			for (File f : MADE.toFile().listFiles()) files.put(f.getName(), Files.readAllBytes(f.toPath()));
			signed = files.get(CATALOG);
			String text = new String(signed, "UTF-8");
			catalog = new JSONObject(text.substring(text.indexOf('\n') + 1));
		} catch (IOException | JSONException e) {
			throw new IllegalStateException("files of this build", e);
		}
	}

	/** Its signed list. */
	static File list() {
		return MADE.resolve(CATALOG).toFile();
	}

	/** The file this build made for a need. */
	static File made(String kind, String language) {
		for (File f : MADE.toFile().listFiles()) if (f.getName().startsWith(kind + "." + language + ".")) return f;
		throw new IllegalStateException("no " + kind + " for " + language);
	}

	private JSONObject entry(String kind, String language) throws JSONException {
		JSONArray all = catalog.getJSONArray("files");
		for (int i = 0; i < all.length(); i++) {
			JSONObject e = all.getJSONObject(i);
			if (e.getString("kind").equals(kind) && e.getString("language").equals(language)) return e;
		}
		throw new JSONException("no " + kind + " for " + language);
	}

	String name(String kind, String language) throws JSONException {
		return entry(kind, language).getString("file");
	}

	int bytes(String kind, String language) throws JSONException {
		return entry(kind, language).getInt("bytes");
	}

	/** Publishes other words, or other names: the next catalog lists them, of the day given. */
	String publish(String kind, String language, String day, byte[] packed) throws Exception {
		String digest = FileCatalog.digest(packed),
			name = kind + "." + language + ".1." + digest.substring(0, 16) + ".gz";
		int next = catalog.getInt("sequence") + 1;
		entry(kind, language)
			.put("file", name)
			.put("sha256", digest)
			.put("bytes", packed.length)
			.put("date", day)
			.put("release", Shared.LanguageFiles.RELEASE + next);
		files.put(name, packed);
		number(next);
		return name;
	}

	void number(int sequence) throws Exception {
		catalog.put("sequence", sequence);
		sign();
	}

	/** Changes one thing of the catalog and signs it. */
	void say(String name, Object value) throws Exception {
		catalog.put(name, value);
		sign();
	}

	private void sign() throws Exception {
		byte[] text = catalog.toString().getBytes("UTF-8");
		String record = header + "\n" + CATALOG + "\n" + text.length + "\n" + FileCatalog.digest(text) + "\n";
		String pem = new String(Files.readAllBytes(MADE.resolveSibling("trial-key.pem")), "UTF-8");
		byte[] key = Base64.getMimeDecoder().decode(pem.replaceAll("-----[A-Z ]+-----", ""));
		Signature s = Signature.getInstance("SHA256withECDSA");
		s.initSign(KeyFactory.getInstance("EC").generatePrivate(new PKCS8EncodedKeySpec(key)));
		s.update(record.getBytes("UTF-8"));
		byte[] der = s.sign(),
			raw = new byte[64];
		// Two numbers, each with its length: the last 32 bytes of each count.
		for (int at = 4, i = 0; i < 2; i++) {
			int length = der[at - 1];
			for (int b = 0; b < Math.min(length, 32); b++) raw[32 * i + 31 - b] = der[at + length - 1 - b];
			at += length + 2;
		}
		ByteArrayOutputStream all = new ByteArrayOutputStream();
		all.write((Base64.getEncoder().encodeToString(raw) + "\n").getBytes("UTF-8"));
		all.write(text);
		signed = all.toByteArray();
	}

	static byte[] packed(byte[]... parts) throws IOException {
		ByteArrayOutputStream out = new ByteArrayOutputStream();
		OutputStream zip = new GZIPOutputStream(out);
		for (byte[] part : parts) zip.write(part);
		zip.close();
		return out.toByteArray();
	}

	/** Parts as a language file holds them. */
	static byte[] file(byte[]... parts) throws IOException {
		StringBuilder line = new StringBuilder();
		for (byte[] part : parts) line.append(line.length() == 0 ? "" : " ").append(part.length);
		byte[][] all = new byte[parts.length + 1][];
		all[0] = (line + "\n").getBytes("UTF-8");
		System.arraycopy(parts, 0, all, 1, parts.length);
		return packed(all);
	}

	@Override
	public byte[] read(String address, int most) throws IOException {
		return read(address, most, null);
	}

	@Override
	public byte[] read(String address, int most, Web.Progress told) throws IOException {
		String name = address.substring(address.lastIndexOf('/') + 1);
		asked.add(name);
		if (address.equals(Shared.LanguageFiles.ADDRESS)) {
			if (refusal != null && name.contains(refused)) throw refusal;
			return signed;
		}
		byte[] all = files.get(name);
		if (all == null) throw new Web.Refused(404);
		if (told != null) told.read((all.length + 1) / 2);
		half.countDown();
		try {
			go.await();
		} catch (InterruptedException e) {
			throw new IOException(e);
		}
		if (refusal != null && name.contains(refused)) throw refusal;
		if (told != null) told.read(all.length);
		return all;
	}

	/** How many times a name that holds this was asked. */
	int times(String part) {
		int n = 0;
		synchronized (asked) {
			for (String a : asked) if (a.contains(part)) n++;
		}
		return n;
	}
}

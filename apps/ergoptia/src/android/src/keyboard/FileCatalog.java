package keyboard;

import java.io.UnsupportedEncodingException;
import java.math.BigInteger;
import java.security.GeneralSecurityException;
import java.security.KeyFactory;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.security.Signature;
import java.security.SignatureException;
import java.security.spec.X509EncodedKeySpec;
import java.util.ArrayList;
import java.util.Base64;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * The signed list of the files of the languages, which live apart from the app: what they are, where they lie, and their
 * digests. language-file-catalog.cjs is its reference, and FileCatalogTest replays the cases of both keyboards. The
 * signature is checked before the rest is read, and what this version does not know is stepped over.
 */
final class FileCatalog {

	/** The language of a file that serves them all. */
	static final String ALL = "all";
	/** What a catalog is worth. Only the last one changes anything. */
	static final String OVERSIZED = "oversized",
		UNSIGNED = "unsigned",
		MALFORMED = "malformed",
		UNKNOWN_FORMAT = "unknown_format",
		OLDER = "older",
		SAME = "same",
		NEWER = "newer";
	/** Enough of a digest to tell two contents apart in the name of a file. */
	private static final int NAMED = 16;
	private static final String[] KINDS = Shared.LanguageFiles.KINDS_ID;
	private static final Pattern NAME = Pattern.compile(
			"([a-z-]+)\\.([a-z0-9-]+)\\.([1-9]\\d{0,5})\\.([0-9a-f]{16})\\.gz"
		),
		LANGUAGE = Pattern.compile("[a-z]{2,3}(-[a-z0-9]{2,8})*"),
		DIGEST = Pattern.compile("[0-9a-f]{64}"),
		MOMENT = Pattern.compile("20\\d\\d-[01]\\d-[0-3]\\dT[0-2]\\d:[0-5]\\d:[0-5]\\dZ"),
		DAY = Pattern.compile("20\\d\\d-[01]\\d-[0-3]\\d"),
		NUMBER = Pattern.compile("[1-9]\\d{0,9}");

	/** What a file is for: « words.fr », « layouts.all ». */
	static class Named {

		final String kind, language;
		final int format;

		Named(String kind, String language, int format) {
			this.kind = kind;
			this.language = language;
			this.format = format;
		}

		String slot() {
			return kind + "." + language;
		}

		/** Whether this version reads it. */
		boolean known() {
			int i = place(kind);
			return i >= 0 && Shared.LanguageFiles.KINDS_FORMAT[i] == format;
		}
	}

	/** A file of the list; what this version does not know has a name only. */
	static final class Entry extends Named {

		String file, release, date, digest;
		int bytes;

		private Entry(String kind, String language, int format) {
			super(kind, language, format);
		}

		/** The address is made here: a list can send no phone to another site. */
		String address() {
			return Shared.LanguageFiles.RELEASES.replace("{tag}", release).replace("{asset}", file);
		}
	}

	/** What answered at the address of the catalog. */
	static final class Opened {

		final String verdict;
		final FileCatalog catalog;

		private Opened(String verdict, FileCatalog catalog) {
			this.verdict = verdict;
			this.catalog = catalog;
		}
	}

	final int sequence;
	final List<Entry> files;

	FileCatalog(int sequence, List<Entry> files) {
		this.sequence = sequence;
		this.files = files;
	}

	/** Where a kind stands in the policy, or -1. */
	static int place(String kind) {
		for (int i = 0; i < KINDS.length; i++) if (KINDS[i].equals(kind)) return i;
		return -1;
	}

	/** What the name of a file on the phone says, or null for a file that is not one of these. */
	static Named named(String name) {
		Matcher m = NAME.matcher(name);
		return m.matches() ? new Named(m.group(1), m.group(2), Integer.parseInt(m.group(3))) : null;
	}

	static String digest(byte[] bytes) {
		return hex(sha256().digest(bytes));
	}

	static MessageDigest sha256() {
		try {
			return MessageDigest.getInstance("SHA-256");
		} catch (NoSuchAlgorithmException e) {
			throw new IllegalStateException("SHA-256", e);
		}
	}

	static String hex(byte[] digest) {
		StringBuilder r = new StringBuilder();
		for (byte x : digest) r.append(String.format("%02x", x));
		return r.toString();
	}

	/**
	 * Reads what answered at the address of the catalog.
	 * @param key The public key, SPKI in base64.
	 * @param known The sequence of the catalog already held, 0 without one.
	 */
	static Opened open(byte[] bytes, String key, int known) {
		if (bytes.length > Shared.LanguageFiles.CATALOG_MOST_BYTES) return new Opened(OVERSIZED, null);
		int line = 0;
		while (line < bytes.length && bytes[line] != '\n') line++;
		if (line == bytes.length || !signed(bytes, line, key)) return new Opened(UNSIGNED, null);
		try {
			JSONObject o = Store.json(new String(bytes, line + 1, bytes.length - line - 1, "UTF-8"));
			int format = count(o, "format", Integer.MAX_VALUE);
			if (format != Shared.LanguageFiles.CATALOG_FORMAT) return new Opened(UNKNOWN_FORMAT, null);
			FileCatalog read = read(o);
			if (read.sequence <= known) return new Opened(read.sequence < known ? OLDER : SAME, null);
			return new Opened(NEWER, read);
		} catch (JSONException e) {
			return new Opened(MALFORMED, null);
		} catch (UnsupportedEncodingException e) {
			throw new IllegalStateException("UTF-8", e);
		}
	}

	/** Whether the first line signs the rest: the header of these files, their name, their size and their digest. */
	private static boolean signed(byte[] bytes, int line, String key) {
		int length = bytes.length - line - 1;
		MessageDigest digest = sha256();
		digest.update(bytes, line + 1, length);
		String record =
			Shared.LanguageFiles.CATALOG_RECORD_HEADER +
			'\n' +
			Shared.LanguageFiles.CATALOG_FILE +
			'\n' +
			length +
			'\n' +
			hex(digest.digest()) +
			'\n';
		try {
			byte[] raw = Base64.getDecoder().decode(new String(bytes, 0, line, "ISO-8859-1"));
			if (raw.length != Shared.LanguageFiles.SIGNATURE_BYTES) return false;
			Signature s = Signature.getInstance("SHA256withECDSA");
			s.initVerify(
				KeyFactory.getInstance("EC").generatePublic(new X509EncodedKeySpec(Base64.getDecoder().decode(key)))
			);
			s.update(record.getBytes("UTF-8"));
			return s.verify(der(raw));
		} catch (IllegalArgumentException | SignatureException e) {
			return false;
		} catch (GeneralSecurityException | UnsupportedEncodingException e) {
			throw new IllegalStateException("signature", e);
		}
	}

	/** The two numbers of a signature the way Java reads them: each a DER integer, in a sequence. */
	private static byte[] der(byte[] raw) {
		int half = raw.length / 2;
		byte[] r = new BigInteger(1, java.util.Arrays.copyOfRange(raw, 0, half)).toByteArray(),
			s = new BigInteger(1, java.util.Arrays.copyOfRange(raw, half, raw.length)).toByteArray();
		java.nio.ByteBuffer b = java.nio.ByteBuffer.allocate(6 + r.length + s.length);
		b.put((byte) 0x30).put((byte) (4 + r.length + s.length));
		b.put((byte) 2)
			.put((byte) r.length)
			.put(r);
		b.put((byte) 2)
			.put((byte) s.length)
			.put(s);
		return b.array();
	}

	// ----- What a catalog must be -----

	static FileCatalog read(JSONObject o) throws JSONException {
		int sequence = count(o, "sequence", Integer.MAX_VALUE);
		text(o, "published", MOMENT);
		if (!(o.opt("files") instanceof JSONArray)) throw new JSONException("files");
		JSONArray list = o.getJSONArray("files");
		List<Entry> files = new ArrayList<Entry>();
		Set<String> seen = new HashSet<String>();
		for (int i = 0; i < list.length(); i++) {
			Entry e = entry(list.getJSONObject(i));
			if (!seen.add(e.slot() + "." + e.format)) throw new JSONException("twice " + e.slot());
			files.add(e);
		}
		return new FileCatalog(sequence, files);
	}

	private static Entry entry(JSONObject o) throws JSONException {
		Entry e = new Entry(text(o, "kind", null), text(o, "language", null), count(o, "format", Integer.MAX_VALUE));
		if (!e.known()) return e;
		int kind = place(e.kind),
			most = Shared.LanguageFiles.KINDS_MOST_UNPACKED[kind];
		boolean each = Shared.LanguageFiles.KINDS_BY_LANGUAGE[kind],
			whole = e.language.equals(ALL);
		if (each == whole || !LANGUAGE.matcher(e.language).matches()) throw new JSONException("language");
		e.digest = text(o, "sha256", DIGEST);
		e.file = text(o, "file", null);
		if (!e.file.equals(e.slot() + "." + e.format + "." + e.digest.substring(0, NAMED) + ".gz")) throw new JSONException(
			"file"
		);
		e.release = text(o, "release", null);
		String begins = Shared.LanguageFiles.RELEASE;
		if (
			!e.release.startsWith(begins) || !NUMBER.matcher(e.release.substring(begins.length())).matches()
		) throw new JSONException("release");
		e.date = text(o, "date", DAY);
		e.bytes = count(o, "bytes", most);
		count(o, "unpacked", most);
		return e;
	}

	/** A text that is there and has its shape. */
	private static String text(JSONObject o, String name, Pattern shape) throws JSONException {
		Object v = o.opt(name);
		if (
			!(v instanceof String) || ((String) v).isEmpty() || (shape != null && !shape.matcher((String) v).matches())
		) throw new JSONException(name);
		return (String) v;
	}

	/** A whole number from one to the most. */
	private static int count(JSONObject o, String name, int most) throws JSONException {
		Object v = o.opt(name);
		if (!(v instanceof Integer) || (Integer) v < 1 || (Integer) v > most) throw new JSONException(name);
		return (Integer) v;
	}
}

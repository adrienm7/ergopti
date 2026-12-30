// packages/layout/editor/src/common/layout_editor/source_io.js

/**
 * ==============================================================================
 * MODULE: Layout Editor Source I/O
 * DESCRIPTION:
 * The one place the unified layout editor reads and writes the Ergopti layout
 * source (packages/layout/format/schema/layout-source-format.md). Everything format-specific
 * lives here: TOML decoding and encoding through the vendored smol-toml codec,
 * validation and capability reports through LayoutSource (the format owner,
 * layout_composer/source_model.js), .keylayout import through the composer
 * reader, and the navigation layer file (layers.toml) through LayerModel. The
 * page and the editing model never touch TOML or XML directly, so a change of
 * the format touches this file and its owner only.
 *
 * FEATURES & RATIONALE:
 * 1. Imports stay lossless: an imported .keylayout is kept verbatim by the
 *    format owner. Editing it is an explicit conversion (convertImport) that
 *    reports what the projection cannot hold, never a silent rewrite.
 * 2. The navigation layer is one layer of the source: layers.toml converts in
 *    both directions, per-OS sections becoming platform_keys, so the drivers'
 *    layer file and the source describe the same bindings.
 * 3. Fail fast: every refusal carries a stable code and a source path the page
 *    translates; nothing is dropped or defaulted silently.
 * ==============================================================================
 */

// A classic script's top-level var is a global of the page (and of a vm context).
var LayoutSourceIO = (function () {
	'use strict';

	// ============================
	// ======= 1/ Constants =======
	// ============================

	// The composer reader's levels and the modifiers each one holds (macOS
	// semantics: Option is the AltGr level, Command the shortcuts level).
	// The four character levels come from the format owner (LayoutSource.TEXT_LEVELS);
	// each composer level of the same name, then Command for the shortcuts level.
	const PROJECTED_LAYERS = LayoutSource.TEXT_LEVELS.map((level) => ({
		id: level.id,
		composer: level.id,
		required: level.required.slice()
	})).concat([{ id: 'command', composer: 'command', required: ['meta'] }]);
	// The four character levels the editor's layer selector always shows, with the
	// modifiers a missing one is added with.
	const LEVEL_LAYERS = LayoutSource.TEXT_LEVELS;
	// layers.toml modifier tokens and the source's built-in names.
	const NAV_MODIFIERS = { ctrl: 'control', alt: 'alt', shift: 'shift', meta: 'meta', fn: 'fn' };
	const NAV_LAYER = 'nav';
	const NAV_MODIFIER = 'nav';
	const FN_MODIFIER = { id: 'fn', mode: 'held', keys: ['Fn'] };
	const REPEAT_ACTION = /^repeat_count_([0-9]+)$/;
	const DEAD_KEY_PREFIX = 'dead_';
	// The records saved beside an import's XML that a conversion carries whole.
	// config-key-literal-ok: fields of the versioned layout format, not application config.
	const ADDED_RECORDS = [
		'modifiers',
		'keys',
		'remap',
		'shortcuts',
		'tap_holds',
		'windows',
		'magic'
	];

	const own = (value, key) => Object.prototype.hasOwnProperty.call(value, key);
	const copy = (value) => JSON.parse(JSON.stringify(value));

	/** A refusal of this module, with a stable code and the place it concerns. */
	class SourceIOError extends Error {
		/** @param {string} code @param {string} path */
		constructor(code, path) {
			super(`${code}: ${path}`);
			this.name = 'SourceIOError';
			this.code = code;
			this.path = path;
		}
	}

	// ========================
	// ======= 2/ Codec =======
	// ========================

	/** The TOML codec the vendored smol-toml file exported into the page. */
	function codec() {
		const loaded = typeof exports === 'object' && exports !== null ? exports : null;
		if (!loaded || typeof loaded.parse !== 'function' || typeof loaded.stringify !== 'function')
			throw new SourceIOError('toml_codec_missing', 'vendor/smol-toml.js');
		return loaded;
	}

	/** A refusal as plain data the page can translate. */
	function failure(error) {
		if (error && typeof error.code === 'string' && typeof error.path === 'string')
			return { code: error.code, path: error.path };
		if (error instanceof codec().TomlError)
			return { code: 'toml_syntax', path: error.message.split('\n')[0] };
		throw error;
	}

	/**
	 * Reads a source document.
	 * @param {string} text - TOML text.
	 * @returns {{ok: true, doc: object}|{ok: false, error: {code: string, path: string}}}
	 */
	function parse(text) {
		try {
			return { ok: true, doc: LayoutSource.read(text, codec()) };
		} catch (error) {
			return { ok: false, error: failure(error) };
		}
	}

	/**
	 * Writes a validated document as TOML; an invalid document throws.
	 * @param {object} doc
	 * @returns {string}
	 */
	function serialize(doc) {
		const text = LayoutSource.write(doc, codec());
		return text.endsWith('\n') ? text : text + '\n';
	}

	/**
	 * Validates a document without changing it.
	 * @param {object} doc
	 * @returns {{ok: true}|{ok: false, error: {code: string, path: string}}}
	 */
	function check(doc) {
		try {
			LayoutSource.validate(doc);
			return { ok: true };
		} catch (error) {
			return { ok: false, error: failure(error) };
		}
	}

	// ==================================
	// ======= 3/ Documents ============
	// ==================================

	/**
	 * A new editable source with an empty base layer.
	 * @returns {object}
	 * @param {string} id - Source identifier ([a-z][a-z0-9_]*).
	 * @param {string} name - Display name.
	 */
	function create(id, name) {
		return LayoutSource.validate({
			format: LayoutSource.FORMAT,
			version: LayoutSource.VERSION,
			layout: { id, name },
			physical: { base: 'iso' },
			layers: [{ id: 'base', required: [], optional: [], keys: {} }]
		});
	}

	/** Whether the document keeps an imported .keylayout verbatim. @param {object} doc @returns {boolean} */
	function isPreserved(doc) {
		return own(doc, 'imported_keylayout');
	}

	/** Imports a .keylayout losslessly; the XML stays the mapping owner. @param {string} xml @param {string} id @param {'iso'|'ansi'} convention @returns {object} */
	function importKeylayout(xml, id, convention) {
		return LayoutSource.importKeylayout(xml, id, convention);
	}

	/** The preserved .keylayout, refused once the source holds edits it cannot compile. @param {object} doc @returns {string} */
	function exportKeylayout(doc) {
		return LayoutSource.exportKeylayout(doc);
	}

	/** The compiler's key tables (generated from their owners: _generated/key_tables.js). */
	function tables() {
		return LAYOUT_SOURCE_TABLES;
	}

	/** A target the page cannot produce, with the compiler's refusal. */
	function refusedRow(target, artifact, error) {
		const code = error && typeof error.code === 'string' ? error.code : 'compile_refused';
		const detail =
			error && typeof error.path === 'string' ? error.path : String(error && error.message);
		return { target, status: 'unavailable', artifact, reason: code, blockers: [detail] };
	}

	/**
	 * Per-target support: the format owner's report, with the compiler's own
	 * macOS and driver rows for a structured source, as tools/lib/layouts/layout-source-report.cjs
	 * builds them. The Linux XKB and Windows KLC rows stay the format owner's
	 * until a download runs their converters (xkbArchive, klcFile).
	 * @param {object} doc @returns {object[]}
	 */
	function capabilities(doc) {
		const report = LayoutSource.capabilities(doc);
		if (isPreserved(doc)) return report;
		const set = (row) => {
			report[report.findIndex((entry) => entry.target === row.target)] = row;
		};
		try {
			// The page holds the source alone: it has no icon file to pass.
			set(LayoutSourceCompiler.exportMacos(doc, tables(), undefined, null).report);
		} catch (error) {
			set(refusedRow('macos', 'bundle', error));
		}
		for (const [target, platform] of [
			['driver_macos', 'macos'],
			['driver_linux', 'linux']
		]) {
			try {
				const compiled = LayoutSourceCompiler.targetKeylayout(doc, tables(), platform);
				const omitted = LayoutSourceCompiler.driverOmissions(
					doc,
					tables(),
					platform,
					compiled.omitted
				);
				set({
					target,
					status: omitted.length ? 'partial' : 'emulated',
					artifact: 'emulation',
					reason: 'compiled_keylayout_installed_by_composer_host',
					blockers: [],
					omitted
				});
			} catch (error) {
				set(refusedRow(target, 'emulation', error));
			}
		}
		return report;
	}

	/**
	 * One .keylayout of a macOS variant: the preserved XML when it is that
	 * variant, else the compilation of the structured source.
	 * @param {object} doc
	 * @param {'iso'|'ansi'} variant
	 * @returns {{filename: string, text: string}}
	 */
	function keylayoutFile(doc, variant) {
		if (isPreserved(doc)) {
			if (doc.imported_keylayout.convention !== variant)
				throw new SourceIOError('source_export_unavailable', 'physical.base');
			return { filename: `${doc.layout.id}.keylayout`, text: exportKeylayout(doc) };
		}
		const [file] = LayoutSourceCompiler.exportMacos(doc, tables(), variant, null).files;
		return { filename: file.path, text: file.text };
	}

	/**
	 * The macOS bundle (ISO and ANSI .keylayout, plists, UTF-16 strings) of a
	 * structured source as one stored ZIP archive the browser downloads.
	 * @param {object} doc
	 * @returns {{filename: string, bytes: Uint8Array}}
	 */
	function macosBundleArchive(doc) {
		if (isPreserved(doc))
			throw new SourceIOError('source_export_unavailable', 'imported_keylayout');
		const { files } = LayoutSourceCompiler.exportMacos(doc, tables(), 'bundle', null);
		const root = files[0].path.split('/')[0];
		return { filename: `${root}.zip`, bytes: LayoutZipWriter.pack(files) };
	}

	/**
	 * Runs a target export step, its refusal turned into this module's error.
	 * @param {function(): *} step
	 */
	function targetStep(step) {
		try {
			return step();
		} catch (error) {
			if (error && error.name === 'TargetExportError')
				throw new SourceIOError('target_export_refused', error.message);
			throw error;
		}
	}

	/**
	 * The Linux XKB files of a source as one stored ZIP archive, written by the
	 * shared target export and the shared Lua converter the repository tool
	 * runs (`export-xkb`), so the files are byte for byte the tool's.
	 * @param {object} doc
	 * @param {{lua: {call: function}, keysyms: object, template: string, types: string}} assets
	 *   A Lua runner (LayoutLuaRunner on the site, the app host's lua_export in
	 *   its windows; its call may answer at once or as a promise) and
	 *   key_sym.json, xkb_symbols.txt, xkb_types.txt.
	 * @returns {Promise<{filename: string, bytes: Uint8Array, files: {path: string, text: string}[], report: object}>}
	 */
	async function xkbArchive(doc, assets) {
		const target = targetStep(() => LayoutTargetCompiler.target(doc, tables(), 'linux'));
		const request = targetStep(() =>
			LayoutTargetExport.xkbRequest(doc, target, {
				keycodes: tables().macKeycodes,
				keysyms: assets.keysyms,
				template: assets.template,
				types: assets.types
			})
		);
		const output = await assets.lua.call('xkb', request.input);
		const { report, files } = targetStep(() =>
			LayoutTargetExport.xkbFiles(target, request, output)
		);
		const root = `${request.id}_xkb`;
		return {
			filename: `${root}.zip`,
			bytes: LayoutZipWriter.pack(
				files.map((file) => ({ path: `${root}/${file.path}`, text: file.text, encoding: 'utf8' }))
			),
			files,
			report
		};
	}

	/**
	 * The Windows .klc of a source in MSKLC bytes (UTF-16LE, BOM, CRLF), written
	 * by the shared target export with the repository tool's KLC generator
	 * (`export-klc`), so the bytes are the tool's.
	 * @param {object} doc
	 * @param {{lua: {call: function}, generator: object}} assets
	 *   A Lua runner (as xkbArchive) and LayoutKlcGenerator.
	 * @returns {Promise<{filename: string, bytes: Uint8Array, report: object}>}
	 */
	async function klcFile(doc, assets) {
		const target = targetStep(() => LayoutTargetCompiler.target(doc, tables(), 'windows'));
		const metadata = targetStep(() => LayoutTargetExport.klcMetadata(doc));
		// A structured source compiles straight to the canonical form; a preserved
		// import's XML is read by the shared Lua reader.
		let canonical = target.canonical;
		if (!canonical) {
			const read = await assets.lua.call('read', { xml: target.text });
			if (!read.ok) throw new SourceIOError('target_export_refused', read.reason);
			canonical = read.canonical;
		}
		const exported = targetStep(() =>
			LayoutTargetExport.klcExport(
				doc,
				target,
				canonical,
				{ keycodes: tables().macKeycodes, physicalKeys: tables().physicalKeys },
				assets.generator
			)
		);
		return {
			filename: `${metadata.dll_name}.klc`,
			bytes: LayoutTargetExport.encodeKlc(exported.klc),
			report: exported.report
		};
	}

	/**
	 * The macOS download the export drop-down chooses (`exports.macos.format`,
	 * `bundle` by default): the bundle as one ZIP, or the single .keylayout of
	 * ISO or ANSI (the page passes no icon file, so none travels beside it). A preserved
	 * import downloads unchanged, as its own variant only.
	 * @param {object} doc
	 * @param {'bundle'|'iso'|'ansi'} [format] - Defaults to the source's choice.
	 * @returns {{filename: string, mime: string, text?: string, bytes?: Uint8Array}}
	 */
	function macosDownload(doc, format) {
		if (isPreserved(doc)) {
			const variant = format || doc.imported_keylayout.convention;
			if (variant === 'bundle')
				throw new SourceIOError('source_export_unavailable', 'imported_keylayout');
			const file = keylayoutFile(doc, variant);
			return { filename: file.filename, mime: 'application/xml', text: file.text };
		}
		const { files } = LayoutSourceCompiler.exportMacos(doc, tables(), format, null);
		if (files.length === 1 && files[0].encoding === 'utf8')
			return { filename: files[0].path, mime: 'application/xml', text: files[0].text };
		const root = files[0].path.split('/')[0].replace(/\.keylayout$/, '');
		return { filename: `${root}.zip`, mime: 'application/zip', bytes: LayoutZipWriter.pack(files) };
	}

	/**
	 * Base64 of bytes, for the host messages that carry DLL images and downloads.
	 * @param {Uint8Array} bytes
	 * @returns {string}
	 */
	function base64(bytes) {
		const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
		let out = '';
		for (let i = 0; i < bytes.length; i += 3) {
			const n = (bytes[i] << 16) | ((bytes[i + 1] || 0) << 8) | (bytes[i + 2] || 0);
			out += alphabet[(n >> 18) & 63] + alphabet[(n >> 12) & 63];
			out += i + 1 < bytes.length ? alphabet[(n >> 6) & 63] : '=';
			out += i + 2 < bytes.length ? alphabet[n & 63] : '=';
		}
		return out;
	}

	/**
	 * The four Windows keyboard layout DLL images of a structured source (x86,
	 * wow64, x64, arm64), written in the page by the repository tool's own
	 * compiler-free writer (_generated/kbd_dll_writer.js, from packages/layout/generator/src/common/kbd-dll),
	 * with what the Windows tables cannot hold.
	 * @param {object} doc
	 * @returns {{dllName: string, model: object, dlls: Object<string, Uint8Array>, omitted: {path: string, reason: string}[]}}
	 */
	function windowsDlls(doc) {
		if (isPreserved(doc)) throw new SourceIOError('source_preserved', 'imported_keylayout');
		if (typeof LayoutKbdDll === 'undefined')
			throw new SourceIOError('kbd_dll_writer_missing', '_generated/kbd_dll_writer.js');
		let converted;
		try {
			converted = LayoutKbdDll.fromSource(doc, { physicalKeys: tables().physicalKeys });
		} catch (error) {
			if (!error || typeof error.code !== 'string') throw error;
			throw new SourceIOError(error.code, error.path || 'exports.windows');
		}
		return {
			dllName: converted.model.dll_name,
			model: converted.model,
			dlls: LayoutKbdDll.writeDlls(converted.model),
			omitted: converted.omitted
		};
	}

	// SHA-256 round constants (FIPS 180-4, 4.2.2).
	const SHA256_K = new Uint32Array([
		0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
		0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
		0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
		0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
		0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
		0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
		0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
		0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2
	]);

	/**
	 * The SHA-256 of bytes as lowercase hex. Synchronous and in the page: the
	 * app windows load their document inline (macOS, Linux), where WebCrypto
	 * is not guaranteed, and the check must not depend on the host.
	 * @param {Uint8Array} bytes
	 * @returns {string}
	 */
	function sha256Hex(bytes) {
		const length = bytes.length;
		const padded = new Uint8Array((((length + 9 + 63) >> 6) << 6) >>> 0);
		padded.set(bytes);
		padded[length] = 0x80;
		const view = new DataView(padded.buffer);
		view.setUint32(padded.length - 8, Math.floor(length / 0x20000000));
		view.setUint32(padded.length - 4, (length << 3) >>> 0);
		const h = new Uint32Array([
			0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19
		]);
		const w = new Uint32Array(64);
		const rotr = (x, n) => (x >>> n) | (x << (32 - n));
		for (let block = 0; block < padded.length; block += 64) {
			for (let i = 0; i < 16; i++) w[i] = view.getUint32(block + i * 4);
			for (let i = 16; i < 64; i++) {
				const s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >>> 3);
				const s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >>> 10);
				w[i] = (w[i - 16] + s0 + w[i - 7] + s1) >>> 0;
			}
			let [a, b, c, d, e, f, g, k] = h;
			for (let i = 0; i < 64; i++) {
				const t1 =
					(k +
						(rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25)) +
						((e & f) ^ (~e & g)) +
						SHA256_K[i] +
						w[i]) >>>
					0;
				const t2 = ((rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22)) + ((a & b) ^ (a & c) ^ (b & c))) >>> 0;
				k = g;
				g = f;
				f = e;
				e = (d + t1) >>> 0;
				d = c;
				c = b;
				b = a;
				a = (t1 + t2) >>> 0;
			}
			const sums = [a, b, c, d, e, f, g, k];
			for (let i = 0; i < 8; i++) h[i] = (h[i] + sums[i]) >>> 0;
		}
		return Array.from(h, (word) => word.toString(16).padStart(8, '0')).join('');
	}

	/**
	 * Checks the generic Windows installer a host handed over against the
	 * size and SHA-256 its build recorded (_generated/kbd_setup_stub.js).
	 * @param {Uint8Array} setup
	 * @returns {Uint8Array} The same bytes, copied into this realm.
	 * @throws {SourceIOError} kbd_setup_stub_missing without the record or the
	 *   bytes, kbd_setup_stub_mismatch when they are not the recorded file.
	 */
	function checkSetupStub(setup) {
		if (typeof LayoutKbdSetupStub === 'undefined')
			throw new SourceIOError('kbd_setup_stub_missing', '_generated/kbd_setup_stub.js');
		// By tag, not instanceof: bytes made in another realm (a frame, a test vm) are bytes too.
		if (Object.prototype.toString.call(setup) !== '[object Uint8Array]')
			throw new SourceIOError('kbd_setup_stub_missing', LayoutKbdSetupStub.path);
		if (setup.length !== LayoutKbdSetupStub.size || sha256Hex(setup) !== LayoutKbdSetupStub.sha256)
			throw new SourceIOError('kbd_setup_stub_mismatch', LayoutKbdSetupStub.path);
		// A copy of this realm, which the ZIP writer recognises as bytes.
		return new Uint8Array(setup);
	}

	/**
	 * The Windows installable package: one stored ZIP with, in <dll>/, the
	 * generic installer as <dll>-setup.exe (its own file, built by makensis in
	 * the repository: the site fetches it, an app host reads it), the
	 * layout.ini it reads, the four DLL images as <arch>/<dll>.dll and
	 * omitted.json listing what the tables leave out. The same on the site and
	 * in the app windows: no page runs makensis, and no script carries the
	 * installer's bytes.
	 * @param {object} doc
	 * @param {Uint8Array} setup - The generic installer, checked by checkSetupStub.
	 * @returns {{filename: string, bytes: Uint8Array}}
	 */
	function windowsPackage(doc, setup) {
		const stub = checkSetupStub(setup);
		const built = windowsDlls(doc);
		const dll = built.dllName;
		let ini;
		try {
			ini = LayoutKbdDll.layoutIni(built.model);
		} catch (error) {
			const match = /^(kbd_[a-z_]+): (.*)$/.exec((error && error.message) || '');
			if (!match) throw error;
			throw new SourceIOError(match[1], match[2]);
		}
		const files = Object.entries(built.dlls).map(([arch, bytes]) => ({
			path: `${dll}/${arch}/${dll}.dll`,
			bytes
		}));
		files.push(
			{ path: `${dll}/${dll}-setup.exe`, bytes: stub },
			{ path: `${dll}/layout.ini`, bytes: ini },
			{
				path: `${dll}/omitted.json`,
				text: `${JSON.stringify(built.omitted, null, 2)}\n`,
				encoding: 'utf8'
			}
		);
		return { filename: `${dll}-windows.zip`, bytes: LayoutZipWriter.pack(files) };
	}

	// The native images a host installs beside the .keylayout, by platform: the
	// Windows host registers the DLLs (the .keylayout serves its emulation).
	// The converter target a host writes its installed layout from: Linux writes
	// its XKB from the source compiled straight to the writer's canonical form,
	// which keeps the levels the .keylayout cannot hold.
	const HOST_TARGETS = Object.freeze({
		linux: (doc) => JSON.stringify(LayoutTargetCompiler.hostTarget(doc, tables()))
	});
	const NATIVE_IMAGES = Object.freeze({
		windows: (doc) => windowsImages(doc)
	});

	/**
	 * The four Windows keyboard layout DLL images of a structured source as a
	 * host receives them: the editor's « Install » (installPayload) and the
	 * layout manager's « Install for all users » both send this, which the
	 * Windows host registers through its elevated helper.
	 * @param {object} doc
	 * @returns {{dll_name: string, dlls: Object<string, string>}} base64 per architecture.
	 * @throws {SourceIOError} When the source cannot be built for Windows.
	 */
	function windowsImages(doc) {
		const built = windowsDlls(doc);
		return {
			dll_name: built.dllName,
			dlls: Object.fromEntries(
				Object.entries(built.dlls).map(([arch, bytes]) => [arch, base64(bytes)])
			)
		};
	}

	/**
	 * What the ErgoptiPlus composer host installs: the TOML, the .keylayout
	 * compiled for the host's OS and, for a structured source, the emulation
	 * table of that OS (composer_save with `source` and `emulation`,
	 * composer.lua), which the driver performs for what the .keylayout cannot
	 * hold (custom modifiers, tap-holds, shortcuts). A preserved import has none.
	 * @param {object} doc
	 * On Windows it also carries the four DLL images (base64 per architecture,
	 * `dll_name`), which the host registers through its elevated helper.
	 * @param {'macos'|'linux'|'windows'} platform
	 * On Linux it carries the converter target (LayoutTargetCompiler.hostTarget)
	 * the host writes the installed XKB from.
	 * @returns {{source: string, keylayout: string, emulation?: string, target?: string,
	 *   dll_name?: string, dlls?: Object<string, string>}}
	 */
	function installPayload(doc, platform) {
		const compiled = LayoutSourceCompiler.targetKeylayout(doc, tables(), platform);
		const payload = { source: serialize(doc), keylayout: compiled.text };
		if (!isPreserved(doc)) payload.emulation = JSON.stringify(emulationTable(doc, platform));
		const hostTarget = HOST_TARGETS[platform];
		if (hostTarget && !isPreserved(doc)) payload.target = hostTarget(doc);
		const images = NATIVE_IMAGES[platform];
		if (images) Object.assign(payload, images(doc));
		return payload;
	}

	/**
	 * The emulation table of a structured source for one OS: what the drivers
	 * and the page preview perform on top of the compiled .keylayout.
	 * @param {object} doc
	 * @param {'macos'|'linux'|'windows'} platform
	 * @returns {object}
	 */
	function emulationTable(doc, platform) {
		return LayoutSourceCompiler.compileEmulation(doc, tables(), { platform });
	}

	/** An identifier the format accepts, derived from free text. @param {string} text @param {string} fallback @returns {string} */
	function identifierFrom(text, fallback) {
		const slug = String(text)
			.normalize('NFD')
			.replace(/[̀-ͯ]/g, '')
			.toLowerCase()
			.replace(/[^a-z0-9]+/g, '_')
			.replace(/^_+|_+$/g, '');
		const id = /^[a-z]/.test(slug) ? slug : `${fallback}_${slug}`.replace(/_+$/, '');
		return id;
	}

	/**
	 * An added dead key beside the file's: the two state and action names are the
	 * only things they can still share, and references go by id, so the added one
	 * takes a free state and lets the compiler derive its action name.
	 * @param {object} entry - The added dead key, its id unused by the file.
	 * @param {object[]} fileKeys - The file's dead keys.
	 * @returns {object}
	 */
	function besideDeadKey(entry, fileKeys) {
		const states = new Set(fileKeys.map((dead) => dead.state || dead.id));
		const kept = Object.assign({}, entry);
		if (fileKeys.some((dead) => own(kept, 'action_id') && dead.action_id === kept.action_id))
			delete kept.action_id;
		if (!states.has(kept.state || kept.id)) return kept;
		let n = 2;
		while (states.has(`${kept.id}_${n}`)) n++;
		return Object.assign(kept, { state: `${kept.id}_${n}` });
	}

	/**
	 * Adds the records a preserved document holds beside its XML to that XML's
	 * conversion: its names, its board and every record of ADDED_RECORDS as they
	 * are, its export settings over the file's, and its layers and dead keys after
	 * the file's. One whose id the file already uses gives way, which lost reports.
	 * @param {object} doc - The preserved document.
	 * @param {object} converted - The structured source its XML converts to.
	 * @param {string[]} lost - The conversion's losses, completed in place.
	 * @returns {object} A new validated document.
	 */
	function withAddedRecords(doc, converted, lost) {
		const added = copy(doc);
		const next = Object.assign({}, converted, {
			layout: added.layout,
			physical: Object.assign(added.physical, converted.physical)
		});
		for (const field of ADDED_RECORDS) if (own(added, field)) next[field] = added[field];
		let replaced = false;
		for (const field of ['layers', 'dead_keys']) {
			const ids = new Set((converted[field] || []).map((entry) => entry.id));
			const kept = (added[field] || []).filter((entry) => !ids.has(entry.id));
			const file = converted[field] || [];
			const beside = field === 'dead_keys' ? kept.map((entry) => besideDeadKey(entry, file)) : kept;
			if (kept.length) next[field] = file.concat(beside);
			if (kept.length < (added[field] || []).length) replaced = true;
		}
		if (replaced) lost.push('keylayout_added_records');
		if (own(added, 'exports')) {
			const macos = Object.assign({}, (converted.exports || {}).macos, added.exports.macos);
			next.exports = Object.assign({}, converted.exports, added.exports);
			if (Object.keys(macos).length) next.exports.macos = macos;
		}
		return LayoutSource.validate(next);
	}

	/**
	 * Converts a preserved import into structured records through the shared
	 * compiler's importer, which compiles back to the same behaviour and refuses
	 * what the records cannot hold. The original bytes are lost, and an added
	 * layer or dead key the file's own replaces (withAddedRecords).
	 * @param {object} doc - A preserved document.
	 * @returns {{doc: object, lost: string[]}}
	 */
	function convertImport(doc) {
		if (!isPreserved(doc)) throw new SourceIOError('source_not_imported', 'imported_keylayout');
		const { text, convention } = doc.imported_keylayout;
		const structured = LayoutSourceCompiler.importStructured(
			text,
			doc.layout.id,
			convention,
			tables()
		);
		const lost = ['keylayout_original_xml'];
		return { doc: withAddedRecords(doc, structured, lost), lost };
	}

	/**
	 * The keys of one composer level and the dead keys they reach, from a
	 * composer source (a parsed .keylayout or a built-in reference). Dead-key
	 * ids are prefixed so several sources never collide.
	 * @param {object} parsed - LayoutComposer.parseSource / referenceSource output.
	 * @param {string[]} levels - Composer levels (base, shift, altgr, shift_altgr, command).
	 * @param {string} prefix - Dead-key id prefix.
	 * @returns {{keys: object[], deadKeys: object[]}} keys[i] is the table of levels[i].
	 */
	function composerLevels(parsed, levels, prefix) {
		const stateIds = new Map();
		const deadId = (state) => {
			if (!stateIds.has(state))
				stateIds.set(state, `${prefix}${identifierFrom(state, 's')}_${stateIds.size + 1}`);
			return stateIds.get(state);
		};
		const keys = levels.map((level) => {
			const table = {};
			for (const [code, cells] of Object.entries(parsed.cells)) {
				const cell = cells[level];
				if (!cell) continue;
				if (own(cell, 'text')) table[code] = { text: cell.text };
				else table[code] = { dead_key: deadId(parsed.actions[cell.dead.action].none.next) };
			}
			return table;
		});
		// Chained states reached only through another dead key still need a record.
		const queue = [...stateIds.keys()];
		for (let index = 0; index < queue.length; index++)
			for (const rule of Object.values(parsed.compositions[queue[index]] || {}))
				if (rule.next && !stateIds.has(rule.next)) {
					deadId(rule.next);
					queue.push(rule.next);
				}
		const deadKeys = [];
		for (const [state, id] of stateIds) {
			const rules = Object.entries(parsed.compositions[state] || {}).map(([input, rule]) =>
				rule.next ? { input, next: deadId(rule.next) } : { input, text: rule.output }
			);
			deadKeys.push({ id, name: state, terminator: parsed.terminators[state] || '', rules });
		}
		return { keys, deadKeys };
	}

	/** The five character levels of a composer source as source layers and dead keys. */
	function projectedLayers(parsed) {
		const converted = composerLevels(
			parsed,
			PROJECTED_LAYERS.map((level) => level.composer),
			DEAD_KEY_PREFIX
		);
		const layers = PROJECTED_LAYERS.map((level, index) => ({
			id: level.id,
			required: level.required.slice(),
			optional: [],
			keys: converted.keys[index]
		}));
		return { layers, deadKeys: converted.deadKeys };
	}

	/** @param {object} doc @returns {{doc: object, lost: string[]}} */
	function approximateImport(doc) {
		if (!isPreserved(doc)) throw new SourceIOError('source_not_imported', 'imported_keylayout');
		const { text, convention } = doc.imported_keylayout;
		const parsed = LayoutComposer.parseSource(
			doc.layout.id,
			text,
			convention,
			LAYOUT_COMPOSER_DATA
		);
		const converted = projectedLayers(parsed);
		const layers = converted.layers;
		const lost = ['keylayout_original_xml', 'keylayout_sided_modifiers'];
		if (convention === 'ansi') lost.push('keylayout_ansi_projected_iso');
		if (parsed.ambiguous.size > 0) lost.push('keylayout_ambiguous_compositions');
		const editable = {
			format: doc.format,
			version: doc.version,
			physical: { base: 'iso' },
			layers
		};
		if (converted.deadKeys.length) editable.dead_keys = converted.deadKeys;
		return { doc: withAddedRecords(doc, editable, lost), lost };
	}

	/**
	 * A new editable source that starts as another layout: a registry layout
	 * through the generator's exact importer, else (the importer refuses it, or
	 * a built-in reference with no .keylayout) its five character levels. The copy
	 * is another layout: it takes no macOS file name or keyboard id from the original.
	 * @param {{id: string, name: string, parsed: object, text?: string, convention?: string}} entry
	 *   One of fillSources.
	 * @param {string} id - The new layout's identifier.
	 * @param {string} name - Its displayed name.
	 * @returns {{doc: object, lost: string[]}} What the copy could not hold (stable codes).
	 */
	function startFrom(entry, id, name) {
		if (typeof entry.text === 'string') {
			try {
				const exact = convertImport(importKeylayout(entry.text, id, entry.convention)).doc;
				exact.layout = Object.assign({}, exact.layout, { id, name });
				// macOS tells layouts apart by these two: without them the compiler
				// derives the copy's from its own id, so both layouts can be installed.
				delete exact.exports.macos.internal_name;
				delete exact.exports.macos.keyboard_id;
				return { doc: LayoutSource.validate(exact), lost: [] };
			} catch (error) {
				if (!(error instanceof LayoutSource.SourceError)) throw error;
			}
		}
		const doc = create(id, name);
		const converted = projectedLayers(entry.parsed);
		doc.layers = converted.layers;
		if (converted.deadKeys.length) doc.dead_keys = converted.deadKeys;
		const lost = typeof entry.text === 'string' ? ['keylayout_sided_modifiers'] : [];
		if (entry.convention === 'ansi') lost.push('keylayout_ansi_projected_iso');
		if (entry.parsed.ambiguous && entry.parsed.ambiguous.size > 0)
			lost.push('keylayout_ambiguous_compositions');
		return { doc: LayoutSource.validate(doc), lost };
	}

	/**
	 * A new editable source that starts as a layout source document another
	 * module wrote (the layout library's entries, LAYOUT_FORMATS.toSource).
	 * @param {object} model - The source document, before TOML encoding.
	 * @param {string} id - The new layout's identifier.
	 * @param {string} name - Its displayed name.
	 * @returns {{doc: object, lost: string[]}} The validated copy (nothing lost).
	 * @throws {LayoutSource.SourceError} On a document the source model refuses.
	 */
	function startFromDocument(model, id, name) {
		const doc = Object.assign({}, model, { layout: Object.assign({}, model.layout, { id, name }) });
		return { doc: LayoutSource.validate(doc), lost: [] };
	}

	/**
	 * The layouts a layer can be filled from: the built-in references (QWERTY,
	 * AZERTY) and the registry layouts a host supplies as {id, name, convention, text}.
	 * @param {object[]} supplied
	 * @returns {{id: string, name: string, parsed: object}[]} Unreadable ones are left out.
	 */
	function fillSources(supplied) {
		const sources = Object.entries(LAYOUT_COMPOSER_REFERENCE).map(([id, reference]) => ({
			id,
			name: reference.name,
			parsed: LayoutComposer.referenceSource(id, reference)
		}));
		for (const entry of supplied || []) {
			try {
				sources.push({
					id: entry.id,
					name: entry.name,
					text: entry.text,
					convention: entry.convention,
					parsed: LayoutComposer.parseSource(
						entry.id,
						entry.text,
						entry.convention,
						LAYOUT_COMPOSER_DATA
					)
				});
			} catch (error) {
				if (!(error instanceof LayoutComposer.ComposerError)) throw error;
			}
		}
		return sources;
	}

	/**
	 * The composer's job inside the editor: replaces one layer's keys with one
	 * level of another layout, and brings that level's dead keys along.
	 * @returns {object}
	 * @param {object} doc - An editable source.
	 * @param {{id: string, parsed: object}} source - From fillSources.
	 * @param {string} level - base, shift, altgr, shift_altgr or command.
	 * @param {string} layerId - The layer to fill.
	 */
	function fillLayer(doc, source, level, layerId) {
		if (isPreserved(doc)) throw new SourceIOError('source_preserved', 'imported_keylayout');
		const prefix = `${identifierFrom(source.id, 'l')}_${level}_`;
		const filled = composerLevels(source.parsed, [level], prefix);
		const next = copy(doc);
		const layer = (next.layers || []).find((entry) => entry.id === layerId);
		if (!layer) throw new SourceIOError('layer_unknown', `layers.${layerId}`);
		layer.keys = filled.keys[0];
		const ids = new Set(filled.deadKeys.map((entry) => entry.id));
		next.dead_keys = (next.dead_keys || [])
			.filter((entry) => !ids.has(entry.id))
			.concat(filled.deadKeys);
		if (next.dead_keys.length === 0) delete next.dead_keys;
		return LayoutSource.validate(next);
	}

	// =======================================
	// ======= 4/ Navigation layer file =======
	// =======================================

	/** One layers.toml binding as a source mapping, for one OS; used collects its modifiers. */
	function navMapping(value, os, data, used) {
		const parsed = LayerModel.parseBinding(value, data);
		if (parsed.type === 'action') return { action: parsed.id };
		if (parsed.type === 'repeat_count') return { action: `repeat_count_${parsed.count}` };
		if (parsed.type === 'keystroke') {
			if (parsed.chords.length !== 1) throw new SourceIOError('nav_binding_sequence', value);
			const chord = parsed.chords[0];
			const modifiers = chord.mods.map((mod) =>
				mod === 'primary' ? NAV_MODIFIERS[data.primary_modifier[os]] : NAV_MODIFIERS[mod]
			);
			for (const modifier of modifiers) used.add(modifier);
			return modifiers.length ? { key: chord.key, modifiers } : { key: chord.key };
		}
		throw new SourceIOError('nav_binding_invalid', String(value));
	}

	/** Whether a binding resolves differently per OS (its `primary` modifier). */
	function navIsPlatformDependent(value, data) {
		const parsed = LayerModel.parseBinding(value, data);
		return parsed.type === 'keystroke' && parsed.chords.some((c) => c.mods.includes('primary'));
	}

	/**
	 * Puts the navigation layer of a layers.toml into a source as its `nav`
	 * layer, entered by holding one of holdKeys.
	 * @param {object} doc - An editable source (not a preserved import).
	 * @param {string|null} text - layers.toml content.
	 * @param {string[]} holdKeys - Physical keys whose hold enters the layer.
	 * @param {object} data - LAYER_EDITOR_DATA.
	 * @returns {object} A new validated document.
	 */
	function withNavLayer(doc, text, holdKeys, data) {
		if (isPreserved(doc)) throw new SourceIOError('source_preserved', 'imported_keylayout');
		if (!Array.isArray(holdKeys) || holdKeys.length === 0)
			throw new SourceIOError('nav_hold_key_missing', 'modifiers.nav.keys');
		const read = LayerModel.readLayerFile(text, data);
		if (read.problem) throw new SourceIOError('nav_file_invalid', read.problem);
		const sections = read.doc.layers[data.layer] || {};
		const keys = {};
		const platformKeys = {};
		const used = new Set();
		for (const [section, bindings] of Object.entries(sections)) {
			if (section !== LayerModel.SECTION_ALL && !data.platforms.includes(section))
				throw new SourceIOError('nav_section_unknown', `layers.${data.layer}.${section}`);
			for (const [code, value] of Object.entries(bindings)) {
				if (section !== LayerModel.SECTION_ALL) {
					platformKeys[section] = platformKeys[section] || {};
					platformKeys[section][code] = navMapping(value, section, data, used);
				} else if (navIsPlatformDependent(value, data)) {
					for (const os of data.platforms) {
						platformKeys[os] = platformKeys[os] || {};
						if (!own(sections[os] || {}, code))
							platformKeys[os][code] = navMapping(value, os, data, used);
					}
				} else keys[code] = navMapping(value, data.platforms[0], data, used);
			}
		}
		const next = copy(doc);
		next.modifiers = (next.modifiers || []).filter((m) => m.id !== NAV_MODIFIER);
		next.modifiers.push({ id: NAV_MODIFIER, mode: 'held', keys: holdKeys.slice() });
		if (used.has(FN_MODIFIER.id) && !next.modifiers.some((m) => m.id === FN_MODIFIER.id))
			next.modifiers.push(copy(FN_MODIFIER));
		const layer = { id: NAV_LAYER, required: [NAV_MODIFIER], optional: [], keys };
		if (Object.keys(platformKeys).length) layer.platform_keys = platformKeys;
		next.layers = (next.layers || []).filter((l) => l.id !== NAV_LAYER);
		next.layers.push(layer);
		return LayoutSource.validate(next);
	}

	/** One source mapping spelled as a layers.toml binding, or a refusal. */
	function navBindingText(mapping, data) {
		if (own(mapping, 'action')) {
			const repeat = REPEAT_ACTION.exec(mapping.action);
			if (repeat) return `repeat_count:${Number(repeat[1])}`;
			if (!own(data.actions, mapping.action))
				throw new SourceIOError('nav_action_unknown', mapping.action);
			return mapping.action;
		}
		if (own(mapping, 'key')) {
			const tokens = (mapping.modifiers || []).map((mod) => {
				const token = Object.keys(NAV_MODIFIERS).find((t) => NAV_MODIFIERS[t] === mod);
				if (!token) throw new SourceIOError('nav_modifier_unsupported', mod);
				return token;
			});
			tokens.sort((a, b) => data.modifier_order.indexOf(a) - data.modifier_order.indexOf(b));
			return `keystroke:${tokens.concat([mapping.key]).join('+')}`;
		}
		throw new SourceIOError('nav_mapping_unsupported', JSON.stringify(mapping));
	}

	/** One source mapping as a binding the layers.toml reader accepts, or a refusal. */
	function navBinding(mapping, data) {
		const binding = navBindingText(mapping, data);
		if (LayerModel.parseBinding(binding, data).type === 'invalid')
			throw new SourceIOError('nav_binding_invalid', binding);
		return binding;
	}

	/**
	 * The FNV-1a 32-bit hash of a text's UTF-8 bytes, as 8 hex digits: enough
	 * to tell a hand-edited layers.toml from the one the Studio compiled, not
	 * a security check.
	 * @param {string} text
	 * @returns {string}
	 */
	function fnv1a32(text) {
		let hash = 0x811c9dc5;
		for (const byte of new TextEncoder().encode(text)) {
			hash ^= byte;
			hash = Math.imul(hash, 0x01000193) >>> 0;
		}
		return hash.toString(16).padStart(8, '0');
	}

	// The comment lines naming the source a compiled layers.toml comes from.
	const NAV_FILE_SOURCE = '# source: ';
	const NAV_FILE_HASH = '# body-fnv1a32: ';

	/**
	 * Writes the source's `nav` layer as the drivers' layers.toml. The layout
	 * source is the one source of truth and layers.toml its compiled form
	 * (coordinator, 2026-11-15, to review by the maintainer): the file opens
	 * with the source's id and the hash of the body below, so a hand edit is
	 * recognisable. The loaders read it as any layers.toml and do not refuse
	 * an edited one: files written before this header have none.
	 * @param {object} doc
	 * @param {object} data - LAYER_EDITOR_DATA.
	 * @returns {string}
	 */
	function navLayerFile(doc, data) {
		const body = navLayerBody(doc, data);
		return (
			[
				`# Compiled by Ergopti Studio from the navigation layer of « ${doc.layout.id} ».`,
				'# Edit that layer in the Studio and apply it again: a change made here is',
				'# replaced the next time it is applied.',
				NAV_FILE_SOURCE + doc.layout.id,
				NAV_FILE_HASH + fnv1a32(body),
				''
			].join('\n') + body
		);
	}

	/** The layers.toml body of the source's `nav` layer, without the source header. */
	function navLayerBody(doc, data) {
		const layer = (doc.layers || []).find((l) => l.id === NAV_LAYER);
		const sections = {};
		if (layer) {
			const all = {};
			for (const [code, mapping] of Object.entries(layer.keys))
				all[code] = navBinding(mapping, data);
			if (Object.keys(all).length) sections[LayerModel.SECTION_ALL] = all;
			for (const [os, bindings] of Object.entries(layer.platform_keys || {})) {
				const out = {};
				for (const [code, mapping] of Object.entries(bindings))
					out[code] = navBinding(mapping, data);
				if (Object.keys(out).length) sections[os] = out;
			}
		}
		const layers = Object.keys(sections).length ? { [data.layer]: sections } : {};
		return LayerModel.serialize({ layers }, data);
	}

	return {
		SourceIOError,
		NAV_LAYER,
		LEVEL_LAYERS,
		parse,
		serialize,
		check,
		create,
		isPreserved,
		importKeylayout,
		exportKeylayout,
		capabilities,
		identifierFrom,
		convertImport,
		approximateImport,
		fillSources,
		startFrom,
		startFromDocument,
		windowsDlls,
		windowsImages,
		windowsPackage,
		checkSetupStub,
		sha256Hex,
		fillLayer,
		keylayoutFile,
		macosBundleArchive,
		macosDownload,
		xkbArchive,
		klcFile,
		installPayload,
		emulationTable,
		withNavLayer,
		navLayerFile,
		base64,
		fnv1a32,
		NAV_FILE_SOURCE,
		NAV_FILE_HASH
	};
})();

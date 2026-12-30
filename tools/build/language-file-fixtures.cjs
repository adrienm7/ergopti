// tools/build/language-file-fixtures.cjs

/**
 * ==============================================================================
 * MODULE: Small Language Files For The Shared Cases
 * DESCRIPTION:
 * The files, the catalogs and the keys that the shared cases are made of
 * (make-language-file-cases.cjs). The keys are new for each run and forgotten.
 * ==============================================================================
 */

'use strict';

const Catalog = require('../lib/language-file-catalog.cjs');
const Signature = require('./update-asset-signature.cjs');

const policy = Catalog.loadPolicy();
const keys = Signature.generateKeyPair();
const stranger = Signature.generateKeyPair();
/** A small file of a slot, whose content says which one it is. */
function file(kind, language, text, sequence, format = 1) {
	const { parts } = policy.kinds[kind];
	const content = Catalog.join(parts.map((part) => `${part} ${text}\n`));
	const packed = Catalog.pack(content);
	const sha256 = Catalog.digestOf(packed);
	return {
		packed,
		entry: {
			kind,
			language,
			format,
			date: '2026-12-29',
			release: `${policy.release}${sequence}`,
			file: Catalog.nameOf({ kind, language, format, sha256 }),
			bytes: packed.length,
			unpacked: content.length,
			sha256,
			content: Catalog.digestOf(content)
		}
	};
}

const F = {
	frOld: file('words', 'fr', 'fr first', 1),
	frNew: file('words', 'fr', 'fr second', 2),
	frNext: file('words', 'fr', 'fr of a format to come', 2, 2),
	en: file('words', 'en', 'en', 1),
	rules: file('hotstrings', 'fr', 'fr', 1),
	emojis: file('emoji-names', 'all', 'all', 1),
	layouts: file('layouts', 'all', 'all', 1)
};
const MODEL = {
	kind: 'model',
	language: 'fr',
	format: 7,
	bytes: 5_000_000_000,
	needs: { memory: 8_000_000_000 }
};
const catalog = (sequence, files, more = {}) => ({
	format: policy.catalog.format,
	sequence,
	published: '2026-12-29T20:00:00Z',
	files: files.map((one) => one?.entry ?? one),
	...more
});
const sealed = (value, pem = keys.privateKeyPem) =>
	Catalog.seal(policy, value, pem).toString('utf8');
/** The text signed as it is, whatever it holds. */
function sealedText(text, header = policy.catalog.record_header) {
	const record = Signature.canonicalRecord(
		header,
		policy.catalog.file,
		Buffer.byteLength(text),
		Catalog.digestOf(Buffer.from(text))
	);
	return `${Signature.signRecord(keys.privateKeyPem, record)}\n${text}`;
}

const first = catalog(1, [F.frOld, F.en]);
const second = catalog(2, [F.frNew, F.en]);
const SIGNED = { first: sealed(first), second: sealed(second) };
const name = (one) => one.entry.file;

module.exports = {
	F,
	MODEL,
	SIGNED,
	catalog,
	file,
	first,
	keys,
	name,
	policy,
	second,
	sealed,
	sealedText,
	stranger
};

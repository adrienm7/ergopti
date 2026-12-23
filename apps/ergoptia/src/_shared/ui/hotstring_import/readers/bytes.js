// _shared/ui/hotstring_import/readers/bytes.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — Bytes to Text
 * DESCRIPTION:
 * Decodes the bytes of an export as text, whatever the encoding its tool
 * wrote, and tells an archive from a plain file.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_PARTS */
(function (parts) {
	'use strict';

	/**
	 * Decodes bytes as text: UTF-8 with or without its mark, UTF-16 by its mark.
	 * A byte sequence that is not UTF-8 is read as Windows-1252, the encoding of
	 * the older Windows expanders' exports, and the caller is told.
	 * @param {Uint8Array} bytes - The bytes.
	 * @returns {{text: string, replaced: boolean}} The text.
	 */
	function decodeText(bytes) {
		if (bytes.length >= 2 && bytes[0] === 0xff && bytes[1] === 0xfe)
			return { text: new TextDecoder('utf-16le').decode(bytes.subarray(2)), replaced: false };
		if (bytes.length >= 2 && bytes[0] === 0xfe && bytes[1] === 0xff)
			return { text: new TextDecoder('utf-16be').decode(bytes.subarray(2)), replaced: false };
		const body =
			bytes.length >= 3 && bytes[0] === 0xef && bytes[1] === 0xbb && bytes[2] === 0xbf
				? bytes.subarray(3)
				: bytes;
		try {
			return { text: new TextDecoder('utf-8', { fatal: true }).decode(body), replaced: false };
		} catch (_) {
			return { text: new TextDecoder('windows-1252').decode(body), replaced: true };
		}
	}

	const ZIP_MAGIC = [0x50, 0x4b, 0x03, 0x04];

	function isZip(bytes) {
		return ZIP_MAGIC.every((value, index) => bytes[index] === value);
	}

	Object.assign(parts, { decodeText, isZip });
})(HOTSTRING_IMPORT_PARTS);

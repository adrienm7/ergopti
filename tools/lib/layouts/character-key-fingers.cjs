// tools/lib/layouts/character-key-fingers.cjs

/**
 * ==============================================================================
 * MODULE: Fingers Of The Character Keys
 * DESCRIPTION:
 * Joins the finger table (azerty.json, by Apple ISO keycode) to the physical-key
 * registry (physical_keys.json), so every system reads the same finger for the
 * same key whatever number it gives that key.
 * ==============================================================================
 */
'use strict';

/**
 * Lists the keys that write a character, with the finger that types them.
 *
 * A key writes a character when the registry says a layout decides what it sends:
 * no layout-independent name to send, in the alphanumeric block. The keys only
 * Japanese and Brazilian boards have are in no finger table and are left out.
 * @param {object} fingerTable Parsed azerty.json.
 * @param {object} registry Parsed physical_keys.json.
 * @returns {{code: string, record: object, kc: number, finger: string}[]} Keys in registry order.
 */
function characterKeyFingers(fingerTable, registry) {
	const byKeycode = new Map(fingerTable.keys.map((entry) => [entry.kc, entry.finger]));
	const keys = [];
	for (const [code, record] of Object.entries(registry.keys)) {
		if (record.kind !== 'key' || record.group !== 'alphanumeric' || record.ahk_send !== null)
			continue;
		// The finger table describes an ISO board, where macOS swaps two keys.
		const kc = record.macos_iso?.hs ?? record.hs;
		const finger = byKeycode.get(kc);
		if (finger) keys.push({ code, record, kc, finger });
		else if (record.geometry?.iso)
			throw new Error(`azerty.json: ${code} (keycode ${kc}) has no finger.`);
	}
	return keys;
}

module.exports = { characterKeyFingers };

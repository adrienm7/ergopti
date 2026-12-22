// tools/test/lib/i18n-dynamic-keys/import.cjs

/**
 * ==============================================================================
 * MODULE: Import Dialog Key Families
 * DESCRIPTION:
 * The run-time key families of the « import from another application » dialog
 * (hotstring_import/wizard/): each is read from the closed codes its shared
 * readers report, or from the named columns and choices of the dialog itself.
 * ==============================================================================
 */

'use strict';

const ctx = require('./context.cjs');

const IMPORT = ctx.repoRel('ergoptia.shared', 'ui/hotstring_import/');
const GROUP = IMPORT + 'wizard/group_parts.js';
const ROWS = IMPORT + 'wizard/rows.js';
const ADVICE = IMPORT + 'wizard/advice.js';
const REMAPS = IMPORT + 'wizard/remaps.js';
const IMPORT_CODES = IMPORT + 'core/vocabulary.js';
const REMAP_CODES = ctx.repoRel('ergoptia.shared', 'ui/remap_import/core/vocabulary.js');

module.exports = [
	{
		prefix: 'import.skip.',
		files: [GROUP],
		source: 'the SKIP codes of the hotstring import core',
		keys: () => ctx.keysOf('import.skip.', Object.values(ctx.literal(IMPORT_CODES, 'SKIP')))
	},
	{
		prefix: 'import.warn.',
		files: [GROUP],
		source: 'the WARN codes of the hotstring import core',
		keys: () => ctx.keysOf('import.warn.', Object.values(ctx.literal(IMPORT_CODES, 'WARN')))
	},
	{
		prefix: 'import.lookalike.',
		files: [ROWS],
		source: 'the LOOKALIKE codes of the hotstring import core',
		keys: () =>
			ctx.keysOf('import.lookalike.', Object.values(ctx.literal(IMPORT_CODES, 'LOOKALIKE')))
	},
	{
		prefix: 'import.advice.',
		files: [ADVICE],
		source: 'the ADVICE codes of the hotstring import core',
		keys: () => ctx.keysOf('import.advice.', Object.values(ctx.literal(IMPORT_CODES, 'ADVICE')))
	},
	{
		prefix: 'import.status.',
		files: [ROWS],
		source: 'the row STATUS values of the hotstring import core',
		keys: () => ctx.keysOf('import.status.', Object.values(ctx.literal(IMPORT_CODES, 'STATUS')))
	},
	{
		prefix: 'import.col.',
		files: [ROWS],
		source: 'the preview columns of the import dialog (ROW_COLUMNS)',
		keys: () => ctx.keysOf('import.col.', ctx.literal(ROWS, 'ROW_COLUMNS'))
	},
	{
		prefix: 'import.resolution.',
		files: [ROWS],
		source: 'the RESOLUTION values of the hotstring import core',
		keys: () =>
			ctx.keysOf('import.resolution.', Object.values(ctx.literal(IMPORT_CODES, 'RESOLUTION')))
	},
	{
		prefix: 'import.remap.col.',
		files: [REMAPS],
		source: 'the remap report columns of the import dialog (REMAP_COLUMNS)',
		keys: () => ctx.keysOf('import.remap.col.', ctx.literal(REMAPS, 'REMAP_COLUMNS'))
	},
	{
		prefix: 'import.remap_kind.',
		files: [REMAPS],
		source: 'the KIND values of the remap import core',
		keys: () => ctx.keysOf('import.remap_kind.', Object.values(ctx.literal(REMAP_CODES, 'KIND')))
	},
	{
		prefix: 'import.remap_reason.',
		files: [REMAPS],
		source: 'the REASON codes of the remap import core',
		keys: () =>
			ctx.keysOf('import.remap_reason.', Object.values(ctx.literal(REMAP_CODES, 'REASON')))
	}
];

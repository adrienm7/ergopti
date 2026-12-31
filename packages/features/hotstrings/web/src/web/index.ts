// packages/features/hotstrings/web/src/web/index.ts

/**
 * The public entry of @ergopti/hotstrings-web: types, TOML files,
 * placeholders, matcher, Backspace undo, typography and the editor model. The Svelte
 * editor is its own entry: `@ergopti/hotstrings-web/HotstringEditor.svelte`.
 */

export type { ExpandMode, Expansion, Hotstring, TerminatorMode } from './types.js';
export {
	FORMAT_V2,
	parseHotstrings,
	quoteTomlString,
	serializeHotstrings,
	type HotstringFileError,
	type ParsedHotstrings
} from './toml.js';
export {
	expandOutput,
	formatDate,
	type ExpandedOutput,
	type PlaceholderContext
} from './placeholders.js';
export { foldCase, lowerCase } from './casing.js';
export {
	DEFAULT_MAGIC_KEY,
	DEFAULT_TERMINATORS,
	HotstringMatcher,
	isWordChar,
	type MatcherOptions
} from './matcher.js';
export { TypographyEngine } from './typography.js';
export type {
	TypographyData,
	TypographyEdit,
	TypographyProfile,
	TypographySettings
} from './typography_types.js';
export { DEFAULT_UNDO_WINDOW_MS, ExpansionUndo, type UndoEdit, type UndoRecord } from './undo.js';
export {
	DEFAULT_LABELS,
	emptyDraft,
	errorLabel,
	exportToml,
	importToml,
	normalizeDraft,
	parseTags,
	problemLabel,
	removeAt,
	saveDraft,
	validateDraft,
	type DraftProblem,
	type EditorLabels,
	type HotstringEditorProps,
	type ImportResult
} from './editor_model.js';

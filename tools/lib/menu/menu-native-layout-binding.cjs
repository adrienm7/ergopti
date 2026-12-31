// tools/lib/menu/menu-native-layout-binding.cjs

'use strict';
const { scriptTokens } = require('../drivers/script-source.cjs');
const { COMMAND } = require('../_generated/config_keys.cjs');

/** Finite necessary Layout-owner evidence; it does not certify native TIS execution. */
function nativeLayoutTemplatePublication(source, section, definition, ownership) {
	if (typeof source !== 'string' || !Array.isArray(definition) || definition.length === 0)
		return false;
	const lex = (text) => {
		const tokens = scriptTokens(text, '.lua'),
			stack = [],
			scopes = [],
			closes = new Map();
		let awaitingDo = 0;
		for (let i = 0; i < tokens.length; i++) {
			scopes[i] = stack.length;
			const token = tokens[i];
			if (token.kind !== 'identifier' || ['.', ':'].includes(tokens[i - 1]?.value)) continue;
			if (['function', 'if', 'for', 'while', 'repeat'].includes(token.value)) {
				stack.push({ word: token.value, at: i });
				if (['for', 'while'].includes(token.value)) awaitingDo++;
			} else if (token.value === 'do') {
				if (awaitingDo) awaitingDo--;
				else stack.push({ word: 'do', at: i });
			} else if (token.value === 'end' || token.value === 'until') {
				const block = stack.pop();
				if (!block || (token.value === 'until') !== (block.word === 'repeat')) return null;
				closes.set(block.at, i);
			}
		}
		return stack.length ? null : { text, tokens, scopes, closes };
	};
	const positions = (unit, text) => {
		if (!unit) return [];
		const wanted = scriptTokens(text, '.lua'),
			found = [];
		for (let at = 0; at < unit.tokens.length; at++) {
			if (['.', ':'].includes(unit.tokens[at - 1]?.value)) continue;
			if (
				wanted.every((token, offset) => {
					const actual = unit.tokens[at + offset];
					return (
						actual?.kind === token.kind &&
						actual.value === token.value &&
						(token.kind !== 'string' ||
							unit.text.slice(actual.start, actual.end) === text.slice(token.start, token.end))
					);
				})
			)
				found.push(at);
		}
		return found;
	};
	const bodyOf = (unit, signature) => {
		const found = positions(unit, signature);
		if (found.length !== 1 || unit.scopes[found[0]] !== 0) return null;
		const start = found[0],
			count = scriptTokens(signature, '.lua').length;
		const functionAt = unit.tokens.findIndex(
			(token, at) => at >= start && at < start + count && token.value === 'function'
		);
		// lex() refused every text whose blocks do not balance: this function has its end.
		const end = unit.closes.get(functionAt);
		return lex(unit.text.slice(unit.tokens[start + count - 1].end, unit.tokens[end].start));
	};
	const body = (signature) => bodyOf(lex(source), signature);
	const one = (unit, statement) => positions(unit, statement).length === 1;
	const ordered = (unit, statements) => {
		let previous = -1;
		for (const statement of statements) {
			const found = positions(unit, statement);
			if (found.length !== 1 || found[0] <= previous) return false;
			previous = found[0];
		}
		return true;
	};
	if (
		section === 'layout_native_record_choice' &&
		(definition.length !== 1 || definition[0].caption_getter !== 'layout_native_caption')
	)
		return false;
	const helper = body('local function layout_declared_row(section, commands, getters, children)');
	const expected = lex(`local renderer = require("menu.engine.manifest_menu")
		local rows = type(renderer.template_rows) == "function"
			and renderer.template_rows(section, commands or {}, getters or {}, children or {}) or nil
		if type(rows) ~= "table" or #rows ~= 1 then return nil end
		return rows[1]`);
	if (
		!helper ||
		!expected ||
		helper.tokens.length !== expected.tokens.length ||
		!helper.tokens.every(
			(token, at) =>
				token.kind === expected.tokens[at].kind && token.value === expected.tokens[at].value
		)
	)
		return false;
	const whole = lex(source);
	if (
		positions(whole, 'local require').length ||
		positions(whole, 'require =').length ||
		positions(whole, 'local pcall').length ||
		positions(whole, 'pcall =').length ||
		['layout_declared_row', 'layout_native_choice'].some(
			(name) =>
				positions(whole, 'local function ' + name).length !== 1 ||
				positions(whole, name + ' =').length
		)
	)
		return false;
	const build = body('function M.build(ctx)');
	if (
		!build ||
		positions(
			build,
			'local ok_mm, ManifestMenu = pcall(require, "menu.engine.manifest_menu")'
		).filter((at) => build.scopes[at] === 0).length !== 1 ||
		positions(build, 'ManifestMenu =').filter((at) => build.scopes[at] === 0).length !== 1 ||
		!one(
			build,
			`if not ok_mm or type(ManifestMenu.build) ~= "function" then
			Logger.error(LOG, "Manifest renderer unavailable — the layout list is not rendered.")
			return nil
		end`
		)
	)
		return false;
	if (
		['layout_declared_row', 'layout_native_choice'].some(
			(name) => positions(build, 'local ' + name).length || positions(build, name + ' =').length
		)
	)
		return false;
	if (
		!ordered(build, [
			'local active_rows = active_layout_rows()',
			'local submenu = ManifestMenu.build("layout_menu", "Layout", nil, group_builders, render_ctx, {',
			'return ManifestMenu.group_row("layout_native_parent", "layout_parent_content", submenu, {})'
		])
	)
		return false;
	if (
		!one(build, '["active_layouts"] = function() return active_rows end') ||
		!one(build, '["layout_switching"] = function() return switching_rows end')
	)
		return false;
	// A census credit additionally proves the actual callable/data owner. The
	// original publication predicate remains unchanged for its existing callers.
	if (ownership !== undefined) {
		if (!['behavior', 'inert'].includes(ownership)) return false;
		const exact = (unit, text) => {
			const expected = lex(text);
			return (
				unit &&
				expected &&
				unit.tokens.length === expected.tokens.length &&
				unit.tokens.every(
					(token, at) =>
						token.kind === expected.tokens[at].kind &&
						token.value === expected.tokens[at].value &&
						(token.kind !== 'string' ||
							unit.text.slice(token.start, token.end) ===
								text.slice(expected.tokens[at].start, expected.tokens[at].end))
				)
			);
		};
		const localPort = (name, declaration) =>
			one(whole, declaration) &&
			positions(whole, 'local ' + name).length === 1 &&
			positions(whole, name + ' =').length === 1;
		if (
			positions(whole, 'local layout_declared_row').length ||
			positions(whole, 'local layout_native_choice').length
		)
			return false;
		// No inert Layout row remains: every declared one is a native choice.
		if (ownership !== 'behavior' || section !== 'layout_native_record_choice') return false;
		const deferred = body('local function defer_tis_call(fn)');
		if (
			!localPort(
				'input_sources',
				'local input_sources = require("layouts.engine.input_sources")'
			) ||
			!localPort(
				'DeferredWork',
				'local DeferredWork = require("core.timing.engine.deferred_work")'
			) ||
			positions(whole, 'local function defer_tis_call').length !== 1 ||
			positions(whole, 'defer_tis_call =').length ||
			positions(whole, 'local defer_tis_call').length ||
			positions(whole, 'DeferredWork.after =').length ||
			!exact(
				deferred,
				`if type(fn) ~= "function" then return false end
			return DeferredWork.after(TIS_CALL_DELAY, fn, "menu_keyboard_layout.tis_call")`
			)
		)
			return false;
		const choice = body('local function layout_native_choice(caption, selected, ready, callback)');
		const active = bodyOf(build, 'local function active_layout_rows()');
		const switching = bodyOf(build, 'local function build_layout_switching_rows()');
		const picker = bodyOf(switching, 'local function picker(current_id, on_pick)');
		if (
			!localPort(
				'set_input_source_async',
				'local set_input_source_async = input_sources.set_input_source_async'
			) ||
			!exact(
				choice,
				`return layout_declared_row("layout_native_record_choice", { layout_native_select = callback }, {
				layout_native_caption = function() return caption end,
				layout_native_selected = function() return selected == true end,
				layout_native_ready = function() return ready == true end,
			})`
			) ||
			!one(
				active,
				`local row = layout_native_choice(row_label, r.selected, not r.selected, function()
				defer_tis_call(function()
					set_input_source_async(target_localised, target_kl_name, function()
						schedule_menu_refresh(update_menu)
					end)
				end)
			end)`
			) ||
			!one(
				picker,
				`local row = layout_native_choice(display_for_record(record), current_id == id, true, function()
				local retained = declared_rows()
				if type(retained) ~= "table" or #retained ~= #native_rows + 2 then return false end
				return on_pick(id)
			end)`
			)
		)
			return false;
		for (const [rows, current, field] of [
			['pause_rows', 'cur_pause', 'layout_on_pause'],
			['resume_rows', 'cur_resume', 'layout_on_resume']
		]) {
			if (
				!one(
					switching,
					`${rows} = picker(${current}, function(id)
				if not parents_present() then return false end
				state.${field} = id
				if save_prefs and save_prefs() ~= true then return false end
				if update_menu then update_menu() end
			end)`
				)
			)
				return false;
		}
	}

	const choice = body('local function layout_native_choice(caption, selected, ready, callback)');
	if (section === 'layout_native_parent')
		return (
			definition.length === 1 &&
			definition[0].type === 'group' &&
			definition[0].id === 'layout_parent_content'
		);
	if (section === 'layout_native_record_choice') {
		const active = bodyOf(build, 'local function active_layout_rows()');
		const switching = bodyOf(build, 'local function build_layout_switching_rows()');
		const picker = bodyOf(switching, 'local function picker(current_id, on_pick)');
		return (
			definition.length === 1 &&
			definition[0].type === 'check' &&
			definition[0].id === COMMAND.LAYOUT_NATIVE_SELECT &&
			definition[0].caption_source === 'native' &&
			require('node:util').isDeepStrictEqual(definition[0].checked_when, [
				'layout_native_selected'
			]) &&
			require('node:util').isDeepStrictEqual(definition[0].disabled_when, [
				'layout_native_ready'
			]) &&
			ordered(choice, [
				'return layout_declared_row("layout_native_record_choice", { layout_native_select = callback }, {',
				'layout_native_caption = function() return caption end',
				'layout_native_selected = function() return selected == true end',
				'layout_native_ready = function() return ready == true end'
			]) &&
			ordered(active, [
				'local row = layout_native_choice(row_label, r.selected, not r.selected, function()',
				'rows[#rows + 1] = row'
			]) &&
			positions(active, 'return rows').filter((at) => active.scopes[at] === 0).length === 1 &&
			ordered(picker, [
				'local row = layout_native_choice(display_for_record(record), current_id == id, true, function()',
				'native_rows[#native_rows + 1] = row',
				'local rows = declared_rows()'
			]) &&
			positions(picker, 'return rows').filter((at) => picker.scopes[at] === 0).length === 1
		);
	}
	return false;
}

/** Exact canonical row ownership through the actual finite Layout publication route. */
function nativeLayoutRowOwnership(
	source,
	extension,
	platform,
	section,
	row,
	definition,
	captionFormat,
	ownership
) {
	if (
		typeof source !== 'string' ||
		!source.includes('layout_declared_row') ||
		extension !== '.lua' ||
		platform !== 'hs' ||
		!['behavior', 'inert'].includes(ownership) ||
		!Array.isArray(definition) ||
		definition.length !== 1 ||
		definition[0] !== row ||
		!row ||
		typeof row !== 'object' ||
		Array.isArray(row) ||
		!Array.isArray(row.platforms) ||
		row.platforms.length !== 1 ||
		row.platforms[0] !== platform ||
		row.unavailable !== 'hide' ||
		typeof row.id !== 'string' ||
		row.id === '' ||
		typeof captionFormat !== 'function' ||
		['command', 'action', 'callback', 'handler', 'provider'].some((field) =>
			Object.hasOwn(row, field)
		) ||
		!(ownership === 'behavior'
			? ['command', 'check'].includes(row.type)
			: ['label', 'section_header'].includes(row.type))
	)
		return false;
	const fields =
		ownership === 'inert'
			? ['type', 'id', 'i18n', 'platforms', 'unavailable', 'caption_getter', 'caption_getters']
			: [
					'type',
					'id',
					'i18n',
					'platforms',
					'unavailable',
					'caption_getter',
					'caption_getters',
					'caption_source',
					'checked_when',
					'disabled_when'
				];
	if (
		Object.keys(row).some((field) => !fields.includes(field)) ||
		(row.type === 'command' &&
			(Object.hasOwn(row, 'checked_when') || Object.hasOwn(row, 'disabled_when')))
	)
		return false;
	try {
		require('./menu-row-availability.cjs').validateChildTemplates(
			{ [section]: definition },
			captionFormat
		);
	} catch {
		return false;
	}
	return nativeLayoutTemplatePublication(source, section, definition, ownership);
}

module.exports = { nativeLayoutTemplatePublication, nativeLayoutRowOwnership };

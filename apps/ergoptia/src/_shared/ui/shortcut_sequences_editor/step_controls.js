// _shared/ui/shortcut_sequences_editor/step_controls.js

/**
 * ==============================================================================
 * MODULE: Shortcut Sequence Step Controls
 * DESCRIPTION:
 * The check boxes and the list that compose one step of a trigger without
 * pressing it: one box per modifier of the host's keyboard, one list of keys.
 * The composer and the leader setting draw the same controls. A release of two
 * keys has two lists of physical keys instead.
 * ==============================================================================
 */

'use strict';
{
	const { DATA, parseStep } = window.ShortcutSequences;
	const { page, t, roleLabel, keyLabel, physicalLabel, make, option, fill } =
		window.ShortcutSequenceWords;
	const el = (id) => document.getElementById(id);

	/**
	 * The controls of one step: its modifiers and its key.
	 * @param {HTMLElement} box The fieldset to fill.
	 * @param {string} id
	 * @param {string} legend
	 * @param {string} emptyKey The text of « no key ».
	 * @param {string|null} step The step shown.
	 * @param {function()} onChange
	 */
	function drawStep(box, id, legend, emptyKey, step, onChange) {
		// No step parses as a refusal, which names no role and no key.
		const part = parseStep(step);
		const roles = Object.keys(DATA.role_keys[page.state.platform]);
		const key = make('select', { id: id + '-key' }, [
			option('', emptyKey, !part.key),
			...DATA.keys.map((name) => option(name, keyLabel(name), name === part.key))
		]);
		key.addEventListener('change', onChange);
		fill(box, [
			make('legend', { textContent: legend }),
			make(
				'p',
				{ className: 'row' },
				roles.map((role) => {
					const box = make('input', {
						type: 'checkbox',
						id: `${id}-${role}`,
						checked: (part.roles || []).includes(role)
					});
					box.addEventListener('change', onChange);
					return make('span', { className: 'check' }, [
						box,
						make('label', { for: box.id, textContent: roleLabel(role) })
					]);
				})
			),
			make('p', { className: 'field' }, [
				make('label', { for: key.id, textContent: t('keyviz.key') }),
				key
			])
		]);
	}

	/** The step a set of controls composes, '' for none. */
	function readStep(id) {
		const roles = Object.keys(DATA.role_keys[page.state.platform]).filter(
			(role) => el(`${id}-${role}`).checked
		);
		return [...roles, el(id + '-key').value].filter((token) => token !== '').join('_');
	}

	/**
	 * The two lists of a release: the keys pressed together, in any order.
	 * @param {HTMLElement} list The list of steps to fill.
	 * @param {function()} onChange
	 */
	function drawReleaseKeys(list, onChange) {
		fill(
			list,
			[0, 1].map((index) => {
				const key = make(
					'select',
					{ id: 'release-' + index },
					DATA.release_keys.map((name, rank) => option(name, physicalLabel(name), rank === index))
				);
				key.addEventListener('change', onChange);
				return make('li', { className: 'field' }, [
					make('label', { for: key.id, textContent: `${t('keyviz.key')} ${index + 1}` }),
					key
				]);
			})
		);
	}

	/** The keys the two lists name, in the order a trigger writes them. */
	function readReleaseKeys() {
		const chosen = [0, 1].map((index) => el('release-' + index).value);
		return DATA.release_keys.filter((name) => chosen.includes(name));
	}

	window.ShortcutSequenceStep = { drawStep, readStep, drawReleaseKeys, readReleaseKeys };
}

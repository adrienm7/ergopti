// _shared/ui/shortcut_sequences_editor/step_controls.js

/**
 * ==============================================================================
 * MODULE: Shortcut Sequence Step Controls
 * DESCRIPTION:
 * The check boxes and the list that compose one step of a trigger without
 * pressing it: one box per modifier of the host's keyboard, one list of keys.
 * The composer and the leader setting draw the same controls.
 * ==============================================================================
 */

'use strict';
{
	const { DATA, parseStep } = window.ShortcutSequences;
	const { page, t, roleLabel, keyLabel, make, option, fill } = window.ShortcutSequenceWords;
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
		const part = step ? parseStep(step) : {};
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

	window.ShortcutSequenceStep = { drawStep, readStep };
}

// _shared/ui/user_workflows/step_value.js

/**
 * ==============================================================================
 * MODULE: Values of the Workflow Editor's Action Steps
 * DESCRIPTION:
 * The control that sets the value a run_action step gives to its action. The
 * page edits two kinds itself, because it knows more than a prompt does: the
 * workflow to run (the ones being edited, saved or not) and a program (its path
 * and its literal arguments). Every other kind is asked by the host, with the
 * prompt a binding of the same action uses, so there is one editor per kind.
 *
 * FEATURES & RATIONALE:
 * 1. What a step stores is shown in full (a command, a program, a menu path):
 *    the user reads here what an imported workflow asks them to approve.
 * 2. An imported workflow whose id is taken gets a new one, and the steps of
 *    the same file that run it follow, so they never run a workflow the user
 *    already had under that id.
 * ==============================================================================
 */

(function () {
	/** The step fields that hold steps, with the part of a step path each adds. */
	const BRANCHES = { then: 'then.', else: 'else.', steps: '' };

	/**
	 * Visits every step of a list and of its nested lists.
	 * @param {Array<object>} steps
	 * @param {(step: object, path: string) => void} visit Given the dotted path the runner reports.
	 * @param {string} [prefix]
	 */
	function eachStep(steps, visit, prefix = '') {
		steps.forEach((step, index) => {
			const path = prefix + (index + 1);
			visit(step, path);
			for (const [branch, part] of Object.entries(BRANCHES))
				if (step[branch]) eachStep(step[branch], visit, path + '.' + part);
		});
	}

	/**
	 * The kind of value the action of a step takes.
	 * @param {object} step
	 * @param {Array<object>} actions The host's actions { id, label, parameter }.
	 * @returns {string|undefined} undefined when the action takes none or is not of this system.
	 */
	function kindOf(step, actions) {
		const action = actions.find((candidate) => candidate.id === step.action);
		return action ? action.parameter : undefined;
	}

	/**
	 * The first step whose action still needs its value.
	 * @param {Array<object>} steps
	 * @param {Array<object>} actions
	 * @returns {string|null} Its dotted path.
	 */
	function missing(steps, actions) {
		let found = null;
		eachStep(steps, (step, path) => {
			if (
				found === null &&
				step.kind === 'run_action' &&
				step.parameter === undefined &&
				kindOf(step, actions)
			)
				found = path;
		});
		return found;
	}

	/**
	 * Points the steps that run a renamed workflow at its new id.
	 * @param {Array<object>} workflows Edited in place.
	 * @param {Map<string, string>} renamed Old id to new id.
	 * @param {string} workflowAction The action that runs a workflow (steps.json).
	 */
	function follow(workflows, renamed, workflowAction) {
		for (const workflow of workflows)
			eachStep(workflow.steps, (step) => {
				if (step.action === workflowAction && renamed.has(step.parameter))
					step.parameter = renamed.get(step.parameter);
			});
	}

	/**
	 * What a stored value reads as: the text of a command, the name of a
	 * shortcut, the path of a menu row, else the value itself.
	 * @param {string} kind
	 * @param {string} value
	 * @param {Array<object>} menuItems The host's tray rows { value, label }.
	 * @returns {string}
	 */
	function describe(kind, value, menuItems) {
		if (kind === 'menu_item') {
			const [row, mode] = value.split(/:(?=(?:on|off|toggle)$)/);
			const item = menuItems.find((candidate) => candidate.value === row);
			return item ? item.label + (mode ? ' : ' + mode : '') : value;
		}
		if (kind !== 'command' && kind !== 'apple_shortcut') return value;
		try {
			const fields = JSON.parse(value);
			return fields.command || fields.name || value;
		} catch {
			return value;
		}
	}

	/**
	 * A labelled row of the editor.
	 * @param {string} text
	 * @param {HTMLElement} control
	 * @param {string} id
	 * @returns {HTMLElement}
	 */
	function labelled(text, control, id) {
		const row = document.createElement('p');
		row.className = 'field';
		const label = document.createElement('label');
		label.htmlFor = id;
		label.textContent = text;
		control.id = id;
		row.append(label, control);
		return row;
	}

	/**
	 * The select of the workflow a step runs. A stored one the document no longer
	 * holds stays listed under its id, so opening the editor rewrites nothing.
	 */
	function workflowControl(step, id, page) {
		const control = document.createElement('select');
		const choices = page.workflows.map((workflow) => [workflow.id, workflow.name]);
		if (step.parameter === undefined)
			choices.unshift(['', page.translate('workflows.editor.none')]);
		else if (!choices.some(([value]) => value === step.parameter))
			choices.unshift([step.parameter, step.parameter]);
		for (const [value, label] of choices) {
			const option = document.createElement('option');
			option.value = value;
			option.textContent = label;
			control.appendChild(option);
		}
		control.value = step.parameter || '';
		control.addEventListener('change', () => page.changed(step, control.value));
		return labelled(page.translate('workflows.field.parameter'), control, id);
	}

	// What is typed for a program that is not valid yet, by step: the editor is
	// drawn again on every change around it, and must not lose it.
	const drafts = new WeakMap();

	/** The path and the arguments of the program a step runs, stored once both are valid. */
	function programControl(step, id, page) {
		const stored =
			drafts.get(step) || ProgramParameter.parse(step.parameter || '', page.executableSyntax);
		const box = document.createElement('fieldset');
		box.className = 'nested';
		const legend = document.createElement('legend');
		legend.textContent = page.translate('workflows.field.parameter');
		const executable = document.createElement('input');
		executable.type = 'text';
		executable.spellcheck = false;
		executable.value = stored ? stored.executable : '';
		const lines = document.createElement('textarea');
		lines.rows = 2;
		lines.spellcheck = false;
		lines.value = stored ? stored.arguments.join('\n') : '';
		const store = () => {
			const list = lines.value === '' ? [] : lines.value.split('\n');
			const value = ProgramParameter.encode(executable.value, list, page.executableSyntax);
			if (value === null) drafts.set(step, { executable: executable.value, arguments: list });
			else drafts.delete(step);
			page.changed(step, value || '');
		};
		executable.addEventListener('change', store);
		lines.addEventListener('change', store);
		box.append(
			legend,
			labelled(page.translate('workflows.editor.program_path'), executable, id),
			labelled(page.translate('workflows.editor.program_arguments'), lines, id + '-arguments')
		);
		return box;
	}

	/** The value the host's own prompt sets, shown in full beside its button. */
	function promptedControl(step, id, page, kind) {
		const shown = document.createElement('output');
		shown.textContent =
			step.parameter === undefined
				? page.translate('workflows.editor.no_value')
				: describe(kind, step.parameter, page.menuItems);
		const row = labelled(page.translate('workflows.field.parameter'), shown, id);
		const choose = document.createElement('button');
		choose.type = 'button';
		choose.id = id + '-choose';
		choose.textContent = page.translate('workflows.editor.choose_value');
		choose.setAttribute('aria-describedby', id);
		choose.addEventListener('click', () => page.ask(step, choose.id));
		row.appendChild(choose);
		return row;
	}

	/**
	 * The control of an action step's value.
	 * @param {object} step Edited through page.changed.
	 * @param {string} id The control's element id.
	 * @param {object} page {
	 *   actions, workflows (the ones the step may run), menuItems, executableSyntax,
	 *   translate(key), changed(step, value) with '' for no value, ask(step, focusId) }
	 * @returns {HTMLElement|null} null when the action takes no value.
	 */
	function control(step, id, page) {
		const kind = kindOf(step, page.actions);
		if (!kind) return null;
		if (kind === 'workflow') return workflowControl(step, id, page);
		if (kind === 'program') return programControl(step, id, page);
		return promptedControl(step, id, page, kind);
	}

	/**
	 * Adds the workflows of an imported file to the document, stamped « import ».
	 * @param {Array<object>} own The document's workflows, edited in place.
	 * @param {Array<object>} imported
	 * @param {() => string} newId An id the document does not hold yet.
	 * @param {string} workflowAction The action that runs a workflow (steps.json).
	 */
	function adopt(own, imported, newId, workflowAction) {
		const used = new Set(own.map((workflow) => workflow.id));
		const renamed = new Map();
		for (const workflow of imported) {
			if (used.has(workflow.id)) {
				const id = newId();
				renamed.set(workflow.id, id);
				workflow.id = id;
			}
			workflow.origin = 'import';
			used.add(workflow.id);
			own.push(workflow);
		}
		follow(imported, renamed, workflowAction);
	}

	/**
	 * Whether some steps run a command or a program, which an imported workflow
	 * does only once the user approved it.
	 * @param {Array<object>} steps
	 * @param {object} catalogue Decoded steps.json.
	 * @returns {boolean}
	 */
	function needsApproval(steps, catalogue) {
		let needed = false;
		eachStep(steps, ({ kind, action }) => {
			needed ||=
				kind === 'shell' || (kind === 'run_action' && catalogue.approved_actions.includes(action));
		});
		return needed;
	}

	/**
	 * Gives the focus to the first control of a step that can take it: a disabled
	 * button takes none, and the only step of a list has Up and Down disabled.
	 * Remove is never chosen, or a second press of Enter would undo the addition.
	 * @param {HTMLElement} node The step's element.
	 * @param {string} [preferred] Selector of the button to try first.
	 */
	function focusStep(node, preferred = '.btn-up') {
		const target = [
			node.querySelector(preferred),
			node.querySelector('.btn-up'),
			node.querySelector('.btn-down'),
			node.querySelector('.step-fields').querySelector('input, select, textarea')
		].find((control) => control && !control.disabled);
		if (target) target.focus();
	}

	/**
	 * @param {object} spec A field declaration of steps.json.
	 * @param {string} name
	 * @param {Array<object>} actions The actions of the host.
	 * @returns {*} A starting value the user then edits.
	 */
	function defaultValue(spec, name, actions) {
		switch (spec.type) {
			case 'integer':
				return Math.max(spec.min, name === 'count' ? 1 : spec.min);
			case 'enum':
				return spec.values[0];
			case 'shortcut':
				return 'ctrl+a';
			case 'variable':
				return 'text';
			case 'action':
				return actions.length > 0 ? actions[0].id : 'select_all';
			case 'steps':
				return [];
			case 'target':
				return { type: 'text', text: '' };
			case 'condition':
				return { type: 'app_front', app: '' };
			default:
				return '';
		}
	}

	/**
	 * Whether the host's answer is still for the step that asked: the step is one
	 * of the workflow's, at any depth, and still runs the action asked about.
	 * @param {{step: object, action: string}|null} asking
	 * @param {{target: string}} result
	 * @param {{steps: Array<object>}|undefined} workflow The one being edited.
	 * @returns {boolean}
	 */
	function answers(asking, result, workflow) {
		if (result.target !== asking?.action || asking.step.action !== result.target) return false;
		let held = false;
		eachStep(workflow?.steps ?? [], (step) => {
			held ||= step === asking.step;
		});
		return held;
	}

	/** Drops what was typed for a step whose action changed. */
	const forget = (step) => drafts.delete(step);

	window.ErgoptiStepValue = {
		control,
		missing,
		adopt,
		needsApproval,
		answers,
		forget,
		focusStep,
		defaultValue
	};
})();

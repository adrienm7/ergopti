// _shared/ui/hotstring_import/wizard/reading.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import Wizard — Reading Sources
 * DESCRIPTION:
 * Reads what the user drops, picks or pastes: each file, folder or pasted text
 * is one source. A host whose web view opens no file input reads the files
 * itself and hands them over through window.importFiles.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_WIZARD_PARTS */
(function (parts) {
	'use strict';

	const { state, t } = parts;

	function onDragOver(event) {
		event.preventDefault();
		event.dataTransfer.dropEffect = 'copy';
		event.currentTarget.classList.add('over');
	}

	function onDragLeave(event) {
		event.currentTarget.classList.remove('over');
	}

	/** Reads every dropped file and folder (each folder is one source). */
	async function onDrop(event) {
		event.preventDefault();
		event.currentTarget.classList.remove('over');
		const items = [...(event.dataTransfer.items || [])].map((item) =>
			item.webkitGetAsEntry ? item.webkitGetAsEntry() : null
		);
		if (items.length && items.every(Boolean)) {
			for (const entry of items)
				await parts.addSource(entry.name, () => parts.readEntry(entry, ''));
		} else {
			for (const file of event.dataTransfer.files)
				await parts.addSource(file.name, async () => [await parts.readFile(file, file.name)]);
		}
		parts.sourcesRead();
	}

	/** A file input change: a folder pick is one source, picked files one each. */
	async function onPicked(event) {
		const files = [...event.target.files];
		if (event.target.id === 'import-folder' && files.length) {
			await parts.addSource(files[0].webkitRelativePath.split('/')[0], () =>
				Promise.all(
					files.map((file) =>
						parts.readFile(file, file.webkitRelativePath.split('/').slice(1).join('/'))
					)
				)
			);
		} else
			for (const file of files)
				await parts.addSource(file.name, async () => [await parts.readFile(file, file.name)]);
		event.target.value = '';
		parts.sourcesRead();
	}

	async function onPasted() {
		const area = document.getElementById('import-paste-text');
		if (!area.value.trim()) return;
		await parts.addSource(t('import.pasted_name'), async () => [
			{ path: 'pasted.txt', bytes: new TextEncoder().encode(area.value) }
		]);
		area.value = '';
		parts.sourcesRead();
	}

	/** Receives the files a host read for the page ({ name, data } in Base64). */
	async function onHostFiles(result) {
		if (!result || result.ok !== true) return;
		for (const file of result.files) {
			const bytes = Uint8Array.from(atob(file.data), (character) => character.charCodeAt(0));
			await parts.addSource(file.name, async () => [{ path: file.name, bytes }]);
		}
		state.unread.push(...result.unread);
		parts.sourcesRead();
	}
	window.importFiles = onHostFiles;

	Object.assign(parts, { onDragOver, onDragLeave, onDrop, onPicked, onPasted });
})(HOTSTRING_IMPORT_WIZARD_PARTS);

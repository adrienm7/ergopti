// Preload (-r) for the AutoHotkey lane: judges each mutant alone at once, without the
// batch phase before it. For a file whose open mutants all survive under many slow tests:
// with an empty cache the batch puts them in one process, on one core, and a survivor of
// the batch is judged a second time anyway. Same tests, stages and confirmed kills.
'use strict';
const { AhkLane } = require(`${process.cwd()}/tools/mutation/ahk-lane.cjs`);
if (typeof AhkLane.prototype.settle !== 'function') throw new Error('AhkLane.settle is gone: read the lane again');
AhkLane.prototype.settle = async () => {};

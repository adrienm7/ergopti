--- tests/support/menu/ui/program_parameter_world_mut.lua

--- ==============================================================================
--- MODULE: Private Program Parameter World
--- DESCRIPTION:
--- A model of the preference, checkpoint, gesture and file owners the program
--- parameter transaction drives. Every mutating call is journaled and can be
--- told to refuse, to raise, or to change foreign state once it ran.
---
--- FEATURES & RATIONALE:
--- 1. Real Text: sources are small TOML documents, so the durable proof runs the
---    real codec over what the model « wrote ».
--- 2. Foreign Readings: `interrupt` changes one value right before a numbered
---    reading, so a proof that re-reads a value is told from one that does not.
--- 3. Foreign Edits: a script's `hook` runs after its call, which is where
---    another writer would interleave; the next guard must see it.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")
local World = require("tests.support.menu.ui.transaction_world_mut")

M.PATH = "/config.toml"
M.BINDING = "tap__slot"
M.VALUE = "/private/tool"

--- Copies plain data.
local function copy(value)
	if type(value) ~= "table" then return value end
	local result = {}
	for key, child in pairs(value) do result[key] = copy(child) end
	return result
end
M.copy = copy

--- Renders one source document.
--- @param action string Assigned action.
--- @param entries table|nil Ordered `{ key, value }` action parameters.
--- @return string content
function M.document(action, entries)
	local text = '[shortcuts.tap_keys]\nslot = "' .. action .. '"\n[gestures.action_parameters]\n'
	for _, entry in ipairs(entries or {}) do text = text .. entry[1] .. ' = "' .. entry[2] .. '"\n' end
	return text
end

M.INITIAL = M.document("none")
M.ASSIGNED = M.document("run_program")
M.SAVED = M.document("run_program", { { "tap__slot__run_program", M.VALUE } })
M.UNASSIGNED = M.document("none", { { "tap__slot__run_program", M.VALUE } })

--- Installs the journal, the readings and the document writer of one world.
local function install_recording(world)
	local live = world.live
	world.journal, world.script, world.prepared, world.readings = {}, world.script or {}, {}, {}
	--- Journals one call, then acts and answers by its script.
	function world.call(entry, act)
		world.journal[#world.journal + 1] = entry
		local script = world.script[entry]
		if script and not script.always then world.script[entry] = nil end
		if script == nil or script.act then act() end
		if script == nil then return true end
		if script.hook then script.hook() end
		if script.raise ~= nil then error(script.raise, 0) end
		return script.value
	end
	--- Counts one reading, and lets a foreign change happen right before the
	--- reading `world.interrupt` names: { kind, rank, change }. `world.after_disk`
	--- is one change that happens right after the next reading of the file.
	function world.reading(kind)
		world.readings[kind] = (world.readings[kind] or 0) + 1
		local interrupt = world.interrupt
		if interrupt and interrupt[1] == kind and interrupt[2] == world.readings[kind] then interrupt[3](live) end
	end
	--- Writes one document through the preference owner.
	function world.publish(content)
		live.disk = { status = "ok", content = content }
		live.loaded = copy(live.disk)
	end
	--- Assigns one action, in its own document row when the slot publishes it.
	function world.assign(action)
		live.action, live.menu = action, action
		if not world.mutation.publishes_assignment then return end
		local text = (live.disk.content or M.INITIAL):gsub('slot = "[^"]*"', 'slot = "' .. action .. '"')
		world.publish(text)
	end
	--- The ordinary save: publishes the document and advances both ledgers.
	function world.commit()
		world.publish(world.saved or M.SAVED)
		live.receipt = { id = live.receipt.id + 1, source = copy(live.disk) }
		live.checkpoint = { revision = live.checkpoint.revision + 1, state = { a = 10 }, preferences = { b = 20 } }
	end
end

--- Compares two classified sources; a malformed one matches nothing.
local function same(left, right)
	if type(left) ~= "table" or type(right) ~= "table" then return false end
	return left.status == right.status and left.content == right.content
end

--- Installs the file publisher the transaction calls.
local function install_writer(world)
	local live = world.live
	world.writer = {
		read_classified = function(path, files, reporter)
			assert(path == M.PATH and files == world.files and type(reporter) == "function", "unexpected read")
			world.reading("disk")
			local content, status = live.disk.content, live.disk.status
			local change = world.after_disk
			world.after_disk = nil
			if change then change(live) end
			return content, status
		end,
		prepare_batch = function(path, updates, files, expected, reporter)
			assert(path == M.PATH and files == world.files and type(reporter) == "function", "unexpected batch")
			world.prepared[#world.prepared + 1] = copy(updates)
			if world.refuse_prepare then return false, "refused" end
			local text = expected.content or M.INITIAL
			return true, nil, (text:gsub('slot = "[^"]*"', 'slot = "' .. updates.row.value .. '"')), expected
		end,
		publish_if_unchanged = function(path, content, files, expected, reporter)
			assert(path == M.PATH and files == world.files and type(reporter) == "function", "unexpected publication")
			world.published = { content = content, expected = copy(expected) }
			local accepted = world.call("publish", function() live.disk = { status = "ok", content = content } end)
			return accepted, nil, world.native
		end,
		remove_if_unchanged = function(path, files, expected, policy)
			assert(path == M.PATH and files == world.files, "unexpected removal")
			world.removal_policy = policy
			local accepted = world.call("remove", function() live.disk = { status = "absent" } end)
			world.removal = world.removal or M.receipt(world, "removal", { removed = true, path = path, expected = expected })
			return accepted, nil, world.removal
		end,
	}
end

--- Installs the action parameter owner.
local function install_gestures(world)
	local live = world.live
	world.gestures = {
		is_assignable = function() return true end,
		get_action_parameter_spec = function() return world.spec == nil and "path" or world.spec end,
		validate_action_parameter = function(_, value) return world.valid == nil and value == M.VALUE or world.valid end,
		get_all_action_parameters = function()
			world.reading("parameters")
			if world.shares_parameters then return live.parameters end
			return copy(live.parameters)
		end,
		set_action_parameter = function(binding, action, value)
			return world.call("parameter!" .. binding .. "|" .. action .. "|" .. value, function()
				live.parameters[binding .. "__" .. action] = value
			end)
		end,
		replace_action_parameters = function(parameters)
			return world.call("parameters-restore", function() live.parameters = copy(parameters) end)
		end,
	}
end

--- Installs the preference source owner and its checkpoint.
local function install_ledgers(world)
	local live = world.live
	world.preferences = {
		source_matches = function(left, right) return same(left, right) end,
		source_snapshot = function(path)
			assert(path == M.PATH, "unexpected snapshot")
			world.reading("loaded")
			return copy(live.loaded)
		end,
		publication_receipt = function() world.reading("receipt"); return copy(live.receipt) end,
		prepare_shortcut_updates = function(source, rows, sections)
			return { row = rows[1], source = copy(source), sections = sections }
		end,
		replace_source = function(path, expected, replacement)
			world.replaced = { path = path, expected = copy(expected), replacement = copy(replacement) }
			return world.call("replace-source", function() live.loaded = copy(replacement) end)
		end,
	}
	world.checkpoint = {
		capture = function() world.reading("checkpoint"); return copy(live.checkpoint) end,
		restore = function(current, target)
			world.checkpoint_call = { copy(current), copy(target) }
			return world.call("checkpoint-restore", function()
				live.checkpoint = { revision = current.revision + 1, state = copy(target.state),
					preferences = copy(target.preferences) }
			end)
		end,
	}
end

--- Installs the assignment participant of the edited slot.
local function install_mutation(world)
	local live = world.live
	world.mutation = {
		section = "shortcuts.tap_keys", key = "slot", publishes_assignment = true,
		read = function()
			world.reading("action")
			return live.action
		end,
		apply = function(reporter, accept)
			world.reporter, world.accept = reporter, accept
			return world.call("assign", function()
				world.assign(world.selected or "run_program")
			end)
		end,
		restore = function(previous, reporter, accept)
			world.restore_ports = { reporter, accept }
			return world.call("unassign:" .. previous, function() world.assign(previous) end)
		end,
	}
	if world.menu then world.mutation.read_menu = function() world.reading("menu"); return live.menu end end
end

--- Builds one world. `world.script[entry]` replaces the reply of one journaled
--- call: { value, act, raise, hook, always }, consumed unless `always`.
--- @param world table|nil Overrides; `absent` starts without a file.
--- @return table world
function M.build(world)
	world = world or {}
	local first = world.absent and { status = "absent" } or { status = "ok", content = M.INITIAL }
	world.live = {
		action = "none", menu = "none", parameters = { retained = "kept" },
		disk = copy(first), loaded = copy(first),
		receipt = { id = 4, source = copy(first) },
		checkpoint = { revision = 7, state = { a = 1 }, preferences = { b = 2 } },
	}
	world.initial = copy(world.live)
	world.files = world.files or {}
	install_recording(world)
	install_writer(world)
	install_gestures(world)
	install_ledgers(world)
	install_mutation(world)
	world.admission, world.claims = World.admission(world.journal)
	world.options = {
		path = M.PATH, files = world.files, gestures = world.gestures, preferences = world.preferences,
		checkpoint = world.checkpoint, admission = world.admission,
		paused = function() if world.paused == nil then return false end return world.paused end,
		current_path = function() return world.current_path or M.PATH end,
		capture_checkpoint_candidate = function()
			if world.on_candidate then return world.on_candidate() end
			return { state = { a = 10 }, preferences = { b = 20 } }
		end,
		save_prefs = function(reporter, accept)
			world.save_ports = { reporter, accept }
			return world.call("save", world.commit)
		end,
	}
	world.module, world.logs = World.load("menu.ui.transactions.program_parameter_transaction", {
		["core.text.engine.toml_codec.writer"] = world.writer,
		["menu.engine.manifest_reader"] = {
			sparse_operation = function(path, value) return { path = path, value = value } end,
		},
	})
	world.owner = world.module.new(world.options)
	--- Applies the private program to the model's slot.
	function world.apply(action, value)
		world.selected = action
		return world.owner.apply(M.BINDING, action or "run_program", value or M.VALUE, world.mutation)
	end
	--- Empties both journals.
	function world.clear()
		World.take(world.journal)
		World.take(world.logs)
	end
	return world
end

--- Creates one native receipt whose release the test controls.
--- @param world table World whose journal records the retries.
--- @param name string Journal name.
--- @param fields table Extra receipt fields.
--- @return table receipt `control` holds { settled, matches, value, sticky }.
function M.receipt(world, name, fields)
	local control = { settled = true, matches = true }
	local receipt = {
		is_settled = function() return control.settled end,
		matches_source = function() return control.matches end,
		retry = function()
			return world.call(name .. "-release", function() if not control.sticky then control.settled = true end end)
		end,
	}
	for key, value in pairs(fields or {}) do receipt[key] = value end
	world[name .. "_control"] = control
	return receipt
end

--- Foreign changes by the value they touch, as another writer would make them.
M.FOREIGN = {
	parameters = function(live) live.parameters.foreign = "x" end,
	receipt = function(live) live.receipt.id = 90 end,
	disk = function(live) live.disk = { status = "ok", content = "foreign" } end,
	loaded = function(live) live.loaded = { status = "ok", content = "foreign" } end,
	checkpoint = function(live) live.checkpoint.revision = 90 end,
	action = function(live) live.action = "foreign" end,
	menu = function(live) live.menu = "foreign" end,
}

--- Asserts that every live value returned and no debt is left.
--- @param world table World whose edit was undone.
--- @param message string|nil Case name.
function M.assert_compensated(world, message)
	local live, initial = world.live, world.initial
	helpers.assert_eq({ live.action, live.menu, live.parameters, live.disk, live.loaded },
		{ initial.action, initial.menu, initial.parameters, initial.disk, initial.loaded }, message)
	helpers.assert_eq({ live.checkpoint.state, live.checkpoint.preferences }, { { a = 1 }, { b = 2 } }, message)
	helpers.assert_eq(world.owner.pending(), false, message)
end

return M

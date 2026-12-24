--- _shared/tests/lua/layouts/xkb/composer_operations_contract.lua

--- ==============================================================================
--- MODULE: Layout Composer Operations Contract
--- DESCRIPTION:
--- The open, save, store and remove operations of `layouts.engine.composer.composer`
--- over an in-memory environment: what each writes, deletes, installs and selects, in
--- which order, what it answers, and where it stops when a step fails.
--- ==============================================================================

local M = {}

local Fixture = require("tests.lua.layouts.xkb.composer_fixture")

local PATHS = Fixture.PATHS
local COMPOSED = Fixture.keylayout("Mine", "composed")
local COMPILED = Fixture.keylayout("mine", "any")

--- Every file the composer may keep, each with a text of its own.
local function all_files()
	local files = {}
	for name, path in pairs(PATHS) do files[path] = "old " .. name end
	return files
end

local function composition(use) return { declaration = Fixture.declaration(), keylayout = COMPOSED, use = use } end

local function source(changes)
	local payload = { source = Fixture.source(), keylayout = COMPILED }
	for name, value in pairs(changes or {}) do payload[name] = value end
	return payload
end

--- Runs one operation and returns its single answer.
local function answer(operation, ...)
	local answers = {}
	local arguments = Fixture.pack(...)
	arguments[arguments.n + 1] = function(...) answers[#answers + 1] = Fixture.pack(...) end
	operation((table.unpack or unpack)(arguments, 1, arguments.n + 1))
	assert(#answers == 1, "an operation answers once, not " .. #answers .. " times")
	return answers[1]
end

local function describe_open(helpers)
	helpers.it("sends the page the stored texts and the state of the composed layout", function()
		local operations, state = Fixture.environment({ [PATHS.declaration] = "D", [PATHS.source] = "S" })
		state.active = "composed"
		helpers.assert_eq(answer(operations.open)[1], { platform = "linux", sources = {}, declaration = "D", source = "S",
			active = true, shortcuts = "full" })
		operations, state = Fixture.environment()
		helpers.assert_eq(answer(operations.open)[1], { platform = "linux", sources = {}, active = false, shortcuts = "full" })
		helpers.assert_eq(state.errors, 0, "nothing stored is no error")
	end)

	helpers.it("says which stored text is unreadable or over its bound", function()
		local operations, state = Fixture.environment({ [PATHS.declaration] = string.rep("d", 1000), [PATHS.source] = string.rep("s", 2001) })
		local data = answer(operations.open)[1]
		helpers.assert_eq(#data.declaration, 1000, "exactly at its bound")
		helpers.assert_eq(data.source, "unreadable")
		helpers.assert_eq(state.errors, 1)
		operations, state = Fixture.environment({ [PATHS.declaration] = false })
		helpers.assert_eq(answer(operations.open)[1].declaration, "unreadable")
		helpers.assert_eq(state.errors, 1)
	end)
end

local function describe_save(helpers)
	helpers.it("stores a composition, clears the other form, installs and selects it", function()
		local operations, state, events = Fixture.environment(all_files())
		state.report = { installed_as = "report" }
		helpers.assert_eq(answer(operations.save, composition(true)), { n = 5, true, nil, nil, true, state.report })
		helpers.assert_eq(events, { "digest " .. #COMPOSED, "write composition.json", "delete source.toml", "delete emulation.json",
			"delete target.json", "install composed", "select composed" })
		helpers.assert_eq(state.files, { [PATHS.declaration] = Fixture.declaration(), [PATHS.keylayout] = "old keylayout" })
		helpers.assert_eq(state.text, COMPOSED)
		helpers.assert_eq({ state.entry.name, state.entry.sha256, state.entry.size, state.entry.platforms },
			{ "Mine", string.rep("ab", 32), #COMPOSED, { "linux" } })
	end)

	helpers.it("stores a source with what came with it", function()
		local operations, state, events = Fixture.environment({ [PATHS.declaration] = "old" })
		local payload = source({ emulation = Fixture.emulation(), target = Fixture.target() })
		helpers.assert_eq(answer(operations.save, payload), { n = 5, true, nil, nil, false, nil })
		helpers.assert_eq(events, { "digest " .. #COMPILED, "write source.toml", "write emulation.json", "write target.json",
			"delete composition.json", "install composed" }, "not in use and not asked to be: not selected")
		helpers.assert_eq(state.files, { [PATHS.source] = payload.source, [PATHS.emulation] = payload.emulation, [PATHS.target] = payload.target })
		helpers.assert_eq(state.entry.keyboard_name, "mine")
	end)

	helpers.it("clears the emulation table and the target of an earlier source", function()
		local operations, state = Fixture.environment(all_files())
		helpers.assert_true(answer(operations.save, source())[1])
		helpers.assert_eq(state.files, { [PATHS.source] = Fixture.source(), [PATHS.keylayout] = "old keylayout" })
	end)

	helpers.it("selects again a composed layout already in use", function()
		local operations, state, events = Fixture.environment()
		state.active = "composed"
		helpers.assert_eq(answer(operations.save, composition(false))[4], true)
		helpers.assert_eq(events[#events], "select composed")
	end)

	helpers.it("refuses, before any effect, what the checks refuse or mixed forms", function()
		local both = "a composition or a source, not both"
		local alone = "only with a source"
		for _, case in ipairs({
			{ { source = Fixture.source(), declaration = Fixture.declaration(), keylayout = COMPOSED }, both },
			{ { declaration = Fixture.declaration(), emulation = Fixture.emulation(), keylayout = COMPOSED }, alone },
			{ { declaration = Fixture.declaration(), target = Fixture.target(), keylayout = COMPOSED }, alone },
			{ { declaration = Fixture.declaration({ schema_version = 9 }), keylayout = COMPOSED }, "schema version" },
			{ {}, "sent as text" }, { source({ source = Fixture.source({ version = 9 }), emulation = "{", target = "{" }), "format or version" },
			{ source({ emulation = Fixture.emulation({ layout = "other" }), target = "{" }), "the emulation table is not the source's" },
			{ source({ target = Fixture.target({ layout = "other" }) }), "the converter target is not the source's" },
		}) do
			local operations, state, events = Fixture.environment(all_files())
			local answered = answer(operations.save, case[1])
			helpers.assert_eq({ answered.n, answered[1], answered[2], answered[4] }, { 4, false, "invalid", false })
			helpers.assert_contains(answered[3], case[2])
			helpers.assert_eq(events, {})
			helpers.assert_eq(state.errors, 1)
		end
	end)
end

local function describe_save_failures(helpers)
	helpers.it("stops at the step that fails and names it", function()
		local payload = source({ emulation = Fixture.emulation(), target = Fixture.target(), use = true })
		local digest = "digest " .. #COMPILED
		for _, case in ipairs({
			{ digest, "write_failed", "cannot digest the compiled layout: no tool", 1, 0 },
			{ "write source.toml", "write_failed", "disk full", 2, 1 }, { "write emulation.json", "write_failed", "disk full", 3, 1 },
			{ "write target.json", "write_failed", "disk full", 4, 1 },
			{ "delete composition.json", "write_failed", "cannot delete " .. PATHS.declaration, 5, 1 },
			{ "install composed", "install_code", "install detail", 6, 0 }, { "select composed", "use_failed", "select_code", 7, 0 },
		}) do
			local operations, state, events = Fixture.environment({ [PATHS.declaration] = "old" })
			state.fail[case[1]] = true
			helpers.assert_eq(answer(operations.save, payload), { n = 4, false, case[2], case[3], false }, case[1])
			helpers.assert_eq(#events, case[4], "nothing runs after " .. case[1])
			helpers.assert_eq(events[#events], case[1])
			helpers.assert_eq(state.errors, case[5], case[1])
		end
	end)

	helpers.it("prefers the detail of a refused selection to its code", function()
		local operations, state = Fixture.environment()
		state.fail["select composed"], state.select_detail = true, "why"
		helpers.assert_eq(answer(operations.save, composition(true)), { n = 4, false, "use_failed", "why", false })
	end)

	-- macOS turns a new layout on at the next login: selecting it now would be refused.
	helpers.it("records the selection for after the login an install waits for", function()
		local asked = {}
		local operations, state, events = Fixture.environment(nil, { select_after_login = function(id)
			asked[#asked + 1] = id
			return true
		end })
		state.report = { pending_activation = true }
		helpers.assert_eq(answer(operations.save, composition(true)), { n = 5, true, nil, nil, false, state.report })
		helpers.assert_eq(asked, { "composed" })
		helpers.assert_eq(events[#events], "install composed", "not selected now")
		state.report = { pending_activation = "later" }
		helpers.assert_eq(answer(operations.save, composition(true))[4], true, "only a plain true waits for the login")
	end)

	helpers.it("fails when the selection after the login cannot be recorded", function()
		for _, port in ipairs({ function() return false end, "absent" }) do
			local operations, state, events = Fixture.environment(nil, { select_after_login = port })
			state.report = { pending_activation = true }
			local answered = answer(operations.save, composition(true))
			helpers.assert_eq({ answered.n, answered[1], answered[2], answered[4] }, { 4, false, "use_failed", false })
			helpers.assert_contains(answered[3], "after the next login")
			helpers.assert_eq(events[#events], "install composed")
			helpers.assert_eq(state.errors, 1)
		end
	end)
end

local function describe_store(helpers)
	helpers.it("keeps a source for the emulation alone and installs nothing", function()
		local operations, state, events = Fixture.environment(all_files())
		helpers.assert_eq(answer(operations.store, source({ emulation = Fixture.emulation() })), { n = 4, true, nil, nil, "composed" })
		helpers.assert_eq(events, { "write source.toml", "write source.keylayout", "write emulation.json", "delete composition.json" })
		helpers.assert_eq(state.files[PATHS.keylayout], COMPILED)
		helpers.assert_eq(answer(operations.store, source())[1], true)
		helpers.assert_eq({ events[5], events[6], events[7], events[8] },
			{ "write source.toml", "write source.keylayout", "delete emulation.json" })
		helpers.assert_eq(state.files, { [PATHS.source] = Fixture.source(), [PATHS.keylayout] = COMPILED, [PATHS.target] = "old target" },
			"a source without a table clears the earlier one")
	end)

	helpers.it("refuses, before any effect, anything but a checked source", function()
		for _, case in ipairs({
			{ source({ declaration = Fixture.declaration() }), "stores a layout source" }, { { keylayout = COMPILED }, "stores a layout source" },
			{ source({ source = Fixture.source({ version = 9 }), emulation = "{" }), "format or version" },
			{ source({ emulation = Fixture.emulation({ layout = "other" }) }), "not the source's" },
		}) do
			local operations, state, events = Fixture.environment(all_files())
			local answered = answer(operations.store, case[1])
			helpers.assert_eq({ answered.n, answered[1], answered[2] }, { 3, false, "invalid" })
			helpers.assert_contains(answered[3], case[2])
			helpers.assert_eq(events, {})
			helpers.assert_eq(state.errors, 1)
		end
	end)

	helpers.it("stops at the file it cannot write or delete", function()
		for _, case in ipairs({
			{ "write source.toml", "disk full", 1 }, { "write source.keylayout", "disk full", 2 }, { "write emulation.json", "disk full", 3 },
			{ "delete composition.json", "cannot delete " .. PATHS.declaration, 4 },
		}) do
			local operations, state, events = Fixture.environment(all_files())
			state.fail[case[1]] = true
			helpers.assert_eq(answer(operations.store, source({ emulation = Fixture.emulation() })), { n = 3, false, "write_failed", case[2] })
			helpers.assert_eq(#events, case[3])
			helpers.assert_eq(state.errors, 1)
		end
	end)
end

local function describe_remove(helpers)
	local deletions = { "delete composition.json", "delete source.toml", "delete emulation.json", "delete source.keylayout", "delete target.json" }

	helpers.it("uninstalls the composed layout, then forgets every file of it", function()
		local operations, state, events = Fixture.environment(all_files())
		state.installed = { composed = {} }
		helpers.assert_eq(answer(operations.remove), { n = 1, true })
		helpers.assert_eq(events, { "uninstall composed", deletions[1], deletions[2], deletions[3], deletions[4], deletions[5] })
		helpers.assert_eq(state.files, {})
	end)

	helpers.it("only deletes the files of a layout that is not installed", function()
		for _, installed in ipairs({ { other = {} }, "none" }) do
			local operations, _, events = Fixture.environment(all_files(),
				{ installed = function() if installed ~= "none" then return installed end end })
			helpers.assert_eq(answer(operations.remove), { n = 1, true })
			helpers.assert_eq(events, deletions)
		end
		local operations, _, events = Fixture.environment()
		helpers.assert_eq(answer(operations.remove), { n = 1, true })
		helpers.assert_eq(events, {}, "nothing stored, nothing to delete")
	end)

	helpers.it("keeps the files when the uninstall fails, and stops at one it cannot delete", function()
		local operations, state, events = Fixture.environment(all_files())
		state.installed, state.fail["uninstall composed"] = { composed = {} }, true
		helpers.assert_eq(answer(operations.remove), { n = 3, false, "remove_code", "remove detail" })
		helpers.assert_eq(events, { "uninstall composed" })
		operations, state, events = Fixture.environment(all_files())
		state.fail["delete source.toml"] = true
		helpers.assert_eq(answer(operations.remove), { n = 3, false, "write_failed", "cannot delete " .. PATHS.source })
		helpers.assert_eq(#events, 2)
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
function M.register(helpers)
	helpers.describe("layout composer operations (shared contract)", function()
		describe_open(helpers)
		describe_save(helpers)
		describe_save_failures(helpers)
		describe_store(helpers)
		describe_remove(helpers)
	end)
end

return M

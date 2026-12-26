--- tests/unit/layouts/engine/registry/test_registry_removal.lua

--- ==============================================================================
--- MODULE: Layout Registry: Removal, the Slot and an Unusable Registry (macOS)
--- DESCRIPTION:
--- A removal ends with both copies proven gone and the record without the
--- layout, or says which part is not; a second operation waits for the first and
--- for the cleanup it left; and a build whose shared data cannot be read answers
--- every entry point instead of raising on the menu's thread.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Scope = require("tests.support.layouts.registry_engine_scope")
local Fixture = require("tests.support.layouts.registry_fixture")
local call = Fixture.call

local COPY, LOCAL_COPY = Fixture.INSTALLED .. "demo.keylayout", Fixture.LOCAL .. "demo.keylayout"

local function recorded(mac) return Json.decode(mac.files[Fixture.RECORD]).layouts.demo ~= nil end

local function removal_cases()
	helpers.it("removes the source, both copies, the pending activation and the record", function()
		Fixture.run({ installed = true }, function(registry, deps, mac, lines)
			mac.pending.demo = "Demo Keyboard"
			local answer = call(registry.uninstall, "demo", deps)
			helpers.assert_eq({ answer[1], answer[2], answer.dispatched }, { true, { id = "demo", disabled = true }, true })
			helpers.assert_eq({ mac.files[COPY], mac.files[LOCAL_COPY], mac.pending.demo, recorded(mac) }, { nil, nil, nil, false })
			helpers.assert_eq(mac.calls, { { "disable", "Demo Keyboard", "Demo" } })
			helpers.assert_eq({ Scope.count(lines, "start"), Scope.count(lines, "success"), Scope.count(lines, "warn") }, { 1, 1, 0 })
			helpers.assert_nil(registry.snapshot(deps).busy)
		end)
	end)

	helpers.it("removes the files of a layout macOS still lists, or whose copies are already gone", function()
		Fixture.run({ installed = true }, function(registry, deps, mac, lines)
			deps.disable_source = function(_, _, done) done(false, "", "not listed") end
			mac.files[LOCAL_COPY] = nil
			deps.remove_exact = function(path, expected)
				helpers.assert_eq({ path, expected.content }, { COPY, mac.text }, "only the copy that is there")
				mac.files[path] = nil
				return true
			end
			helpers.assert_eq(call(registry.uninstall, "demo", deps)[2], { id = "demo", disabled = false })
			helpers.assert_eq({ Scope.count(lines, "warn"), recorded(mac) }, { 1, false })
		end)
	end)

	helpers.it("says which part of a removal is not done, and frees the slot", function()
		for index, case in ipairs({
			{ "write_failed", "unavailable", false, function(deps) deps.remove_exact = nil end },
			{ "foreign_file", "verification is unavailable", false, function(deps) deps.inspect_file = nil end },
			{ "foreign_file", "verification is unavailable", false, function(deps) deps.read_status = nil end },
			{ "foreign_file", "verification is unavailable", false, function(deps) deps.digest = nil end },
			{ "foreign_file", COPY, false, function(_, mac) mac.files[COPY] = "edited" end },
			{ "write_failed", "device busy", true, function(deps) deps.remove_exact = function() return false, "device busy" end end },
			{ "write_failed", COPY, true, function(deps) deps.remove_exact = function() return "yes" end end },
			{ "foreign_file", "confirmed", true, function(deps) deps.remove_exact = function() return true end end },
			{ "foreign_file", LOCAL_COPY, true, function(deps, mac)
				mac.files[LOCAL_COPY] = nil
				deps.disable_source = function(_, _, done) mac.files[LOCAL_COPY] = "back"; done(true) end
			end },
			{ "record_failed", "disk full", true, function(deps) deps.write = function() return false, "disk full" end end },
			{ "record_failed", "record", true, function(deps, mac)
				deps.disable_source = function(_, _, done) mac.files[Fixture.RECORD] = "{"; done(true) end
			end },
		}) do
			Fixture.run({ installed = true }, function(registry, deps, mac)
				case[4](deps, mac)
				local answer = call(registry.uninstall, "demo", deps)
				helpers.assert_eq({ answer[1], answer[2], answer.dispatched }, { false, case[1], case[3] }, "case " .. index)
				helpers.assert_contains(answer[3], case[2])
				helpers.assert_nil(registry.snapshot(deps).busy, "case " .. index)
				if index <= 9 then helpers.assert_true(recorded(mac), "case " .. index) end
			end)
		end
	end)

	helpers.it("logs a removal it could not finish as an error", function()
		for _, name in ipairs({ "remove_exact", "write" }) do
			Fixture.run({ installed = true }, function(registry, deps, _, lines)
				deps[name] = function() return false, "refused" end
				call(registry.uninstall, "demo", deps)
				helpers.assert_true(Scope.count(lines, "error") >= 1, name)
				helpers.assert_eq(Scope.count(lines, "success"), 0)
			end)
		end
	end)
end

local function slot_cases()
	helpers.it("refuses a second operation while one runs, naming the first", function()
		Fixture.run({ installed = true }, function(registry, deps, mac, lines)
			local finish
			deps.disable_source = function(_, _, done) finish = done end
			local first
			registry.uninstall("demo", function(...) first = { ... } end, deps)
			helpers.assert_eq(registry.snapshot(deps).busy, { id = "demo", action = "uninstall" })
			for _, attempt in ipairs({ { registry.install, "demo" }, { registry.uninstall, "demo" },
				{ registry.install_local, mac.entry, mac.text } }) do
				local arguments = { table.unpack(attempt, 2) }
				arguments[#arguments + 1] = deps
				local answer = call(attempt[1], table.unpack(arguments))
				helpers.assert_eq({ answer[1], answer[2], answer.dispatched }, { false, "busy", false })
				helpers.assert_contains(answer[3], "still running")
			end
			helpers.assert_eq(Scope.count(lines, "warn"), 3)
			finish(true)
			helpers.assert_eq(first[1], true)
			local done
			deps.enable_source = function(_, _, callback) done = callback; return true end
			registry.install_local(mac.entry, mac.text, function() end, deps)
			helpers.assert_eq(registry.snapshot(deps).busy, { id = "demo", action = "install" })
			done(false)
			helpers.assert_nil(registry.snapshot(deps).busy)
			registry.install("demo", function() end, deps)
			helpers.assert_eq(registry.snapshot(deps).busy, { id = "demo", action = "install" })
			registry._reset()
			helpers.assert_nil(registry.snapshot(deps).busy)
		end)
	end)

	helpers.it("waits for the cleanup a removal left, in order, before anything else", function()
		Fixture.run({ installed = true }, function(registry, deps, mac)
			local order, answers = {}, { false, "yes", "raise", true }
			deps.remove_exact = function()
				return false, "unlink unknown", nil, function()
					order[#order + 1] = answers[1]
					local answer = table.remove(answers, 1)
					if answer == "raise" then error("lock lost") end
					return answer
				end
			end
			helpers.assert_eq(call(registry.uninstall, "demo", deps)[2], "write_failed")
			for _ = 1, 3 do
				local answer = call(registry.install_local, mac.entry, mac.text, deps)
				helpers.assert_eq({ answer[1], answer[2], answer.dispatched }, { false, "write_failed", false })
				helpers.assert_contains(answer[3], "cleanup")
				helpers.assert_nil(registry.snapshot(deps).busy, "the slot is free for the next try")
			end
			helpers.assert_eq(call(registry.install_local, mac.entry, mac.text, deps)[1], true)
			helpers.assert_eq(order, { false, "yes", "raise", true })
			helpers.assert_eq(call(registry.install_local, mac.entry, mac.text, deps)[1], true)
			helpers.assert_eq(#order, 4, "a settled cleanup is not run again")
		end)
	end)
end

--- Runs a case over a registry whose shared data cannot be read.
local function with_unreadable_data(body)
	Scope.run(Fixture.MODULE, { ["core.fs.adapters.file_system"] = setmetatable({ read = function() return nil end },
		{ __index = require("core.fs.adapters.file_system") }) }, body)
end

local function unusable_cases()
	helpers.it("answers every entry point when the shared defaults cannot be read", function()
		with_unreadable_data(function(registry, lines)
			local settings, settings_err = registry.settings()
			helpers.assert_eq({ settings, type(settings_err) }, { nil, "string" })
			for name, code in pairs({ install = "download_failed", uninstall = "record_failed", select = "select_failed" }) do
				local answer = call(function(on_done) return registry[name]("demo", on_done) end, nil)
				helpers.assert_eq({ answer[1], answer[2], type(answer[3]), answer.dispatched }, { false, code, "string", false }, name)
			end
			local composed = call(function(on_done) return registry.install_local({ id = "demo" }, "", on_done) end, nil)
			helpers.assert_eq({ composed[1], composed[2], type(composed[3]), composed.dispatched }, { false, "write_failed", "string", false })
			for _, name in ipairs({ "composer_save", "composer_emulate", "source_save", "source_export", "studio_save",
				"studio_remove", "studio_corpus" }) do
				local answer = call(function(on_done) return registry[name]({}, on_done) end, nil)
				helpers.assert_eq({ answer[1], answer[2], type(answer[3]), answer.dispatched }, { false, "write_failed", "string", false }, name)
			end
			for _, name in ipairs({ "composer_remove", "studio_list" }) do
				local answer = call(function(on_done) return registry[name](on_done) end, nil)
				helpers.assert_eq({ answer[1], answer[2], type(answer[3]), answer.dispatched }, { false, "write_failed", "string", false }, name)
			end
			helpers.assert_eq(call(function(on_done) return registry.source_open(on_done) end, nil)[1], {})
			helpers.assert_eq(registry.composer_open(function() error("no page data") end), false)
			helpers.assert_true(Scope.count(lines, "error") >= 2)
		end)
	end)

	helpers.it("reads nothing, and says why, when the shared defaults cannot be read", function()
		with_unreadable_data(function(registry)
			for _, name in ipairs({ "composer_settings", "composer_copy" }) do
				local value, err = registry[name]()
				helpers.assert_eq({ value, type(err) }, { nil, "string" }, name)
			end
			helpers.assert_eq(registry.picker(), { layouts = {}, active = "" })
			local snapshot = registry.snapshot()
			helpers.assert_eq({ snapshot.installed, snapshot.provided, snapshot.active, snapshot.platform }, { {}, {}, "", "macos" })
			for _, name in ipairs({ "add_source", "shipped_extension_root" }) do
				helpers.assert_eq((pcall(registry[name], name == "add_source" and "demo" or nil, function() end)), false, name)
			end
		end)
	end)
end

helpers.describe("layout registry (macOS): removing a layout", removal_cases)
helpers.describe("layout registry (macOS): one operation at a time", slot_cases)
helpers.describe("layout registry (macOS): without its shared data", unusable_cases)

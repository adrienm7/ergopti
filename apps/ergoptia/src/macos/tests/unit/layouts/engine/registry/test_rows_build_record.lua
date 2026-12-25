--- tests/unit/layouts/engine/registry/test_rows_build_record.lua

--- ==============================================================================
--- MODULE: Layout Rows Build: the Record and the Retirements (macOS)
--- DESCRIPTION:
--- The build record is all that remembers which loose layouts the driver left in
--- the user's folder. An unreadable one stops a build rather than losing them, a
--- retirement that fails is kept and retried in order, and a build that cannot
--- be recorded is never written.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Build = require("layouts.engine.registry.rows_build")
local FakeMac = require("tests.support.layouts.rows_fake_mac")
local Scope = require("tests.support.layouts.registry_engine_scope")

local MODULE = "layouts.engine.registry.rows_build"
local RECORD = "/C/rows_builds.json"

local SOURCE = require("tests.support.layouts.rows_small_source").SOURCE

local function replace(deps)
	local answers = {}
	local dispatched = Build.replace(SOURCE, { order = "symbols", edges = false },
		function(...) answers[#answers + 1] = { ... } end, deps)
	helpers.assert_eq(#answers, 1, "exactly one answer")
	return answers[1], dispatched
end

local function retire_all(deps)
	local answers = {}
	Build.retire_all(function(...) answers[#answers + 1] = { ... } end, deps)
	helpers.assert_eq(#answers, 1, "exactly one answer")
	return answers[1]
end

--- A Mac whose record holds builds: one file and one enabled source each.
local function recorded(current, pending, options)
	Build._reset()
	local mac, deps = FakeMac.new(options)
	local function build(n)
		local item = { n = n, name = "Ergo-L " .. n, path = "/L/ErgoptiRows-" .. n .. ".keylayout", source_id = "ergol" }
		mac.files[item.path], mac.enabled[item.name] = "build", item.path
		return item
	end
	local record = { schema = 1, n = 9, current = current and build(current) or nil, pending_removal = {} }
	for index, n in ipairs(pending) do record.pending_removal[index] = build(n) end
	mac.files[RECORD] = Json.encode(record)
	return mac, deps
end

local function pending_names(mac)
	local names = {}
	for index, build in ipairs(Json.decode(mac.files[RECORD]).pending_removal) do names[index] = build.name end
	return names
end

local function record_cases()
	helpers.it("builds nothing over a record it cannot read", function()
		for _, text in ipairs({ "{", '"text"', '{"schema":2,"n":1}', '{"schema":1}', false }) do
			local reason = text and "malformed" or "unreadable"
			Build._reset()
			local mac, deps = FakeMac.new()
			mac.files[RECORD] = text
			local answer, dispatched = replace(deps)
			helpers.assert_eq({ answer[1], answer[2], dispatched }, { false, "record_failed", false }, tostring(text))
			helpers.assert_contains(answer[3], reason)
			helpers.assert_eq(#mac.calls, 0)
			helpers.assert_eq(mac.files[RECORD], text, "the record is left for a person to read")
			helpers.assert_nil(Build.current(deps))
			local retired = retire_all(deps)
			helpers.assert_eq({ retired[1], type(retired[2]) }, { false, "string" })
			mac.files[RECORD] = nil
			helpers.assert_eq(replace(deps)[1], true, "the next build runs")
		end
	end)

	helpers.it("goes on from a record that lists no retirement", function()
		for _, pending in ipairs({ "", ',"pending_removal":0' }) do
			Build._reset()
			local mac, deps = FakeMac.new()
			mac.files[RECORD] = '{"schema":1,"n":4' .. pending .. "}"
			helpers.assert_eq(replace(deps)[2].build.name, "Ergo-L 5")
		end
	end)

	helpers.it("writes no build it could not record first", function()
		for _, case in ipairs({
			{ "prepare_parent", function() return false, "no folder" end, "record_failed", "no folder" },
			{ "write", function() return false, "disk full" end, "record_failed", "disk full" },
			{ "write_build", function() return false, "read-only" end, "write_failed", "read-only" },
		}) do
			Build._reset()
			local mac, deps = FakeMac.new()
			deps[case[1]] = case[2]
			local answer = replace(deps)
			helpers.assert_eq({ answer[1], answer[2], answer[3] }, { false, case[3], case[4] })
			helpers.assert_nil(mac.files["/L/ErgoptiRows-1.keylayout"])
			helpers.assert_eq(#mac.calls, 0)
		end
	end)

	helpers.it("says so when the build types but its record cannot be written", function()
		Build._reset()
		local mac, deps = FakeMac.new()
		local write, writes = deps.write, 0
		deps.write = function(path, text)
			writes = writes + 1
			if writes == 2 then return false, "disk full" end
			return write(path, text)
		end
		local answer = replace(deps)
		helpers.assert_eq({ answer[1], answer[2], answer[3] }, { false, "record_failed", "disk full" })
		helpers.assert_eq(pending_names(mac), { "Ergo-L 1" }, "the first record still names the file to remove")
	end)
end

local function retirement_cases()
	helpers.it("retires the recorded builds before the next one, in order", function()
		local mac, deps = recorded(nil, { 3, 4 })
		local answer = replace(deps)
		helpers.assert_eq({ answer[1], answer[2].ghosts }, { true, 0 })
		helpers.assert_eq({ mac.calls[1], mac.calls[2], mac.calls[3] }, { "disable Ergo-L 3", "disable Ergo-L 4", "enable Ergo-L 10" })
		helpers.assert_eq(pending_names(mac), {})
	end)

	helpers.it("lists nothing left once the previous build is gone", function()
		local mac, deps = recorded(5, {})
		helpers.assert_eq(replace(deps)[2].ghosts, 0)
		helpers.assert_eq({ pending_names(mac), mac.enabled["Ergo-L 5"] }, { {} })
	end)

	helpers.it("builds with one retirement outstanding and refuses with two", function()
		local mac, deps = recorded(nil, { 3 }, { undeletable = true })
		local answer = replace(deps)
		helpers.assert_eq({ answer[1], answer[2].ghosts }, { true, 1 })
		helpers.assert_eq(pending_names(mac), { "Ergo-L 3" })
		mac, deps = recorded(5, { 3, 4 }, { undeletable = true })
		answer = replace(deps)
		helpers.assert_eq({ answer[1], answer[2] }, { false, "stale_sources_pending" })
		helpers.assert_contains(answer[3], "2 ")
		helpers.assert_eq(Build.current(deps).name, "Ergo-L 5")
	end)

	helpers.it("keeps a build whose source or file is still there", function()
		for _, case in ipairs({
			{ "disable_source", function(_, _, done) done(false, "", "not listed") end },
			{ "delete_build", function() return true end },
			{ "delete_build", function() return false, "busy" end },
		}) do
			local mac, deps = recorded(5, {})
			deps[case[1]] = case[2]
			local answer = replace(deps)
			helpers.assert_eq({ answer[1], answer[2].ghosts }, { true, 1 })
			helpers.assert_eq(pending_names(mac), { "Ergo-L 5" })
			helpers.assert_eq(Build.current(deps).name, "Ergo-L 10")
		end
		-- A deletion refused although the file is gone is not a proven one.
		local _, deps = recorded(5, {})
		local delete = deps.delete_build
		deps.delete_build = function(path) delete(path); return false, "unlink reported an error" end
		helpers.assert_eq(replace(deps)[2].ghosts, 1)
	end)

	helpers.it("retires everything on a reset and counts what is left", function()
		local mac, deps = recorded(5, { 3 })
		helpers.assert_eq(retire_all(deps), { true, 0 })
		helpers.assert_eq(mac.enabled, {})
		helpers.assert_nil(Build.current(deps))
		mac, deps = recorded(5, { 3 }, { undeletable = true })
		helpers.assert_eq(retire_all(deps), { false, 2 })
		helpers.assert_eq(pending_names(mac), { "Ergo-L 3", "Ergo-L 5" })
		helpers.assert_nil(Build.current(deps), "a build being retired is no longer the one typing")
		mac, deps = recorded(nil, {})
		helpers.assert_eq(retire_all(deps), { true, 0 })
		deps.write = function() return false, "disk full" end
		helpers.assert_eq(retire_all(deps), { false, "disk full" })
	end)
end

local function production_cases()
	--- The production collaborators over recorded modules.
	local function with_production(keycodes_path, keycodes_text, body)
		local reads = {}
		local files = { read = function(path) reads[#reads + 1] = path; return keycodes_text end, write = "write",
			exists = "exists", prepare_parent_for_create = "prepare",
			expand_path = function(path) return (path:gsub("^~", "/Users/me")) end }
		Scope.run(MODULE, {
			["core.fs.adapters.file_system"] = files,
			["core.fs.engine.paths"] = { shared = function(rel) return keycodes_path and keycodes_path .. rel end },
			["settings.engine.paths"] = { get_config_dir = function() return "/config/" end },
			["layouts.adapters.keyboard_layout_files"] = { write_new = "write_new", remove = "remove" },
			["layouts.engine.input_sources"] = { enable_keylayout_source_async = "enable",
				disable_keylayout_source_async = "disable", set_input_source_async = "select",
				confirm_enabled_async = "confirm_enabled", confirm_source_async = "confirm_source" },
			["layouts.adapters.keyboard_source_probe"] = { request = function(request, done) return { request, done } end },
		}, function(Fresh) body(Fresh, reads) end)
	end

	helpers.it("drives the user's layouts folder, the input sources and the native probe", function()
		with_production("/shared/", '{"keys":[]}', function(Fresh, reads)
			local deps = Fresh.default_deps({ file_prefix = "Probe-" })
			helpers.assert_eq({ deps.layouts_dir, deps.record_path, deps.file_prefix },
				{ "/Users/me/Library/Keyboard Layouts/", "/config/layouts/rows_builds.json", "Probe-" })
			helpers.assert_eq({ deps.write, deps.write_build, deps.delete_build, deps.exists, deps.prepare_parent },
				{ "write", "write_new", "remove", "exists", "prepare" })
			helpers.assert_eq({ deps.enable_source, deps.disable_source, deps.select_source, deps.confirm_enabled, deps.confirm_source },
				{ "enable", "disable", "select", "confirm_enabled", "confirm_source" })
			helpers.assert_eq(deps.probe("request", "done"), { "request", "done" })
			helpers.assert_eq(deps.decode_json(deps.encode_json({ n = 1 })), { n = 1 })
			helpers.assert_eq(deps.keycodes_table, { keys = {} })
			helpers.assert_eq(Fresh.default_deps().file_prefix, "ErgoptiRows-")
			helpers.assert_eq(reads, { "/shared/layouts/data/mac_keycodes.json" }, "the menu rebuilds: the table is read once")
			helpers.assert_eq(deps.read("/x"), '{"keys":[]}')
		end)
	end)

	helpers.it("has no key-code table while the shared data cannot be read", function()
		with_production(nil, "{}", function(Fresh, reads)
			helpers.assert_nil(Fresh.default_deps().keycodes_table)
			helpers.assert_eq(#reads, 0)
		end)
		with_production("/shared/", nil, function(Fresh) helpers.assert_nil(Fresh.default_deps().keycodes_table) end)
	end)
end

helpers.describe("layout rows build: its record", record_cases)
helpers.describe("layout rows build: retirements", retirement_cases)
helpers.describe("layout rows build: the production collaborators", production_cases)

--- tests/unit/layouts/engine/registry/test_registry_operations.lua

--- ==============================================================================
--- MODULE: Layout Registry: Each Operation's Answer (macOS)
--- DESCRIPTION:
--- Installing, removing, selecting and adding back a layout, one refusal at a
--- time: the closed code the layout manager words, one answer per call, nothing
--- left half done, and the operation slot free again whatever happened.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Scope = require("tests.support.layouts.registry_engine_scope")
local Fixture = require("tests.support.layouts.registry_fixture")
local call = Fixture.call

local COPY, LOCAL_COPY = Fixture.INSTALLED .. "demo.keylayout", Fixture.LOCAL .. "demo.keylayout"

--- Asserts a refusal and that the next operation may run.
local function refused(registry, answer, code, detail, dispatched, label)
	helpers.assert_eq({ answer[1], answer[2], answer.dispatched }, { false, code, dispatched }, label)
	helpers.assert_contains(tostring(answer[3]), detail, label)
	helpers.assert_nil(registry.snapshot({ exists = function() return false end, read = function() return nil end,
		decode_json = Json.decode, local_dir = "/none/", layouts_dir = "/none/", settings = registry.settings(),
		bundle_names = function() return {} end, active_sources = function() return {} end }).busy, label)
end

local function install_cases()
	helpers.it("installs a downloaded layout and answers its state", function()
		Fixture.run({ shipped = true }, function(registry, deps, mac, lines)
			local answer = call(registry.install, "demo", deps)
			helpers.assert_eq({ answer[1], answer.dispatched }, { true, true })
			local state = answer[2]
			helpers.assert_eq({ state.entry.id, state.path, state.source, state.enabled, state.pending_activation, state.consent, state.reason },
				{ "demo", COPY, "network", true, false, true, nil })
			helpers.assert_eq({ mac.files[COPY], mac.files[LOCAL_COPY] }, { mac.text, mac.text })
			helpers.assert_eq(mac.calls, { { "enable", COPY, "Demo" },
				{ "confirm", "Demo Keyboard", { register_path = COPY, refresh = false } } })
			helpers.assert_eq({ Scope.count(lines, "start"), Scope.count(lines, "success"), Scope.count(lines, "error") }, { 2, 2, 0 }, "the refresh and the installation")
			local again = call(registry.install, "demo", deps)
			helpers.assert_eq({ again[1], again[2].consent }, { true, false }, "an update asks for no consent")
			helpers.assert_eq(mac.calls[4], { "confirm", "Demo Keyboard", { register_path = COPY, refresh = true } })
			helpers.assert_eq({ lines[#lines][1], lines[#lines][2] }, { "success", "layout_registry" })
		end)
	end)

	helpers.it("refuses an installation with the code of what stopped it, writing nothing", function()
		for _, case in ipairs({
			{ "unknown_layout", "not a registry layout id", false, function() end, "../demo" },
			{ "unknown_layout", "not in the registry index", true, function() end, "other" },
			{ "record_failed", "record", false, function(_, mac) mac.files[Fixture.RECORD] = "{" end },
			{ "download_failed", "could not connect", true, function(_, mac) mac.served = {} end },
			{ "download_failed", "could not connect", true, function(_, mac) mac.served["demo.keylayout"] = nil end },
			{ "download_failed", "", true, function(_, mac) mac.served["demo.keylayout"] = "tampered" end },
			{ "unsupported_platform", "macOS", true, function(_, mac)
				mac.served["index.json"] = Json.encode({ schema_version = 1,
					layouts = { Fixture.entry(mac.text, { platforms = { "linux", "windows" } }) } })
			end },
			{ "foreign_file", COPY, true, function(_, mac) mac.files[COPY] = "the user's own" end },
			{ "foreign_file", LOCAL_COPY, true, function(_, mac) mac.files[LOCAL_COPY] = "an older copy" end },
			{ "bundle_scan_failed", "", true, function(deps) deps.bundle_names = function() error("refused") end end },
			{ "bundle_scan_failed", "", true, function(_, mac) mac.provided = nil end },
			{ "bundle_scan_failed", "", true, function(_, mac) mac.provided = "text" end },
			{ "provided_by_bundle", "Demo Keyboard", true, function(_, mac) mac.provided = { ["Demo Keyboard"] = true } end },
			{ "write_failed", "no folder", true, function(deps) deps.prepare_parent = function() return false, "no folder" end end },
			{ "write_failed", "disk full", true, function(deps) deps.create = function() return false, "error", "disk full" end end },
			{ "write_failed", "exclusive", true, function(deps) deps.create = nil end },
		}) do
			Fixture.run({}, function(registry, deps, mac, lines)
				case[4](deps, mac)
				local kept = { mac.files[COPY], mac.files[LOCAL_COPY], mac.files[Fixture.RECORD] }
				local answer = call(registry.install, case[5] or "demo", deps)
				local label = case[1] .. " " .. case[2]
				refused(registry, answer, case[1], case[2], case[3], label)
				helpers.assert_eq({ mac.files[COPY], mac.files[LOCAL_COPY], mac.files[Fixture.RECORD] }, kept, label)
				helpers.assert_eq(mac.calls, {}, label)
				if case[1] == "bundle_scan_failed" then helpers.assert_eq(Scope.count(lines, "warn"), 1, "and why") end
				if case[5] ~= "../demo" then helpers.assert_true(Scope.count(lines, "error") >= 1, label) end
			end)
		end
	end)
end

local function interrupted_install_cases()
	helpers.it("logs a Mac known to be offline as no fault", function()
		for _, part in ipairs({ "index.json", "demo.keylayout" }) do
			Fixture.run({}, function(registry, deps, mac, lines)
				mac.served[part], mac.report = nil, { kind = "offline" }
				helpers.assert_eq(call(registry.install, "demo", deps)[2], "download_failed")
				local last = lines[#lines]
				helpers.assert_eq(last[1], "info", part)
			end)
		end
	end)

	helpers.it("keeps the copies it made when the record cannot follow, and names them", function()
		for _, case in ipairs({
			{ "record_failed", function(deps) deps.write = function() return false, "disk full" end end, { COPY, LOCAL_COPY } },
			{ "record_failed", function(deps)
				deps.prepare_parent = function(path) return path ~= Fixture.RECORD, "no such volume" end
			end, { "folder of " .. Fixture.RECORD .. ": no such volume", COPY, LOCAL_COPY } },
			{ "write_failed", function(deps, mac)
				local create = deps.create
				deps.create = function(path, text)
					if path == COPY then return false, "error" end
					return create(path, text)
				end
			end, { LOCAL_COPY } },
		}) do
			Fixture.run({}, function(registry, deps, mac)
				case[2](deps, mac)
				local answer = call(registry.install_local, mac.entry, mac.text, deps)
				refused(registry, answer, case[1], "retained", true)
				for _, path in ipairs(case[3]) do helpers.assert_contains(answer[3], path) end
				helpers.assert_nil(mac.files[Fixture.RECORD])
			end)
		end
	end)
end

local function composed_cases()
	helpers.it("installs a composed layout without any catalogue", function()
		Fixture.run({}, function(registry, deps, mac, lines)
			mac.served = {}
			local answer = call(registry.install_local, mac.entry, mac.text, deps)
			helpers.assert_eq({ answer[1], answer.dispatched, answer[2].source, answer[2].path, answer[2].enabled, answer[2].consent },
				{ true, true, "composer", COPY, true, true })
			helpers.assert_true(answer[2].entry == mac.entry)
			helpers.assert_eq({ Scope.count(lines, "start"), Scope.count(lines, "success") }, { 1, 1 })
			local again = call(registry.install_local, mac.entry, mac.text, deps)
			helpers.assert_eq(again[2].consent, false)
			helpers.assert_eq(mac.calls[4][3].refresh, true)
		end)
	end)

	helpers.it("refuses a composed layout with the code of what stopped it", function()
		for _, case in ipairs({
			{ "unknown_layout", "", false, function(_, mac) mac.entry = "text" end },
			{ "unknown_layout", "Bad Id", false, function(_, mac) mac.entry = Fixture.entry(mac.text, { id = "Bad Id" }) end },
			{ "record_failed", "record", false, function(_, mac) mac.files[Fixture.RECORD] = "{" end },
			{ "foreign_file", COPY, false, function(_, mac) mac.files[COPY] = "the user's own" end },
			{ "bundle_scan_failed", "", false, function(_, mac) mac.provided = nil end },
			{ "provided_by_bundle", "Demo Keyboard", false, function(_, mac) mac.provided = { ["Demo Keyboard"] = true } end },
			{ "invalid", "checksum", true, function(_, mac) mac.entry.sha256 = string.rep("0", 64) end },
			{ "invalid", "", true, function(deps) deps.transport.sha256 = function(_, done) done(nil, "no digest") end end },
			{ "write_failed", "no folder", true, function(deps) deps.prepare_parent = function() return false, "no folder" end end },
		}) do
			Fixture.run({}, function(registry, deps, mac)
				case[4](deps, mac)
				refused(registry, call(registry.install_local, mac.entry, mac.text, deps), case[1], case[2], case[3], case[1])
				helpers.assert_eq(mac.calls, {})
			end)
		end
	end)
end

--- What enabling a layout can come to: the collaborators' answers, then the state.
local ENABLES = {
	{ function(deps) deps.enable_source = function(_, _, done) done(false, "", "process_failed"); return true end end,
		{ enabled = false, pending_activation = false, consent = false, reason = "process_failed" }, "warn" },
	{ function(deps) deps.confirm_source = function(_, _, done) done(false, nil, "unreadable"); return true end end,
		{ enabled = false, pending_activation = false, consent = false, reason = "unreadable" }, "error" },
	{ function(deps) deps.confirm_source = function(_, _, done) done(true, { enabled = false }); return true end end,
		{ enabled = false, pending_activation = true, consent = false, reason = "macos_requires_logout" }, "warn" },
	{ function(deps)
		deps.confirm_source = function(_, _, done) done(true, { enabled = 1 }); return true end
		deps.pending.record = function() return "yes" end
	end, { enabled = false, pending_activation = false, consent = false, reason = "pending_record_failed" }, "error" },
}

local function enable_cases()
	helpers.it("installs a layout macOS does not turn on, and says why", function()
		for index, case in ipairs(ENABLES) do
			for _, source in ipairs({ "network", "composer" }) do
				Fixture.run({ shipped = true }, function(registry, deps, mac, lines)
					case[1](deps)
					local answer = source == "network" and call(registry.install, "demo", deps)
						or call(registry.install_local, mac.entry, mac.text, deps)
					local state = answer[2]
					helpers.assert_eq({ answer[1], state.source }, { true, source })
					helpers.assert_eq({ enabled = state.enabled, pending_activation = state.pending_activation,
						consent = state.consent, reason = state.reason }, case[2], "case " .. index)
					helpers.assert_eq(Scope.count(lines, case[3]), 1, "case " .. index)
					helpers.assert_eq(mac.pending.demo, index == 3 and "Demo Keyboard" or nil)
				end)
			end
		end
	end)

	helpers.it("forgets a pending activation once macOS turned the layout on", function()
		Fixture.run({ installed = true }, function(registry, deps, mac, lines)
			mac.pending.demo = "Demo Keyboard"
			local answer = call(registry.add_source, "demo", deps)
			helpers.assert_eq({ answer[1], answer[2], answer.dispatched }, { true, { id = "demo", enabled = true, pending_activation = false }, true })
			helpers.assert_nil(mac.pending.demo)
			helpers.assert_eq(mac.calls, { { "enable", COPY, "Demo" },
				{ "confirm", "Demo Keyboard", { register_path = COPY, refresh = true } } })
			helpers.assert_eq({ Scope.count(lines, "start"), Scope.count(lines, "success"), Scope.count(lines, "info") }, { 1, 1, 1 })
		end)
	end)

	helpers.it("adds a layout back, pending at worst, or answers why it could not", function()
		for index, case in ipairs(ENABLES) do
			Fixture.run({ installed = true }, function(registry, deps)
				case[1](deps)
				local answer = call(registry.add_source, "demo", deps)
				if index == 3 then
					helpers.assert_eq({ answer[1], answer[2] }, { true, { id = "demo", enabled = false, pending_activation = true } })
				else
					helpers.assert_eq({ answer[1], answer[2], answer[3] }, { false, "add_source_failed", case[2].reason })
				end
			end)
		end
	end)

	helpers.it("warns when the fresh read could not start", function()
		Fixture.run({ installed = true }, function(registry, deps, _, lines)
			deps.confirm_source = function() return false end
			registry.add_source("demo", function() error("nothing was read") end, deps)
			helpers.assert_eq(Scope.count(lines, "warn"), 1)
		end)
	end)
end

local function select_cases()
	helpers.it("selects an installed layout by its keyboard name", function()
		Fixture.run({ installed = true }, function(registry, deps, mac, lines)
			local answer = call(registry.select, "demo", deps)
			helpers.assert_eq({ answer[1], answer[2], answer.dispatched }, { true, { id = "demo" }, true })
			helpers.assert_eq(mac.calls, { { "select", "Demo Keyboard", "Demo Keyboard" } })
			helpers.assert_eq({ Scope.count(lines, "start"), Scope.count(lines, "success") }, { 1, 1 })
			deps.select_source = function(_, _, done) done(false, "", "MISS"); return "dispatched" end
			answer = call(registry.select, "demo", deps)
			helpers.assert_eq({ answer[1], answer[2], answer[3], answer.dispatched }, { false, "select_failed", "MISS", "dispatched" })
			helpers.assert_eq(Scope.count(lines, "error"), 1)
		end)
	end)

	helpers.it("neither selects, adds nor removes what is not installed or cannot be read", function()
		Fixture.run({ installed = true }, function(registry, deps, mac)
			for _, name in ipairs({ "select", "add_source", "uninstall" }) do
				for _, id in ipairs({ "other", "../demo" }) do
					refused(registry, call(registry[name], id, deps), "not_installed", id, false, name)
				end
			end
			mac.files[Fixture.RECORD] = "{"
			for _, name in ipairs({ "select", "add_source" }) do
				refused(registry, call(registry[name], "demo", deps), "not_installed", "record", false, name)
			end
			refused(registry, call(registry.uninstall, "demo", deps), "record_failed", "record", false)
			helpers.assert_eq(mac.calls, {})
		end)
	end)
end

helpers.describe("layout registry (macOS): installing from the catalogue", install_cases)
helpers.describe("layout registry (macOS): an interrupted installation", interrupted_install_cases)
helpers.describe("layout registry (macOS): installing a composed layout", composed_cases)
helpers.describe("layout registry (macOS): what enabling came to", enable_cases)
helpers.describe("layout registry (macOS): selecting and adding back", select_cases)

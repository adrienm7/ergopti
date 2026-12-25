--- tests/unit/layouts/engine/registry/test_registry_details.lua

--- ==============================================================================
--- MODULE: Layout Registry Details (macOS)
--- DESCRIPTION:
--- What the layout page tells beside a failure code: which layout, which file and
--- which copies are left on the disk, so the user can act on it; and the cases of
--- the registry where a file or a record changes in the middle of an operation.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Scope = require("tests.support.layouts.registry_engine_scope")
local Fixture = require("tests.support.layouts.registry_fixture")
local call = Fixture.call

local COPY, LOCAL_COPY = Fixture.INSTALLED .. "demo.keylayout", Fixture.LOCAL .. "demo.keylayout"
local INVERSE = "settings.engine.migration.file_inverse"
local NEW = "<keyboard version='2'/>"

--- Asserts the exact failure an operation answers.
local function fails(answer, code, detail)
	helpers.assert_eq({ answer[1], answer[2], answer[3] }, { false, code, detail })
end

--- Changes the platforms, the name or the presence of the catalogue's layout.
local function serve(mac, changes)
	mac.served["index.json"] = Json.encode({ schema_version = 1, layouts = { Fixture.entry(mac.text, changes) } })
end

local function name_cases()
	helpers.it("names the layout a refused installation is about", function()
		local provided = "an installed Ergopti bundle already provides Demo Keyboard"
		local unlisted = "installed keyboard bundles could not be listed"
		for _, case in ipairs({
			{ "../demo", "unknown_layout", "'../demo' is not a registry layout id", function() end },
			{ "other", "unknown_layout", "the layout 'other' is not in the registry index", function() end },
			{ "demo", "unsupported_platform", "the layout 'demo' is not published for macOS", function(mac) serve(mac, { platforms = { "linux" } }) end },
			{ "demo", "bundle_scan_failed", unlisted, function(mac) mac.provided = nil end, true },
			{ "demo", "provided_by_bundle", provided, function(mac) mac.provided = { ["Demo Keyboard"] = true } end, true },
		}) do
			Fixture.run({}, function(registry, deps, mac)
				case[4](mac)
				fails(call(registry.install, case[1], deps), case[2], case[3])
				if case[5] then fails(call(registry.install_local, mac.entry, mac.text, deps), case[2], case[3]) end
			end)
		end
		Fixture.run({}, function(registry, deps, mac)
			mac.entry = Fixture.entry(mac.text, { id = "Bad Id" })
			fails(call(registry.install_local, mac.entry, mac.text, deps), "unknown_layout", "'Bad Id' is not a layout id")
			fails(call(registry.uninstall, "other", deps), "not_installed", "the layout 'other' was not installed here")
			for _, name in ipairs({ "select", "add_source" }) do
				fails(call(registry[name], "other", deps), "not_installed", "the layout 'other' is not installed")
			end
		end)
	end)

	helpers.it("lists an installed layout that declares no keyboard name", function()
		Fixture.run({}, function(registry, deps, mac)
			mac.entry.keyboard_name = nil
			helpers.assert_eq(call(registry.install_local, mac.entry, mac.text, deps)[1], true)
			mac.active = { { selected = true, id = "Demo Keyboard" } }
			local picker = registry.picker(deps)
			helpers.assert_eq({ #picker.layouts, picker.active }, { 1, "" })
		end)
	end)

	helpers.it("tells the composer whether its own layout types now", function()
		Fixture.run({}, function(registry, deps, mac)
			local id = registry.composer_settings().id
			local entry = Fixture.entry(mac.text, { id = id, family = registry.composer_settings().family, keyboard_name = "Mine" })
			helpers.assert_eq(call(registry.install_local, entry, mac.text, deps)[1], true)
			for _, typing in ipairs({ true, false }) do
				mac.active = { { selected = typing, id = "Mine", name = "Mine" }, { selected = not typing, id = "French", name = "French" } }
				helpers.assert_eq(call(registry.composer_open, deps)[1].active, typing)
			end
		end)
	end)

	helpers.it("sorts the menu's layouts by name, in whatever order they were installed", function()
		Fixture.run({}, function(registry, deps, mac)
			local names = { "Echo", "Alpha", "Delta", "Bravo", "Golf", "Charlie", "Foxtrot" }
			for _, name in ipairs(names) do
				local entry = Fixture.entry(mac.text, { id = name:reverse():lower(), name = name, keyboard_name = name })
				helpers.assert_eq(call(registry.install_local, entry, mac.text, deps)[1], true, name)
			end
			local shown = {}
			for _, entry in ipairs(registry.picker(deps).layouts) do shown[#shown + 1] = entry.name end
			table.sort(names)
			helpers.assert_eq(shown, names)
		end)
	end)
end

local function installation_cases()
	helpers.it("prepares the folder of each copy and says which one it could not make", function()
		Fixture.run({}, function(registry, deps, mac)
			local prepared = {}
			deps.prepare_parent = function(path) prepared[#prepared + 1] = path; return true end
			helpers.assert_eq(call(registry.install_local, mac.entry, mac.text, deps)[1], true)
			helpers.assert_eq({ prepared[1], prepared[2], prepared[3] }, { LOCAL_COPY, COPY, Fixture.RECORD })
		end)
		for _, case in ipairs({
			{ LOCAL_COPY, "cannot create " .. LOCAL_COPY .. ": disk full" },
			{ COPY, "cannot create " .. COPY .. ": disk full; created copies retained at " .. LOCAL_COPY },
		}) do
			Fixture.run({}, function(registry, deps, mac)
				local create = deps.create
				deps.create = function(path, text)
					if path == case[1] then return false, "error", "disk full" end
					return create(path, text)
				end
				fails(call(registry.install_local, mac.entry, mac.text, deps), "write_failed", case[2])
			end)
		end
	end)

	helpers.it("names both copies when the record can no longer be read once they are made", function()
		Fixture.run({}, function(registry, deps, mac)
			local create = deps.create
			deps.create = function(path, text)
				if path == COPY then mac.files[Fixture.RECORD] = "{" end
				return create(path, text)
			end
			local answer = call(registry.install_local, mac.entry, mac.text, deps)
			helpers.assert_eq({ answer[1], answer[2] }, { false, "record_failed" })
			helpers.assert_contains(answer[3], "; created copies retained at " .. LOCAL_COPY .. ", " .. COPY)
		end)
	end)

	helpers.it("stages no extension over a copy the user edited", function()
		local manifest = "[meta]"
		local function part(path, text)
			return { file = "demo/" .. path, path = path, size = #text, sha256 = Fixture.digest(text) }
		end
		for _, edited in ipairs({ true, false }) do
			Fixture.run({ installed = true }, function(registry, deps, mac)
				serve(mac, { extension = { id = "demo", name = "Demo", sha256 = Fixture.digest("both"),
					files = { part("manifest.toml", manifest), part("demo.keylayout", mac.text) } } })
				mac.served["manifest.toml"] = manifest
				if edited then mac.files[COPY] = "edited" end
				local answer = call(registry.install, "demo", deps)
				helpers.assert_eq({ answer[1], edited and answer[2] or nil }, { not edited, edited and "foreign_file" or nil })
				local staged = 0
				for path in pairs(mac.files) do if path:find("/extensions/", 1, true) then staged = staged + 1 end end
				helpers.assert_eq(staged, edited and 0 or 2)
			end)
		end
	end)
end

local function change_cases()
	helpers.it("names the file a removal could not finish", function()
		Fixture.run({ installed = true }, function(registry, deps)
			deps.remove_exact = function() return false, "read-only" end
			fails(call(registry.uninstall, "demo", deps), "write_failed",
				"removal not confirmed for " .. COPY .. "; the file may have been removed: read-only")
		end)
		Fixture.run({ installed = true }, function(registry, deps, mac)
			mac.files[LOCAL_COPY] = nil
			deps.disable_source = function(_, _, done) mac.files[LOCAL_COPY] = "new"; done(true, "OK"); return true end
			fails(call(registry.uninstall, "demo", deps), "foreign_file",
				"a previously absent layout path is no longer absent: " .. LOCAL_COPY)
		end)
	end)

	helpers.it("says that a publication raised, and where its copies are", function()
		local Real = require(INVERSE)
		local module = { for_current_writer = function()
			local inverse, writer = Real.for_current_writer()
			writer.publish_if_unchanged = function(path) error("raised at " .. path, 0) end
			return inverse, writer
		end }
		local Writer = require("core.text.engine.toml_codec.writer")
		local publish = Writer.publish_if_unchanged
		Fixture.run({ installed = true, scope = { [INVERSE] = module } }, function(registry, deps, mac)
			local before = Json.encode(mac.files)
			local ok, answer = pcall(call, registry.install_local, Fixture.entry(NEW, { version = "2.0.0" }), NEW, deps)
			Writer.publish_if_unchanged = publish
			helpers.assert_true(ok, tostring(answer))
			fails(answer, "write_failed", "raised at " .. LOCAL_COPY)
			helpers.assert_eq(Json.encode(mac.files), before)
		end)
	end)

	helpers.it("undoes each step once, even when a restored copy is edited before the next try", function()
		Fixture.run({ installed = true }, function(registry, deps, mac)
			local replace, blocked = deps.replace_exact, false
			deps.replace_exact = function(path, text, expected)
				if path == Fixture.RECORD and not blocked then blocked = true; return false, "read-only" end
				if path == LOCAL_COPY and blocked == true then return false, "read-only" end
				return replace(path, text, expected)
			end
			local entry = Fixture.entry(NEW, { version = "2.0.0" })
			helpers.assert_contains(call(registry.install_local, entry, NEW, deps)[3], "rollback remains pending")
			helpers.assert_eq({ mac.files[LOCAL_COPY], mac.files[COPY] }, { NEW, mac.text }, "the second copy is restored")
			mac.files[COPY], blocked = "edited since", "over"
			local answer = call(registry.uninstall, "demo", deps)
			helpers.assert_eq(answer[2], "foreign_file", "the cleanup ended; the edited copy is what stops the removal")
			helpers.assert_eq({ mac.files[LOCAL_COPY], mac.files[COPY] }, { mac.text, "edited since" })
		end)
	end)
end

--- Runs a case where the shared files whose path holds `part` cannot be read.
local function without_data(part, body)
	local real = require("core.fs.adapters.file_system")
	Scope.run(Fixture.MODULE, { ["core.fs.adapters.file_system"] = setmetatable({ read = function(path, ...)
		if path:find(part, 1, true) then return nil end
		return real.read(path, ...)
	end }, { __index = real }) }, body)
end

local function unusable_cases()
	helpers.it("gives the reason its settings gave, and logs what no answer carries", function()
		without_data("defaults.json", function(registry, lines)
			local _, reason = registry.settings()
			helpers.assert_eq({ registry.composer_settings() }, { nil, reason })
			helpers.assert_eq({ pcall(registry.shipped_extension_root) }, { false, reason })
			local function errors(run)
				local before = Scope.count(lines, "error")
				run()
				return Scope.count(lines, "error") - before
			end
			helpers.assert_eq(errors(function() call(function(done) return registry.install("demo", done) end, nil) end), 1)
			helpers.assert_eq(errors(function() registry.composer_open(function() end) end), 1)
			local saved = call(function(done) return registry.composer_save({}, done) end, nil)
			helpers.assert_eq({ saved[3], saved[4] }, { reason, false }, "the composition is not used")
			local ok, err = pcall(registry.add_source, "demo", function() end)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "declares no registry.failures.add_source")
		end)
	end)

	helpers.it("answers why a layout could not be added back, and logs a refusal", function()
		without_data("updater/data/defaults.json", function(registry)
			local _, reason = registry.settings()
			local answer = call(function(done) return registry.add_source("demo", done) end, nil)
			fails(answer, "add_source_failed", reason)
			helpers.assert_eq({ answer.dispatched, type(reason) }, { false, "string" })
			helpers.assert_eq(call(function(done) return registry.composer_save({}, done) end, nil)[3], reason)
		end)
		Fixture.run({ installed = true }, function(registry, deps, _, lines)
			deps.confirm_source = function(_, _, done) done(false, nil, "unreadable"); return true end
			local before = Scope.count(lines, "error")
			fails(call(registry.add_source, "demo", deps), "add_source_failed", "unreadable")
			helpers.assert_eq(Scope.count(lines, "error") - before, 2, "the state it could not read, then the refusal")
		end)
	end)

	helpers.it("warns about the shipped extension only when the app ships none", function()
		Fixture.run({}, function(registry, deps, mac, lines)
			helpers.assert_nil(registry.shipped_extension_root(deps))
			helpers.assert_eq(Scope.count(lines, "warn"), 1)
			local folder = Fixture.SHIPPED .. deps.settings.ergopti_family
			mac.files[folder .. "/manifest.toml"] = "x"
			helpers.assert_eq(registry.shipped_extension_root(deps), { pack = folder })
			helpers.assert_eq(Scope.count(lines, "warn"), 1)
		end)
	end)
end

helpers.describe("layout registry details (macOS): the layout a refusal names", name_cases)
helpers.describe("layout registry details (macOS): the copies of an installation", installation_cases)
helpers.describe("layout registry details (macOS): files changed on the way", change_cases)
helpers.describe("layout registry details (macOS): an unusable registry", unusable_cases)

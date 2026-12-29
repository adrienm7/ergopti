--- tests/unit/metrics/settings/test_preferences_contract.lua

--- ==============================================================================
--- MODULE: Statistics Preferences Answers (Linux)
--- DESCRIPTION:
--- What the statistics settings read and write in config.toml: the values they
--- answer, the ones they refuse, what a refusal leaves in the file and what the
--- user's log says about it.
--- ==============================================================================

local H = require("tests.helpers")
local World = require("tests.support.metrics.module_world")
local Sandbox = require("tests.lua.settings.unused_keys_contract").sandbox
local Codec = require("core.text.engine.toml_codec")

local FRESH = { "metrics.engine.preferences", "settings.engine.migration.outdated" }

--- The preferences over one isolated config.toml.
local function with_file(source, body)
	Sandbox.with_config(source, function(path)
		local paths = { config = function(name)
			H.assert_eq(name, "config.toml")
			return path
		end }
		World.with({ ["settings.engine.paths"] = paths }, FRESH, function(lines)
			body(require("metrics.engine.preferences"), path, lines)
		end)
	end)
end

H.describe("statistics preferences ownership", function()
	H.it("one owner holds the settings until it is settled (prefs-owner)", function()
		with_file("", function(preferences)
			local pending = true
			local owner = { pending = function() return pending end }
			local other = { pending = function() return false end }
			H.assert_true(preferences.admit())
			H.assert_eq(preferences.acquire("not an owner"), false)
			H.assert_true(preferences.admit(), "a refused claim holds nothing")
			H.assert_eq(preferences.acquire(owner), true)
			H.assert_eq(preferences.admit(), false)
			H.assert_eq(preferences.acquire(other), false)
			H.assert_eq(preferences.release(other), false, "only the owner releases")
			H.assert_eq(preferences.release(owner), false, "an owner with a pending inverse keeps them")
			H.assert_eq(preferences.admit(), false)
			pending = false
			H.assert_eq(preferences.release(owner), true)
			H.assert_true(preferences.admit())
		end)
	end)

	H.it("a held setting is not written (prefs-held)", function()
		with_file("[metrics]\nenabled = true\n", function(preferences, path)
			local before = Sandbox.read_bytes(path)
			preferences.acquire({ pending = function() return false end })
			H.assert_eq(preferences.set("metrics.enabled", false), false)
			H.assert_eq(Sandbox.read_bytes(path), before)
		end)
	end)
end)

H.describe("statistics preferences reading", function()
	H.it("only a declared setting of the right kind is answered (prefs-declared)", function()
		with_file("", function(preferences)
			for _, path in ipairs({ "metrics.nope", "metrics.disabled_apps", "layout.emulation_enabled", false }) do
				local ok, why = pcall(preferences.get, path)
				H.assert_eq(ok, false, tostring(path))
				H.assert_contains(tostring(why), "unknown boolean metrics preference: " .. tostring(path))
			end
			local ok, why = pcall(preferences.get_list, "metrics.enabled")
			H.assert_eq(ok, false)
			H.assert_contains(tostring(why), "unknown array metrics preference: metrics.enabled")
		end)
	end)

	H.it("an absent file answers the shipped defaults (prefs-absent)", function()
		with_file(nil, function(preferences, path, lines)
			local values, source = preferences.snapshot()
			H.assert_eq(source.status, "absent")
			H.assert_nil(source.content)
			H.assert_eq(values["metrics.enabled"], false)
			H.assert_eq(values["metrics.disabled_apps"], {})
			H.assert_nil(Sandbox.read_bytes(path), "reading creates nothing")
			H.assert_eq(World.said(lines, "warn"), "")
		end)
	end)

	H.it("an unreadable file is an error, not a silent default (prefs-unreadable)", function()
		-- A folder where the file should be cannot be read as one.
		local paths = { config = function() return H.driver_root() .. "/tests" end }
		World.with({ ["settings.engine.paths"] = paths }, FRESH, function()
			local ok, why = pcall(require("metrics.engine.preferences").snapshot)
			H.assert_eq(ok, false)
			H.assert_contains(tostring(why), "metrics preferences are unreadable: ")
			H.assert_nil(tostring(why):find("unreadable: nil", 1, true), "the refusal says why")
		end)
	end)

	H.it("a value of another shape is warned and read as the default (prefs-outdated)", function()
		with_file('[metrics]\nenabled = "yes"\ndisabled_apps = "Firefox"\n', function(preferences, _, lines)
			local values = preferences.snapshot()
			H.assert_eq(values["metrics.enabled"], false, "never read as consent")
			H.assert_eq(values["metrics.disabled_apps"], {})
			local warned = World.said(lines, "warn")
			H.assert_contains(warned, "metrics.enabled")
			H.assert_contains(warned, "the value is not a boolean")
			H.assert_contains(warned, "metrics.disabled_apps")
			H.assert_contains(warned, "the value is not a list of strings")
		end)
	end)

	H.it("a list holding anything but strings in order is not a list (prefs-list-shape)", function()
		with_file("", function(preferences)
			for label, bad in pairs({ number = { "a", 2 }, keyed = { "a", other = "b" },
				zero = { "a", [0] = "b" }, fraction = { "a", [1.5] = "b" }, beyond = { "a", [3] = "b" } }) do
				local values = preferences.resolve({ metrics = { disabled_apps = bad } })
				H.assert_eq(values["metrics.disabled_apps"], {}, label)
				H.assert_eq(preferences.set("metrics.disabled_apps", bad), false, label)
			end
		end)
	end)

	H.it("a whole section of another shape is warned and left at defaults (prefs-section)", function()
		with_file("metrics = 4\n", function(preferences, _, lines)
			local values = preferences.snapshot()
			H.assert_eq(values["metrics.enabled"], false)
			H.assert_contains(World.said(lines, "warn"), "a table of settings is expected here")
			H.assert_contains(World.said(lines, "warn"), "metrics", "the warning names the section")
		end)
	end)
end)

H.describe("statistics preferences reading, continued", function()
	H.it("a configuration that did not parse is refused (prefs-unparsed)", function()
		with_file("", function(preferences)
			local ok, why = pcall(preferences.resolve, nil)
			H.assert_eq(ok, false)
			H.assert_contains(tostring(why), "malformed TOML")
		end)
	end)

	H.it("the value a transaction just wrote must have its shape (prefs-written)", function()
		with_file("", function(preferences)
			for path, bad in pairs({ ["metrics.enabled"] = "yes", ["metrics.disabled_apps"] = 3 }) do
				local key = path:sub(9)
				local ok, why = pcall(preferences.resolve, { metrics = { [key] = bad } }, nil, { [path] = true })
				H.assert_eq(ok, false, path)
				H.assert_contains(tostring(why), "preference: " .. path)
				H.assert_eq((pcall(preferences.resolve, { metrics = { [key] = bad } }, nil, {})), true,
					"another write leaves it outdated configuration")
			end
		end)
	end)

	H.it("the cleanup is told of each value read, and of no other (prefs-mark)", function()
		with_file("", function(preferences)
			local marked = {}
			local values = preferences.resolve({ metrics = { enabled = true, disabled_apps = { "a", "b" },
				private_filter_enabled = "no" } }, function(section, key) marked[#marked + 1] = section .. "." .. key end)
			table.sort(marked)
			H.assert_eq(marked, { "metrics.disabled_apps", "metrics.enabled" })
			H.assert_eq(values["metrics.disabled_apps"], { "a", "b" })
			H.assert_eq(values["metrics.enabled"], true)
		end)
	end)

	H.it("the answered list is a copy the caller may change (prefs-copy)", function()
		with_file("", function(preferences)
			local list = { "Firefox" }
			local values = preferences.resolve({ metrics = { disabled_apps = list } })
			values["metrics.disabled_apps"][1] = "changed"
			H.assert_eq(list, { "Firefox" })
			H.assert_eq(preferences.get_list("metrics.disabled_apps"), {})
		end)
	end)

	H.it("strict reading answers unknown for a broken source (prefs-strict)", function()
		local cases = { ["metrics = 4\n"] = "a number section", ["metrics = []\n"] = "an array section",
			['metrics = ["x"]\n'] = "a filled array section", ['[metrics]\nenabled = "yes"\n'] = "a text value" }
		for source, label in pairs(cases) do
			with_file(source, function(preferences)
				H.assert_eq(preferences.get("metrics.enabled"), false, label)
				H.assert_nil(preferences.get("metrics.enabled", true), label)
			end)
		end
		with_file("", function(preferences)
			H.assert_eq(preferences.get("metrics.enabled", true), false, "no section is the default")
		end)
		with_file("[metrics]\nenabled = true\n", function(preferences)
			H.assert_eq(preferences.get("metrics.enabled", true), true)
		end)
	end)
end)

H.describe("statistics preferences writing", function()
	H.it("a file that cannot be written is logged with the reason (prefs-unwritable)", function()
		local paths = { config = function() return os.tmpname() .. "-absent/config.toml" end }
		World.with({ ["settings.engine.paths"] = paths }, FRESH, function(lines)
			H.assert_eq(require("metrics.engine.preferences").set("metrics.enabled", true), false)
			local said = World.said(lines, "error")
			H.assert_contains(said, "was not persisted: ")
			H.assert_nil(said:find("persisted: true", 1, true), said)
			H.assert_nil(said:find("persisted: nil", 1, true), said)
		end)
	end)

	H.it("what is said of a choice is filed under the preferences' name (prefs-log)", function()
		with_file("", function(preferences, _, lines)
			H.assert_eq(preferences.set("metrics.enabled", true), true)
			H.assert_eq(preferences.set("metrics.enabled", "no"), false)
			local own = {}
			for _, line in ipairs(lines) do
				if line.text:find("Metrics preference '", 1, true) then own[#own + 1] = line end
			end
			H.assert_eq(#own, 2)
			World.assert_tag(own, "metrics.engine.preferences")
		end)
	end)

	H.it("a choice is written, logged and answered again (prefs-set)", function()
		with_file("[keep]\nvalue = 1\n", function(preferences, path, lines)
			H.assert_eq(preferences.set("metrics.enabled", true), true)
			H.assert_eq(preferences.set("metrics.disabled_apps", { "a", "b" }), true)
			local document = Codec.decode(Sandbox.read_bytes(path))
			H.assert_eq(document.metrics.enabled, true)
			H.assert_eq(document.metrics.disabled_apps, { "a", "b" })
			H.assert_eq(document.keep.value, 1)
			local said = World.said(lines, "debug")
			H.assert_contains(said, "'metrics.enabled' persisted as true")
			H.assert_contains(said, "'metrics.disabled_apps' persisted as 2 entries")
			H.assert_eq(preferences.set("metrics.enabled", false), true)
			H.assert_nil(Codec.decode(Sandbox.read_bytes(path)).metrics.enabled, "the default is not stored")
		end)
	end)

	H.it("a refused choice changes nothing and is logged (prefs-refused)", function()
		with_file("[metrics]\nenabled = true\n", function(preferences, path, lines)
			local before = Sandbox.read_bytes(path)
			H.assert_eq(preferences.set("metrics.enabled", "no"), false)
			H.assert_contains(World.said(lines, "error"), "require boolean or list values")
			H.assert_eq(preferences.set("metrics.enabled", { "x" }), false)
			H.assert_contains(World.said(lines, "error"), "unknown array metrics preference")
			H.assert_eq(preferences.set("metrics.disabled_apps", { 1 }), false)
			H.assert_contains(World.said(lines, "error"), "require strings")
			H.assert_eq(preferences.set("metrics.nope", true), false)
			H.assert_contains(World.said(lines, "error"), "'metrics.nope' was not persisted")
			H.assert_eq(Sandbox.read_bytes(path), before)
		end)
	end)
end)

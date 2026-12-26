--- _shared/tests/lua/layouts/registry/registry_entries_stores_contract.lua

--- ==============================================================================
--- MODULE: Layout Registry Entries Stores Contract
--- DESCRIPTION:
--- The second half of the entries contract: the editor and Studio stores, the
--- corpus texts, the saved sources of the emulation picker, and the reads of
--- installed and shipped layouts, each with the refusal its caller receives.
--- ==============================================================================

local Fixture = require("tests.lua.layouts.registry.registry_entries_fixture")

local M = {}

local function source_cases(helpers, run)
	helpers.it("builds the editor store over the collaborators", function()
		run(function(env)
			local deps, built = env.deps(), nil
			helpers.assert_eq(env.helpers.with_source(deps, function(operations) built = operations end), true)
			local ports = built.ports
			helpers.assert_true(ports.settings == env.source_settings)
			helpers.assert_eq(ports.config_dir, "/deps-config/")
			for _, key in ipairs({ "read", "read_bounded", "exists", "delete", "encode_json", "decode_json", "list_names" }) do
				helpers.assert_true(ports[key] == deps[key], key)
			end
			helpers.assert_true(ports.decode_toml == require("core.text.engine.toml_codec").decode)
			ports.write("/s", "text")
			helpers.assert_true(env.writes[1][1] == deps and env.writes[1][2] == "/s" and env.writes[1][3] == "text")
			ports.log("info", "x")
			helpers.assert_eq(env.seen[1].level, "info")
			helpers.assert_eq(ports.downloads_dir(), "downloads:function")
			deps.downloads_dir = function() return "/given" end
			env.helpers.with_source(deps, function(operations) built = operations end)
			helpers.assert_eq(built.ports.downloads_dir(), "/given")
		end)
	end)

	helpers.it("builds the Studio store with the given or the installed shared folder", function()
		run(function(env)
			local deps, built = env.deps(), nil
			local function open() env.helpers.with_studio(deps, function(operations) built = operations end) end
			open()
			local ports = built.ports
			helpers.assert_true(ports.settings == env.studio_settings)
			helpers.assert_eq(ports.config_dir, "/deps-config/")
			helpers.assert_eq(ports.shared_dir, "/shared/")
			helpers.assert_true(ports.read_bounded == deps.read_bounded and ports.exists == deps.exists)
			ports.write("/t", "v")
			helpers.assert_true(env.writes[1][1] == deps and env.writes[1][2] == "/t" and env.writes[1][3] == "v")
			ports.log("debug", "y")
			helpers.assert_eq(env.seen[1].level, "debug")
			deps.shared_dir = "/given/"
			open()
			helpers.assert_eq(built.ports.shared_dir, "/given/")
			deps.shared_dir, env.shared_root = nil, nil
			open()
			helpers.assert_nil(built.ports.shared_dir)
		end)
	end)

	helpers.it("refuses an operation whose store is unusable, with the exact reason", function()
		for _, case in ipairs({
			{ store = "with_source", spoil = "settings_value", reason = "no settings" },
			{ store = "with_source", spoil = "source_settings", reason = "no source settings" },
			{ store = "with_source", spoil = "defaults_json", reason = "no shared defaults" },
			{ store = "with_studio", spoil = "studio_settings", reason = "no studio settings" },
			{ store = "with_studio", spoil = "defaults_json", reason = "no shared defaults" },
		}) do
			run(function(env)
				env[case.spoil], env.settings_error = nil, "no settings"
				local refused, ran = {}, 0
				local deps = case.spoil ~= "settings_value" and env.deps() or nil
				local dispatched = env.helpers[case.store](deps, function() ran = ran + 1 end,
					function(reason) refused[#refused + 1] = reason end)
				helpers.assert_eq(dispatched, false, case.spoil)
				helpers.assert_eq(ran, 0)
				helpers.assert_eq(#refused, 1)
				helpers.assert_eq(refused[1], case.reason)
				helpers.assert_eq(env.seen[1].level, "error")
				helpers.assert_true(env.seen[1].text:find(case.reason, 1, true) ~= nil)
			end)
		end
	end)
end

local function corpus_cases(helpers, run)
	local function ports_of(env)
		return { cache_dir = function() return "/cache" end, size = function() end, ensure_dir = function() end,
			rename = function() end, download = function() end }
	end

	helpers.it("reads a corpus text through the driver ports and the registry location", function()
		run(function(env)
			local deps, payload, done = env.deps(), {}, function() end
			deps.studio_corpus_text = ports_of(env)
			deps.settings = { folder = "layouts/registry", owner = "o", repo = "r", branch = "b",
				url_template = "https://h/{owner}/{repo}/{branch}/{folder}/{path}" }
			helpers.assert_eq(env.R.studio_corpus_text(payload, done, deps), true)
			local ports = env.corpus_ports
			helpers.assert_true(env.corpus_read[1] == payload and env.corpus_read[2] == done)
			helpers.assert_true(ports.settings == env.corpus_settings)
			helpers.assert_eq(ports.cache_dir, "/cache")
			helpers.assert_eq(ports.url("fr.txt"), "https://h/o/r/b/corpus/folder/fr.txt")
			helpers.assert_eq(deps.settings.folder, "layouts/registry", "the registry settings are not rewritten")
			for _, key in ipairs({ "size", "ensure_dir", "rename", "download" }) do
				helpers.assert_true(ports[key] == deps.studio_corpus_text[key], key)
			end
			helpers.assert_true(ports.read_bounded == deps.read_bounded and ports.delete == deps.delete)
			ports.log("start", "z")
			helpers.assert_eq(env.seen[1].level, "start")
		end)
	end)

	helpers.it("answers the shipped failure code when no corpus port can serve", function()
		for _, case in ipairs({ { unusable = false, detail = "the driver has no corpus text ports" },
			{ unusable = true, detail = "no settings" } }) do
			run(function(env)
				local answers = {}
				if case.unusable then env.settings_value, env.settings_error = nil, "no settings" end
				local deps = not case.unusable and env.deps() or nil
				local dispatched = env.R.studio_corpus_text({}, function(...) answers[#answers + 1] = { ... } end, deps)
				helpers.assert_eq(dispatched, false)
				helpers.assert_eq(#answers, 1)
				helpers.assert_eq(answers[1][1], false)
				helpers.assert_eq(answers[1][2], "corpus_failed")
				helpers.assert_eq(answers[1][3], case.detail)
				helpers.assert_eq(env.seen[1].level, "error")
				helpers.assert_nil(env.corpus_ports)
			end)
		end
	end)

	helpers.it("raises when the shipped defaults cannot name the refusal", function()
		for _, case in ipairs({ { "defaults_json", "no shared defaults" }, { "corpus_settings", "no corpus settings" } }) do
			run(function(env)
				env[case[1]] = nil
				local ok, failure = pcall(env.R.studio_corpus_text, {}, function() end, env.deps())
				helpers.assert_eq(ok, false)
				helpers.assert_eq(failure, "studio_corpus_text: " .. case[2])
			end)
		end
	end)
end

--- The collaborators of a saved-sources call, with a compiled composition.
local function saved_deps(env, present)
	local deps = env.deps()
	deps.exists = function(path) env.checked = path; return present end
	deps.read = function(path) return "text of " .. path end
	return deps
end

local function saved_cases(helpers, run)
	helpers.it("lists the saved sources with the composed layout's source when it exists", function()
		for _, case in ipairs({ { true, "text of /deps-config/composer/source.toml" }, { false, nil } }) do
			run(function(env)
				local deps, listed = saved_deps(env, case[1]), {}
				local SourceStore = package.loaded["layouts.engine.composer.source_store"]
				local build = SourceStore.new
				SourceStore.new = function(ports)
					local built = build(ports)
					built.saved = function(text) listed[1] = text; return "entries" end
					return built
				end
				helpers.assert_eq(env.R.saved_sources(deps), "entries")
				helpers.assert_eq(env.checked, "/deps-config/composer/source.toml")
				helpers.assert_eq(listed[1], case[2])
				env.composed, env.checked, listed[1] = nil, nil, "stale"
				env.R.saved_sources(deps)
				helpers.assert_nil(env.checked)
				helpers.assert_nil(listed[1])
			end)
		end
	end)

	helpers.it("raises the exact reason when the saved sources cannot be listed", function()
		for _, case in ipairs({ { "settings_value", "no settings" }, { "source_settings", "no source settings" } }) do
			run(function(env)
				env[case[1]], env.settings_error = nil, "no settings"
				local deps = case[1] ~= "settings_value" and env.deps() or nil
				local ok, failure = pcall(env.R.saved_sources, deps)
				helpers.assert_eq(ok, false)
				helpers.assert_eq(failure, "saved_sources: " .. case[2])
			end)
		end
	end)

	helpers.it("emulates a saved source through the composer", function()
		run(function(env)
			local deps, done, payload = env.deps(), function() end, { name = "payload" }
			local SourceStore = package.loaded["layouts.engine.composer.source_store"]
			local build = SourceStore.new
			SourceStore.new = function(ports)
				local built = build(ports)
				built.saved_payload = function(file)
					if file == "good.toml" then return payload end
					return nil, "unreadable source"
				end
				return built
			end
			helpers.assert_eq(env.R.emulate_saved_source("good.toml", done, deps), "emulating")
			local call = env.driver_calls[1]
			helpers.assert_true(call[1] == payload and call[2] == done and call[3] == deps)
			local answers = {}
			local function answer(...) answers[#answers + 1] = { ... } end
			helpers.assert_eq(env.R.emulate_saved_source("bad.toml", answer, deps), false)
			env.source_settings = nil
			helpers.assert_eq(env.R.emulate_saved_source("good.toml", answer, deps), false)
			env.settings_value, env.settings_error = nil, "no settings"
			env.source_settings = {}
			helpers.assert_eq(env.R.emulate_saved_source("good.toml", answer), false)
			helpers.assert_eq(#env.driver_calls, 1)
			helpers.assert_eq(#answers, 3)
			for index, reason in ipairs({ "unreadable source", "no source settings", "no settings" }) do
				helpers.assert_eq(answers[index][1], false)
				helpers.assert_eq(answers[index][2], "write_failed")
				helpers.assert_eq(answers[index][3], reason)
				helpers.assert_eq(env.seen[index].level, "error")
			end
		end)
	end)
end

local function reopening_cases(helpers, run)
	helpers.it("answers the editor with the saved sources, or one of them", function()
		run(function(env)
			local deps, answers = env.deps(), {}
			local function answer(...) answers[#answers + 1] = { ... } end
			local SourceStore = package.loaded["layouts.engine.composer.source_store"]
			local build = SourceStore.new
			local fails = false
			SourceStore.new = function(ports)
				local built = build(ports)
				built.saved_failure = "saved_code"
				built.saved = function()
					if fails then error("no folder", 0) end
					return { { file = "a.toml", name = "A", emulable = true }, { file = "b.toml", name = "b.toml", reason = "unreadable" } }
				end
				built.saved_text = function(name)
					if name == "a.toml" then return "text" end
					return nil, "gone"
				end
				return built
			end
			helpers.assert_eq(env.R.source_saved({}, answer, deps), true)
			env.R.source_saved({ filename = "a.toml" }, answer, deps)
			env.R.source_saved({ filename = "b.toml" }, answer, deps)
			fails = true
			env.R.source_saved({}, answer, deps)
			env.source_settings = nil
			helpers.assert_eq(env.R.source_saved({}, answer, deps), false)
			helpers.assert_eq(answers, {
				{ true, { sources = { { file = "a.toml", name = "A" }, { file = "b.toml", name = "b.toml" } } } },
				{ true, { filename = "a.toml", text = "text" } },
				{ false, "saved_code", "gone" },
				{ false, "saved_code", "no folder" },
				{ false, "write_failed", "no source settings" },
			})
		end)
	end)
end

local function copy_cases(helpers, run)
	helpers.it("reads the composed layout's emulation table from its source folder", function()
		run(function(env)
			local deps = env.deps()
			helpers.assert_eq(env.R.composer_emulation(deps), "emulation")
			helpers.assert_true(env.emulation_read[1] == env.composed and env.emulation_read[3] == deps)
			helpers.assert_eq(env.emulation_read[2], "/deps-config/")
			env.settings_value, env.settings_error = nil, "no settings"
			local value, reason = env.R.composer_emulation()
			helpers.assert_nil(value)
			helpers.assert_eq(reason, "no settings")
			env.composed = nil
			value, reason = env.R.composer_emulation(deps)
			helpers.assert_nil(value)
			helpers.assert_eq(reason, "no composer")
		end)
	end)

	helpers.it("reads an installed copy, or says it is unreadable", function()
		run(function(env)
			local deps = env.deps()
			deps.read = function(path) env.read_path = path; return env.copy end
			env.copy = "layout text"
			local text, reason = env.R.read_local_copy("ergol", deps)
			helpers.assert_eq(text, "layout text")
			helpers.assert_nil(reason)
			helpers.assert_eq(env.read_path, "/local/copies/ergol.keylayout")
			env.copy = nil
			text, reason = env.R.read_local_copy("ergol", deps)
			helpers.assert_nil(text)
			helpers.assert_eq(reason, "the installed copy of 'ergol' is unreadable")
			env.settings_value, env.settings_error = nil, "no settings"
			text, reason = env.R.read_local_copy("ergol")
			helpers.assert_nil(text)
			helpers.assert_eq(reason, "no settings")
		end)
	end)

	helpers.it("digests a text through the driver's port", function()
		run(function(env)
			local deps, done = env.deps(), function() end
			deps.transport.sha256 = function(text, on_done) env.digest = { text, on_done } end
			env.R.sha256_text("abc", done, deps)
			helpers.assert_true(env.digest[1] == "abc" and env.digest[2] == done)
			env.settings_value, env.settings_error, env.digest = nil, "no settings", nil
			local answers = {}
			env.R.sha256_text("abc", function(...) answers[#answers + 1] = { n = select("#", ...), ... } end)
			helpers.assert_eq(#answers, 1)
			helpers.assert_nil(answers[1][1])
			helpers.assert_eq(answers[1][2], "no settings")
			helpers.assert_nil(env.digest)
		end)
	end)
end

local function shipped_cases(helpers, run)
	helpers.it("reads a shipped layout with its index entry", function()
		run(function(env)
			local deps = env.deps()
			deps.read = function(path) if path == "/bundled/b/b.keylayout" then return "B" end end
			env.bundled = { layouts = { { id = "a", file = "a/a.keylayout" }, { id = "b", file = "b/b.keylayout" } } }
			local found, reason = env.R.shipped_layout("b", deps)
			helpers.assert_true(found.entry == env.bundled.layouts[2])
			helpers.assert_eq(found.text, "B")
			helpers.assert_nil(reason)
			helpers.assert_true(env.bundled_for == deps)
			found, reason = env.R.shipped_layout("a", deps)
			helpers.assert_nil(found)
			helpers.assert_eq(reason, "the shipped a layout is unreadable")
			found, reason = env.R.shipped_layout("c", deps)
			helpers.assert_nil(found)
			helpers.assert_eq(reason, "the app ships no c layout")
			env.bundled = nil
			helpers.assert_eq(select(2, env.R.shipped_layout("b", deps)), "the app ships no b layout")
			env.bundled, deps.bundled_dir = { layouts = { { id = "b", file = "b/b.keylayout" } } }, nil
			helpers.assert_eq(select(2, env.R.shipped_layout("b", deps)), "the shipped b layout is unreadable")
			env.settings_value, env.settings_error = nil, "no settings"
			helpers.assert_eq(select(2, env.R.shipped_layout("b")), "no settings")
		end)
	end)

	helpers.it("answers the committed extension roots, or raises why it cannot", function()
		run(function(env)
			env.record = { layouts = {} }
			helpers.assert_eq(env.R.extension_roots(env.deps())[1], "/root-1")
			helpers.assert_eq(env.extension_calls[1][1], "/local/")
			helpers.assert_true(env.extension_calls[1][2] == env.record)
			env.record, env.record_error = nil, "record is not JSON"
			local ok, failure = pcall(env.R.extension_roots, env.deps())
			helpers.assert_eq(ok, false)
			helpers.assert_eq(failure, "record is not JSON")
			env.settings_value, env.settings_error = nil, "no settings"
			ok, failure = pcall(env.R.extension_roots)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(failure, "no settings")
			helpers.assert_eq(#env.extension_calls, 1)
		end)
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	local function run(body) return Fixture.with_entries(body) end
	helpers.describe("layout registry entries: editor and Studio stores (shared contract)", function()
		source_cases(helpers, run)
		corpus_cases(helpers, run)
	end)
	helpers.describe("layout registry entries: saved and installed layouts (shared contract)", function()
		saved_cases(helpers, run)
		reopening_cases(helpers, run)
		copy_cases(helpers, run)
		shipped_cases(helpers, run)
	end)
end

return M

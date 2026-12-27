--- tests/unit/shortcuts/actions/test_chatgpt_outcomes.lua

--- ==============================================================================
--- MODULE: ChatGPT Address Outcomes Tests (Linux)
--- DESCRIPTION:
--- What each refusal of the ChatGPT address leaves behind: the value kept, the
--- log line naming the failure, and nothing launched. The file, the writer and
--- the launcher are stand-ins; the value schema and the manifest are the real
--- ones.
--- ==============================================================================

local helpers = require("tests.helpers")

local Manifest = require("menu.engine.manifest_reader")

local DEPENDENCIES = {
	"core.logger.engine.shim", "core.process.adapters.shell_runner", "core.text.engine.toml_codec.writer",
	"settings.engine.paths", "settings.engine.migration.outdated",
}

local DEFAULT = Manifest.default_for("shortcuts.chatgpt_url")

--- Runs `body` against a fresh module reading `world.content`.
local function with_chatgpt(world, body)
	local saved = {}
	for _, name in ipairs(DEPENDENCIES) do saved[name] = package.loaded[name] or false end
	local seen = { logs = {}, outdated = {}, commands = {}, writes = {} }
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "info", "warn", "error" }) do
		logger[level] = function(tag, message, detail)
			assert(tag == "shortcuts.engine.chatgpt", "a log line names its owner: " .. tostring(tag))
			seen.logs[#seen.logs + 1] = level .. ": " .. string.format(message, detail)
		end
	end
	package.loaded["core.logger.engine.shim"] = logger
	package.loaded["settings.engine.migration.outdated"] = {
		report = function(segments, detail, sink)
			seen.outdated[#seen.outdated + 1] = { table.concat(segments, "."), detail, sink == logger }
		end,
	}
	package.loaded["settings.engine.paths"] = { config = function(name) return "/cfg/" .. name end }
	package.loaded["core.text.engine.toml_codec.writer"] = {
		read_classified = function(path)
			seen.read_path = path
			local status = world.status or (world.content and "ok" or "absent")
			return world.content, status, world.detail
		end,
		batch_write = function(path, operations, files, source)
			seen.writes[#seen.writes + 1] = { path, operations, files, source }
			if world.write_raises then error("disk gone", 0) end
			return world.committed, world.write_detail
		end,
	}
	package.loaded["core.process.adapters.shell_runner"] = {
		has_command = function(name) return name == "xdg-open" and world.no_opener ~= true end,
		quote = function(value) return "<" .. value .. ">" end,
		run = function(command)
			seen.commands[#seen.commands + 1] = command
			return world.run_fails ~= true
		end,
	}
	local ok, err = pcall(function()
		body(helpers.fresh_module("shortcuts.engine.chatgpt"), seen)
	end)
	for name, module in pairs(saved) do package.loaded[name] = module or nil end
	if not ok then error(err, 0) end
end

local STORED = '[shortcuts]\nchatgpt_url = "https://stored.example"\n'

helpers.describe("ChatGPT address outcomes", function()

	helpers.it("chatgpt: the shipped default is the manifest one and a web address", function()
		with_chatgpt({}, function(Chat)
			helpers.assert_eq(Chat.DEFAULT_URL, DEFAULT)
			helpers.assert_eq(Chat.is_valid(DEFAULT), true)
			helpers.assert_eq(Chat.is_valid("ftp://x"), false)
		end)
	end)

	helpers.it("chatgpt: a manifest default that is no web address stops the module", function()
		local real = Manifest.default_for
		Manifest.default_for = function() return "ftp://bad" end
		local ok, err = pcall(with_chatgpt, {}, function() end)
		Manifest.default_for = real
		helpers.assert_eq(ok, false)
		helpers.assert_contains(err, "manifest default for 'shortcuts.chatgpt_url' is not an HTTP(S) URL")
	end)

	helpers.it("chatgpt: absent, empty and stored values", function()
		for _, case in ipairs({
			{ world = {}, url = DEFAULT },
			{ world = { content = "" }, url = DEFAULT },
			{ world = { content = "[other]\na = 1\n" }, url = DEFAULT },
			{ world = { content = "[shortcuts]\nunknown = 1\n" }, url = DEFAULT },
			{ world = { content = STORED }, url = "https://stored.example" },
		}) do
			with_chatgpt(case.world, function(Chat, seen)
				helpers.assert_eq(select("#", Chat.get_url()), 1, "only the address is returned")
				helpers.assert_eq(Chat.get_url(), case.url)
				helpers.assert_eq(seen.read_path, "/cfg/config.toml")
				helpers.assert_eq(seen.outdated, {})
			end)
		end
	end)

	helpers.it("chatgpt: a value of the wrong shape is reported and the default kept", function()
		for _, case in ipairs({
			{ content = 'shortcuts = "old"\n', path = "shortcuts", why = "a table of settings is expected here" },
			{ content = "[shortcuts]\nchatgpt_url = 5\n", path = "shortcuts.chatgpt_url", why = "the value is not an HTTP(S) URL" },
		}) do
			with_chatgpt({ content = case.content }, function(Chat, seen)
				helpers.assert_eq(Chat.get_url(), DEFAULT)
				helpers.assert_eq(seen.outdated, { { case.path, case.why, true } })
			end)
		end
	end)

	helpers.it("chatgpt: only a valid stored address is marked as read", function()
		with_chatgpt({}, function(Chat)
			local marks = {}
			local function mark(...) marks[#marks + 1] = { ... } end
			Chat.mark_config_reads({ shortcuts = { chatgpt_url = "https://a.example" } }, mark)
			Chat.mark_config_reads({ shortcuts = { chatgpt_url = "nope" } }, mark)
			Chat.mark_config_reads({}, mark)
			helpers.assert_eq(marks, { { "shortcuts", "chatgpt_url" } })
		end)
	end)

	helpers.it("chatgpt: an unreadable or malformed file is an error, never a default", function()
		with_chatgpt({ status = "error", detail = "permission denied" }, function(Chat)
			local ok, err = pcall(Chat.get_url)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "ChatGPT configuration is unreadable: permission denied")
		end)
		with_chatgpt({ content = "[[[" }, function(Chat)
			local ok, err = pcall(Chat.get_url)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "ChatGPT configuration is malformed")
		end)
	end)

end)

helpers.describe("ChatGPT address writes and launches", function()

	helpers.it("chatgpt: a saved address is written against the source just read", function()
		with_chatgpt({ content = STORED, committed = true }, function(Chat, seen)
			helpers.assert_eq(Chat.set_url("https://new.example"), true)
			helpers.assert_eq(#seen.writes, 1)
			helpers.assert_eq(seen.writes[1][1], "/cfg/config.toml")
			helpers.assert_eq(seen.writes[1][2], { Manifest.sparse_operation("shortcuts.chatgpt_url", "https://new.example") })
			helpers.assert_eq(seen.writes[1][4], { status = "ok", content = STORED })
			helpers.assert_eq(seen.logs, { "info: ChatGPT URL updated." })
		end)
	end)

	helpers.it("chatgpt: a failed write is reported and logged with its cause", function()
		for _, case in ipairs({
			{ world = { committed = false, write_detail = "conflict" }, log = "conflict" },
			{ world = { committed = "maybe", write_detail = "odd" }, log = "odd" },
			{ world = { write_raises = true }, log = "disk gone" },
			{ world = { status = "error", detail = "denied" }, log = "denied" },
		}) do
			with_chatgpt(case.world, function(Chat, seen)
				helpers.assert_eq(Chat.set_url("https://new.example"), false)
				helpers.assert_eq(#seen.logs, 1)
				helpers.assert_contains(seen.logs[1], "error: ChatGPT URL was not persisted: ")
				helpers.assert_contains(seen.logs[1], case.log)
			end)
		end
	end)

	helpers.it("chatgpt: a refused address is logged and never written", function()
		with_chatgpt({ committed = true }, function(Chat, seen)
			helpers.assert_eq(Chat.set_url("file:///etc/passwd"), false)
			helpers.assert_eq(seen.writes, {})
			helpers.assert_eq(#seen.logs, 1)
			helpers.assert_contains(seen.logs[1], "error: Refusing a ChatGPT URL")
		end)
	end)

	helpers.it("chatgpt: the address opens in the browser, detached and quoted", function()
		with_chatgpt({ content = STORED }, function(Chat, seen)
			helpers.assert_eq(Chat.open(), true)
			helpers.assert_eq(seen.commands, { "/usr/bin/xdg-open <https://stored.example> >/dev/null 2>&1 &" })
			helpers.assert_eq(seen.logs, {})
		end)
	end)

	helpers.it("chatgpt: a missing opener or a refused launch is logged", function()
		with_chatgpt({ no_opener = true }, function(Chat, seen)
			helpers.assert_eq(Chat.open(), false)
			helpers.assert_eq(seen.commands, {})
			helpers.assert_contains(seen.logs[1], "error: xdg-open is unavailable")
		end)
		with_chatgpt({ run_fails = true }, function(Chat, seen)
			helpers.assert_eq(Chat.open(), false)
			helpers.assert_eq(#seen.commands, 1)
			helpers.assert_contains(seen.logs[1], "error: The ChatGPT URL could not be opened.")
		end)
	end)

end)

helpers.describe("ChatGPT address configuration ownership", function()

	helpers.it("chatgpt: a held configuration refuses both a change and a launch", function()
		with_chatgpt({ content = STORED, committed = true }, function(Chat, seen)
			local owner, other = {}, {}
			helpers.assert_eq(Chat.acquire_configuration("token"), false)
			helpers.assert_eq(Chat.acquire_configuration(nil), false)
			helpers.assert_eq(Chat.acquire_configuration(owner), true)
			helpers.assert_eq(Chat.acquire_configuration(other), false)
			helpers.assert_eq(Chat.set_url("https://new.example"), false)
			helpers.assert_eq(Chat.open(), false)
			helpers.assert_eq(seen.writes, {})
			helpers.assert_eq(seen.commands, {})
			helpers.assert_eq(Chat.release_configuration(other), false)
			helpers.assert_eq(Chat.release_configuration(nil), false)
			helpers.assert_eq(Chat.open(), false, "still held")
			helpers.assert_eq(Chat.release_configuration(owner), true)
			helpers.assert_eq(Chat.release_configuration(owner), false)
			helpers.assert_eq(Chat.open(), true)
		end)
	end)

	helpers.it("chatgpt: a scoped candidate is read, and a written one must be a web address", function()
		with_chatgpt({}, function(Chat)
			local good = { shortcuts = { chatgpt_url = "https://c.example" } }
			local bad = { shortcuts = { chatgpt_url = "nope" } }
			helpers.assert_eq(Chat.configuration_candidate(good, true), "https://c.example")
			helpers.assert_eq(Chat.configuration_candidate(good), "https://c.example")
			helpers.assert_eq(Chat.configuration_candidate(bad), DEFAULT)
			helpers.assert_eq(Chat.configuration_candidate({}, true), DEFAULT)
			helpers.assert_eq(Chat.configuration_candidate({ shortcuts = "old" }, true), DEFAULT)
			local ok, err = pcall(Chat.configuration_candidate, bad, true)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "ChatGPT shortcut URL must be an HTTP(S) URL")
		end)
	end)

end)

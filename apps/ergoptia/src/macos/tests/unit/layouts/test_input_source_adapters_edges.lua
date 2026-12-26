--- tests/unit/layouts/test_input_source_adapters_edges.lua

--- ==============================================================================
--- MODULE: Input Source And Layout File Adapters, Edge Behaviour
--- DESCRIPTION:
--- The refusals and the bookkeeping the nominal tests leave open in
--- layouts/adapters/input_source_broker.lua, input_source_selector.lua and
--- keyboard_layout_files.lua.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Loads the broker over a setter that records each native call.
--- @param options table|nil { fail = boolean, keycodes = false|table }
--- @return table context { broker, calls, native, errors, keycodes }
local function broker_context(options)
	options = options or {}
	local context = { calls = 0, errors = 0 }
	local logger = helpers.make_logger_stub()
	logger.error = function() context.errors = context.errors + 1 end
	package.loaded["core.logger.engine.logger"] = logger
	context.keycodes = { inputSourceChanged = function(callback)
		context.calls = context.calls + 1
		if context.fail then error("native setter failed") end
		context.native = callback
	end }
	context.broker = helpers.load_with_stubs("layouts.adapters.input_source_broker",
		{ keycodes = context.keycodes })
	context.fail = options.fail
	return context
end

helpers.describe("input source broker: subscribers", function()
	helpers.it("refuses an unnamed subscriber or a callback that cannot be called", function()
		local context = broker_context()
		for _, case in ipairs({ { nil, print }, { "", print }, { 3, print }, { "id", nil }, { "id", "text" } }) do
			helpers.assert_eq(context.broker.subscribe(case[1], case[2]), false)
		end
		for _, id in ipairs({ "", 3 }) do helpers.assert_eq(context.broker.unsubscribe(id), false) end
		helpers.assert_eq(context.broker.unsubscribe(nil), false)
		helpers.assert_eq(context.calls, 0)
		helpers.assert_eq(context.errors, 8)
		helpers.assert_eq(context.broker.is_subscribed("id"), false)
		helpers.assert_eq(context.broker.is_subscribed(3), false)
	end)

	helpers.it("replaces one name and keeps one native callback for it", function()
		local context = broker_context()
		local seen = {}
		context.broker.subscribe("a", function() seen[#seen + 1] = "old" end)
		context.broker.subscribe("a", function() seen[#seen + 1] = "new" end)
		context.native()
		helpers.assert_eq(seen, { "new" })
		helpers.assert_eq(context.calls, 1)
		helpers.assert_eq(context.broker.is_subscribed("a"), true)
	end)

	helpers.it("notifies a fixed snapshot in name order", function()
		local context = broker_context()
		local seen = {}
		for _, id in ipairs({ "d", "b", "e", "a", "c" }) do
			context.broker.subscribe(id, function() seen[#seen + 1] = id end)
		end
		context.broker.subscribe("0", function()
			context.broker.unsubscribe("e")
			context.broker.subscribe("f", function() seen[#seen + 1] = "f" end)
		end)
		context.native()
		helpers.assert_eq(seen, { "a", "b", "c", "d", "e" })
	end)

end)

helpers.describe("input source broker: the native slot", function()
	helpers.it("notifies many subscribers in name order, whatever they are called", function()
		for round = 1, 12 do
			local context = broker_context()
			local seen, names = {}, {}
			for index = 1, 15 do
				local id = string.format("%d subscriber %d", index * 7 % 16, index * round)
				names[index] = id
				context.broker.subscribe(id, function() seen[#seen + 1] = id end)
			end
			context.native()
			table.sort(names)
			helpers.assert_eq(seen, names, "round " .. round)
		end
	end)

	helpers.it("unsets nothing for a name that leaves while others stay or before any install", function()
		local context = broker_context()
		helpers.assert_eq(context.broker.unsubscribe("never"), true)
		helpers.assert_eq(context.calls, 0)
		context.broker.subscribe("a", print)
		context.broker.subscribe("b", print)
		helpers.assert_eq(context.broker.unsubscribe("a"), true)
		helpers.assert_eq(context.calls, 1)
		helpers.assert_eq(context.broker.is_subscribed("a"), false)
		helpers.assert_eq(context.broker.unsubscribe("b"), true)
		helpers.assert_eq(context.broker.unsubscribe("b"), true)
		helpers.assert_eq(context.calls, 2, "an unset slot is not unset again")
		context.broker.subscribe("c", print)
		helpers.assert_eq(context.calls, 3, "and is installed again")
	end)

	helpers.it("keeps the previous callback when the dispatcher cannot be installed", function()
		local context = broker_context()
		local seen = {}
		context.broker.subscribe("a", function() seen[#seen + 1] = "first" end)
		local dispatcher = context.native
		context.fail = true
		helpers.assert_eq(context.broker.unsubscribe("a"), false)
		helpers.assert_eq(context.broker.subscribe("b", print), false)
		helpers.assert_eq(context.broker.is_subscribed("b"), false)
		context.fail = false
		helpers.assert_eq(context.broker.subscribe("b", function() seen[#seen + 1] = "b" end), true)
		helpers.assert_eq(context.calls, 4)
		context.broker.subscribe("c", function() end)
		helpers.assert_eq(context.calls, 4, "a certain dispatcher is not reinstalled")
		dispatcher()
		helpers.assert_eq(seen, { "b" })
	end)

	helpers.it("refuses to subscribe without the native callback API", function()
		for _, keycodes in ipairs({ false, {} }) do
			local context = broker_context()
			_G.hs.keycodes = keycodes or nil
			package.loaded["layouts.adapters.input_source_broker"] = nil
			local broker = require("layouts.adapters.input_source_broker")
			helpers.assert_eq(broker.subscribe("a", print), false)
			helpers.assert_eq(broker.is_subscribed("a"), false)
			helpers.assert_eq(context.errors, 1)
		end
	end)
end)

helpers.describe("input source broker: repairing a doubtful slot", function()
	helpers.it("installs again after an installation that failed", function()
		local context = broker_context({ fail = true })
		helpers.assert_eq(context.broker.subscribe("a", print), false)
		context.fail = false
		helpers.assert_eq(context.broker.subscribe("a", print), true)
		helpers.assert_eq({ context.calls, context.errors }, { 2, 1 })
	end)

	helpers.it("installs again after a removal it could not perform", function()
		for index, lose in ipairs({
			function(context) context.fail = true end,
			function(context) context.keycodes.inputSourceChanged = nil end,
			function() _G.hs.keycodes = nil end,
		}) do
			local context = broker_context()
			local setter = context.keycodes.inputSourceChanged
			context.broker.subscribe("a", print)
			lose(context)
			helpers.assert_eq(context.broker.unsubscribe("a"), false, "case " .. index)
			helpers.assert_eq(context.errors, 1, "case " .. index)
			context.fail, context.keycodes.inputSourceChanged, _G.hs.keycodes = false, setter, context.keycodes
			local before = context.calls
			helpers.assert_eq(context.broker.subscribe("b", print), true, "case " .. index)
			helpers.assert_eq(context.calls, before + 1, "case " .. index)
		end
	end)

	helpers.it("logs nothing for subscribers that succeed", function()
		local context = broker_context()
		context.broker.subscribe("a", function() end)
		context.native()
		helpers.assert_eq(context.errors, 0)
	end)
end)

--- Loads the command builder over a helper resolver answering as told.
--- @param answer function Returns what the resolver returns.
--- @return table selector
local function selector_over(answer)
	package.loaded["keyboard.adapters.karabiner.lease_helper"] = { resolve = answer }
	package.loaded["layouts.adapters.input_source_selector"] = nil
	local selector = require("layouts.adapters.input_source_selector")
	package.loaded["keyboard.adapters.karabiner.lease_helper"] = nil
	return selector
end

helpers.describe("input source commands: refusals", function()
	helpers.it("accepts an identifier of exactly the byte limit", function()
		local selector = selector_over(function() return "/bin/launcher", nil, {} end)
		local identifier = string.rep("i", 1024)
		local executable, arguments, _, reason = selector.command(identifier)
		helpers.assert_eq({ executable, arguments[2], reason }, { "/bin/launcher", identifier, nil })
		helpers.assert_nil((selector.command(identifier .. "i")))
		helpers.assert_eq(select(4, selector.command("\0leading")), "invalid_source")
		helpers.assert_eq(select(4, selector.command_named("French", identifier .. "i")), "invalid_source")
	end)

	helpers.it("passes on why the helper is unavailable, and never answers a partial command", function()
		local cases = {
			{ function() return nil, "bundle moved" end, "bundle moved" },
			{ function() return "", nil, {} end, "helper_unavailable" },
			{ function() return 5, nil, {} end, "helper_unavailable" },
			{ function() return "/bin/launcher", nil, "environment" end, "helper_unavailable" },
		}
		for index, case in ipairs(cases) do
			local executable, arguments, environment, reason = selector_over(case[1]).command("id")
			helpers.assert_eq({ executable, arguments, environment, reason },
				{ nil, nil, nil, case[2] }, "case " .. index)
		end
	end)

	helpers.it("refuses a replacement list that is not a dense list of pairs", function()
		local selector = selector_over(function() error("must not resolve") end)
		local pair = { old_id = "a", new_id = "b" }
		for index, entries in ipairs({ "pairs", { "pair" }, { pair, [1.5] = pair }, { pair, [0] = pair },
			{ pair, [-1] = pair }, { pair, name = pair } }) do
			helpers.assert_eq(select(4, selector.upgrade(entries)), "invalid_entries", "case " .. index)
		end
		helpers.assert_eq(select(4, selector.upgrade(nil)), "invalid_entries")
		-- A constructor hole keeps the length, so only the per-key rules refuse these.
		for index, entries in ipairs({ { pair, nil, pair }, { pair, nil, pair, [1.5] = pair },
			{ pair, nil, pair, [0] = pair }, { pair, nil, pair, name = pair },
			{ { old_id = "", new_id = "b" } } }) do
			helpers.assert_eq(select(4, selector.upgrade(entries)), "invalid_entries", "hole case " .. index)
		end
	end)
end)

--- Loads the build files adapter over a scripted file system.
--- @param filesystem table
--- @return table files
--- @param warnings table|nil Receives one entry per warning.
local function files_over(filesystem, warnings)
	local previous = package.loaded["core.fs.adapters.file_system"]
	package.loaded["core.fs.adapters.file_system"] = filesystem
	local logger = helpers.make_logger_stub()
	logger.warn = function(...) if warnings then warnings[#warnings + 1] = string.format(select(2, ...)) end end
	package.loaded["core.logger.engine.logger"] = logger
	package.loaded["layouts.adapters.keyboard_layout_files"] = nil
	local files = require("layouts.adapters.keyboard_layout_files")
	package.loaded["core.fs.adapters.file_system"] = previous
	package.loaded["layouts.adapters.keyboard_layout_files"] = nil
	return files
end

helpers.describe("keyboard layout build files: refusals", function()
	helpers.it("creates only an absolute .keylayout file from a text", function()
		local created = {}
		local files = files_over({ create_if_absent = function(path, text)
			created[#created + 1] = { path, text }
			return true
		end })
		for index, case in ipairs({ { nil, "x" }, { 3, "x" }, { "Rows.keylayout", "x" }, { "/.keylayout", "x" },
			{ "/a.keylayout.bak", "x" }, { "/a_keylayout", "x" }, { "/a.keylayout", nil } }) do
			local written, reason = files.write_new(case[1], case[2])
			helpers.assert_eq({ written, reason }, { false, "a build is an absolute .keylayout path and its text" }, "case " .. index)
		end
		helpers.assert_eq(created, {})
		helpers.assert_eq({ files.write_new("/a.keylayout", "t") }, { true })
		helpers.assert_eq(created, { { "/a.keylayout", "t" } })
	end)

	helpers.it("answers why a build was not created", function()
		local cases = {
			{ { false, "exists" }, "/a.keylayout already exists" },
			{ { false, "error", "disk full" }, "disk full" },
			{ { "yes", "error" }, "the build could not be created" },
		}
		for index, case in ipairs(cases) do
			local files = files_over({ create_if_absent = function() return (table.unpack or unpack)(case[1]) end })
			local written, reason = files.write_new("/a.keylayout", "t")
			helpers.assert_eq({ written, reason }, { false, case[2] }, "case " .. index)
		end
	end)

	helpers.it("removes only what is proven to be a regular file", function()
		for index, answer in ipairs({ { nil, "error", "denied" }, { { mode = "file" }, "error" },
			{ nil, "ok" }, { { mode = "directory" }, "ok" } }) do
			local warnings = {}
			local files = files_over({ classify_no_follow = function() return answer[1], answer[2], answer[3] end }, warnings)
			local real_remove, asked = os.remove, 0
			os.remove = function() asked = asked + 1; return true end
			local ran, removed, reason = pcall(files.remove, "/a.keylayout")
			os.remove = real_remove
			helpers.assert_eq({ ran, removed, reason, asked }, { true, false, "not a regular file", 0 }, "case " .. index)
			helpers.assert_eq(#warnings, 1)
			helpers.assert_contains(warnings[1], "(" .. ({ "denied", "file", "ok", "directory" })[index] .. ")", "why it is left in place")
		end
	end)

	helpers.it("removes a regular file, and an absent one is already removed", function()
		for index, case in ipairs({ { { { mode = "file" }, "ok" }, 1 }, { { nil, "absent" }, 0 } }) do
			local files = files_over({ classify_no_follow = function() return case[1][1], case[1][2] end })
			local real_remove, asked = os.remove, 0
			os.remove = function() asked = asked + 1; return true end
			local ran, removed, reason = pcall(files.remove, "/a.keylayout")
			os.remove = real_remove
			helpers.assert_eq({ ran, removed, reason, asked }, { true, true, nil, case[2] }, "case " .. index)
		end
	end)

	helpers.it("answers why the system refused to remove the file", function()
		local files = files_over({ classify_no_follow = function() return { mode = "file" }, "ok" end })
		local real_remove = os.remove
		os.remove = function() return nil, "read-only volume" end
		local ran, removed, reason = pcall(files.remove, "/a.keylayout")
		os.remove = real_remove
		helpers.assert_eq({ ran, removed, reason }, { true, false, "read-only volume" })
	end)
end)

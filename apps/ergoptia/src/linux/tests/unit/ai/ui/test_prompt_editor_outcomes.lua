--- tests/unit/ai/ui/test_prompt_editor_outcomes.lua

--- ==============================================================================
--- MODULE: Prompt Editor Bridge Outcomes
--- DESCRIPTION:
--- Drives ai/ui/prompt_editor/bridge.lua through a fake webview manager and
--- checks what each page message returns, what reaches the page, what the save
--- owner receives and which editor session survives.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local SWAPPED = { "core.ui.ui.webview_manager", "core.i18n.engine.i18n", "core.logger.engine.shim",
	"ai.ui.prompt_editor.bridge" }

--- Runs a body against a private bridge instance and a recording window owner.
local function with_editor(body)
	local previous = {}
	for _, name in ipairs(SWAPPED) do previous[name] = package.loaded[name] end
	local world = { shown = {}, hidden = {}, evals = {}, logs = {}, notices = {}, visible = false,
		window_epoch = 40, show_ok = true, hide_ok = true, eval_ok = true, live = true }
	local manager = {
		show = function(name)
			world.shown[#world.shown + 1] = name
			if world.on_show then local hook = world.on_show; world.on_show = nil; hook() end
			return world.show_ok
		end,
		hide = function(name)
			world.hidden[#world.hidden + 1] = name
			if world.on_hide then local hook = world.on_hide; world.on_hide = nil; hook() end
			return world.hide_ok
		end,
		is_visible = function(name)
			world.visible_asked = name
			if world.on_visible then local hook = world.on_visible; world.on_visible = nil; hook() end
			return world.visible
		end,
		current_epoch = function(name)
			world.epoch_asked = name
			if world.on_epoch then local hook = world.on_epoch; world.on_epoch = nil; hook() end
			return world.window_epoch
		end,
		eval_js = function(name, script)
			world.evals[#world.evals + 1] = { name = name, script = script }
			if world.eval_raises then error("eval refused") end
			return world.eval_ok
		end,
		page_current = function(name, epoch)
			world.live_asked = { name, epoch }
			if world.on_live then local hook = world.on_live; world.on_live = nil; hook() end
			if world.live_raises then error("page gone") end
			return world.live
		end,
	}
	world.manager = manager
	package.loaded["core.ui.ui.webview_manager"] = manager
	package.loaded["core.i18n.engine.i18n"] = { get = function(key) return "T:" .. key end }
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "warn", "error" }) do
		logger[level] = function(_, message) world.logs[#world.logs + 1] = level .. ": " .. message end
	end
	package.loaded["core.logger.engine.shim"] = logger
	package.loaded["ai.ui.prompt_editor.bridge"] = nil
	world.bridge = require("ai.ui.prompt_editor.bridge")
	world.state = { notify_error = function(key) world.notices[#world.notices + 1] = key end }
	local ok, err = xpcall(function() body(world, world.bridge) end, debug.traceback)
	for _, name in ipairs(SWAPPED) do package.loaded[name] = previous[name] end
	if not ok then error(err, 0) end
end

--- Sends "ready" and returns the data the page was given.
local function ready(world, context)
	local result = world.bridge.on_message({ action = "ready" }, world.state, context)
	return result, result and result.data
end

--- A save or cancel message addressed to the session whose data is given.
local function message(data, action, fields)
	local payload = { action = action, edit_id = data.edit_id, epoch = data.epoch }
	for k, v in pairs(fields or {}) do payload[k] = v end
	return payload
end

local function saving(data, fields)
	local payload = message(data, "save", { name = "Name", prompt = "Prompt", batch = false })
	for k, v in pairs(fields or {}) do payload[k] = v end
	return payload
end

--- Opens an editor collecting the candidates its save owner receives.
local function open(world, existing, opts)
	local received = {}
	local owner = { accept = true }
	local ok = world.bridge.open(existing, function(candidate)
		received[#received + 1] = candidate
		if owner.hook then owner.hook() end
		if owner.raises then error("disk full") end
		return owner.accept
	end, opts)
	return ok, received, owner
end

helpers.describe("prompt editor bridge: opening", function()
	helpers.it("answers the prompt_bridge messages", function()
		with_editor(function(_, bridge) helpers.assert_eq(bridge.bridge_name, "prompt_bridge") end)
	end)

	helpers.it("refuses to open without a save callback", function()
		with_editor(function(world, bridge)
			helpers.assert_eq(bridge.open(nil, "not a function"), false)
			helpers.assert_eq(#world.shown, 0)
			helpers.assert_eq(bridge.is_open(), false)
		end)
	end)

	helpers.it("refuses a window manager that cannot show or cannot hide", function()
		for _, missing in ipairs({ "show", "hide" }) do
			with_editor(function(world, bridge)
				world.manager[missing] = nil
				helpers.assert_eq(open(world), false, missing)
				helpers.assert_eq(bridge.is_open(), false, missing)
				helpers.assert_eq(#world.shown, 0, missing)
			end)
		end
	end)

	helpers.it("shows the prompt_editor window and owns one session", function()
		with_editor(function(world, bridge)
			helpers.assert_eq(open(world), true)
			helpers.assert_eq(world.shown, { "prompt_editor" })
			helpers.assert_eq(world.epoch_asked, "prompt_editor")
			helpers.assert_eq(bridge.is_open(), true)
		end)
	end)

	helpers.it("retires the session when the native window does not open", function()
		with_editor(function(world, bridge)
			world.show_ok = false
			helpers.assert_eq(open(world), false)
			helpers.assert_eq(bridge.is_open(), false)
		end)
	end)

	helpers.it("yields to the editor opened while its window was being shown", function()
		with_editor(function(world, bridge)
			local inner
			world.on_show = function() inner = bridge.open({ id = "user_inner", label = "Inner" }, function() return true end) end
			helpers.assert_eq(open(world), false)
			helpers.assert_eq(inner, true)
			local _, data = ready(world)
			helpers.assert_eq(data.name, "Inner")
		end)
	end)

	helpers.it("yields to the editor opened while the window epoch was read", function()
		with_editor(function(world, bridge)
			local inner
			world.on_epoch = function()
				world.window_epoch = 41
				inner = bridge.open({ id = "user_inner", label = "Inner" }, function() return true end)
				world.window_epoch = 99
			end
			helpers.assert_eq(open(world), false)
			helpers.assert_eq(inner, true)
			-- The successor keeps its own window epoch, not the late read of the first.
			local result = ready(world, { epoch = 41 })
			helpers.assert_eq(result.pushed, true)
		end)
	end)

	helpers.it("replaces a visible editor only after its window hid", function()
		with_editor(function(world, bridge)
			local _, first_saves = open(world, { id = "user_a", label = "A" })
			local _, first = ready(world)
			world.visible, world.hide_ok = true, false
			helpers.assert_eq(bridge.open({ id = "user_b", label = "B" }, function() return true end), false)
			helpers.assert_eq(world.visible_asked, "prompt_editor")
			helpers.assert_eq(world.hidden, { "prompt_editor" })
			helpers.assert_eq(#world.shown, 1, "no second window was requested")
			local result = bridge.on_message(saving(first), world.state)
			helpers.assert_eq(result.saved, true)
			helpers.assert_eq(first_saves[1].id, "user_a", "the retained session still saves to its owner")
		end)
	end)

	helpers.it("replaces a hidden editor without hiding anything", function()
		with_editor(function(world, bridge)
			open(world, { id = "user_a", label = "A" })
			helpers.assert_eq(bridge.open({ id = "user_b", label = "B" }, function() return true end), true)
			helpers.assert_eq(#world.hidden, 0)
			local _, data = ready(world)
			helpers.assert_eq(data.edit_id, "user_b")
		end)
	end)

	helpers.it("replaces a visible editor after hiding it", function()
		with_editor(function(world, bridge)
			open(world, { id = "user_a", label = "A" })
			world.visible = true
			helpers.assert_eq(bridge.open({ id = "user_b", label = "B" }, function() return true end), true)
			helpers.assert_eq(world.hidden, { "prompt_editor" })
			helpers.assert_eq(#world.shown, 2)
			local _, data = ready(world)
			helpers.assert_eq(data.edit_id, "user_b")
		end)
	end)

	helpers.it("treats a manager without a visibility query as hidden", function()
		with_editor(function(world, bridge)
			open(world)
			world.manager.is_visible = nil
			helpers.assert_eq(open(world), true)
			helpers.assert_eq(#world.hidden, 0)
		end)
	end)

	for _, hook in ipairs({ "on_visible", "on_hide" }) do
		helpers.it("yields to the editor opened during the replacement's " .. hook, function()
			with_editor(function(world, bridge)
				open(world, { id = "user_a", label = "A" })
				world.visible = true
				world[hook] = function()
					world.visible = false
					bridge.open({ id = "user_inner", label = "Inner" }, function() return true end)
				end
				helpers.assert_eq(bridge.open({ id = "user_outer", label = "Outer" }, function() return true end), false)
				local _, data = ready(world)
				helpers.assert_eq(data.edit_id, "user_inner")
			end)
		end)
	end

	helpers.it("opens without a window epoch when the manager cannot tell one", function()
		with_editor(function(world)
			world.manager.current_epoch = nil
			helpers.assert_eq(open(world), true)
			helpers.assert_eq(ready(world, { epoch = 7 }).pushed, true, "ready binds the first page epoch")
			helpers.assert_eq(ready(world, { epoch = 8 }).pushed, false, "a second epoch is stale")
		end)
	end)
end)

helpers.describe("prompt editor bridge: the page's first data", function()
	helpers.it("seeds a new profile with translated defaults", function()
		with_editor(function(world)
			open(world)
			local result, data = ready(world)
			helpers.assert_eq(result.pushed, true)
			helpers.assert_eq(data.edit_id, "")
			helpers.assert_eq(data.epoch, 1)
			helpers.assert_eq(data.title, "T:prompt_editor.title_new")
			helpers.assert_eq(data.name, "")
			helpers.assert_eq(data.mode, "parallel")
			helpers.assert_eq(data.prompt, "T:prompt_editor.placeholder_prompt")
			helpers.assert_eq(world.evals[1].name, "prompt_editor")
			local prefix, suffix = "if(window.init) window.init(", ")"
			local script = world.evals[1].script
			helpers.assert_eq(script:sub(1, #prefix), prefix)
			helpers.assert_eq(script:sub(-1), suffix)
			local sent = Json.decode(script:sub(#prefix + 1, -2))
			helpers.assert_eq(sent.title, "T:prompt_editor.title_new")
			helpers.assert_eq(sent.epoch, 1)
		end)
	end)

	helpers.it("seeds an edit from the stored profile", function()
		with_editor(function(world)
			open(world, { id = "user_a", label = "Label", batch = true, system_single = "Single" })
			local _, data = ready(world)
			helpers.assert_eq(data.edit_id, "user_a")
			helpers.assert_eq(data.title, "T:prompt_editor.title_edit")
			helpers.assert_eq(data.name, "Label")
			helpers.assert_eq(data.mode, "batch")
			helpers.assert_eq(data.prompt, "Single")
		end)
	end)

	helpers.it("clones a seed as a new identity", function()
		with_editor(function(world, bridge)
			local _, received = open(world, { id = "user_a", label = "Label", batch = "yes", system_single = "S" },
				{ as_new = true })
			local _, data = ready(world)
			helpers.assert_eq(data.edit_id, "")
			helpers.assert_eq(data.title, "T:prompt_editor.title_new")
			helpers.assert_eq(data.name, "Label")
			helpers.assert_eq(data.mode, "parallel", "only a true batch flag means batch")
			bridge.on_message(saving(data), world.state)
			helpers.assert_true(received[1].id ~= "user_a")
		end)
	end)

	helpers.it("shows the raw prompt when the profile has one, else its single system prompt", function()
		for _, case in ipairs({ { raw = "Raw text", shown = "Raw text" }, { raw = "", shown = "Single" } }) do
			with_editor(function(world)
				open(world, { id = "user_a", label = 12, raw_prompt = case.raw, system_single = "Single" })
				local _, data = ready(world)
				helpers.assert_eq(data.prompt, case.shown)
				helpers.assert_eq(data.name, "", "a label that is not text is not shown")
			end)
		end
	end)

	helpers.it("keeps a requested user_ identity and replaces any other with a generated one", function()
		local cases = { { " user_ab-1_c ", "user_ab-1_c" }, { "other_1", false }, { "user_a b", false },
			{ "xuser_1", false }, { 5, false } }
		for _, case in ipairs(cases) do
			with_editor(function(world, bridge)
				local _, received = open(world, nil, { profile_id = case[1] })
				local _, data = ready(world)
				bridge.on_message(saving(data), world.state)
				if case[2] then
					helpers.assert_eq(received[1].id, case[2])
				else
					helpers.assert_true(received[1].id:match("^user_%d+_1$") ~= nil, received[1].id)
				end
			end)
		end
	end)

	helpers.it("generates an identity for a seed whose stored id is empty or not text", function()
		for _, id in ipairs({ "", 9 }) do
			with_editor(function(world, bridge)
				local _, received = open(world, { id = id, label = "L" })
				local _, data = ready(world)
				helpers.assert_eq(data.edit_id, "")
				bridge.on_message(saving(data), world.state)
				helpers.assert_true(received[1].id:match("^user_%d+_1$") ~= nil, tostring(received[1].id))
			end)
		end
	end)

	helpers.it("numbers each session", function()
		with_editor(function(world, bridge)
			open(world)
			open(world)
			local _, data = ready(world)
			helpers.assert_eq(data.epoch, 2)
			bridge._reset()
			helpers.assert_eq(bridge.is_open(), false)
			open(world)
			local _, fresh = ready(world)
			helpers.assert_eq(fresh.epoch, 1)
		end)
	end)

	helpers.it("falls back to the key when the translator cannot answer", function()
		with_editor(function(world)
			package.loaded["core.i18n.engine.i18n"] = {}
			open(world)
			local _, data = ready(world)
			helpers.assert_eq(data.title, "prompt_editor.title_new")
		end)
	end)

	helpers.it("reports a page that refused or raised on its data", function()
		for _, failure in ipairs({ "refused", "raised" }) do
			with_editor(function(world)
				open(world)
				if failure == "refused" then world.eval_ok = false else world.eval_raises = true end
				local result = ready(world)
				helpers.assert_eq(result.pushed, false, failure)
				helpers.assert_eq(#world.logs, 1, failure)
			end)
		end
	end)

	helpers.it("cannot push through a manager without script evaluation", function()
		with_editor(function(world)
			open(world)
			world.manager.eval_js = nil
			local result = ready(world)
			helpers.assert_eq(result.pushed, false)
			helpers.assert_nil(result.data)
		end)
	end)

	helpers.it("uses the state's window manager when it carries one", function()
		with_editor(function(world)
			open(world)
			local own = {}
			world.state.webview_manager = { eval_js = function(name) own[#own + 1] = name; return true end }
			helpers.assert_eq(ready(world).pushed, true)
			helpers.assert_eq(own, { "prompt_editor" })
			helpers.assert_eq(#world.evals, 0)
		end)
	end)

	helpers.it("sends nothing to a page from another window epoch", function()
		with_editor(function(world)
			open(world)
			local result = ready(world, { epoch = 39 })
			helpers.assert_eq(result.pushed, false)
			helpers.assert_eq(#world.evals, 0)
			helpers.assert_eq(ready(world, { epoch = 40 }).pushed, true)
			helpers.assert_eq(ready(world, {}).pushed, true)
		end)
	end)
end)

helpers.describe("prompt editor bridge: save and cancel", function()
	helpers.it("ignores messages without a session or a table", function()
		with_editor(function(world, bridge)
			helpers.assert_nil(bridge.on_message({ action = "ready" }, world.state))
			open(world)
			helpers.assert_nil(bridge.on_message("ready", world.state))
			helpers.assert_eq(#world.evals, 0)
		end)
	end)

	helpers.it("logs and ignores an unknown action", function()
		with_editor(function(world, bridge)
			open(world)
			local _, data = ready(world)
			helpers.assert_nil(bridge.on_message(message(data, "delete"), world.state))
			helpers.assert_eq(#world.logs, 1)
			helpers.assert_eq(bridge.is_open(), true)
		end)
	end)

	helpers.it("ignores a stale edit id, session epoch or window epoch", function()
		with_editor(function(world, bridge)
			local _, received = open(world, { id = "user_a", label = "A" })
			local _, data = ready(world)
			local stale = saving(data)
			stale.edit_id = "user_b"
			helpers.assert_nil(bridge.on_message(stale, world.state))
			stale = saving(data)
			stale.epoch = data.epoch + 1
			helpers.assert_nil(bridge.on_message(stale, world.state))
			helpers.assert_nil(bridge.on_message(saving(data), world.state, { epoch = 39 }))
			helpers.assert_eq(#received, 0)
			helpers.assert_eq(#world.logs, 3)
			helpers.assert_eq(bridge.on_message(saving(data), world.state, { epoch = 40 }).saved, true)
		end)
	end)

	helpers.it("cancels without saving and closes its window", function()
		with_editor(function(world, bridge)
			local _, received = open(world)
			local _, data = ready(world)
			local result = bridge.on_message(message(data, "cancel"), world.state)
			helpers.assert_eq(result.cancelled, true)
			helpers.assert_eq(result.closed, true)
			helpers.assert_eq(world.hidden, { "prompt_editor" })
			helpers.assert_eq(#received, 0)
			helpers.assert_eq(bridge.is_open(), false)
		end)
	end)

	helpers.it("keeps a settled session until its window closes", function()
		with_editor(function(world, bridge)
			local _, received = open(world)
			local _, data = ready(world)
			local closes = false
			local context = { close_owned_window = function() return closes end }
			local result = bridge.on_message(message(data, "cancel"), world.state, context)
			helpers.assert_eq(result.cancelled, true)
			helpers.assert_eq(result.closed, false)
			helpers.assert_eq(bridge.is_open(), true)
			closes = true
			local retry = bridge.on_message(saving(data), world.state, context)
			helpers.assert_eq(retry.closed, true)
			helpers.assert_nil(retry.saved)
			helpers.assert_eq(#received, 0, "a cancelled editor never saves")
			helpers.assert_eq(#world.hidden, 0, "the page's own closer is used")
			helpers.assert_eq(bridge.is_open(), false)
		end)
	end)

	helpers.it("retains the session when the manager refuses or cannot hide", function()
		for _, case in ipairs({ "refused", "absent" }) do
			with_editor(function(world, bridge)
				open(world)
				local _, data = ready(world)
				if case == "refused" then world.hide_ok = false else world.manager.hide = nil end
				local result = bridge.on_message(message(data, "cancel"), world.state)
				helpers.assert_eq(result.closed, false, case)
				helpers.assert_eq(bridge.is_open(), true, case)
			end)
		end
	end)

	helpers.it("keeps the editor opened by the closing window", function()
		with_editor(function(world, bridge)
			open(world)
			local _, data = ready(world)
			local context = { close_owned_window = function()
				bridge.open({ id = "user_next", label = "Next" }, function() return true end)
				return true
			end }
			local result = bridge.on_message(message(data, "cancel"), world.state, context)
			helpers.assert_eq(result.closed, true)
			helpers.assert_eq(bridge.is_open(), true)
		end)
	end)

	helpers.it("saves the trimmed name, the prompt byte for byte and the profile's hidden options", function()
		with_editor(function(world, bridge)
			local stops = { "a", "b" }
			local _, received = open(world, { id = "user_a", label = "Old", batch = false, system_single = "Old",
				system_multi = "Multi", system_multi_template = "Tpl", stop_sequences = stops, extra = "dropped" })
			local _, data = ready(world)
			local result = bridge.on_message(saving(data, { name = "  New  ", prompt = " Body \n", batch = true }),
				world.state)
			helpers.assert_eq(result.saved, true)
			helpers.assert_eq(result.closed, true)
			local saved = received[1]
			helpers.assert_eq(saved.id, "user_a")
			helpers.assert_eq(saved.label, "New")
			helpers.assert_eq(saved.batch, true)
			helpers.assert_eq(saved.system_single, " Body \n")
			helpers.assert_eq(saved.system_multi, "Multi")
			helpers.assert_eq(saved.system_multi_template, "Tpl")
			helpers.assert_nil(saved.raw_prompt)
			helpers.assert_nil(saved.extra)
			helpers.assert_eq(saved.stop_sequences, { "a", "b" })
			helpers.assert_true(saved.stop_sequences ~= stops, "the seed's list stays detached")
			helpers.assert_eq(bridge.is_open(), false)
		end)
	end)

	helpers.it("saves a raw profile's text as its raw prompt and keeps the hidden template", function()
		with_editor(function(world, bridge)
			local _, received = open(world, { id = "user_a", label = "Raw", raw_prompt = "old", system_single = "T" })
			local _, data = ready(world)
			bridge.on_message(saving(data, { prompt = "new raw " }), world.state)
			helpers.assert_eq(received[1].raw_prompt, "new raw ")
			helpers.assert_eq(received[1].system_single, "T")
		end)
	end)

	helpers.it("refuses a blank name, a blank prompt or a missing mode", function()
		local cases = { { name = "  " }, { name = "" }, { name = 4 }, { prompt = " \n " }, { prompt = "" },
			{ prompt = false }, { batch = "true" } }
		for index, fields in ipairs(cases) do
			with_editor(function(world, bridge)
				local _, received = open(world)
				local _, data = ready(world)
				local result = bridge.on_message(saving(data, fields), world.state)
				helpers.assert_eq(result.saved, false, "case " .. index)
				helpers.assert_eq(result.closed, false, "case " .. index)
				helpers.assert_eq(#received, 0, "case " .. index)
				helpers.assert_eq(bridge.is_open(), true, "case " .. index)
			end)
		end
	end)

	helpers.it("answers busy to messages sent while the owner is saving", function()
		with_editor(function(world, bridge)
			local _, received, owner = open(world)
			local _, data = ready(world)
			local again, cancel
			owner.hook = function()
				owner.hook = nil
				again = bridge.on_message(saving(data), world.state)
				cancel = bridge.on_message(message(data, "cancel"), world.state)
			end
			helpers.assert_eq(bridge.on_message(saving(data), world.state).saved, true)
			helpers.assert_eq(again.saved, false)
			helpers.assert_eq(again.closed, false)
			helpers.assert_nil(again.busy)
			helpers.assert_eq(cancel.cancelled, false)
			helpers.assert_eq(cancel.closed, false)
			helpers.assert_eq(cancel.busy, true)
			helpers.assert_eq(#received, 1)
		end)
	end)

	for _, failure in ipairs({ "refused", "raised", "truthy" }) do
		helpers.it("stays retryable and says so when the save is " .. failure, function()
			with_editor(function(world, bridge)
				local _, received, owner = open(world)
				local _, data = ready(world)
				if failure == "raised" then owner.raises = true
				elseif failure == "truthy" then owner.accept = "yes"
				else owner.accept = false end
				local result = bridge.on_message(saving(data), world.state)
				helpers.assert_eq(result.saved, false)
				helpers.assert_eq(result.closed, false)
				helpers.assert_eq(world.notices, { "prompt_editor.save_failed" })
				helpers.assert_eq(world.live_asked, { "prompt_editor", 40 })
				helpers.assert_eq(bridge.is_open(), true)
				owner.raises, owner.accept = false, true
				helpers.assert_eq(bridge.on_message(saving(data), world.state).saved, true)
				helpers.assert_eq(#received, 2)
			end)
		end)
	end

	local silent = {
		["the page is gone"] = function(world) world.live = false end,
		["the page probe raises"] = function(world) world.live_raises = true end,
		["the probe replaces the session"] = function(world)
			world.on_live = function() world.bridge.open(nil, function() return true end) end
		end,
		["the probe is replaced under the check"] = function(world)
			world.on_live = function() world.manager.page_current = function() return true end end
		end,
		["the reporter is replaced under the check"] = function(world)
			world.on_live = function() world.state.notify_error = function() world.notices[#world.notices + 1] = "other" end end
		end,
		["the manager has no page probe"] = function(world) world.manager.page_current = nil end,
	}
	for name, arrange in pairs(silent) do
		helpers.it("says nothing about a refused save when " .. name, function()
			with_editor(function(world, bridge)
				local _, _, owner = open(world)
				local _, data = ready(world)
				owner.accept = false
				arrange(world)
				helpers.assert_eq(bridge.on_message(saving(data), world.state).saved, false)
				helpers.assert_eq(#world.notices, 0)
			end)
		end)
	end

	helpers.it("stays quiet when the state carries no reporter", function()
		with_editor(function(world, bridge)
			local _, _, owner = open(world)
			local _, data = ready(world)
			owner.accept = false
			helpers.assert_eq(bridge.on_message(saving(data), {}).saved, false)
			helpers.assert_nil(world.live_asked)
		end)
	end)

	helpers.it("asks nothing about a page that never had an epoch", function()
		with_editor(function(world, bridge)
			world.manager.current_epoch = nil
			local _, _, owner = open(world)
			local _, data = ready(world)
			owner.accept = false
			bridge.on_message(saving(data), world.state)
			helpers.assert_eq(#world.notices, 0)
			helpers.assert_nil(world.live_asked)
		end)
	end)
end)

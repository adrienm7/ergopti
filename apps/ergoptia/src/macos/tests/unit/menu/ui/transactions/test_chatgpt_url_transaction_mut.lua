--- tests/unit/menu/ui/transactions/test_chatgpt_url_transaction_mut.lua

--- ==============================================================================
--- MODULE: ChatGPT URL Owner Transitions
--- DESCRIPTION:
--- Drives the ChatGPT URL owner over journaling ports: each refusal, its exact
--- inverse, the retained debt and the protected rollback projection.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.menu.ui.transaction_world_mut")

local ChatGptUrl, logs = World.load("menu.ui.llm_chatgpt_url_transaction")

local ENTER = "admit:ChatGPT URL preference"
local RECOVER = "admit:ChatGPT URL recovery"
local REFUSED = "warn|menu.chatgpt_url_transaction|ChatGPT URL runtime mutation was not acknowledged."
local UNRELATED = "warn|menu.chatgpt_url_transaction|ChatGPT URL recovery refused an unrelated runtime value."
local OLD, SAVED, NEW = "https://old.test", "https://saved.test", "https://new.test"

--- Builds one owner over journaling ports; `world` fields script the replies.
local function build(world)
	world = world or {}
	world.state = world.state or { chatgpt_url = SAVED }
	World.bind(world, logs, function(state) return state.chatgpt_url end)
	world.runtime = OLD
	world.shortcuts = {
		marker = "native",
		get_chatgpt_url = function() return World.read(world) end,
		set_chatgpt_url = function(value)
			return World.write(world, "set:" .. tostring(value), function() world.runtime = value end)
		end,
	}
	world.options.shortcuts = world.shortcuts
	world.owner = ChatGptUrl.new(world.options)
	return world
end

--- Builds an owner that retained its inverse after a disk refusal.
local function retained()
	local world = build()
	return World.retain(world, function() return world.owner.set(NEW) end)
end

helpers.describe("ChatGPT URL owner transitions", function()
	helpers.it("requires its state and each port by name", function()
		World.assert_ports_required(ChatGptUrl.new, "ChatGPT URL")
	end)

	helpers.it("publishes natively, then in state, then on disk", function()
		local world = build()
		helpers.assert_eq(world.owner.set(NEW), true)
		helpers.assert_eq(world.journal, { ENTER, "paused", "get", "paused", "set:" .. NEW, "get", "save:" .. NEW })
		helpers.assert_eq({ world.runtime, world.state.chatgpt_url }, { NEW, NEW })
		helpers.assert_eq(world.owner.pending(), false)
		helpers.assert_eq(logs, {})
	end)

	helpers.it("publishes over a state that never held a URL", function()
		local world = build({ state = {} })
		helpers.assert_eq(world.owner.set(NEW), true)
		helpers.assert_eq(world.state.chatgpt_url, NEW)
	end)

	helpers.it("refuses an empty or malformed URL before admission", function()
		local world = build()
		for _, value in ipairs({ "", 12, false }) do helpers.assert_eq(world.owner.set(value), false) end
		helpers.assert_eq(world.journal, {})
	end)

	helpers.it("refuses a pause seen before or during the capture", function()
		local world = build({ pauses = { true } })
		helpers.assert_eq(world.owner.set(NEW), false)
		helpers.assert_eq(world.journal, { ENTER, "paused" })
		world = build({ pauses = { false, true } })
		helpers.assert_eq(world.owner.set(NEW), false)
		helpers.assert_eq(world.journal, { ENTER, "paused", "get", "paused" })
		helpers.assert_eq(world.owner.pending(), false)
	end)

	helpers.it("refuses an absent facade, port or malformed saved URL before reading the runtime", function()
		for _, break_world in ipairs({
			function(world) world.options.shortcuts = 12 end,
			function(world) world.shortcuts.set_chatgpt_url = nil end,
			function(world) world.shortcuts.get_chatgpt_url = nil end,
			function(world) world.state.chatgpt_url = false end,
		}) do
			local world = build()
			break_world(world)
			helpers.assert_eq(world.owner.set(NEW), false)
			helpers.assert_eq(world.journal, { ENTER, "paused" })
		end
	end)

	helpers.it("refuses a raising or malformed runtime reading before mutating", function()
		for _, get in ipairs({ function() error("getter raised", 0) end, function() return "" end,
			function() return 12 end }) do
			local world = build({ get = get })
			helpers.assert_eq(world.owner.set(NEW), false)
			helpers.assert_eq(world.journal, { ENTER, "paused", "get" })
			helpers.assert_eq(world.owner.pending(), false)
		end
	end)
end)

helpers.describe("ChatGPT URL compensation", function()
	helpers.it("undoes a native refusal, a raise and an unapplied acknowledgement", function()
		for _, reply in ipairs(World.REFUSED_WRITES) do
			local world = build({ replies = { reply } })
			helpers.assert_eq(world.owner.set(NEW), false)
			local expected = { ENTER, "paused", "get", "paused", "set:" .. NEW }
			if reply == "ignored" then expected[#expected + 1] = "get" end
			for _, entry in ipairs({ "get", "set:" .. OLD, "get" }) do expected[#expected + 1] = entry end
			helpers.assert_eq(world.journal, expected)
			helpers.assert_eq(world.state, { chatgpt_url = SAVED })
			helpers.assert_eq(world.owner.pending(), false)
			helpers.assert_eq(logs, { REFUSED })
		end
	end)

	helpers.it("undoes a refused, truthy or raising save", function()
		for _, save in ipairs(World.REFUSED_SAVES) do
			local world = build({ save = save })
			helpers.assert_eq(world.owner.set(NEW), false)
			helpers.assert_eq(world.journal, { ENTER, "paused", "get", "paused", "set:" .. NEW, "get",
				"save:" .. NEW, "get", "set:" .. OLD, "get" })
			helpers.assert_eq({ world.runtime, world.state.chatgpt_url }, { OLD, SAVED })
			helpers.assert_eq(world.owner.pending(), false)
		end
	end)
end)

helpers.describe("ChatGPT URL retained inverse", function()
	helpers.it("settles the retained inverse before a new URL", function()
		local world = retained()
		world.replies = { { value = false } }
		helpers.assert_eq(world.owner.set("https://next.test"), false)
		helpers.assert_eq(world.journal, { ENTER, "paused", "get", "set:" .. OLD })
		helpers.assert_eq(world.state.chatgpt_url, NEW, "the state follows an acknowledged runtime only")
		World.take(world.journal)
		helpers.assert_eq(world.owner.set("https://next.test"), true)
		helpers.assert_eq(world.journal, { ENTER, "paused", "get", "set:" .. OLD, "get", "get", "paused",
			"set:https://next.test", "get", "save:https://next.test" })
		helpers.assert_eq(world.owner.pending(), false)
	end)

	helpers.it("keeps the debt through restore_runtime and retires it through retry_restore", function()
		local world = retained()
		World.assert_debt_retires(world, RECOVER, { "get", "set:" .. OLD, "get" })
		helpers.assert_eq({ world.runtime, world.state.chatgpt_url }, { OLD, SAVED })
	end)

	helpers.it("refuses to overwrite a foreign state or runtime URL", function()
		local world = retained()
		world.state.chatgpt_url = "https://foreign.test"
		helpers.assert_eq(world.owner.retry_restore(), false)
		helpers.assert_eq(world.journal, { RECOVER })
		helpers.assert_eq(world.state.chatgpt_url, "https://foreign.test")
		world = retained()
		world.runtime = "https://foreign.test"
		helpers.assert_eq(world.owner.retry_restore(), false)
		helpers.assert_eq(world.journal, { RECOVER, "get" })
		helpers.assert_eq(world.state.chatgpt_url, NEW)
		helpers.assert_eq(logs, { UNRELATED })
		helpers.assert_eq(world.owner.pending(), true)
	end)

	helpers.it("never calls a facade or a port it did not capture", function()
		for _, replace in ipairs({
			function(world)
				world.options.shortcuts = { get_chatgpt_url = world.shortcuts.get_chatgpt_url,
					set_chatgpt_url = world.shortcuts.set_chatgpt_url }
			end,
			function(world) world.shortcuts.set_chatgpt_url = function() return true end end,
			function(world) world.shortcuts.get_chatgpt_url = function() return NEW end end,
		}) do
			local world = retained()
			replace(world)
			helpers.assert_eq(world.owner.restore_runtime(), false)
			helpers.assert_eq(world.journal, {})
			helpers.assert_eq(world.owner.pending(), true)
		end
	end)

	helpers.it("projects a rollback whose URL setter acknowledges without mutating", function()
		local world = build()
		local modules = { shortcuts_mod = world.shortcuts }
		helpers.assert_eq(world.owner.rollback_modules(modules), nil, "no debt needs no projection")
		world = retained()
		local projected = World.project_rollback(world.owner, world.shortcuts)
		helpers.assert_eq(projected.set_chatgpt_url("https://rollback.test"), true)
		helpers.assert_eq(world.runtime, NEW)
		helpers.assert_eq(world.journal, {})
	end)
end)

return true

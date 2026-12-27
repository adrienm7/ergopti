--- tests/unit/shortcuts/ui/test_user_workflows_window.lua

--- ==============================================================================
--- MODULE: User Workflows Window (macOS)
--- DESCRIPTION:
--- Posts what the workflow editor's page posts into the window's channel, over the
--- real editor host and the real workflow owner: a save reaches workflows.json and
--- its empty lists stay lists.
---
--- ROOT CAUSE ENCODED:
--- The page posted an object, which Hammerspoon converts to plain Lua tables that
--- do not tell an array from an object: the model refused every save, test run,
--- approval and export.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local OwnerContract = require("tests.lua.workflows.workflow_owner_contract")

local WINDOW = "shortcuts.ui.menu.user_workflows"
local FILE = "/cfg/workflows.json"

--- @param relative string A path under _shared/.
--- @return table
local function shared_json(relative)
	local handle = assert(io.open(helpers.shared(relative), "rb"))
	local text = handle:read("*a")
	handle:close()
	return assert(Json.decode(text))
end

--- The modules the window opens, over a page that records its scripts.
local function doubles(page, owner)
	local view = { evaluateJavaScript = function(_, script) page.scripts[#page.scripts + 1] = script end, delete = function() end }
	return {
		["core.logger.engine.logger"] = helpers.make_logger_stub(),
		["core.i18n.engine.i18n"] = { get = function(key) return key end },
		["core.fs.adapters.file_system"] = {},
		["core.ui.adapters.file_panel"] = {},
		["gestures.engine.actions"] = { get_sg_names = function() return {} end, get_action_parameter_spec = function() end,
			menu_item_rows = function() return {} end },
		["shortcuts.engine.workflows"] = { owner = function() return owner end, abort_all = owner.abort_all },
		["core.ui.adapters.webview_channel"] = {
			new = function() return { setCallback = function(self, callback) page.callback = callback return self end } end,
			resizable_style = function() return 11 end,
		},
		["core.ui.ui.builder"] = {
			get_app_geometry = function() return {} end, get_app_frame = function() return {} end,
			show_webview = function(opts) return opts.on_webview_created(view) == true and view or nil end,
		},
	}
end

--- Runs a case in the open window, then puts every module back.
--- @param saved string|nil The bytes of workflows.json.
--- @param run function (page) with post(body), last(name), files.
local function with_page(saved, run)
	local owner, world = OwnerContract.harness(shared_json("shortcuts/data/workflows/steps.json"),
		shared_json("shortcuts/data/actions/send_keys.json"), { [FILE] = saved })
	local page = { scripts = {}, files = world.files }
	function page.post(body) page.callback({ body = body }) end
	function page.last(name)
		local script = page.scripts[#page.scripts] or ""
		return Json.decode_lossless(script:match("window%." .. name .. "%((.*)%)$") or "null")
	end
	local replaced = doubles(page, owner)
	replaced[WINDOW], replaced["shortcuts.engine.workflows.editor_host"] = false, false
	local previous = {}
	for name, double in pairs(replaced) do previous[name], package.loaded[name] = package.loaded[name] or false, double or nil end
	local ok, failure = xpcall(function()
		helpers.assert_eq(require(WINDOW).open(), true)
		run(page)
	end, debug.traceback)
	for name, module in pairs(previous) do package.loaded[name] = module or nil end
	if not ok then error(failure, 0) end
end

helpers.describe("workflow editor window (macOS)", function()
	for _, document in ipairs({
		'{"schema_version":1,"workflows":[]}',
		'{"schema_version":1,"workflows":[{"id":"wf_1","name":"Mine","origin":"local","steps":[],"images":{}}]}',
		'{"schema_version":1,"workflows":[{"id":"wf_1","name":"Mine","origin":"local","steps":[{"kind":"notify","text":"hi"}]}]}',
	}) do
		helpers.it("saves what the page posts, and opens it again: " .. document, function()
			local saved = Json.encode(Json.decode_lossless(document))
			with_page(nil, function(page)
				page.post('{"action":"save","doc":' .. document .. "}")
				helpers.assert_eq(page.last("onSaved").ok, true)
				helpers.assert_eq(page.files[FILE], saved)
			end)
			with_page(saved, function(page)
				page.post('{"action":"ready"}')
				helpers.assert_eq(Json.encode(page.last("initData").doc), saved)
			end)
		end)
	end

	helpers.it("ignores a message that is not a JSON object", function()
		with_page(nil, function(page)
			for _, body in ipairs({ "ready", "[]", "null", 3 }) do page.post(body) end
			page.callback(nil)
			helpers.assert_eq(page.scripts, {})
		end)
	end)
end)

--- common/tests/lua/keyboard/gif_window_contract.lua

--- The window of the GIF search of macOS and Linux: it opens the shared page, keeps the
--- choices in a file of this computer and the key in its key store, asks the sites
--- through the network client of the system, and copies the picture taken.
local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local WINDOW = "keyboard.engine.gifs.window"
local SECRET = "my own key"

--- Runs body(host, session) with the window open over recorded collaborators.
local function with_opened(system, files, body)
	local host = { files = files, keys = {}, requests = {}, copied = {} }
	local modules, saved = system.doubles(host), {}
	modules["core.ui.ui.session_window"] = {
		new = function(spec)
			host.spec = spec
			return { open = function(_, create) host.owner = create() return true end,
				send = function(_, _, state) host.pushed = state end }
		end,
		page = function(_, bridge) return { bridge_name = bridge } end,
	}
	modules["clipboard.adapters.picture"] = { copy = function(bytes, kind, name)
			helpers.assert_eq(name, "ergopti-picture")
		host.copied[#host.copied + 1] = { bytes, kind }
		return true
	end }
	modules["keyboard.engine.gifs.page"], modules[WINDOW] = false, false
	for name, module in pairs(modules) do
		saved[name] = package.loaded[name] or false
		package.loaded[name] = module or nil
	end
	local ok, detail = xpcall(function()
		local Window = require(WINDOW)
		helpers.assert_eq(Window.open(), true)
		helpers.assert_eq({ host.spec.app_id, host.spec.receive }, { "gif_search", "receiveGifSearch" })
		helpers.assert_eq(system.bridge(host, Window), "gif_search_bridge")
		body(host, host.owner.session)
	end, debug.traceback)
	for name, module in pairs(saved) do package.loaded[name] = module or nil end
	if not ok then error(detail, 0) end
end

local function send(session, message)
	message.session = session.token
	return session:handle(message)
end

--- @param system table { bridge = function(host, window) -> the page's bridge, folder = where the
---   choices are kept, doubles = function(host) -> the collaborators of this system, by module.
---   host = { files, keys, out_of_reach = whether the key store answers nothing, requests = { { address, done } }, visited, copied } }
return function(system)
	local function with_window(files, body) return with_opened(system, files, body) end
	local path = system.folder .. "/gif_search.json"

	helpers.describe("the window of the GIF search (gif-search)", function()
		helpers.it("keeps the choices in its file, and the key in the key store alone", function()
			local files = {}
			with_window(files, function(host, session)
				helpers.assert_eq(session:handle("ready").on, false, "off until asked")
				send(session, { action = "turn", on = true })
				send(session, { action = "key", site = "giphy", key = SECRET })
				helpers.assert_eq(host.pushed.notice, "key_kept")
				helpers.assert_nil(files[path]:find(SECRET, 1, true), "no key in the file")
				helpers.assert_eq(Json.decode(files[path]).on, true)
			end)
			with_window(files, function(host, session)
				host.keys["gifs-giphy"] = SECRET
				helpers.assert_eq(session:handle("ready").on, true, "read again")
				send(session, { action = "search", site = "giphy", words = "cat", number = 1 })
				helpers.assert_true(host.requests[1][1]:find("my%20own%20key", 1, true) ~= nil)
				host.requests[1][2](200, "{}")
				helpers.assert_eq(host.pushed.answer.body, "{}")
				send(session, { action = "key", site = "giphy", key = "" })
				helpers.assert_eq(host.keys, {}, "the key leaves the key store")
			end)
		end)

		helpers.it("keeps no key and searches nothing while the key store is out of reach", function()
			with_window({ [path] = '{"on":true}' }, function(host, session)
				host.out_of_reach = true
				send(session, { action = "key", site = "giphy", key = SECRET })
				helpers.assert_eq({ host.pushed.notice, host.keys }, { "key_refused", {} })
				host.out_of_reach = false
				send(session, { action = "key", site = "giphy", key = SECRET })
				helpers.assert_eq(host.pushed.notice, "key_kept")
				host.out_of_reach = true
			end)
		end)

		helpers.it("copies the picture taken, and opens the page of a site", function()
			with_window({ [path] = '{"on":true}' }, function(host, session)
				send(session, { action = "take", address = "https://i.example/a.gif", number = 3 })
				helpers.assert_eq(host.requests[1][1], "https://i.example/a.gif")
				host.requests[1][2](200, "GIF89a..")
				helpers.assert_eq(host.copied, { { "GIF89a..", "gif" } })
				helpers.assert_eq(host.pushed.taken, { number = 3, ok = true })
				send(session, { action = "take", address = "https://i.example/b.gif", number = 4 })
				host.requests[2][2](nil, nil)
				helpers.assert_eq(host.pushed.taken, { number = 4, ok = false })
				send(session, { action = "visit", site = "giphy", page = "home" })
				helpers.assert_eq(host.visited, "https://giphy.com")
			end)
		end)

		helpers.it("starts off again when its file is damaged", function()
			with_window({ [path] = "{" }, function(_, session)
				helpers.assert_eq(session:handle("ready").on, false)
			end)
		end)
	end)
end

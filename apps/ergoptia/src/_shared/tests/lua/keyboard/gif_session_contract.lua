--- _shared/tests/lua/keyboard/gif_session_contract.lua

--- The search of GIFs and memes answers _shared/tests/corpus/keyboard/gif_session_vectors.json,
--- which Windows replays too, and takes to the clipboard nothing but a picture.
local helpers = require("tests.helpers")
local Data = require("tests.lua.dictionary.shared_data")
local Json = require("core.text.engine.json")
local Session = require("keyboard.engine.gifs.session")

local function shared_json(relative) return assert(Json.decode(Data.read(Data.ROOT .. "/" .. relative))) end

local PICTURES = {
	{ "GIF87a..", "gif" }, { "GIF89a..", "gif" }, { "RIFF\1\2\3\4WEBPVP8 ", "webp" },
	{ "\137PNG\r\n\26\n....", "png" }, { "\255\216\255\224..", "jpeg" },
	{ "<!doctype html>", nil }, { "RIFF\1\2\3\4WAVE", nil }, { "GIF88a", nil }, { "", nil },
}

--- A session over a computer that answers as the test says.
local function open(host)
	host.asked, host.pushed = {}, {}
	host.session = Session.new({
		catalog = shared_json("keyboard/data/gif_sites.json"),
		load = function() return host.kept end,
		save = function(choices)
			host.saved = choices
			return host.full ~= true
		end,
		seal = function(name, key, done)
			host.sealed = { name, key }
			done(host.reference)
		end,
		open = function(reference, done)
			host.opened = (host.opened or 0) + 1
			done(host.keys and host.keys[reference])
		end,
		erase = function(reference) host.erased = reference end,
		fetch = function(purpose, address, done) host.asked[#host.asked + 1] = { purpose, address, done } end,
		copy = function(bytes, kind)
			host.copied = { bytes, kind }
			return host.refuses ~= true
		end,
		visit = function(address) host.visited = address end,
		language = function() return "fr" end,
		push = function(state) host.pushed[#host.pushed + 1] = state end,
	})
	return host.session
end

--- Sends one message in the session's own name.
local function send(host, message)
	message.session = message.session or host.session.token
	return host.session:handle(message)
end

--- The sites of a state that may be asked.
local function ready(state)
	local ids = {}
	for _, site in ipairs(state.sites) do
		if site.ready then ids[#ids + 1] = site.id end
	end
	return ids
end

--- Replays one step of the vectors.
local function replay(host, step, label)
	host.asked, host.pushed = {}, {}
	host.saved, host.sealed, host.erased, host.visited = nil, nil, nil, nil
	host.full, host.reference = step.save == false, step.seal or nil
	local reply, close
	if type(step.send) == "table" then reply, close = send(host, step.send) else reply, close = host.session:handle(step.send) end
	helpers.assert_eq(close, step.close == true, label)
	helpers.assert_eq(#host.asked, step.fetch and 1 or 0, label .. ": requests")
	if step.fetch then
		helpers.assert_eq({ host.asked[1][1], host.asked[1][2] }, { "search", step.fetch.address }, label)
		host.asked[1][3](step.fetch.status, step.fetch.body)
	end
	reply = reply or host.pushed[1]
	helpers.assert_eq(reply ~= nil, step.reply ~= false, label .. ": an answer")
	for name, value in pairs(step.reply or {}) do helpers.assert_eq(reply[name], value, label .. " " .. name) end
	if step.ready then helpers.assert_eq(ready(reply), step.ready, label) end
	if step.saved then helpers.assert_eq(host.saved, step.saved, label) end
	if step.sealed then helpers.assert_eq(host.sealed, step.sealed, label) end
	helpers.assert_eq(host.erased, step.erased, label)
	helpers.assert_eq(host.visited, step.visit, label)
end

helpers.describe("the page of the GIF search (gif-search)", function()
	helpers.it("answers the steps every system replays", function()
		local host = {}
		open(host)
		for index, step in ipairs(shared_json("tests/corpus/keyboard/gif_session_vectors.json").steps) do
			replay(host, step, "step " .. index)
		end
	end)

	helpers.it("knows a picture by its first bytes", function()
		local catalog = shared_json("keyboard/data/gif_sites.json")
		for _, case in ipairs(PICTURES) do helpers.assert_eq(Session.kind_of(case[1], catalog), case[2], case[1]) end
	end)

	helpers.it("copies the picture taken, and says when it is none or stays away", function()
		local host = { kept = { on = true } }
		open(host)
		local function take(status, body)
			host.copied, host.pushed = nil, {}
			send(host, { action = "take", address = "https://i.example/a.gif", number = 7 })
			local request = table.remove(host.asked)
			helpers.assert_eq({ request[1], request[2] }, { "picture", "https://i.example/a.gif" })
			request[3](status, body)
			helpers.assert_eq(host.pushed[1].taken.number, 7)
			return host.pushed[1].taken.ok
		end
		helpers.assert_eq(take(200, "GIF89a.."), true)
		helpers.assert_eq(host.copied, { "GIF89a..", "gif" })
		helpers.assert_eq(take(200, "<html>"), false)
		helpers.assert_eq(take(404, "GIF89a.."), false)
		helpers.assert_eq(take(0, nil), false)
		helpers.assert_eq(take(200, "GIF89a" .. ("."):rep(12582912)), false, "too large")
		helpers.assert_nil(host.copied, "nothing of these reaches the clipboard")
		host.refuses = true
		helpers.assert_eq(take(200, "GIF89a.."), false)
	end)

	helpers.it("reads a kept key once, and says when the computer lost it", function()
		local host = { kept = { on = true, safe = false, site = "giphy", keys = { giphy = "stored:giphy" } },
			keys = { ["stored:giphy"] = "secret" } }
		open(host)
		helpers.assert_eq((host.session:handle("ready")).site, "giphy")
		for _ = 1, 2 do send(host, { action = "search", site = "giphy", words = "", number = 1 }) end
		helpers.assert_eq(host.opened, 1)
		helpers.assert_true(host.asked[2][2]:find("api_key=secret&", 1, true) ~= nil)
		host.keys = nil
		open(host)
		send(host, { action = "search", site = "giphy", words = "", number = 2 })
		helpers.assert_eq({ #host.asked, host.pushed[1].answer.key_lost }, { 0, true })
	end)

	helpers.it("starts from the defaults when the file holds anything else, and drops what comes after the window", function()
		for _, kept in ipairs({ { on = "yes", safe = 1, site = 3, keys = "x" }, { keys = { giphy = 4 } } }) do
			local host = { kept = kept }
			local state = open(host):handle("ready")
			helpers.assert_eq({ state.on, state.safe, state.site, ready(state) }, { false, true, "imgflip", { "imgflip" } })
		end
		local host = { kept = { on = true } }
		open(host)
		send(host, { action = "search", site = "imgflip", words = "", number = 1 })
		host.session:close()
		host.asked[1][3](200, "{}")
		helpers.assert_eq(host.pushed, {})
	end)
end)

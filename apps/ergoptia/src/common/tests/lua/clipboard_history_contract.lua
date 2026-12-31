--- common/tests/lua/clipboard_history_contract.lua

--- ==============================================================================
--- MODULE: Clipboard History Contract
--- DESCRIPTION:
--- Replays history_vectors.json through the keeping rules both Lua drivers run
--- (clipboard/engine), then drives the service and the page session over ports
--- held in memory: what is written, read back, forgotten and refused. The search
--- steps of the vectors belong to the page (clipboard-history.test.js).
--- ==============================================================================

local M = {}

local Edges = require("tests.lua.clipboard_history_edges_contract")
local History = require("clipboard.engine.history")
local Json = require("core.text.engine.json")
local PageSession = require("clipboard.engine.page_session")
local Pattern = require("clipboard.engine.pattern")
local Paths = require("core.fs.engine.paths")
local Service = require("clipboard.engine.service")
local Settings = require("clipboard.engine.settings")
local Stories = require("tests.lua.clipboard_history_stories")
local Waits = require("tests.lua.clipboard_history_waits_contract")

local NOON = Stories.NOON
local MINUTE = 60000

local function decoded(path)
	local handle = assert(io.open(Paths.shared(path), "rb"))
	local text = handle:read("*a")
	handle:close()
	return Json.decode(text)
end

local rules = decoded("clipboard/clipboard.json")
local vectors = decoded("tests/corpus/clipboard/history_vectors.json")

--- An empty history, with what a case changes in the settings.
local function new_history(changes)
	return History.new({ rules = rules, settings = Stories.settings(vectors, changes) })
end

--- What a story keeps, written as the vectors write it.
local function kept(history, names)
	local told = {}
	for index, clip in ipairs(history.clips) do
		told[index] = (clip.pinned and "*" or "") .. (clip.picture and "[" .. names[clip.id] .. "]" or clip.text)
	end
	return table.concat(told, "\n")
end

--- A driver held in memory: its clock, timers, disk and key store.
local function world()
	local w = { time = NOON, timers = {}, disk = {}, stored = nil, answer = nil, sealed = 0, changes = 0 }
	w.ports = {
		now = function() return w.time end,
		after = function(seconds, fn)
			local handle = { at = w.time + seconds * 1000, fn = fn }
			w.timers[#w.timers + 1] = handle
			return handle
		end,
		cancel = function(handle) handle.fn = nil end,
		random_bytes = function(count) return string.rep("k", count) end,
		digest = function(bytes) return "digest of " .. bytes end,
		read = function(name) return w.disk[name] end,
		write = function(name, text) w.disk[name] = text return true end,
		delete = function(name) w.disk[name] = nil return true end,
		pictures = {
			list = function()
				local ids = {}
				for name in pairs(w.disk) do ids[#ids + 1] = type(name) == "number" and name or nil end
				return ids
			end,
			seal = function(id, bytes, key, done) w.disk[id] = key .. bytes done(true) end,
			open = function(id, key, done) done(w.disk[id] and w.disk[id]:sub(#key + 1)) end,
			delete = function(id) w.disk[id] = nil return true end,
		},
		keys = {
			get = function(done) if w.answer then done(nil, w.answer) else done(w.stored, "absent") end end,
			set = function(key, done) w.stored = key done(true) end,
			forget = function(done) w.stored = nil done(true) end,
		},
		cipher = function(key)
			return {
				seal = function(text) w.sealed = w.sealed + 1 return key .. (text:gsub(".", function(c) return ("%02x"):format(c:byte()) end)) end,
				open = function(line)
					if line:sub(1, #key) ~= key then return nil end
					return (line:sub(#key + 1):gsub("%x%x", function(pair) return string.char(tonumber(pair, 16)) end))
				end,
			}
		end,
		on_change = function() w.changes = w.changes + 1 end,
	}
	--- Lets time pass, timer by timer.
	function w.pass(milliseconds)
		local ends = w.time + milliseconds
		while true do
			local first = nil
			for index, handle in ipairs(w.timers) do
				if handle.fn and handle.at <= ends and (not first or handle.at < w.timers[first].at) then first = index end
			end
			if not first then break end
			local handle = table.remove(w.timers, first)
			w.time = math.max(w.time, handle.at)
			handle.fn()
		end
		w.time = ends
	end
	return w
end

--- A service started on a world.
local function started(w, settings)
	local opts = { rules = rules, settings = Stories.settings(vectors, settings), enabled = true }
	for name, port in pairs(w.ports) do opts[name] = port end
	local service = Service.new(opts)
	service:start()
	return service
end

--- A session on a service, and what its host was asked.
local function opened(w, extra)
	local service = started(w)
	local host = { given = {}, sent = {}, locked = false, cancelled = 0 }
	local function give(content) host.given[#host.given + 1] = content return host.refuses ~= true end
	host.session = PageSession.new({ service = service, rules = rules, clean = true,
		keys = function() return { modifier = "ctrl" } end, locked = function() return host.locked end,
		base64 = function(bytes) return "b64 " .. bytes end, paste = give, copy = give,
		send = function(state) host.sent[#host.sent + 1] = state end,
		cancel = function() host.cancelled = host.cancelled + 1 end })
	if extra then extra(service) end
	host.service, host.state = service, host.session:handle("ready")
	function host.ask(payload)
		payload.session = payload.session or host.state.session
		return host.session:handle(payload)
	end
	return host
end

--- What the shared vectors say.
local function register_cases(helpers)
	helpers.describe("clipboard history: the shared cases", function()
		helpers.it("counts the time in milliseconds, from a clock with a fraction or two whole numbers", function()
			helpers.assert_eq(Service.milliseconds(1700000000.25), 1700000000250)
			helpers.assert_eq(Service.milliseconds(1700000000, 999999), 1700000000999)
		end)

		helpers.it("starts from the settings the vectors start from", function()
			local defaults = {}
			for _, feature in ipairs(require("settings.engine.features.manifest_data").features) do defaults[feature.path] = feature.default end
			local _, usual = Settings.read(function(key) return defaults[key] end)
			helpers.assert_eq(usual, vectors.settings)
		end)

		for index, case in ipairs(vectors.kinds) do
			helpers.it(string.format("code or not %d: %q", index, case.text), function()
				local history = new_history()
				helpers.assert_eq(history:is_code({ text = case.text }), case.kind == "code")
			end)
		end

		for _, story in ipairs(vectors.stories) do
			helpers.it(story.name, function()
				local history = new_history(story.settings)
				local checked, asks = 0, 0
				Stories.play(history, story, function(index, _, names)
					local step = story.steps[index]
					if step.found or step.apps then asks = asks + 1 end
					if not step.kept then return end
					helpers.assert_eq(kept(history, names), table.concat(step.kept, "\n"), "step " .. index)
					checked = checked + 1
				end)
				helpers.assert_true(checked + asks > 0, "the story asks nothing")
			end)
		end
	end)
end

--- What they do not reach.
local function register_limits(helpers)
	helpers.describe("clipboard history: limits past the vectors", function()
		helpers.it("counts a picture's own number, size and weight together", function()
			local history = new_history({ pictureCount = 2, pictureSize = 10, pictureTotal = 15 })
			local function picture(name, bytes) return history:copy_picture({ mime = "image/png", bytes = bytes, digest = name }, {}, NOON) end
			helpers.assert_eq(picture("heavy", 11), nil)
			picture("a", 4)
			picture("b", 4)
			picture("c", 4)
			helpers.assert_eq(history:usage().pictures, 2)
			picture("d", 10)
			helpers.assert_eq(history:usage().pictures, 2)
			picture("e", 6)
			helpers.assert_eq(history:usage().bytes, 6)
			history:configure({ pictures = false })
			helpers.assert_eq(picture("f", 1), nil)
		end)

		helpers.it("tells the moment the next copy leaves", function()
			local history = new_history()
			helpers.assert_eq(history:next_end(), nil)
			history:copy("texte", {}, NOON)
			history:copy("493021", {}, NOON)
			helpers.assert_eq(history:next_end(), NOON + 60 * MINUTE)
		end)

		helpers.it("refuses a setting it does not know", function()
			helpers.assert_eq((pcall(new_history, { day = 1 })), false)
			helpers.assert_eq((pcall(new_history, { days = "1" })), false)
			helpers.assert_eq((pcall(new_history, { days = 1 })), true)
		end)

		helpers.it("refuses to open while a setting is missing", function()
			helpers.assert_eq((pcall(History.new, { rules = rules })), false)
			local settings = Stories.settings(vectors)
			settings.pictures = nil
			local opened, reason = pcall(History.new, { rules = rules, settings = settings })
			helpers.assert_eq({ opened, (reason:find("its setting pictures.", 1, true)) ~= nil }, { false, true })
		end)

		helpers.it("refuses a pattern it could only match wrongly", function()
			for _, pattern in ipairs({ "\\p{L}", "a**", "(?>a)", "(a", "a)", "{2}", "[a" }) do
				helpers.assert_eq((pcall(Pattern.compile, pattern)), false, pattern)
			end
		end)

		helpers.it("compiles every pattern of a code, look-around included", function()
			local whole = Pattern.compile("(?i)(?<![\\d.])a[^b-d]{1,2}?(?<it>[x\\d]+)(?!z)\\b|É")
			helpers.assert_eq(whole("AÉ12x"), true)
			helpers.assert_eq(whole("abx"), false)
			helpers.assert_eq(whole("É"), true)
		end)
	end)
end

--- What the service writes and reads back.
local function register_storage(helpers)
	helpers.describe("clipboard history: the service", function()
		helpers.it("writes the history encrypted, soon after a change, and reads it back", function()
			local w = world()
			local service = started(w)
			helpers.assert_eq(w.stored, string.rep("k", 32))
			service:copied("premier", { app = "a", label = "A" })
			service:copied("second", {})
			service:patch(service.history.clips[2].id, { pinned = true })
			w.pass(999)
			local before = w.disk.history
			w.pass(1)
			helpers.assert_true(before ~= w.disk.history, "nothing was written")
			helpers.assert_eq(w.disk.history:find("premier", 1, true), nil)
			service:stop()
			local again = started(w)
			helpers.assert_eq(kept(again.history), "second\n*premier")
			helpers.assert_eq(again.history.clips[2].label, "A")
			-- A copy that did not change is not encrypted again.
			local sealed = w.sealed
			again:copied("troisième", {})
			w.pass(1000)
			helpers.assert_eq(w.sealed, sealed + 1)
		end)

		helpers.it("stays in memory, and says why, without a key store", function()
			local w = world()
			w.answer = "unavailable"
			local service = started(w)
			service:copied("texte", {})
			w.pass(5000)
			helpers.assert_eq(w.disk.history, nil)
			helpers.assert_eq(service:usage().stored, false)
			helpers.assert_eq(service:usage().reason, "unavailable")
			helpers.assert_eq(service:usage().count, 1)
		end)

		helpers.it("leaves the file alone while the key store does not answer, then reads it", function()
			local w = world()
			local service = started(w)
			service:copied("ancien", {})
			service:stop()
			local file = w.disk.history
			w.answer = "locked"
			local later = started(w)
			later:copied("nouveau", {})
			w.pass(5000)
			helpers.assert_eq(w.disk.history, file)
			w.answer = nil
			later:unlock()
			helpers.assert_eq(kept(later.history), "nouveau\nancien")
			w.pass(1000)
			helpers.assert_true(w.disk.history ~= file, "the merged history was not written")
		end)
	end)
end

--- What leaves the history on time.
local function register_ends(helpers)
	helpers.describe("clipboard history: what the service keeps on time", function()
		helpers.it("drops a line another key wrote, and keeps the others", function()
			local w = world()
			local service = started(w)
			service:copied("lisible", {})
			service:stop()
			w.disk.history = "other key\n" .. w.disk.history .. "\n" .. string.rep("k", 32) .. "7b7d"
			helpers.assert_eq(kept(started(w).history), "lisible")
		end)

		helpers.it("forgets a copy on time, with nothing asked", function()
			local w = world()
			local service = started(w)
			service:copied("493021", {})
			w.pass(60 * MINUTE - 1)
			helpers.assert_eq(service:usage().count, 1)
			w.pass(1)
			helpers.assert_eq(service:usage().count, 0)
			w.pass(1000)
			helpers.assert_eq(w.disk.history, "")
		end)

		helpers.it("keeps a removed picture until the window closes", function()
			local w = world()
			local service = started(w)
			service:copied_picture({ mime = "image/png", data = "PNG" }, {})
			local id = service.history.clips[1].id
			helpers.assert_eq(w.disk[id], string.rep("k", 32) .. "PNG")
			service:remove({ id })
			w.pass(1000)
			service:restore()
			local seen
			service:picture(id, function(bytes) seen = bytes end)
			helpers.assert_eq(seen, "PNG")
			service:remove({ id })
			service:settle()
			w.pass(1000)
			helpers.assert_eq(w.disk[id], nil)
			helpers.assert_eq(next(service.bytes), nil)
		end)
	end)
end

--- What the service forgets at once.
local function register_oblivion(helpers)
	helpers.describe("clipboard history: what the service forgets", function()
		helpers.it("forgets everything: copies, pictures, file and key", function()
			local w = world()
			local service = started(w)
			service:copied("texte", {})
			service:patch(service.history.clips[1].id, { pinned = true })
			service:copied_picture({ mime = "image/png", data = "PNG" }, {})
			w.pass(1000)
			local calls = 0
			w.ports.keys.forget = function(done) calls = calls + 1 w.stored = nil done(true) end
			service.ports.keys.forget = w.ports.keys.forget
			service:configure(false, {})
			helpers.assert_eq(service:usage().count, 0)
			helpers.assert_eq(next(w.disk), nil)
			helpers.assert_eq(w.stored, nil)
			helpers.assert_eq(calls, 1)
			helpers.assert_eq(service:copied("rien", {}), false)
			w.pass(5000)
			helpers.assert_eq(next(w.disk), nil)
			service:configure(true, {})
			helpers.assert_eq(service:copied("de nouveau", {}), true)
		end)

		helpers.it("forgets what a history turned off elsewhere left behind", function()
			local w = world()
			local service = started(w)
			service:copied("texte", {})
			service:stop()
			local opts = { rules = rules, settings = Stories.settings(vectors), enabled = false }
			for name, port in pairs(w.ports) do opts[name] = port end
			Service.new(opts):start()
			helpers.assert_eq(next(w.disk), nil)
			helpers.assert_eq(w.stored, nil)
		end)
	end)
end

--- What the page is given and what it pastes.
local function register_page(helpers)
	helpers.describe("clipboard history: the page session", function()
		helpers.it("gives the beginning of a long copy, and pastes it whole", function()
			local long = string.rep("é", rules.partsUpTo + 1)
			local host = opened(world(), function(service) service:copied(long, {}) end)
			local shown = host.state.clips[1]
			helpers.assert_eq(host.state.rules, rules)
			helpers.assert_eq(shown.length, rules.partsUpTo + 1)
			helpers.assert_eq(#shown.text, 2 * rules.partsUpTo)
			local reply, close = host.ask({ action = "paste", items = { { id = shown.id }, { text = "fin" } }, join = "\n" })
			helpers.assert_eq(reply, nil)
			helpers.assert_eq(close, true)
			helpers.assert_eq(host.given[1].text, long .. "\nfin")
		end)

		helpers.it("refuses another token, and closes on a locked session without a word", function()
			local host = opened(world(), function(service) service:copied("texte", {}) end)
			helpers.assert_eq(host.ask({ action = "forget", session = "clipboard_history-0" }), nil)
			helpers.assert_eq(host.service:usage().count, 1)
			host.locked = true
			local reply, close = host.ask({ action = "undo" })
			helpers.assert_eq(reply, nil)
			helpers.assert_eq(close, true)
		end)

		helpers.it("says a refusal and stays open", function()
			local host = opened(world(), function(service) service:copied("texte", {}) end)
			host.refuses = true
			local _, close = host.ask({ action = "copy", items = { { id = host.state.clips[1].id } }, join = "" })
			helpers.assert_eq(close, false)
			helpers.assert_eq(host.sent[1].notice, "clipboard_history.refused")
			_, close = host.ask({ action = "paste", items = { { id = 1 } }, join = "" })
			helpers.assert_eq(close, false)
			helpers.assert_eq(#host.given, 1)
		end)
	end)
end

--- What the page asks.
local function register_requests(helpers)
	helpers.describe("clipboard history: what the page asks of the history", function()
		helpers.it("removes, undoes, pins and forgets", function()
			local host = opened(world(), function(service) service:copied("texte", {}) end)
			local id = host.state.clips[1].id
			helpers.assert_eq(host.ask({ action = "remove", ids = { id } }).undo, 1)
			helpers.assert_eq(#host.ask({ action = "undo" }).clips, 1)
			helpers.assert_eq(host.ask({ action = "patch", id = id, pinned = true }).clips[1].pinned, true)
			helpers.assert_eq(#host.ask({ action = "clear" }).clips, 1)
			local state = host.ask({ action = "forget" })
			helpers.assert_eq(#state.clips, 0)
			helpers.assert_eq(state.notice, "clipboard_history.forgotten")
		end)

		helpers.it("shows a picture, and pastes one read late by closing itself", function()
			local w = world()
			local host = opened(w, function(service) service:copied_picture({ mime = "image/png", data = "PNG" }, {}) end)
			local id = host.state.clips[1].id
			host.ask({ action = "picture", id = id })
			helpers.assert_eq(host.sent[1].picture.url, "data:image/png;base64,b64 PNG")
			local answer
			host.service.ports.pictures.open = function(_, _, done) answer = done end
			local _, close = host.ask({ action = "paste", items = { { id = id } }, join = "" })
			helpers.assert_eq(close, false)
			answer("PNG")
			helpers.assert_eq(host.given[1].picture, "PNG")
			helpers.assert_eq(host.cancelled, 1)
		end)
	end)
end

--- Registers the checks in a driver's test.
--- @param helpers table The driver's describe/it/assertion functions.
function M.register(helpers)
	register_cases(helpers)
	register_limits(helpers)
	register_storage(helpers)
	register_ends(helpers)
	register_oblivion(helpers)
	register_page(helpers)
	register_requests(helpers)
	Waits.register(helpers, { world = world, started = started, opened = opened })
	Edges.register(helpers)
end

return M

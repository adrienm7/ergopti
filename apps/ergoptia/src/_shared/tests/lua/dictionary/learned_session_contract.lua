--- _shared/tests/lua/dictionary/learned_session_contract.lua

--- The page of the learned words answers _shared/tests/corpus/dictionary/learned_session_vectors.json,
--- which Windows replays too, and the window of this system opens it.
return function(helpers)
	local Json = require("core.text.engine.json")
	local NativePath = require("core.fs.engine.native_path")
	local Session = require("dictionary.engine.learned_session")
	local shared = debug.getinfo(1, "S").source:gsub("^@", "")
	for _ = 1, 4 do shared = assert(NativePath.dirname(shared)) end

	local function read(path)
		local handle = assert(io.open(path, "rb"), "missing " .. path)
		local text = handle:read("*a")
		handle:close()
		return text
	end

	local steps = assert(Json.decode(read(shared .. "/tests/corpus/dictionary/learned_session_vectors.json"))).steps

	--- A session over the real owner, whose dialogs end as the test says.
	local function open(host)
		local owner = require("tests.lua.dictionary.learned_double").fresh(shared .. "/dictionary/data/charset.txt")
		host.owner = owner
		return Session.new({ owner = owner, limits = owner.limits(), learning = function() return true end,
			export = function(text, done)
				host.text = text
				if host.ending == "later" then host.finish = done else done(host.ending) end
			end,
			push = function(state) host.pushed = state end })
	end

	helpers.describe("the page of the learned words (learned-words-page)", function()
		helpers.it("answers the steps every system replays", function()
			local host = {}
			local session = open(host)
			for index, step in ipairs(steps) do
				local label, message = "step " .. index, step.send
				if type(message) == "table" and message.session == nil then message.session = session.token end
				host.pushed, host.ending, host.text = nil, step.export, nil
				local reply, close = session:handle(message)
				if close then session:close() end
				reply = reply or host.pushed
				helpers.assert_eq(close, step.close == true, label)
				helpers.assert_eq(host.text, step.text, label)
				helpers.assert_eq(reply ~= nil, step.reply ~= false, label)
				for key, value in pairs(step.reply or {}) do helpers.assert_eq(reply[key], value, label .. " " .. key) end
				if step.list then
					local list = {}
					for at, entry in ipairs(reply.words) do list[at] = { entry.word, entry.times } end
					helpers.assert_eq(list, step.list, label)
				end
			end
		end)

		helpers.it("tells nothing to a page closed while its file was being chosen", function()
			local host = { ending = "later" }
			local session = open(host)
			session:handle({ action = "export", session = session.token })
			session:close()
			host.finish(Session.SAVED)
			helpers.assert_nil(host.pushed)
		end)

		helpers.it("keeps the words when their file stays", function()
			local session = Session.new({ owner = {
				state = function() return "kept" end, list = function() return { { word = "zorblax", times = 2 } } end,
				forget_all = function() return false end,
			}, limits = { shortest = 3, longest = 40 }, learning = function() return false end, export = print, push = print })
			local reply = session:handle({ action = "forget_all", session = session.token })
			helpers.assert_eq({ reply.notice, #reply.words, reply.learning }, { "forget_failed", 1, false })
		end)
	end)
end

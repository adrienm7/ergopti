--- _shared/tests/lua/hotstrings/matcher/quiet_typing_contract.lua

--- ==============================================================================
--- MODULE: Quiet Typing Contract
--- DESCRIPTION:
--- Replays _shared/tests/corpus/hotstrings/quiet_typing_vectors.json through
--- `hotstrings.engine.matcher.quiet_typing` on macOS and Linux, then the switch
--- itself: off at each start, one listener, refused before its installation. The
--- driver's own suites tie its gates to it; the Windows suite replays the same
--- corpus through its twin.
--- ==============================================================================

--- Decodes one shared JSON file.
local function shared_json(relative)
	local file = assert(io.open(require("core.fs.engine.paths").shared(relative), "rb"))
	local decoded = assert(require("core.text.engine.json").decode(file:read("*a")))
	file:close()
	return decoded
end

--- @param helpers table Driver test helpers.
return function(helpers)
	local corpus = shared_json("tests/corpus/hotstrings/quiet_typing_vectors.json")

	--- A switch of its own, so the suite never turns the driver's over.
	local function fresh()
		local name = "hotstrings.engine.matcher.quiet_typing"
		local kept = package.loaded[name]
		package.loaded[name] = nil
		local Quiet = require(name)
		package.loaded[name] = kept
		return Quiet
	end

	helpers.describe("shared quiet typing vectors", function()
		for _, vector in ipairs(corpus.triggers) do
			helpers.it("(leave-text-alone) " .. vector.name, function()
				local Quiet = fresh()
				Quiet.install(function() return vector.magic_key end)
				local mapping = { trigger = vector.trigger }
				helpers.assert_eq(Quiet.silences(mapping), false)
				helpers.assert_eq(Quiet.toggle(), true)
				helpers.assert_eq(Quiet.silences(mapping), vector.silenced)
				helpers.assert_eq(Quiet.toggle(), false)
				helpers.assert_eq(Quiet.silences(mapping), false)
			end)
		end

		helpers.it("(leave-text-alone) tells its listener each new state, and starts off again", function()
			local Quiet, told = fresh(), {}
			Quiet.install(function() return "★" end)
			Quiet.follow(function(on) told[#told + 1] = on end)
			Quiet.toggle()
			Quiet.toggle()
			Quiet.toggle()
			helpers.assert_eq(told, { true, false, true })
			helpers.assert_eq(Quiet.is_on(), true)
			Quiet.install(function() return "★" end)
			helpers.assert_eq(Quiet.is_on(), false)
			Quiet.toggle()
			helpers.assert_eq(#told, 4)
		end)

		helpers.it("(leave-text-alone) keeps its listener when the engine loads again", function()
			local Quiet, told = fresh(), {}
			Quiet.follow(function(on) told[#told + 1] = on end)
			Quiet.install(function() return "★" end)
			Quiet.toggle()
			helpers.assert_eq(told, { true })
		end)

		helpers.it("(leave-text-alone) is refused before its installation", function()
			local Quiet = fresh()
			for _, call in ipairs({
				function() Quiet.toggle() end,
				function() Quiet.install("★") end,
			}) do
				helpers.assert_eq(pcall(call), false)
			end
			Quiet.install(function() return "★" end)
			helpers.assert_eq(pcall(Quiet.follow, nil), false)
			helpers.assert_eq(Quiet.is_on(), false)
		end)
	end)
end

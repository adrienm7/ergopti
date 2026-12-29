--- _shared/tests/lua/platform/modifier_custody_channel_mixed_use_contract.lua

--- ==============================================================================
--- MODULE: Modifier Custody Channel, Several Uses Within One Proof
--- DESCRIPTION:
--- A proof of the output is withdrawn when custody was used while the issuer was
--- answering, however many uses came and whatever their kind: a second use never
--- hides the first. Run by the custody channel behavior contract of each driver.
--- ==============================================================================





-- ==============================
-- ==============================
-- ======= 1/ Entry Point =======
-- ==============================
-- ==============================

--- @param helpers table Test helpers.
return function(helpers)
	local Channel = require("tests.lua.platform.modifier_custody_channel_fixture")
	local SHIFT, KEY, open, accept = Channel.SHIFT, Channel.KEY, Channel.open, Channel.accept

	--- Uses of custody that leave no key held and no debt behind.
	local uses = {
		["an edge without an owner"] = function(broker) broker.edge("owner", KEY, 0, accept) end,
		["a refused handoff"] = function(broker, channel)
			channel.refuse.acquire = true
			broker.handoff(SHIFT, "suspended", accept)
			channel.refuse.acquire = nil
		end,
		["a whole session"] = function(broker) broker.begin().finish() end,
	}

	--- Answers one proof during which two uses came.
	--- @return boolean
	local function proof(name, first, second)
		local broker, channel = open()
		channel.retired = true
		channel.refuse.observer = accept
		channel.on_observe = function()
			channel.on_observe = nil
			first(broker, channel)
			second(broker, channel)
		end
		return broker[name]()
	end

	helpers.describe("modifier custody channel: several uses within one proof (custody-uses-never-cancel)", function()
		helpers.it("withdraws both proofs whatever the two uses were", function()
			for first_name, first in pairs(uses) do
				for second_name, second in pairs(uses) do
					for _, name in ipairs({ "output_current", "output_retired" }) do
						helpers.assert_eq(proof(name, first, second), false,
							name .. ": " .. first_name .. ", then " .. second_name)
					end
				end
			end
		end)

		helpers.it("withdraws the acknowledgment when a retirement came with another use", function()
			local function retire(broker) broker.retire() end
			for name, use in pairs(uses) do
				helpers.assert_eq(proof("output_retired", use, retire), false, name .. ", then a retirement")
			end
		end)

		helpers.it("asks no port for a proof while a release still waits", function()
			local broker, channel = open()
			local held, reads = {}, 0
			broker.edge(held, SHIFT, 1, accept)
			-- The holder lets go while the edge of another key is being committed.
			local commit = channel.writer.commit_transaction
			channel.writer.commit_transaction = function(...)
				channel.writer.commit_transaction = commit
				broker.edge(held, SHIFT, 0, accept)
				return commit(...)
			end
			broker.edge({}, KEY, 1, accept)
			helpers.assert_eq(broker.view().down, { KEY, SHIFT }, "the release was only queued")
			channel.on_observe = function() reads = reads + 1 end
			helpers.assert_eq(broker.output_current(), false)
			helpers.assert_eq(reads, 0)
		end)

		helpers.it("keeps both proofs when nothing came", function()
			local function nothing() end
			helpers.assert_eq(proof("output_current", nothing, nothing), true)
			helpers.assert_eq(proof("output_retired", nothing, nothing), true)
		end)
	end)
end

--- _shared/tests/lua/platform/modifier_custody_channel_session_contract.lua

--- ==============================================================================
--- MODULE: Modifier Custody Channel Session
--- DESCRIPTION:
--- The synthetic session custody opens over its channel: the keys it types, the
--- holders it spends, suspends and restores, and the releases queued during its
--- writes. Run by the custody channel behaviour contract.
--- ==============================================================================





-- ==========================
-- ==========================
-- ======= 1/ Fixture =======
-- ==========================
-- ==========================

--- The held state of one owner, or nil once it is gone.
--- @param broker table
--- @param owner table
--- @return string|nil
local function state_of(broker, owner)
	local row = broker.view().owners[owner]
	return row and row.state
end

--- Opens a session over two Shift holders and one Alt holder.
--- @param fixture table Channel fixture.
--- @return table session, table broker, table channel, table owners
local function held_session(fixture)
	local SHIFT, ALT, open, accept = fixture.SHIFT, fixture.ALT, fixture.open, fixture.accept
	local broker, channel = open()
	local owners = { first = {}, second = {}, alt = {} }
	broker.edge(owners.first, SHIFT, 1, accept)
	broker.edge(owners.second, SHIFT, 1, accept)
	broker.edge(owners.alt, ALT, 1, accept)
	channel.log = {}
	return assert(broker.begin()), broker, channel, owners
end





-- ==========================
-- ==========================
-- ======= 2/ Session =======
-- ==========================
-- ==========================

--- What a session answers while open, once finished and after a refused write.
local function session_lifecycle(helpers, fixture)
	local SHIFT, ALT, KEY, open, writes = fixture.SHIFT, fixture.ALT, fixture.KEY, fixture.open, fixture.writes

	helpers.describe("modifier custody channel: session", function()
		helpers.it("types a key and leaves the channel free", function()
			local broker, channel = open()
			local session = broker.begin()
			helpers.assert_eq(broker.view().busy, true)
			helpers.assert_eq(broker.begin(), nil, "one session at a time")
			helpers.assert_eq(session.emit(KEY, 1), true)
			helpers.assert_eq(session.emit(KEY, 1), false, "already down")
			helpers.assert_eq(session.borrow(KEY), true)
			helpers.assert_eq(session.emit(KEY, 0), true)
			helpers.assert_eq(session.emit(KEY, 0), true, "already up")
			helpers.assert_eq(session.emit(KEY, 2), false)
			helpers.assert_eq(session.emit(KEY, nil), false)
			helpers.assert_eq(session.finish(), true)
			helpers.assert_eq(writes(channel), { { KEY, 1 }, { KEY, 0 } })
			helpers.assert_eq(broker.view(), { down = {}, busy = false, debt = false, owners = {} })
			helpers.assert_true(broker.begin() ~= nil, "a finished session frees the channel")
		end)

		helpers.it("answers nothing once finished", function()
			local session, broker, channel = held_session(fixture)
			helpers.assert_eq(session.is_open(), true)
			helpers.assert_eq(session.finish(), true)
			helpers.assert_eq({ session.emit(KEY, 1), session.emit(KEY, 0), session.neutralize(SHIFT), session.neutralize(KEY),
				session.restore(SHIFT), session.borrow(SHIFT), session.finish(), session.is_open() },
				{ false, false, false, false, false, false, false, false })
			helpers.assert_eq(writes(channel), {})
			helpers.assert_eq(broker.has_debt(), false)
		end)

		helpers.it("answers nothing after a refused write", function()
			local session, broker, channel = held_session(fixture)
			channel.refuse.write = function(code) return code == KEY end
			helpers.assert_eq(session.emit(KEY, 1), false)
			helpers.assert_eq(broker.has_debt(), true)
			helpers.assert_eq({ session.emit(ALT, 0), session.emit(31, 0), session.neutralize(SHIFT), session.neutralize(31),
				session.restore(SHIFT), session.borrow(SHIFT), session.finish(), session.is_open() },
				{ false, false, false, false, false, false, false, false })
			helpers.assert_eq(writes(channel), { { KEY, 1 } })
		end)

		helpers.it("is open only while its reservation is current", function()
			local session, _, channel = held_session(fixture)
			channel.refuse.current = true
			helpers.assert_eq(session.is_open(), false)
		end)
	end)
end

--- The holders a typed or released key spends.
local function session_holders(helpers, fixture)
	local SHIFT, accept, writes = fixture.SHIFT, fixture.accept, fixture.writes

	helpers.describe("modifier custody channel: session holders", function()
		helpers.it("releasing a held key spends its holders, whose own release writes nothing", function()
			local session, broker, channel, owners = held_session(fixture)
			helpers.assert_eq(session.emit(SHIFT, 0), true)
			helpers.assert_eq({ state_of(broker, owners.first), state_of(broker, owners.second), state_of(broker, owners.alt) },
				{ "spent", "spent", "held" })
			helpers.assert_eq(session.finish(), true)
			helpers.assert_eq(broker.edge(owners.first, SHIFT, 2, accept),
				{ ok = true, native_writes = 0, disposition = "spent-repeat" })
			helpers.assert_eq(broker.edge(owners.first, SHIFT, 0, accept),
				{ ok = true, native_writes = 0, disposition = "spent-retirement" })
			helpers.assert_eq(state_of(broker, owners.first), nil)
			local later = {}
			broker.edge(later, SHIFT, 1, accept)
			helpers.assert_eq(broker.edge(owners.second, SHIFT, 0, accept).native_writes, 0, "the new holder keeps the key")
			helpers.assert_eq(broker.edge(later, SHIFT, 0, accept).native_writes, 1, "a spent row holds nothing down")
			helpers.assert_eq(writes(channel), { { SHIFT, 0 }, { SHIFT, 1 }, { SHIFT, 0 } })
		end)

		helpers.it("a key typed over a spent holder is synthetic and spends nobody", function()
			local session, broker, _, owners = held_session(fixture)
			session.neutralize(SHIFT)
			helpers.assert_eq(session.emit(SHIFT, 1), true)
			helpers.assert_eq(session.emit(SHIFT, 0), true)
			helpers.assert_eq(state_of(broker, owners.first), "suspended")
			helpers.assert_eq(session.restore(SHIFT), true)
			helpers.assert_eq(session.finish(), true)
			helpers.assert_eq(state_of(broker, owners.first), "held")
		end)

		helpers.it("a refused release keeps the key and its holders", function()
			local session, broker, channel, owners = held_session(fixture)
			channel.refuse.write = accept
			helpers.assert_eq(session.emit(SHIFT, 0), false)
			helpers.assert_eq(state_of(broker, owners.first), "held")
			helpers.assert_eq(broker.has_debt(), true)
		end)
	end)
end

--- The suspension of holders and their restoration.
local function session_neutralize(helpers, fixture)
	local SHIFT, ALT, KEY, accept, writes = fixture.SHIFT, fixture.ALT, fixture.KEY, fixture.accept, fixture.writes

	helpers.describe("modifier custody channel: session neutralize", function()
		helpers.it("neutralizes every holder once and restores them once", function()
			local session, broker, channel, owners = held_session(fixture)
			helpers.assert_eq(session.neutralize(SHIFT), true)
			helpers.assert_eq(session.neutralize(SHIFT), true)
			helpers.assert_eq(session.borrow(SHIFT), false)
			helpers.assert_eq({ state_of(broker, owners.first), state_of(broker, owners.second), state_of(broker, owners.alt) },
				{ "suspended", "suspended", "held" })
			helpers.assert_eq(session.restore(SHIFT), true)
			helpers.assert_eq(session.restore(SHIFT), true)
			helpers.assert_eq({ state_of(broker, owners.first), state_of(broker, owners.second) }, { "held", "held" })
			helpers.assert_eq(writes(channel), { { SHIFT, 0 }, { SHIFT, 1 } })
			helpers.assert_eq(session.finish(), true)
			helpers.assert_eq(broker.view().down, { SHIFT, ALT })
		end)

		helpers.it("neutralizes an up key without a write and refuses one it types itself", function()
			local session, broker, channel = held_session(fixture)
			helpers.assert_eq(session.neutralize(KEY), true)
			helpers.assert_eq(session.restore(KEY), true)
			helpers.assert_eq(writes(channel), {})
			session.emit(KEY, 1)
			helpers.assert_eq(session.neutralize(KEY), false)
			helpers.assert_eq(writes(channel), { { KEY, 1 } })
			helpers.assert_eq(broker.has_debt(), false)
			helpers.assert_eq(session.emit(KEY, 0), true)
			helpers.assert_eq(session.finish(), true)
		end)

		helpers.it("an unacknowledged neutralize or restore changes no holder", function()
			local session, broker, channel, owners = held_session(fixture)
			channel.refuse.write = accept
			helpers.assert_eq(session.neutralize(SHIFT), false)
			helpers.assert_eq(state_of(broker, owners.first), "held")
			helpers.assert_eq(broker.has_debt(), true)

			session, broker, channel, owners = held_session(fixture)
			session.neutralize(SHIFT)
			channel.refuse.write = accept
			helpers.assert_eq(session.restore(SHIFT), false)
			helpers.assert_eq(state_of(broker, owners.first), "suspended")
			helpers.assert_eq(broker.has_debt(), true)
		end)

		helpers.it("does not restore over a key it still types", function()
			local session, broker, channel = held_session(fixture)
			session.neutralize(SHIFT)
			session.emit(SHIFT, 1)
			helpers.assert_eq(session.restore(SHIFT), false)
			helpers.assert_eq(writes(channel), { { SHIFT, 0 }, { SHIFT, 1 } })
			helpers.assert_eq(broker.has_debt(), false)
			session.emit(SHIFT, 0)
			helpers.assert_eq(session.restore(SHIFT), true)
			helpers.assert_eq(session.finish(), true)
		end)

		helpers.it("keeps a holder suspended while it types the same key", function()
			local session, _, channel = held_session(fixture)
			session.neutralize(SHIFT)
			session.emit(SHIFT, 1)
			helpers.assert_eq(session.neutralize(SHIFT), true)
			helpers.assert_eq(writes(channel), { { SHIFT, 0 }, { SHIFT, 1 } }, "the typed key stays down")
		end)

		helpers.it("cannot finish with a key it types or a holder it suspended", function()
			for _, leave in ipairs({ function(session) session.emit(KEY, 1) end, function(session) session.neutralize(SHIFT) end }) do
				local session, broker = held_session(fixture)
				leave(session)
				helpers.assert_eq(session.finish(), false)
				helpers.assert_eq(broker.has_debt(), true)
				helpers.assert_eq(broker.view().busy, true)
			end
		end)
	end)
end

--- The releases queued during a write and settled before the next question.
local function session_queue(helpers, fixture)
	local SHIFT, ALT, KEY, accept, writes = fixture.SHIFT, fixture.ALT, fixture.KEY, fixture.accept, fixture.writes

	helpers.describe("modifier custody channel: session queue", function()
		helpers.it("settles a release queued during its write before the next question", function()
			local session, broker, channel, owners = held_session(fixture)
			channel.during = function() broker.edge(owners.alt, ALT, 0, accept) end
			helpers.assert_eq(session.emit(KEY, 1), true)
			helpers.assert_eq(broker.view().down, { KEY, SHIFT, ALT }, "queued")
			helpers.assert_eq(session.borrow(ALT), false)
			helpers.assert_eq(writes(channel), { { KEY, 1 }, { ALT, 0 } })
			helpers.assert_eq(state_of(broker, owners.alt), nil)

			session, broker, channel, owners = held_session(fixture)
			channel.during = function() broker.edge(owners.alt, ALT, 0, accept) end
			session.emit(KEY, 1)
			helpers.assert_eq(session.neutralize(ALT), true)
			helpers.assert_eq(writes(channel), { { KEY, 1 }, { ALT, 0 } }, "released once, by its holder")
			session.emit(KEY, 0)
			helpers.assert_eq(session.finish(), true)

			session, broker, channel, owners = held_session(fixture)
			channel.during = function() broker.edge(owners.alt, ALT, 0, accept) end
			session.neutralize(SHIFT)
			helpers.assert_eq(session.restore(KEY), true)
			helpers.assert_eq(writes(channel), { { SHIFT, 0 }, { ALT, 0 } }, "restore settles the queue first")
			helpers.assert_eq(session.restore(SHIFT), true)
			channel.during = function() broker.edge(owners.first, SHIFT, 0, accept) end
			session.emit(KEY, 1)
			session.emit(KEY, 0)
			helpers.assert_eq(session.finish(), true)
			helpers.assert_eq(state_of(broker, owners.first), nil, "finish settles the queue")
			helpers.assert_eq(broker.view().down, { SHIFT })
		end)

		helpers.it("restores only the holders left, or nothing when all released", function()
			local session, broker, channel, owners = held_session(fixture)
			channel.during = function() broker.edge(owners.first, SHIFT, 0, accept) end
			session.neutralize(SHIFT)
			helpers.assert_eq(session.restore(SHIFT), true)
			helpers.assert_eq(state_of(broker, owners.first), nil)
			helpers.assert_eq(state_of(broker, owners.second), "held")
			helpers.assert_eq(writes(channel), { { SHIFT, 0 }, { SHIFT, 1 } })

			session, broker, channel, owners = held_session(fixture)
			channel.during = function()
				broker.edge(owners.first, SHIFT, 0, accept)
				broker.edge(owners.second, SHIFT, 0, accept)
			end
			session.neutralize(SHIFT)
			helpers.assert_eq(session.restore(SHIFT), true)
			helpers.assert_eq(writes(channel), { { SHIFT, 0 } })
			helpers.assert_eq(session.finish(), true)
			helpers.assert_eq(broker.view().down, { ALT })
		end)
	end)
end

--- The queued releases whose write is refused.
local function session_queue_refusals(helpers, fixture)
	local SHIFT, ALT, accept, writes = fixture.SHIFT, fixture.ALT, fixture.accept, fixture.writes

	helpers.describe("modifier custody channel: session queue refusals", function()
		helpers.it("a release queued during the restore settles with it", function()
			local session, broker, channel, owners = held_session(fixture)
			session.neutralize(SHIFT)
			channel.during = function() broker.edge(owners.alt, ALT, 0, accept) end
			helpers.assert_eq(session.restore(SHIFT), true)
			helpers.assert_eq(writes(channel), { { SHIFT, 0 }, { SHIFT, 1 }, { ALT, 0 } })

			session, broker, channel, owners = held_session(fixture)
			session.neutralize(SHIFT)
			channel.during = function() broker.edge(owners.alt, ALT, 0, accept) end
			channel.refuse.write = function(code) return code == ALT end
			helpers.assert_eq(session.restore(SHIFT), false)
			helpers.assert_eq(broker.has_debt(), true)
		end)

		helpers.it("a queued release that fails refuses the question that settles it", function()
			for name, ask in pairs({
				neutralize = function(session) return session.neutralize(31) end,
				restore = function(session) return session.restore(31) end,
				borrow = function(session) return session.borrow(SHIFT) end,
				finish = function(session) return session.finish() end,
			}) do
				local session, broker, channel, owners = held_session(fixture)
				channel.refuse.write = function(code) return code == ALT end
				channel.during = function() broker.edge(owners.alt, ALT, 0, accept) end
				session.neutralize(SHIFT)
				helpers.assert_eq(broker.has_debt(), false)
				helpers.assert_eq(ask(session), false, name)
				helpers.assert_eq(broker.has_debt(), true, name)
				helpers.assert_eq(broker.view().busy, true, name)
			end
		end)
	end)
end





-- ========================
-- ========================
-- ======= 3/ Entry =======
-- ========================
-- ========================

--- @param helpers table Test helpers.
--- @param fixture table Channel fixture.
return function(helpers, fixture)
	session_lifecycle(helpers, fixture)
	session_holders(helpers, fixture)
	session_neutralize(helpers, fixture)
	session_queue(helpers, fixture)
	session_queue_refusals(helpers, fixture)
end

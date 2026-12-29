-- A pretend FFXI running the real BubbleWrap.lua: recasts, buffs, MP, the moogle and the party.
-- python tests/run.py tests/test_bubbles.lua
os.execute('rm -rf tests/tmp && mkdir -p tests/tmp')
dofile('tests/harness.lua')
local core = require('core')
local n = 0
local function eq(a, b, what) n = n + 1; if a ~= b then error(('%s: got %s, wanted %s'):format(what, tostring(a), tostring(b)), 2) end end

local now, tasks = 1000, {}
os.clock = function() return now end
local G   -- the game
local function spawn(fn, d) tasks[#tasks + 1] = {at = now + (d or 0), co = coroutine.create(fn)} end
local function advance(sec)
	local stop = now + sec
	while now < stop do
		now = now + 0.05
		for k, v in pairs(G.spell_cd) do G.spell_cd[k] = math.max(0, v - 0.05) end
		G.entrust = math.max(0, G.entrust - 0.05)
		local due = {}
		for k = #tasks, 1, -1 do if tasks[k].at <= now then table.insert(due, 1, table.remove(tasks, k)) end end
		for _, t in ipairs(due) do
			local ok, d = coroutine.resume(t.co)
			if not ok then error(debug.traceback(t.co, d)) end
			if coroutine.status(t.co) ~= 'dead' then t.at = now + d; tasks[#tasks + 1] = t end
		end
		G.ev.prerender()
	end
end

local function boot(o)
	tasks = {}
	G = {ev = {}, chat = {}, log = {}, spell_cd = {}, entrust = 0, mp = 1400, main = 'GEO', sub = 'RDM', zone = 279,
		moogle = 3, lobby = true, buffs = {}, interrupts = 0, hidden = 0, jobs = {}, busy_until = 0, on = {},
		party = {{'Sirel', 'RUN', 101, 5}, {'Xoz', 'BLM', 102, 6}, {'Vino', 'SCH', 103, 7}, {'Drak', 'COR', 104, 8}, {'Cetux', 'BRD', 105, 9}}}
	for _, j in ipairs(core.JOBS) do G.jobs[j] = 99 end
	for k, v in pairs(o or {}) do G[k] = v end
	local function has(b) for k, v in ipairs(G.buffs) do if v == b then return k end end end
	local env = setmetatable({}, {__index = _G}); env._G = env; env._addon = {}
	env.coroutine = setmetatable({schedule = spawn, sleep = function(d) coroutine.yield(d) end}, {__index = coroutine})
	env.windower = {
		addon_path = 'tests/tmp/',
		register_event = function(name, fn) local old = G.ev[name]; G.ev[name] = old and function(...) local r = old(...); return fn(...) or r end or fn end,
		add_to_chat = function(_, s) G.chat[#G.chat + 1] = s end,
		dir_exists = function() return os.execute('test -d tests/tmp/data') == 0 end,
		create_dir = function() os.execute('mkdir -p tests/tmp/data') end,
		get_windower_settings = function() return {ui_x_res = 1920, ui_y_res = 1080} end,
		send_command = function(c)
			if G.dead_commands then return end
			assert(now >= G.busy_until, 'acted too soon: ' .. c)
			if c == 'input /ja "Entrust" <me>' then
				assert(G.entrust <= 0, 'Entrust used on recast')
				G.log[#G.log + 1] = 'Entrust'; G.entrust = 600; G.busy_until = now + 1
				spawn(function() G.buffs[#G.buffs + 1] = 584 end, 0.4)
			else
				local spell, who = c:match('^input /ma "Indi%-(%a+)" (.+)$')
				local s = assert(core.SPELL[spell], c)
				assert((G.spell_cd[s.id] or 0) <= 0, 'spell on recast'); assert(G.mp >= s.mp, 'no MP')
				local id = 1
				if who ~= '<me>' then
					assert(has(584), 'cast on ' .. who .. ' without Entrust')
					for _, m in ipairs(G.party) do if m[1] == who then id = m[3] end end
				else assert(not has(584), 'own bubble with Entrust up') end
				G.busy_until = now + 2
				spawn(function()
					if G.interrupts > 0 then
						G.interrupts = G.interrupts - 1; G.log[#G.log + 1] = 'interrupted'
						G.ev.action({actor_id = 1, category = 8, param = 28787, targets = {{id = id}}})
						return
					end
					G.ev.action({actor_id = 999, category = 4, param = s.id, targets = {{id = id}}})   -- someone else's
					G.mp = G.mp - s.mp; G.spell_cd[s.id] = 12; G.busy_until = now + 2.5
					if who ~= '<me>' then table.remove(G.buffs, has(584)) end
					G.on[who] = spell; G.log[#G.log + 1] = spell .. '>' .. who
					G.ev.action({actor_id = 1, category = 4, param = s.id, targets = {{id = id}}})
				end, 1.2)
			end
		end,
		ffxi = {
			get_info = function() return {logged_in = true, zone = G.zone} end,
			get_player = function() return {name = 'Linktri', id = 1, main_job = G.main, sub_job = G.sub, jobs = G.jobs, status = 0, buffs = G.buffs, vitals = {mp = G.mp}} end,
			get_party = function() local p = {p0 = {name = 'Linktri'}}
				for i, m in ipairs(G.party) do p['p' .. i] = {name = m[1], hpp = 100, mob = m[4] and {id = m[3], distance = m[4] ^ 2} or nil} end return p end,
			get_mob_array = function() return G.lobby and {{name = G.zone == 279 and 'Pilgrim Moogle' or 'Nomad Moogle', id = 7, index = 8, valid_target = true, distance = G.moogle ^ 2}} or {} end,
			get_ability_recasts = function() return {[93] = G.entrust} end,
			get_spell_recasts = function() local t = {}; for k, v in pairs(G.spell_cd) do t[k] = v * 60 end return t end,
			get_spells = function() return G.unlearned and {[G.unlearned] = false} or {} end,
			cancel_buff = function(b) table.remove(G.buffs, has(b)) end,
		},
	}
	local mods = {
		resources = {zones = {[247] = {en = 'Rabao'}, [279] = {en = 'Walk of Echoes [P1]'}, [100] = {en = 'West Ronfaure'}}},
		packets = {new = function(_, id, f) return {id = id, f = f} end, inject = function(p)
			if p.id == 0x01A then spawn(function() if G.ev['incoming chunk'](0x02E, '') then G.hidden = G.hidden + 1 end end, 0.2)
			elseif not G.no_change then
				assert(G.moogle <= 6, 'too far from moogle'); assert(p.f['Main Job'] == nil)
				spawn(function() G.sub = core.JOBS[p.f['Sub Job']]; assert(G.sub ~= G.main); G.entrust = 0; G.buffs = {}; G.on['<me>'] = nil
					G.log[#G.log + 1] = 'sub ' .. G.sub end, 0.3)
			end end},
	}
	local loaded = {}
	env.require = function(m)
		if mods[m] then return mods[m] end
		if m == 'texts' or m == 'images' then return require(m) end
		if not loaded[m] then loaded[m] = setfenv(assert(loadfile(m .. '.lua')), env)() end
		return loaded[m]
	end
	setfenv(assert(loadfile('BubbleWrap.lua')), env)()
	G.ui, G.KEYS = loaded.ui, loaded.linkui.KEYS
	G.ev.load()
	-- job packets: 0x0DD for most, 0x0DF for the last one
	for i, m in ipairs(G.party) do
		local id, job = string.char(m[3], 0, 0, 0), string.char(core.JOB_ID[m[2]] or 0)
		if i < 5 then G.ev['incoming chunk'](0x0DD, ('\0'):rep(4) .. id .. ('\0'):rep(0x1A) .. job .. ('\0'):rep(5) .. m[1] .. '\0\0')
		else G.ev['incoming chunk'](0x0DF, ('\0'):rep(4) .. id .. ('\0'):rep(0x18) .. job .. ('\0'):rep(5)) end
	end
end
local function cmd(...) G.ev['addon command'](...) end
local function click(id, right)
	local w = G.ui.win():get(id); assert(G.ui.win():is_shown(w), id .. ' is hidden')
	local x, y = G.ui.win():center(id)
	G.ev.mouse(0, x, y, 0, false)
	if right then G.ev.mouse(4, x, y, 0, false); G.ev.mouse(5, x, y, 0, false) else G.ev.mouse(1, x, y, 0, false); G.ev.mouse(2, x, y, 0, false) end
end
local function text(id) return (G.ui.win():get(id).label:text():gsub('\\cs%b()', ''):gsub('\\cr', '')) end
local function choose(name) for i = 1, 35 do local w = G.ui.win():get('pick' .. i); if G.ui.win():is_shown(w) and text('pick' .. i) == name then click('pick' .. i) return end end error('no ' .. name) end
local function type_in(s) for ch in s:gmatch('.') do for dik, k in pairs(G.KEYS) do if k[1] == ch and dik < 70 then G.ev.keyboard(dik, true, 0, false); G.ev.keyboard(dik, false, 0, false) break end end end; G.ev.keyboard(28, true, 0, false) end
local function last() return G.chat[#G.chat] end
local function logs() return table.concat(G.log, ' ') end

-- Build the plan with the mouse
boot(); cmd(); advance(1)
click('fill')
eq(text('job1') .. text('job2') .. text('job3') .. text('job4') .. text('job5'), 'RUNBLMSCHCORBRD', 'party jobs, both packets')
eq(text('who5'), 'Cetux', 'who')
click('spell1'); choose('Haste'); choose('INT'); choose('Refresh')      -- moves down by itself
click('spell6'); choose('Acumen')
click('del5'); click('del4')
click('up2')
eq(text('job1') .. text('spell1') .. text('job2') .. text('spell2'), 'BLMINTRUNHaste', 'moved up')
click('up2')
click('name'); 
for _ = 1, 24 do G.ev.keyboard(14, true, 0, false) end
type_in('ongo')
eq(text('name'), '1/1  ongo', 'renamed')
click('start'); advance(0.5)
eq(text('stat2'), 'waiting', 'status while running')
click('spell1'); assert(last():find('Busy'))
advance(70)
eq(logs(), 'Entrust Haste>Sirel sub WHM Entrust INT>Xoz sub RDM Entrust Refresh>Vino sub WHM sub RDM Acumen><me>', 'whole run')
eq(G.sub, 'RDM', 'came back to the first subjob'); eq(G.entrust, 0, 'Entrust ready for the fight'); eq(G.on['<me>'], 'Acumen', 'own bubble survives')
eq(last(), 'BubbleWrap: All 4 bubbles up. Go!', 'done'); assert(text('stat1'):find('^Up %d')); eq(G.hidden, 4, 'moogle menu hidden')

-- Saved between sessions; interrupted casts and low MP are handled
boot({interrupts = 1, mp = 150}); cmd('start', 'ongo'); advance(30)
assert(logs():find('Entrust interrupted Haste>Sirel'), logs())
eq(G.on.Xoz, nil, 'waiting for MP'); G.mp = 1000; advance(80)
eq(G.on.Vino, 'Refresh', 'finished after MP'); eq(G.on['<me>'], 'Acumen', 'own')

-- Automatic subjob change off: waits for you
boot(); cmd('sub'); cmd('start'); advance(15)
eq(logs(), 'Entrust Haste>Sirel', 'waits'); cmd()
assert(text('info'):find('Change your subjob'), text('info'))
G.entrust = 0; G.sub = 'WHM'; advance(12); eq(G.on.Xoz, 'INT', 'goes on'); G.entrust = 0; advance(25)
eq(G.sub, 'WHM', 'leaves your subjob alone'); eq(G.on['<me>'], 'Acumen', 'own'); cmd('sub'); cmd()

-- Two of a job, someone missing, an unknown job picked by hand
boot({party = {{'Aaa', 'COR', 101, 5}, {'Bbb', 'COR', 102, 5}, {'Anon', nil, 103, 5}}}); cmd(); click('new'); type_in('two')
click('fill'); eq(text('job1') .. text('job2'), 'CORCOR', 'two CORs'); eq(text('who1') .. text('who2'), 'AaaBbb', 'different people')
click('job3'); choose('BRD'); choose('Focus'); eq(text('stat3'), 'not in party', 'missing')
click('spell1'); choose('Fend'); choose('Fury')
click('who3'); click('who3'); click('who3'); eq(text('who3'), 'Anon', 'picked by hand')
cmd('start'); advance(70); eq(G.on.Anon, 'Focus', 'cast on them'); eq(G.on.Bbb, 'Fury', 'second COR')
click('who3'); eq(text('who3'), '-', 'back to automatic'); cmd('start'); advance(1); eq(text('stat3'), 'no BRD in party', 'skipped'); 

-- Stop, then Retry does only the rest
advance(8); cmd('stop'); advance(1); assert(last():find('stopped') or G.chat[#G.chat - 1]:find('stopped'), last())
local before = #G.log; click('retry'); advance(60)
eq(table.concat(G.log, ' ', before + 1):find('Fend'), nil, 'retry skips what is up')
click('delete'); click('delete'); eq(text('name'), '1/1  ongo', 'deleted')
click('spell6', true); eq(text('spell6'), 'pick', 'right-click clears'); click('spell6'); choose('Acumen')

-- Trouble
boot({no_change = true}); cmd('start'); advance(40); assert(G.chat[#G.chat]:find("moogle didn't change"), last())
boot({moogle = 12}); cmd('start'); advance(60); assert(last():find('too far from the moogle'), last())
boot({party = {{'Sirel', 'RUN', 101, 30}, {'Xoz', 'BLM', 102, 6}}}); cmd('start'); advance(80)
eq(G.on.Sirel, nil, 'out of range'); eq(G.on.Xoz, 'INT', 'others still get theirs'); assert(last():find('2 up, 1 not cast'), last())
boot(); cmd('start'); advance(6); G.lobby = false; advance(1); assert(last():find('left the lobby'), last())
local count = #G.log; advance(30); eq(#G.log, count, 'nothing cast after leaving')
boot({lobby = false}); cmd('start'); assert(last():find('Odyssey lobby')); boot({main = 'WHM', sub = 'GEO'}); cmd('start'); assert(last():find('on GEO'))
boot({zone = 247}); cmd('start'); advance(70); eq(G.on['<me>'], 'Acumen', 'practice in Rabao')
boot({unlearned = 771}); cmd('start'); advance(60); eq(G.on.Sirel, nil, 'not learned'); eq(G.on.Xoz, 'INT', 'rest fine')
boot({dead_commands = true}); cmd('start'); advance(200); assert(last():find('0 up, 4 not cast'), last())
boot(); G.buffs = {584}; G.entrust = 500; cmd('start'); advance(80); eq(G.on.Sirel, 'Haste', 'uses an Entrust already up')

-- Every spell and job in the plan file survives a round trip
local p = {{name = 'A', me = 'STR', rows = {{job = 'WAR', spell = 'Wilt'}, {job = 'WAR'}}}}
eq(core.encode(core.decode(core.encode(p))), core.encode(p), 'round trip')
eq(#core.decode('junk\n[x]\nBLM=Nope\nQQQ=INT')[1].rows, 1, 'bad lines')
for _ in ipairs({1}) do for _, s in ipairs(core.SPELLS) do eq(core.SPELL[s[1]].id, s[2], s[1]) end end
os.execute('rm -rf tests/tmp')
print(n .. ' checks passed')

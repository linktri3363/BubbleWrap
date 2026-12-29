--[[
BubbleWrap - lobby bubbles for Geomancers in Odyssey Sheol Gaol.
By Linktri @ Asura. MIT License.

Pick an Indi- spell for each job in your party, then press Start in the lobby. BubbleWrap casts them
all with Entrust, changing your subjob at the Pilgrim Moogle to reset Entrust between casts.

//bw          open or close the window
//bw start    cast the plan
//bw stop     stop
//bw help     all commands

The moogle and job change packets were worked out from JobChange by Sammeh and Akaden. Thank you!
]]
_addon.name = 'BubbleWrap'
_addon.author = 'Linktri @ Asura'
_addon.version = '1.0.0'
_addon.commands = {'bubblewrap', 'bw'}

local packets = require('packets')
local res = require('resources')
local core = require('core')
local UI = require('ui')

local ENTRUST_RECAST, ENTRUST_BUFF = 93, 584
local INTERRUPTED = 28787          -- "param" of an action packet when a cast is interrupted
local ODYSSEY = {[279] = true, [298] = true}   -- Walk of Echoes [P1] / [P2]
local PRACTICE = {}                -- towns with a Nomad Moogle: good for trying it out
for _, z in ipairs({'Selbina', 'Mhaura', 'Rabao', 'Kazham', 'Norg', 'Tavnazian Safehold', 'Nashmau'}) do PRACTICE[z] = true end

local RANGE = 20                   -- yalms you can cast on someone from
local MOOGLE_RANGE = 6
local LOBBY_RANGE = 50             -- the Pilgrim Moogle this close = you're in the lobby

-- Seconds
local T = {
	ja_answer = 3,      -- wait this long for Entrust to go up
	after_ja = 1.2,     -- between Entrust and the spell
	cast_answer = 8,    -- wait this long for a cast to finish
	after_cast = 3,     -- before the next action
	job_answer = 5,     -- wait this long for the subjob to change
	after_job = 1.5,    -- let the game (and GearSwap) settle after a job change
	patience = 20,      -- wait for someone to come closer
	mp = 90,            -- wait for MP
}
local TRIES = 3

local function msg(s) windower.add_to_chat(207, 'BubbleWrap: ' .. s) end
local function player() return windower.ffxi.get_player() end

--------------------------------------------------------------------------------------------------
-- Files: data/plans.txt and data/settings.txt
--------------------------------------------------------------------------------------------------
local DATA = windower.addon_path .. 'data/'
local settings, plans

local function read_file(name)
	local f = io.open(DATA .. name, 'r')
	if not f then return nil end
	local s = f:read('*a')
	f:close()
	return s
end
local function write_file(name, s)
	if not windower.dir_exists(DATA) then windower.create_dir(DATA) end
	local f = io.open(DATA .. name, 'w')
	if not f then msg('Could not write ' .. DATA .. name) return end
	f:write(s)
	f:close()
end

local function load_files()
	local t = {}
	for k, v in (read_file('settings.txt') or ''):gmatch('([%w_]+)=([^\r\n]*)') do t[k] = v end
	settings = {
		pos = {x = tonumber(t.x) or 300, y = tonumber(t.y) or 180},
		button = {x = tonumber(t.button_x) or -9999, y = tonumber(t.button_y) or -9999, placed = t.button_placed == '1'},
		show_button = t.show_button ~= '0', show_help = t.show_help ~= '0', auto_sub = t.auto_sub ~= '0',
		plan = t.plan or '', font = 'Consolas', font_size = 10,
	}
	function settings:save()
		local function b(v) return v and 1 or 0 end
		write_file('settings.txt', table.concat({
			'x=' .. self.pos.x, 'y=' .. self.pos.y, 'button_x=' .. self.button.x, 'button_y=' .. self.button.y,
			'button_placed=' .. b(self.button.placed), 'show_button=' .. b(self.show_button),
			'show_help=' .. b(self.show_help), 'auto_sub=' .. b(self.auto_sub), 'plan=' .. self.plan}, '\n') .. '\n')
	end
	plans = core.decode(read_file('plans.txt'))
	if #plans == 0 then plans[1] = {name = 'My Plan', rows = {}} end
end
local function save_plans() write_file('plans.txt', core.encode(plans)) end

local function current_plan()
	local p, k = core.find(plans, settings.plan)
	if p then return p, k end
	settings.plan = plans[1].name
	return plans[1], 1
end

--------------------------------------------------------------------------------------------------
-- The party and its jobs. The game sends each member's job in party packets (nothing is asked for).
-- Someone who is /anon has no job here: click their Who box to pick them by hand.
--------------------------------------------------------------------------------------------------
local job_of_id, job_of_name = {}, {}

local function u32(s, at) local a, b, c, d = s:byte(at, at + 3); return a + b * 256 + c * 65536 + d * 16777216 end

local function party_packet(id, data)
	if id == 0x0DD and #data >= 0x29 then
		local job = core.JOBS[data:byte(0x23)]
		job_of_id[u32(data, 5)] = job
		local name = data:sub(0x29):match('^%a+')
		if name then job_of_name[name] = job end
	elseif id == 0x0DF and #data >= 0x21 then
		local job = core.JOBS[data:byte(0x21)]
		if job then job_of_id[u32(data, 5)] = job end
	end
end

local function party()
	local list, P = {}, windower.ffxi.get_party() or {}
	for i = 1, 5 do
		local m = P['p' .. i]
		if m and m.name then
			local mob = m.mob
			list[#list + 1] = {name = m.name, id = mob and mob.id, hpp = m.hpp or 0,
				job = (mob and job_of_id[mob.id]) or job_of_name[m.name],
				dist = mob and mob.distance and math.sqrt(mob.distance)}
		end
	end
	return list
end

local function member(name)
	for _, m in ipairs(party()) do if m.name == name then return m end end
end

--------------------------------------------------------------------------------------------------
-- Where am I?
--------------------------------------------------------------------------------------------------
local function nearest(name)
	local best, best_d
	for _, m in pairs(windower.ffxi.get_mob_array() or {}) do
		if m.name == name and m.valid_target and m.distance then
			local d = math.sqrt(m.distance)   -- Windower gives the distance squared
			if not best_d or d < best_d then best, best_d = m, d end
		end
	end
	return best, best_d
end

-- ok, moogle, distance
local function place()
	local info = windower.ffxi.get_info()
	if not info then return false end
	if ODYSSEY[info.zone] then
		local m, d = nearest('Pilgrim Moogle')
		return m ~= nil and d <= LOBBY_RANGE, m, d
	end
	local z = res.zones[info.zone]
	if z and PRACTICE[z.en] then
		local m, d = nearest('Nomad Moogle')
		return m ~= nil and d <= LOBBY_RANGE, m, d
	end
	return false
end

--------------------------------------------------------------------------------------------------
-- Casting the plan
--------------------------------------------------------------------------------------------------
local run = nil            -- {token, plan, now = row being worked on, text}
local token = 0
local results = {}         -- row (or plan, for your own bubble) -> {state, text, at, spell}
local cast = nil           -- the cast being watched: {id, target, state}
local hide_until = 0       -- until when the moogle's "open the Mog menu" answer is ours to hide
local answered = false

local STOP = {}            -- thrown to end a run
local function halt(text) error({STOP, text}, 0) end

local function set(key, state, text, spell)
	results[key] = {state = state, text = text, at = os.time(), spell = spell}
	UI.render()
end
local function note(text) if run and run.text ~= text then run.text = text; UI.render() end end

-- The run is its own coroutine (Windower's Lua can't pause inside pcall): each yield is a 0.1 second
-- pause, made by start() below. Every pause goes through here, so Stop and leaving the lobby always work
local function check(mine)
	if mine ~= token then halt('stopped') end
	local p = player()
	if not p then halt('logged out') end
	if p.status == 2 or p.status == 3 then halt('you died') end
	if p.main_job ~= 'GEO' then halt('you\'re not on GEO') end
	if not place() then halt('you left the lobby') end
end
local function pause(mine, sec)
	local stop = os.clock() + sec
	repeat coroutine.yield(); check(mine) until os.clock() >= stop
end
-- true as soon as test() is true, false after sec
local function wait_for(mine, sec, test)
	local stop = os.clock() + sec
	while not test() do
		if os.clock() >= stop then return false end
		coroutine.yield()
		check(mine)
	end
	return true
end

local function has_buff(id)
	for _, b in pairs(player().buffs or {}) do if b == id then return true end end
	return false
end
local function entrust_wait() return (windower.ffxi.get_ability_recasts() or {})[ENTRUST_RECAST] or 0 end
local function mp() local p = player(); return p.vitals and p.vitals.mp or 0 end

-- Change the subjob to anything else. That resets Entrust.
local function swap_sub(mine, home)
	local p = player()
	local want = core.swap_job(p.main_job, p.sub_job, p.jobs or {}, home)
	if not want then halt('no other subjob to change to') end
	if not wait_for(mine, T.patience, function()
		local _, m, d = place()
		if m and d <= MOOGLE_RANGE then return true end
		note('Move within 6 yalms of the ' .. (m and m.name or 'moogle') .. '.')
	end) then halt('too far from the moogle') end
	note('Changing subjob to ' .. want .. ' to reset Entrust.')
	local _, npc = place()
	answered, hide_until = false, os.clock() + 3
	packets.inject(packets.new('outgoing', 0x01A, {['Target'] = npc.id, ['Target Index'] = npc.index}))
	wait_for(mine, 1.5, function() return answered end)
	pause(mine, 0.3)
	local function changed() return (player().sub_job or '') == want end
	for _ = 1, 2 do
		packets.inject(packets.new('outgoing', 0x100, {['Sub Job'] = core.JOB_ID[want]}))
		if wait_for(mine, T.job_answer / 2, changed) then break end
	end
	if not changed() then halt('the moogle didn\'t change your subjob') end
	pause(mine, T.after_job)
end

local function entrust_ready(mine)
	if has_buff(ENTRUST_BUFF) or entrust_wait() <= 0 then return end
	if settings.auto_sub then
		swap_sub(mine)
		if not wait_for(mine, 3, function() return entrust_wait() <= 0 end) then halt('Entrust didn\'t reset') end
		return
	end
	wait_for(mine, 660, function()
		note('Change your subjob to reset Entrust (' .. core.clock(entrust_wait()) .. ' left).')
		return entrust_wait() <= 0
	end)
	pause(mine, T.after_job)
end

-- MP and recast, before Entrust is spent
local function spell_ready(mine, s)
	if not wait_for(mine, T.mp, function()
		if mp() >= s.mp then return true end
		note(('Waiting for MP: Indi-%s needs %d.'):format(s.name, s.mp))
	end) then return false, 'not enough MP' end
	if not wait_for(mine, 30, function()
		if ((windower.ffxi.get_spell_recasts() or {})[s.id] or 0) <= 0 then return true end
		note('Waiting for Indi-' .. s.name .. '\'s recast.')
	end) then return false, 'spell not ready' end
	return true
end

-- One cast. target_id is checked so a bubble on the wrong person isn't counted.
local function cast_spell(mine, s, target, target_id)
	cast = {id = s.id, target = target_id}
	windower.send_command('input /ma "Indi-' .. s.name .. '" ' .. target)
	wait_for(mine, T.cast_answer, function() return cast.state ~= nil end)
	local state = cast.state
	cast = nil
	pause(mine, state == 'done' and T.after_cast or 2)
	return state == 'done'
end

local function entrust_row(mine, row, name)
	local s = core.SPELL[row.spell]
	local why = 'didn\'t cast'
	for _ = 1, TRIES do
		if not wait_for(mine, T.patience, function()
			local m = member(name)
			if m and m.id and m.hpp > 0 and m.dist and m.dist <= RANGE then return true end
			note('Waiting for ' .. name .. ' to come closer.')
		end) then return false, 'too far away' end
		local ok, reason = spell_ready(mine, s)
		if not ok then return false, reason end
		entrust_ready(mine)
		-- a new subjob can mean less MP
		ok, reason = spell_ready(mine, s)
		if not ok then return false, reason end
		note(('Indi-%s on %s'):format(s.name, name))
		if not has_buff(ENTRUST_BUFF) then
			windower.send_command('input /ja "Entrust" <me>')
			if wait_for(mine, T.ja_answer, function() return has_buff(ENTRUST_BUFF) end) then pause(mine, T.after_ja) end
		end
		if has_buff(ENTRUST_BUFF) then
			local m = member(name)
			if m and m.id and cast_spell(mine, s, name, m.id) then return true end
		else
			why = 'Entrust didn\'t go up'
		end
	end
	return false, why
end

local function own_bubble(mine, name)
	local s = core.SPELL[name]
	if has_buff(ENTRUST_BUFF) then windower.ffxi.cancel_buff(ENTRUST_BUFF); pause(mine, 1) end
	for _ = 1, TRIES do
		local ok, reason = spell_ready(mine, s)
		if not ok then return false, reason end
		note('Indi-' .. name .. ' on you')
		if cast_spell(mine, s, '<me>', player().id) then return true end
	end
	return false, 'didn\'t cast'
end

local function knows(name) return (windower.ffxi.get_spells() or {})[core.SPELL[name].id] ~= false end

-- only_failed: skip bubbles that already went up
local function start(only_failed)
	if run then msg('Already casting. //bw stop to stop.') return end
	local p, plan = player(), current_plan()
	if not p then return end
	if p.main_job ~= 'GEO' then msg('You need to be on GEO.') return end
	if not place() then msg('Go to the Odyssey lobby first (or stand by a Nomad Moogle to practice).') return end
	local got, jobs = core.match(plan.rows, party()), {}
	local function wanted(key) return not only_failed or not results[key] or results[key].state ~= 'done' end
	for _, r in ipairs(plan.rows) do
		if r.spell and wanted(r) then
			if not got[r] then set(r, 'skip', 'no ' .. r.job .. ' in party')
			elseif not knows(r.spell) then set(r, 'fail', 'spell not learned')
			else jobs[#jobs + 1] = {row = r, name = got[r].name}; set(r, 'wait', 'waiting') end
		end
	end
	-- a subjob change wipes your own bubble, so it's cast again whenever anyone else's is
	local me = plan.me and (#jobs > 0 or wanted(plan)) and plan.me
	if me and not knows(me) then set(plan, 'fail', 'spell not learned'); me = nil end
	if me then set(plan, 'wait', 'waiting') end
	if #jobs == 0 and not me then msg('Nothing to cast in "' .. plan.name .. '".') UI.render() return end

	token = token + 1
	local mine, home = token, p.sub_job
	run = {plan = plan, text = 'Starting.'}
	UI.render()

	coroutine.schedule(function()
		local good, bad = 0, 0
		local work = coroutine.create(function()
			check(mine)
			for _, j in ipairs(jobs) do
				run.now = j.row
				set(j.row, 'work', 'casting')
				local done, why = entrust_row(mine, j.row, j.name)
				if done then good = good + 1; set(j.row, 'done', j.name, j.row.spell)
				else bad = bad + 1; set(j.row, 'fail', why) end
			end
			run.now = plan
			-- finish on the subjob you came with, with Entrust ready for the fight
			if #jobs > 0 and settings.auto_sub and core.JOB_ID[home or ''] then
				if player().sub_job == home and entrust_wait() > 0 then swap_sub(mine) end
				if player().sub_job ~= home then swap_sub(mine, home) end
			end
			if me then
				set(plan, 'work', 'casting')
				local done, why = own_bubble(mine, me)
				if done then good = good + 1; set(plan, 'done', 'you', me)
				else bad = bad + 1; set(plan, 'fail', why) end
			end
		end)
		local ok, err = coroutine.resume(work)
		while ok and coroutine.status(work) ~= 'dead' do
			coroutine.sleep(0.1)
			ok, err = coroutine.resume(work)
		end
		cast = nil
		run = nil
		local reason = not ok and (type(err) == 'table' and err[1] == STOP and err[2] or tostring(err))
		if reason then
			for _, r in pairs(results) do
				if r.state == 'wait' or r.state == 'work' then r.state, r.text = 'fail', 'not cast'; bad = bad + 1 end
			end
			msg(('Stopped: %s. %d up, %d not cast. //bw retry does the rest.'):format(reason, good, bad))
			local now = player()
			if now and home and now.sub_job ~= home then msg('Your subjob is ' .. (now.sub_job or 'none') .. ' now (it was ' .. home .. ').') end
		elseif bad > 0 then msg(('%d up, %d not cast. //bw retry tries again.'):format(good, bad))
		else msg(('All %d bubble%s up. Go!'):format(good, good == 1 and '' or 's')) end
		UI.render()
	end, 0)
end

local function stop()
	if not run then msg('Nothing to stop.') return end
	token = token + 1
end

--------------------------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------------------------
windower.register_event('incoming chunk', function(id, data)
	if id == 0x0DD or id == 0x0DF then party_packet(id, data)
	elseif id == 0x02E and os.clock() < hide_until then
		hide_until, answered = 0, true
		return true   -- don't pop the Mog House menu open
	end
end)

windower.register_event('action', function(act)
	local p = cast and player()
	if not p or act.actor_id ~= p.id then return end
	if act.category == 4 and act.param == cast.id then
		local t = act.targets and act.targets[1]
		cast.state = t and t.id == cast.target and 'done' or 'wrong'
	elseif act.category == 8 and act.param == INTERRUPTED then
		cast.state = 'interrupted'
	end
end)

windower.register_event('load', function()
	load_files()
	UI.init({
		msg = msg, start = start, stop = stop, party = party, save_plans = save_plans, place = place,
		settings = function() return settings end,
		plans = function() return plans end,
		plan = current_plan,
		run = function() return run end,
		result = function(key) return results[key] end,
		clear = function(key) results[key] = nil end,
		job = function() local p = player(); return p and p.main_job end,
	})
	UI.build_button()
end)
windower.register_event('login', function() coroutine.schedule(UI.build_button, 2) end)
windower.register_event('logout', function()
	token = token + 1
	job_of_id, job_of_name = {}, {}
	UI.close()
end)
windower.register_event('unload', function() token = token + 1; UI.close() end)
windower.register_event('zone change', function() results = {}; UI.render() end)

local next_look = 0
windower.register_event('prerender', function()
	if not UI.is_open() or os.clock() < next_look then return end
	next_look = os.clock() + 1
	UI.render()
end)

windower.register_event('mouse', function(kind, x, y, delta, blocked)
	if blocked then return end
	return UI.mouse(kind, x, y, delta)
end)
windower.register_event('keyboard', function(dik, down, _, blocked)
	if blocked then return end
	return UI.keyboard(dik, down)
end)

--------------------------------------------------------------------------------------------------
-- Commands
--------------------------------------------------------------------------------------------------
local HELP = {
	'//bw  --Open or close the window.',
	'//bw start [plan]  --Cast the plan on screen, or the one you name.',
	'//bw retry  --Cast only the bubbles that didn\'t go up.',
	'//bw stop  --Stop.',
	'//bw plan <name>  --Switch to a plan.',
	'//bw list  --List your plans.',
	'//bw sub  --Turn the automatic subjob change on or off.',
	'//bw button [reset]  --Show or hide the Bub button, or move it back.',
}

local function pick_plan(name)
	local p = core.find(plans, name)
	if not p then msg('No plan named "' .. name .. '". //bw list shows them.') return false end
	if run then msg('Busy casting. //bw stop first.') return false end
	settings.plan = p.name
	settings:save()
	UI.render()
	return true
end

windower.register_event('addon command', function(...)
	local args = {...}
	local cmd, rest = (args[1] or ''):lower(), table.concat(args, ' ', 2)
	if cmd == '' then UI.toggle()
	elseif cmd == 'start' then if rest == '' or pick_plan(rest) then start() end
	elseif cmd == 'retry' then start(true)
	elseif cmd == 'stop' then stop()
	elseif cmd == 'plan' and rest ~= '' then if pick_plan(rest) then msg('Plan: ' .. settings.plan) end
	elseif cmd == 'list' then
		for _, p in ipairs(plans) do
			local t = {}
			for _, r in ipairs(p.rows) do t[#t + 1] = r.job .. ' ' .. (r.spell or '-') end
			t[#t + 1] = 'you ' .. (p.me or '-')
			windower.add_to_chat(207, '  ' .. p.name .. ': ' .. table.concat(t, ', '))
		end
	elseif cmd == 'sub' then
		settings.auto_sub = not settings.auto_sub
		settings:save()
		UI.render()
		msg('Automatic subjob change ' .. (settings.auto_sub and 'on.' or 'off. You change it; BubbleWrap waits for you.'))
	elseif cmd == 'button' then UI.button_command(args[2])
	else for _, l in ipairs(HELP) do windower.add_to_chat(207, l) end end
end)

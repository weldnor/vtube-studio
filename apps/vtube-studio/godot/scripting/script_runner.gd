class_name ScriptRunner
extends RefCounted
## One running script with a Lua of its own. A mistake or a call that does not end stops it, and
## nothing else.
##
## The classes of the Lua extension are not named here: without it the application works, and only
## the scripts do not.

const LIMIT_US := 100_000
## The clock is read after so many instructions, short calls never read it.
const HOOK_STEP := 10_000
const LATE := "stopped, it worked longer than 100 ms: a loop may have no end"
# Constants of LuaState, LuaThread.
const LIBRARIES := 1 | 8 | 32 | 64  # base, string, math, table
const COUNT_HOOK := 8
const YIELD := -1
const STATUS_OK := 0
const STATUS_DEAD := -1

## The names that scripts have. A value of a list, like a position, is a copy, so that it can be
## remembered; an assignment to its part changes the object.
const PRELUDE := """
local api = __api
__api = nil
local kind, read, part, why = api.kind, api.read, api.part, api.why
local write, write_vector, write_part = api.write, api.write_vector, api.write_part
local error, type, tostring, pcall, select, rawget, rawset, next, tonumber =
	error, type, tostring, pcall, select, rawget, rawset, next, tonumber
local setmetatable, concat, match = setmetatable, table.concat, string.match

local SIZES = {vector2 = 2, vector3 = 3}
local NAMES = {'x', 'y', 'z'}
local AXES = {x = 1, y = 2, z = 3, 1, 2, 3}
local PARTS, PLACE = {}, {}

local builtin = {}
local owners = setmetatable({}, {__mode = 'k'})
local common, timer, player, avatar = {}, {}, {}, {}

local vector = {__metatable = false}
local function axis_of(self, key)
	local axis = AXES[key]
	if not axis or axis > #rawget(self, PARTS) then
		error("'" .. rawget(self, PLACE)[3] .. "' has no part '" .. tostring(key) .. "'", 3)
	end
	return axis
end
function vector.__index(self, key)
	local axis = axis_of(self, key)
	return rawget(self, PARTS)[axis]
end
function vector.__newindex(self, key, value)
	local axis = axis_of(self, key)
	local place = rawget(self, PLACE)
	if not write_part(place[1], place[2], place[3], axis, value) then error(why(), 2) end
	rawget(self, PARTS)[axis] = value
end
function vector.__len(self)
	return #rawget(self, PARTS)
end
function vector.__tostring(self)
	local parts = rawget(self, PARTS)
	local texts = {}
	for i = 1, #parts do texts[i] = tostring(parts[i]) end
	return '(' .. concat(texts, ', ') .. ')'
end

local function numbers(value)
	if type(value) ~= 'table' then return nil end
	local parts = rawget(value, PARTS)
	if parts then return parts[1], parts[2], parts[3] end
	return rawget(value, 1) or rawget(value, 'x'), rawget(value, 2) or rawget(value, 'y'),
		rawget(value, 3) or rawget(value, 'z')
end

-- A position becomes a simple table.
local function plain(value, level)
	if type(value) ~= 'table' or level > 20 then return value end
	local result = {}
	local parts = rawget(value, PARTS)
	if parts then
		for i = 1, #parts do result[NAMES[i]] = parts[i] end
		return result
	end
	for key, item in next, value do result[key] = plain(item, level + 1) end
	return result
end
local function pack(...)
	local list = {n = select('#', ...)}
	for i = 1, list.n do list[i] = plain((select(i, ...)), 1) end
	return list
end

-- `self.bones.Head.rotation` is the field 'bone:Head' of the avatar.
local all_bones = {}
local function bones_of(id)
	if all_bones[id] then return all_bones[id] end
	local list = {}
	local function check(field)
		if field ~= 'rotation' then
			error("a bone has only 'rotation', not '" .. tostring(field) .. "'", 3)
		end
	end
	all_bones[id] = setmetatable({}, {
		__metatable = false,
		__index = function(_, name)
			if list[name] then return list[name] end
			local field = 'bone:' .. tostring(name)
			if not kind('object', id, field) then error(why(), 2) end
			list[name] = setmetatable({}, {
				__metatable = false,
				__index = function(_, key)
					check(key)
					local x = read('object', id, field)
					if x == nil then error(why(), 2) end
					return setmetatable({[PARTS] = {x, part(2), part(3)}, [PLACE] = {'object', id, field}}, vector)
				end,
				__newindex = function(_, key, value)
					check(key)
					local ok
					if value == nil then
						ok = write('object', id, field, nil)
					else
						ok = write_vector('object', id, field, numbers(value))
					end
					if not ok then error(why(), 2) end
				end,
			})
			return list[name]
		end,
		__newindex = function() error('change the rotation of a bone: bones.Head.rotation = {0, 20, 0}', 2) end,
	})
	return all_bones[id]
end

local known = {}
local function proxy(target, id, title)
	local key = target .. ':' .. id
	if known[key] then return known[key] end
	local kinds = {}
	local function size_of(field)
		if kinds[field] == nil then
			local found = kind(target, id, tostring(field))
			if not found then return nil end
			kinds[field] = SIZES[found] or 0
		end
		return kinds[field]
	end
	local meta = {__metatable = false}
	local has_methods = target == 'object' or target == 'scene'
	function meta.__index(_, field)
		if has_methods then
			if common[field] then return common[field] end
			if timer[field] and api.is_timer(id) then return timer[field] end
			if player[field] and api.is_sound(id) then return player[field] end
			if (avatar[field] or field == 'bones') and api.is_avatar(id) then
				return avatar[field] or bones_of(id)
			end
		end
		local size = size_of(field)
		if not size then
			local reason = why()
			if not has_methods or type(field) ~= 'string' then error(reason, 2) end
			if not api.has_function(id, field) then
				error(reason .. ', and its script has no such function', 2)
			end
			return function(me, ...)
				if owners[me] ~= id then
					error("use a colon to call a function: " .. title .. ":" .. field .. "()", 2)
				end
				local result = api.call(id, field, pack(...))
				local problem = why()
				if problem ~= '' then error(problem, 2) end
				return result
			end
		end
		local value = read(target, id, field)
		if value == nil then error(why(), 2) end
		if size == 0 then return value end
		local parts = {value, part(2), size == 3 and part(3) or nil}
		return setmetatable({[PARTS] = parts, [PLACE] = {target, id, field}}, vector)
	end
	function meta.__newindex(_, field, value)
		local size = size_of(field)
		if not size then error(why(), 2) end
		local ok
		if size > 0 and value ~= nil then
			local x, y, z = numbers(value)
			ok = write_vector(target, id, field, x, y, z)
		else
			ok = write(target, id, field, value)
		end
		if not ok then error(why(), 2) end
	end
	function meta.__tostring() return title end
	known[key] = setmetatable({}, meta)
	if has_methods then owners[known[key]] = id end
	return known[key]
end

local function check_text(name, value)
	if type(value) ~= 'string' or value == '' then
		error(name .. '() needs a name in quotes', 3)
	end
end

-- Methods of objects and of the scene. An empty id is the scene.
local function id_of(me, name)
	local id = owners[me]
	if not id then error('use a colon to call a function: self:' .. name .. '()', 3) end
	return id
end
local handlers = {}
local function handlers_of(id, name)
	local key = name .. '\\n' .. id
	handlers[key] = handlers[key] or {}
	return handlers[key]
end
function common.connect(me, name, handler)
	local id = id_of(me, 'connect')
	check_text('connect', name)
	if type(handler) ~= 'function' then error('connect() needs a function after the name', 2) end
	local list = handlers_of(id, name)
	for i = 1, #list do
		if list[i] == handler then return end
	end
	list[#list + 1] = handler
	api.listen(id, name)
end
function common.disconnect(me, name, handler)
	local id = id_of(me, 'disconnect')
	check_text('disconnect', name)
	local list = handlers_of(id, name)
	for i = #list, 1, -1 do
		if list[i] == handler then
			for j = i, #list do list[j] = list[j + 1] end
		end
	end
end
function common.emit(me, name, ...)
	local id = id_of(me, 'emit')
	check_text('emit', name)
	api.emit(id, name, pack(...))
	local problem = why()
	if problem ~= '' then error(problem, 2) end
end
function timer.start(me, seconds)
	if not api.start_timer(id_of(me, 'start'), seconds) then error(why(), 2) end
end
function timer.stop(me) api.stop_timer(id_of(me, 'stop')) end
function timer.is_stopped(me) return api.is_timer_stopped(id_of(me, 'is_stopped')) end
function player.play(me)
	if not api.play_object(id_of(me, 'play')) then error(why(), 2) end
end
function player.stop(me) api.stop_object(id_of(me, 'stop')) end
function player.is_playing(me) return api.is_object_playing(id_of(me, 'is_playing')) end
function avatar.play(me, path)
	local id = id_of(me, 'play')
	check_text('play', path)
	if not api.play_pose(id, path) then error(why(), 2) end
end
function avatar.stop(me) api.stop_pose(id_of(me, 'stop')) end

scene = proxy('scene', '', 'scene')
head = proxy('head', '', 'head')
tracking = proxy('tracking', '', 'tracking')
function object(id)
	check_text('object', id)
	if not api.has_object(id) then error(why(), 2) end
	return proxy('object', id, "object '" .. id .. "'")
end
function node(id)
	check_text('node', id)
	if not api.has_node(id) then error(why(), 2) end
	return proxy('node', id, "node '" .. id .. "'")
end
if api.object == '' then self = scene else self = proxy('object', api.object, "object '" .. api.object .. "'") end

function show_scene(id)
	check_text('show_scene', id)
	if not api.show_scene(id) then error(why(), 2) end
end
function show_camera(id)
	check_text('show_camera', id)
	if not api.show_camera(id) then error(why(), 2) end
end
sound = {}
function sound.play(path, volume)
	check_text('sound.play', path)
	if volume == nil then volume = 0 end
	if type(volume) ~= 'number' then error('sound.play() needs a number for the volume', 2) end
	if not api.play_sound(path, volume) then error(why(), 2) end
end
function send(name, data)
	check_text('send', name)
	if not api.send(name, plain(data, 0)) then error(why(), 2) end
end
function print(...)
	local texts = {}
	for i = 1, select('#', ...) do texts[i] = tostring((select(i, ...))) end
	local _, place = pcall(error, '', 3)
	api.log(concat(texts, '\\t'), tonumber(match(place, ':(%d+):')) or 0)
end

for name, value in next, _G do builtin[name] = value end
-- A function that the script itself has made.
local function own(name)
	local found = rawget(_G, name)
	if type(found) == 'function' and found ~= builtin[name] then return found end
end
return {
	own = own,
	-- As in Godot a function gives one value.
	run = function(name, ...) return plain((own(name)(...)), 1) end,
	hear = function(id, name, ...)
		local list = {}
		for i, handler in next, handlers_of(id, name) do list[i] = handler end
		for i = 1, #list do list[i](...) end
	end,
}
"""


class Problem:
	## 0 when it is not known.
	var line := 0
	var text := ""


var api: ScriptApi
var path := ""
## After a mistake: the script is not called any more.
var is_stopped := false
## What the last call returned.
var result: Variant
## The time of the last call that its caller is not to blame for: a script in it has hung.
var excused_us := 0

var _lua: Object
var _own: Object
var _run: Object
var _hear: Object
var _heard: Dictionary = {}  # [object, signal] -> true, what the script is connected to
var _thread: Object
var _deadline := 0
var _is_late := false
var _excused_us := 0  # of the call that goes on


func _init(new_api: ScriptApi, new_path: String) -> void:
	api = new_api
	path = new_path


static func is_available() -> bool:
	return ClassDB.can_instantiate("LuaState")


## Looks for mistakes in the text without running it. Returns null when it is good.
static func check(text: String) -> Problem:
	var loaded: Variant = ClassDB.instantiate("LuaState").load_string(_clean(text), "=script")
	return _problem(loaded.get("message")) if _is_error(loaded) else null


## Runs the text itself, before any of its functions.
func run(text: String) -> Problem:
	_lua = ClassDB.instantiate("LuaState")
	_lua.open_libraries(LIBRARIES)
	var functions: Object = _lua.create_table(
		{
			"kind": api.kind, "read": api.read, "part": api.part, "why": api.why,
			"write": api.write, "write_vector": api.write_vector, "write_part": api.write_part,
			"has_object": api.has_object, "has_node": api.has_node, "show_scene": api.show_scene,
			"show_camera": api.show_camera, "play_sound": api.play_sound, "send": api.send, "log": api.write_log,
			"object": api.object, "is_timer": api.is_timer, "start_timer": api.start_timer,
			"stop_timer": api.stop_timer, "is_timer_stopped": api.is_timer_stopped,
			"is_sound": api.is_sound, "play_object": api.play_object, "stop_object": api.stop_object,
			"is_object_playing": api.is_object_playing,
			"is_avatar": api.is_avatar, "play_pose": api.play_pose, "stop_pose": api.stop_pose,
			"has_function": api.has_function, "call": _call_other, "emit": _emit, "listen": _listen,
		}
	)
	_lua.globals.set("__api", functions)
	var prepared: Variant = _lua.do_string(PRELUDE, "=vtube")
	if _is_error(prepared):
		return _stop(_problem(prepared.get("message")))
	_own = prepared.rawget("own")
	_run = prepared.rawget("run")
	_hear = prepared.rawget("hear")
	var loaded: Variant = _lua.load_string(_clean(text), "=script")
	return _stop(_problem(loaded.get("message"))) if _is_error(loaded) else _call(loaded, [])


## Calls a function of the script if it has one. Returns null when nothing went wrong.
func call_function(name: String, arguments: Array) -> Problem:
	if is_stopped:
		return null
	var function: Variant = _lua.globals.rawget(name)
	if not function is Object or not function.is_class("LuaFunction"):
		return null
	return _call(function, arguments.map(_to_lua))


## A function that other scripts can call. Those that Lua and the application give do not count.
func has_own_function(name: String) -> bool:
	return _own != null and _own.invoke(name) != null


## Calls it for another script. `result` is a plain value then, or null.
func call_own_function(name: String, arguments: Array) -> Problem:
	result = null
	if is_stopped:
		return null
	var problem := _call(_run, [name] + arguments.map(_to_lua))
	if problem != null:
		result = null
		return problem
	result = api.to_plain(result)
	if api.why() == "":
		return null
	problem = Problem.new()
	problem.text = "%s() returns a wrong value: %s" % [name, api.why()]
	return _stop(problem)


func hears(object: String, name: String) -> bool:
	return not is_stopped and _heard.has([object, name])


## Calls everything that the script has connected to the signal.
func hear(object: String, name: String, arguments: Array) -> Problem:
	return _call(_hear, [object, name] + arguments.map(_to_lua))


func _listen(object: String, name: String) -> void:
	_heard[[object, name]] = true


## `why` of the API tells Lua about a mistake.
func _call_other(object: String, function: String, packed: Object) -> Variant:
	var answer: Variant = _reach_out(api.on_call.bind(object, function), packed)
	return _to_lua(answer)


func _emit(object: String, name: String, packed: Object) -> void:
	_reach_out(api.on_emit.bind(object, name), packed)


## Other scripts work inside of this call, and their time is a part of it. When one of them hangs, only
## that one is to blame.
func _reach_out(action: Callable, packed: Object) -> Variant:
	var data: Variant = api.to_plain(packed)
	if api.why() != "":
		return null
	if Time.get_ticks_usec() > _deadline:
		api.fail(LATE)
		return null
	var arguments: Array = []
	for i: int in data["n"]:
		arguments.append(data.get(i + 1))
	var answer: Array = action.call(arguments)  # [problem, excused time, value]
	_deadline += answer[1]
	_excused_us += answer[1]
	api.fail(answer[0])
	return answer[2]


## May be called again from inside, when another script calls this one back.
func _call(function: Object, arguments: Array) -> Problem:
	var outer := [_thread, _deadline, _is_late, _excused_us]
	_excused_us = 0
	var began := Time.get_ticks_usec()
	var problem := _resume(function, arguments)
	excused_us = Time.get_ticks_usec() - began if _is_late else _excused_us
	_thread = outer[0]
	_deadline = outer[1]
	_is_late = outer[2]
	_excused_us = outer[3]
	return problem


func _resume(function: Object, arguments: Array) -> Problem:
	_thread = ClassDB.class_call_static("LuaCoroutine", "create", function)
	_thread.set_hook(_on_step, COUNT_HOOK, HOOK_STEP)
	_is_late = false
	_deadline = Time.get_ticks_usec() + LIMIT_US
	result = _thread.resumev(arguments)
	var status: int = _thread.get_status()
	var trace := str(_thread.get_traceback("")) if _is_late or status > STATUS_OK else ""
	_thread = null
	if _is_late:
		var late := _problem("")
		late.line = _line_in(trace)
		late.text = LATE
		return _stop(late)
	if status in [STATUS_OK, STATUS_DEAD]:
		return null
	var problem := _problem(result.get("message") if _is_error(result) else "unknown error")
	if problem.line == 0:
		problem.line = _line_in(trace)
	return _stop(problem)


## A pause ends the call: nobody goes on with it. Inside of a function of Lua itself, like
## `table.sort`, a pause is an error that the script could catch, so then every instruction counts.
func _on_step(_a: Variant = null, _b: Variant = null) -> int:
	if Time.get_ticks_usec() <= _deadline:
		return 0
	if not _is_late:
		_is_late = true
		_thread.set_hook(_on_step, COUNT_HOOK, 1)
	return YIELD


func _stop(problem: Problem) -> Problem:
	is_stopped = true
	return problem


func _to_lua(value: Variant) -> Variant:
	if value is Dictionary:
		var copy := {}
		for key: Variant in value:
			copy[key] = _to_lua(value[key])
		return _lua.create_table(copy)
	if value is Array:
		var copy := {}
		for i: int in value.size():
			copy[i + 1] = _to_lua(value[i])
		return _lua.create_table(copy)
	return value


static func _is_error(value: Variant) -> bool:
	return value is Object and value.is_class("LuaError")


static func _clean(text: String) -> String:
	return text.trim_prefix("\ufeff")


## Lua begins its messages with "script:<line>: ".
static func _problem(message: Variant) -> Problem:
	var result := Problem.new()
	result.text = str(message)
	var start := RegEx.create_from_string("^script:(\\d+): ").search(result.text)
	if start != null:
		result.line = int(start.get_string(1))
		result.text = result.text.substr(start.get_end())
	return result


static func _line_in(trace: String) -> int:
	var found := RegEx.create_from_string("script:(\\d+):").search(trace)
	return int(found.get_string(1)) if found != null else 0

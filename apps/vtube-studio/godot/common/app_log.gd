class_name AppLog
extends RefCounted
## What has happened since the start of the application, the oldest first. What is wrong now is shown by
## `NoticeCard`; here it stays after it has ended.

signal changed

enum Level { INFO, WARNING, ERROR }

const MAX_ENTRIES := 500
## The same text again is counted when it is among so many last ones.
const LOOK_BACK := 20


class Entry:
	var time := ""  # of the last one
	var level := Level.INFO
	var source := ""
	var text := ""
	var count := 1
	## Opens the place in the project that it is about, may be empty.
	var target: Callable

	func _to_string() -> String:
		var line := "%s  %-7s  %-7s  %s" % [time, Level.keys()[level].to_lower(), source, text]
		return line + ("  ×%d" % count if count > 1 else "")


var entries: Array[Entry] = []
## How many errors came since the start or `clear`, the repeated ones too.
var error_count := 0


func add(level: Level, source: String, text: String, target := Callable(), look_back := LOOK_BACK) -> void:
	text = text.strip_edges()
	if level == Level.ERROR:
		error_count += 1
	var entry: Entry = null
	for i in range(entries.size() - 1, maxi(entries.size() - 1 - look_back, -1), -1):
		var known := entries[i]
		if known.text == text and known.source == source and known.level == level:
			entry = known
			entries.remove_at(i)
			entry.count += 1
			break
	if entry == null:
		entry = Entry.new()
		entry.level = level
		entry.source = source
		entry.text = text
	entry.time = Time.get_time_string_from_system()
	entry.target = target
	entries.append(entry)
	if entries.size() > MAX_ENTRIES:
		entries.pop_front()
	changed.emit()


func clear() -> void:
	entries.clear()
	error_count = 0
	changed.emit()

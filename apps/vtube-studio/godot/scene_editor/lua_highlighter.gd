class_name LuaHighlighter
extends CodeHighlighter
## Colors of Lua and of the names that the application gives to scripts.

const KEYWORDS: PackedStringArray = [
	"and", "break", "do", "else", "elseif", "end", "false", "for", "function", "goto", "if", "in",
	"local", "nil", "not", "or", "repeat", "return", "then", "true", "until", "while",
]
const NAMES: PackedStringArray = [
	"self", "scene", "head", "tracking", "object", "node", "show_scene", "show_camera", "sound", "send", "print",
	"connect", "disconnect", "emit", "bones",
	"start", "update", "on_key", "on_event",
]


func _init() -> void:
	number_color = AppTheme.CODE_NUMBER
	symbol_color = AppTheme.TEXT_DIM
	function_color = AppTheme.TEXT
	member_variable_color = AppTheme.TEXT
	for word in KEYWORDS:
		add_keyword_color(word, AppTheme.CODE_KEYWORD)
	for word in NAMES:
		add_keyword_color(word, AppTheme.CODE_NAME)
	add_color_region("\"", "\"", AppTheme.CODE_STRING)
	add_color_region("'", "'", AppTheme.CODE_STRING)
	add_color_region("[[", "]]", AppTheme.CODE_STRING)
	add_color_region("--", "", AppTheme.CODE_COMMENT, true)
	add_color_region("--[[", "]]", AppTheme.CODE_COMMENT)

class_name ControlServer
extends Node
## Lets programs on this computer run `ControlCommands`, see the package vtube-mcp.
##
## One JSON object in a line: {"id", "method", "params"} -> {"id", "result"} or {"id", "error"}.
## A client that sends anything else is disconnected at once, so that a web page cannot reach the
## commands with an HTTP request: its first line is not JSON.

const MAX_LINE := 1 << 20
## The rest waits for the next frame: the video is more important.
const BUDGET_US := 2000
const NEW_LINE := 10


class Client:
	var stream: StreamPeerTCP
	var input := PackedByteArray()
	var output := PackedByteArray()
	var is_closed := false


var _commands: ControlCommands
var _server := TCPServer.new()
var _clients: Array[Client] = []


func _init(commands: ControlCommands) -> void:
	_commands = commands


## Returns an error text, or an empty string.
func listen(port: int) -> String:
	var error := _server.listen(port, "127.0.0.1")
	if error != OK:
		return "Cannot open port %d for MCP: %s." % [port, error_string(error)]
	return ""


func local_port() -> int:
	return _server.get_local_port()


func _exit_tree() -> void:
	for client in _clients:
		client.stream.disconnect_from_host()
	_server.stop()


func _process(_delta: float) -> void:
	if not _server.is_listening():
		return
	while _server.is_connection_available():
		var client := Client.new()
		client.stream = _server.take_connection()
		client.stream.set_no_delay(true)
		_clients.append(client)
	var deadline := Time.get_ticks_usec() + BUDGET_US
	for client in _clients:
		_receive(client)
		while not client.is_closed and Time.get_ticks_usec() < deadline:
			var end := client.input.find(NEW_LINE)
			if end < 0:
				break
			var line := client.input.slice(0, end).get_string_from_utf8()
			client.input = client.input.slice(end + 1)
			_answer(client, line)
		_send(client)
	for client in _clients:
		if client.is_closed:
			client.stream.disconnect_from_host()
	_clients = _clients.filter(func(client: Client) -> bool: return not client.is_closed)


func _receive(client: Client) -> void:
	client.stream.poll()
	if client.stream.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		client.is_closed = true
		return
	var count := mini(client.stream.get_available_bytes(), MAX_LINE - client.input.size())
	if count > 0:
		client.input.append_array(client.stream.get_partial_data(count)[1])
	if client.input.size() >= MAX_LINE and client.input.find(NEW_LINE) < 0:
		client.is_closed = true


func _answer(client: Client, line: String) -> void:
	var json := JSON.new()
	var request: Variant = json.data if json.parse(line) == OK else null
	if not request is Dictionary or not request.get("method") is String:
		client.is_closed = true
		return
	var params: Variant = request.get("params", {})
	var answer := {"error": "'params' must be an object"}
	if params is Dictionary:
		answer = _commands.run(request["method"], params)
	answer["id"] = request.get("id")
	client.output.append_array((JSON.stringify(answer) + "\n").to_utf8_buffer())


## Never waits for a client that does not read.
func _send(client: Client) -> void:
	if client.is_closed or client.output.is_empty():
		return
	var sent := client.stream.put_partial_data(client.output)
	if sent[0] != OK:
		client.is_closed = true
		return
	client.output = client.output.slice(sent[1])

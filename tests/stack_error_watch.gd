extends Logger
## Counts the script and engine errors logged while a Teeterline test runs,
## so the test can fail on them (a SCRIPT ERROR mid-run used to scroll past
## with the test still exiting 0). Errors raised before the test script
## starts, such as its own compile errors, never reach a logger:
## tests/stack_tests.sh greps the output for those.

var script_errors := 0
var engine_errors := 0
var first := ""
var _lock := Mutex.new()

func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
	if error_type != ERROR_TYPE_SCRIPT and error_type != ERROR_TYPE_ERROR:
		return
	_lock.lock()
	if error_type == ERROR_TYPE_SCRIPT:
		script_errors += 1
	else:
		engine_errors += 1
	if first == "":
		first = "%s:%d (%s) %s" % [file, line, function, rationale if rationale != "" else code]
	_lock.unlock()

func _log_message(_message: String, _error: bool) -> void:
	pass

## A FAIL line and true when anything was logged.
func report(tag: String) -> bool:
	if script_errors + engine_errors == 0:
		return false
	print("%s FAIL: %d script error(s), %d engine error(s) logged; first: %s" % [tag, script_errors, engine_errors, first])
	return true

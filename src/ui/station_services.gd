class_name StationServices
extends CanvasLayer
## Concourse terminal overlay: commodity market, outfitting, and contacts. Opens over the running world.

const ROWS_SHOWN := 16

signal transaction(text: String)

var service: String = ""
var selected: int = 0
## Each row: {"label": String, "action": Callable (or null)}.
var _rows: Array = []
var _provider: Callable = Callable()
var _panel: PanelContainer = null
var _label: Label = null
var _message: String = ""


func _init() -> void:
	layer = 6
	visible = false


func _ready() -> void:
	_ensure_ui()


func is_open() -> bool:
	return visible


## `provider` returns fresh rows for the service each refresh.
func open(p_service: String, provider: Callable) -> void:
	_ensure_ui()
	service = p_service
	_provider = provider
	selected = 0
	_message = ""
	visible = true
	refresh()


func close() -> void:
	visible = false
	service = ""


func get_row_count() -> int:
	return _rows.size()


func get_row_label(index: int) -> String:
	return String(_rows[index]["label"])


## First row whose label contains the text, or -1.
func find_row(text: String) -> int:
	for k in range(_rows.size()):
		if String(_rows[k]["label"]).contains(text):
			return k
	return -1


func move_selection(step: int) -> void:
	if not _rows.is_empty():
		selected = posmod(selected + step, _rows.size())
		_render()


## Runs the selected row's action. Actions return a status string.
func confirm() -> String:
	if not visible or selected >= _rows.size():
		return ""
	var action: Callable = _rows[selected]["action"]
	if not action.is_valid():
		return ""
	_message = String(action.call())
	transaction.emit(_message)
	refresh()
	return _message


func refresh() -> void:
	if not _provider.is_valid():
		return
	_rows = _provider.call()
	selected = clampi(selected, 0, maxi(_rows.size() - 1, 0))
	_render()


func get_text() -> String:
	return _label.text


func _render() -> void:
	var lines := PackedStringArray(["%s   [Up/Down] Select  [Enter] Confirm  [F] Close" % service.to_upper(), ""])
	var first := clampi(selected - ROWS_SHOWN / 2, 0, maxi(_rows.size() - ROWS_SHOWN, 0))
	for k in range(first, mini(first + ROWS_SHOWN, _rows.size())):
		lines.append(("> " if k == selected else "  ") + String(_rows[k]["label"]))
	if not _message.is_empty():
		lines.append("")
		lines.append(_message)
	_label.text = "\n".join(lines)


func _ensure_ui() -> void:
	if _panel != null:
		return
	_panel = PanelContainer.new()
	_panel.name = "ServicesPanel"
	_panel.anchor_left = 1.0
	_panel.anchor_right = 1.0
	_panel.offset_left = -640.0
	_panel.offset_right = -20.0
	_panel.offset_top = 40.0
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.03, 0.06, 0.05, 0.9)
	style.border_color = Color(0.3, 0.85, 0.5)
	style.set_border_width_all(1)
	style.set_content_margin_all(14.0)
	_panel.add_theme_stylebox_override("panel", style)
	add_child(_panel)
	_label = Label.new()
	_label.name = "ServicesText"
	_label.add_theme_font_size_override("font_size", 16)
	_label.add_theme_color_override("font_color", Color(0.75, 1.0, 0.82))
	_panel.add_child(_label)

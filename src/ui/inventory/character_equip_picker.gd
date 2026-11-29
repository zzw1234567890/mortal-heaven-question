extends RefCounted
## CharacterEquipPicker —— 「装入哪位道友」选择层（跨区块装佩的兜底路径）。[br]
## [br][b]为什么需要它[/b]：装佩的动作是把「功法/法宝」栏里的一条放到「角色」栏的
## 某张卡上——两个区块不同时可见，鼠标拖拽的落点因此落不到角色卡上。本层给出
## 一条与输入设备无关的路径：选中条目 → 回车/点击 → 弹出道友列表 → 选人 → 装入
## （decision ③「同节内拖动 + 跨节用弹列表兜底」）。[br]
## [br][b]与拖拽的分工[/b]：[code]CharacterEquipDrag[/code] 管同节内的真拖拽
## （拖回栏位区 = 卸下），本层管跨区块的装佩；两者最后都落到同两个出口
## （[code]equip_requested[/code] / [code]unequip_requested[/code]），不存在
## 「鼠标一条路、键盘另一条路」的语义漂移。[br]
## [br][b]零状态所有权[/b]（ADR-0031 §2）：本层只发「玩家选了这一项」的意图
## （[signal chosen]），不判定能不能装、不调绑定系统——判定在结算层。[br]
## [br][b]键位走 ui_* 动作[/b]（.claude/rules/ui-code.md 双输入）：上下选行、
## 回车确认、Esc 取消，键盘与手柄同一条实现。[br]
## [br][b]文案本地化豁免[/b]：与 character_status_screen / shop_panel_screen 同源口径。[br]
##
## 来源: design/ux/interaction-patterns.md §装备拖拽（Equip Drag）、
## .claude/rules/ui-code.md（双输入 + 焦点可见）、ADR-0031 §2/§4、
## 先例 [code]shop_panel_layout.gd[/code]（遮罩 + 居中面板 + 焦点环）、
## [code]shop_panel_navigator.gd[/code]（游标）。

## 玩家选中了某一项（[code]{kind, character_id, ...}[/code]——载荷原样来自行）。
signal chosen(p_payload: Dictionary)

## 取消（Esc / 取消按钮）——面板据此把键盘焦点还给列表。
signal cancelled

## 控件树骨架（遮罩 + 居中面板 + 焦点环只在那两处定义）。
const ShopLayoutScript := preload("res://src/ui/exploration/shop_panel_layout.gd")
const LayoutScript := preload("res://src/ui/inventory/inventory_panel_layout.gd")
## 游标（上下选行 / 回车确认 / Esc 取消——与商店面板同一个实现）。
const NavigatorScript := preload("res://src/ui/exploration/shop_panel_navigator.gd")

const PANEL_WIDTH: int = 460
const PANEL_HEIGHT: int = 360
const ITEM_HEIGHT: int = ShopLayoutScript.ITEM_HEIGHT
const FONT_SIZE_BODY: int = ShopLayoutScript.FONT_SIZE_BODY
const FONT_SIZE_TITLE: int = 20
## 列表行名前缀（测试按名取行）。
const ROW_PREFIX: String = "Option"
const TEXT_CANCEL: String = "取消"

var _root: Control = null
var _panel: PanelContainer = null
var _title_label: Label = null
var _hint_label: Label = null
var _option_box: VBoxContainer = null
var _cancel_button: Button = null
var _navigator: RefCounted = null


## 建控件树（[code]_init[/code] 之后由面板调用一次——幂等）。[br]
## [br][param p_host] 宿主面板（本层作为它的子节点覆盖其上）。
func attach(p_host: Control) -> void:
	if _root != null or p_host == null:
		return
	_build(p_host)


## 打开——[param p_options] 是
## [code]Array[{text, payload}][/code]（由 [code]CharacterEquipRows.option_rows[/code] 组装）。
## [br][br][param p_title] 标题（写明「装入谁」——同一个列表也可能用于卸下）。[br]
## [param p_hint] 操作提示（键盘怎么走，写进界面而非让玩家猜）。
func open(p_options: Array, p_title: String, p_hint: String) -> void:
	if _root == null:
		return
	_title_label.text = p_title
	_hint_label.text = p_hint
	_hint_label.visible = not p_hint.strip_edges().is_empty()
	LayoutScript.clear_box(_option_box)
	_option_box.visible = true
	LayoutScript.add_rows(_option_box, p_options, ROW_PREFIX, _on_option_pressed)
	_root.visible = true
	_navigator.call(&"reset")
	_focus_current()


## 关闭（幂等）。
func close() -> void:
	if _root != null:
		_root.visible = false


## 是否处于打开态（面板据此决定输入事件先喂谁）。
func is_open() -> bool:
	return _root != null and _root.visible


## 当前游标所在行（-1 = 无可选行）。
func focus_index() -> int:
	return int(_navigator.call(&"focus_index")) if _navigator != null else -1


## 选项行文本（渲染实证——测试断言「列表里有哪些道友」）。
func option_texts() -> Array:
	var out: Array = []
	if _option_box == null:
		return out
	for child: Node in _option_box.get_children():
		out.append(LayoutScript.row_text(child))
	return out


## 处理一条输入事件。[br]
## [br][b]返回[/b]：是否应当消费（本层打开时，事件不该再落到面板的列表游标上）。[br]
## [br][b]取消键为什么不在这里截[/b]：内部游标的 [code]handle_event[/code] 已在
## [code]ui_cancel[/code] 上调它自己的取消回调（[method _request_cancel]）——本层要的
## 正是「关掉列表、面板留着」；再截一道只会多一条走不到的分支。
func handle_event(p_event: InputEvent) -> bool:
	if not is_open():
		return false
	if _navigator.call(&"handle_event", p_event):
		_focus_current()
		return true
	return false


## 测试用：确认第 [param p_index] 行（不依赖真实输入事件）。
func press_row(p_index: int) -> void:
	if _option_box == null or p_index < 0 or p_index >= _option_box.get_child_count():
		return
	_option_box.get_child(p_index).emit_signal(&"pressed")


## 测试用：按下「取消」。
func press_cancel() -> void:
	if _cancel_button != null:
		_cancel_button.emit_signal(&"pressed")


# ═══════════════════════════════════════════════════════════════════════════════
# 内部
# ═══════════════════════════════════════════════════════════════════════════════

## 建覆盖层（遮罩吃掉点穿 + 居中面板 + 标题 + 列表 + 取消）。[br]
## [br][b]挂在宿主面板之内而非场景根[/b]：本层属于面板的一次操作，面板关闭时它
## 也随之不可见——挂到根上就要自己管生命周期，多一处能忘的地方。
func _build(p_host: Control) -> void:
	_root = Control.new()
	_root.name = "EquipPicker"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.visible = false

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(dim)

	_panel = PanelContainer.new()
	_panel.name = "PickerPanel"
	_panel.custom_minimum_size = Vector2(PANEL_WIDTH, PANEL_HEIGHT)
	_panel.set_anchors_preset(Control.PRESET_CENTER)
	_panel.offset_left = -PANEL_WIDTH / 2
	_panel.offset_top = -PANEL_HEIGHT / 2
	_panel.offset_right = PANEL_WIDTH / 2
	_panel.offset_bottom = PANEL_HEIGHT / 2
	_root.add_child(_panel)

	var margin := MarginContainer.new()
	for side: String in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 20)
	for side: String in ["top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 16)
	_panel.add_child(margin)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	margin.add_child(column)

	_title_label = Label.new()
	_title_label.name = "PickerTitle"
	_title_label.add_theme_font_size_override("font_size", FONT_SIZE_TITLE)
	column.add_child(_title_label)

	_hint_label = Label.new()
	_hint_label.name = "PickerHint"
	_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint_label.add_theme_font_size_override("font_size", FONT_SIZE_BODY)
	column.add_child(_hint_label)

	var scroll := ScrollContainer.new()
	scroll.name = "PickerScroll"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)

	_option_box = VBoxContainer.new()
	_option_box.name = "PickerOptions"
	_option_box.add_theme_constant_override("separation", 6)
	_option_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_option_box)

	var footer := HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_END
	column.add_child(footer)

	_cancel_button = Button.new()
	_cancel_button.name = "PickerCancel"
	_cancel_button.text = TEXT_CANCEL
	_cancel_button.focus_mode = Control.FOCUS_ALL
	ShopLayoutScript.apply_focus_ring(_cancel_button)
	_cancel_button.pressed.connect(_request_cancel)
	footer.add_child(_cancel_button)

	_root.set_meta(&"picker_root", true)
	p_host.add_child(_root)

	_navigator = NavigatorScript.new()
	_navigator.call(&"bind", _options, _activate_focused, _request_cancel)
	_navigator.connect(&"focus_changed", _on_focus_changed)


## 列表行（游标每次现取——重建会换一批控件）。
func _options() -> Array:
	var out: Array = []
	if _option_box == null:
		return out
	for child: Node in _option_box.get_children():
		out.append(child)
	return out


## 行被点击——与游标确认同一出口。
func _on_option_pressed(p_index: int) -> void:
	_chosen_at(p_index)


## 游标确认。
func _activate_focused(p_index: int) -> void:
	_chosen_at(p_index)


## 发出「选了这一行」的意图（抄一份载荷——行随时会被重建）。
func _chosen_at(p_index: int) -> void:
	var rows: Array = _options()
	if p_index < 0 or p_index >= rows.size():
		return
	var payload: Dictionary = LayoutScript.row_payload(rows[p_index])
	if payload.is_empty():
		return
	close()
	chosen.emit(payload.duplicate(true))


## 取消（Esc / 取消按钮）——关掉列表，面板留着。
func _request_cancel() -> void:
	close()
	cancelled.emit()


## 游标焦点变化 → 把键盘焦点搬到新行（焦点环随焦点绘制）。
func _on_focus_changed(p_index: int) -> void:
	var rows: Array = _options()
	if p_index < 0 or p_index >= rows.size():
		return
	var row: Node = rows[p_index]
	if row is Button and not (row as Button).disabled:
		(row as Button).grab_focus()


## 打开后把焦点落到当前游标行（键盘玩家一眼看到焦点在哪）。
func _focus_current() -> void:
	_on_focus_changed(focus_index())

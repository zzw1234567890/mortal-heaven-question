extends RefCounted
## CharacterEquipSections —— 角色面板「功法 / 法宝」两节的交互接线（装佩节挂载模块）。[br]
## [br][b]为什么拆出来[/b]：角色状态面板本轮多出两节 + 拖拽 + 跨区块弹列表，这些代码
## 塞回面板会把它推过 300 行上限；而「装佩节怎么交互」与「面板怎么搭、键盘怎么走」
## 本就是两件事（同 [code]character_equip_rows.gd[/code] 的拆分先例）。[br]
## [br][b]两条路径、同一组出口[/b]（decision ③）：[br]
##   · [b]同节内真拖拽[/b]——按住已装备条目行移动 ≥8px 起幽灵，松手回栏位区 = 卸下；[br]
##   · [b]跨区块兜底[/b]——确认（回车 / 点击）某条目行 → 弹出「装入哪位道友」列表 →
##     选人 = 装入。跨区块之所以要兜底：功法栏与角色栏不同时可见，鼠标落点根本落不到
##     角色卡上；列表是唯一对两种输入设备都成立的路径。[br]
## 两条最后都调面板注入的同一组出口（[code]equip_requested[/code] /
## [code]unequip_requested[/code]）——不存在「鼠标一条路、键盘另一条路」的语义漂移。[br]
## [br][b]为什么同节内拖拽只有「卸下」这一种结果[/b]：装佩节里没有角色行（角色在另一节），
## 拖到别的条目行上没有语义。能成立的真拖拽只有一种——把已装备的那条从栏位里拎出来、
## 松回栏位区，即卸下（这也是需求 2 明写的动作）。[br]
## [br][b]不做结算[/b]（ADR-0031 §2）：本模块只发意图，合法性判定与中文原因全在
## [code]CharacterEquip[/code]。[br]
## [br][b]零轮询[/b]：无 [code]_process()[/code]——幽灵跟手由鼠标移动事件驱动。[br]
## [br][b]文案本地化豁免[/b]：与 character_status_screen 同源口径。[br]
##
## 来源: design/ux/interaction-patterns.md §装备拖拽（Equip Drag）、ADR-0031 §2/§2.1、
## .claude/rules/ui-code.md（双输入 + 焦点可见）、
## 先例 [code]combat_input_layer.gd[/code]（事件 → 手势 → 意图）。

## 手势状态机（阈值 / 落点解析——纯逻辑在那边）。
const DragScript := preload("res://src/ui/inventory/character_equip_drag.gd")
## 条目文案与载荷组装（本模块只搬载荷，不拼文案）。
const RowsScript := preload("res://src/ui/inventory/character_equip_rows.gd")
## 跨区块兜底列表。
const PickerScript := preload("res://src/ui/inventory/character_equip_picker.gd")
## 幽灵 + 落点高亮（两个面板共用同一个控件）。
const GhostScript := preload("res://src/ui/shared/drag_ghost.gd")
## 行载荷读取（与布局模块同一口径）。
const LayoutScript := preload("res://src/ui/inventory/inventory_panel_layout.gd")

## 装佩节的小节 id（与 [code]CharacterStatusScreen.SECTIONS[/code] 一致）。
const SECTION_TECHNIQUE: String = "technique"
const SECTION_ARTIFACT: String = "artifact"

## 落点种类（[method _target_at] 的产出——与 [code]CharacterEquipDrag.resolve_drop[/code]
## 的输入形状对应）。
const KIND_CHARACTER: String = "character"
const KIND_SLOT_AREA: String = "slot_area"

## 「装入哪位道友」列表的标题前缀。
const TEXT_PICKER_TITLE: String = "装入哪位道友"
## 拖起后的提示（说清「松手会怎样」，不靠玩家猜）。
const TEXT_DRAG_HINT: String = "拖回栏位区即卸下「%s」"
## 无效落点的提示（可读地说明为何没生效，而不是静默无反应）。
const TEXT_DROP_INVALID: String = "这里放不下——拖回栏位区可卸下。"

var _panel: Control = null
var _item_box: VBoxContainer = null
## 意图出口（面板注入）。
var _on_equip: Callable = Callable()
var _on_unequip: Callable = Callable()
## 提示文案出口 [code]func(text: String) -> void[/code]。
var _on_hint: Callable = Callable()
## 手势状态机。
var _drag: RefCounted = DragScript.new()
## 幽灵 + 高亮。
var _ghost: Control = null
## 跨区块列表。
var _picker: RefCounted = null
## 列表待装的条目（打开列表时记下，选人后拿它去发意图）。
var _picker_pending: Dictionary = {}
## 当前小节 id（决定是否装佩节）。
var _section_id: String = ""
## 装佩节的默认对象（名册首位——由面板在刷新时同步进来）。[br]
## [br][b]为什么默认要有一个[/b]：装佩节的行文案里「已装备（功法位）」是按[b]某位道友
## 身上[/b]算的；没有默认对象时整节只能显示行囊侧的可装备项，玩家会以为装上去的东西
## 消失了。默认取谁不改变任何数据（真装给谁是玩家的下一次操作）。
var _target_character_id: int = -1
## 上一次手势是否为拖拽（抑制拖拽结束那一下被误当成点击——见 [method _finish_press]）。
var _dragged_last: bool = false


## 建幽灵与列表（面板 [code]_init[/code] 之后调用一次——幂等）。[br]
## [br][param p_on_equip] [code]func(payload: Dictionary, character_id: int) -> void[/code]。[br]
## [param p_on_unequip] [code]func(binding_id: int) -> void[/code]。[br]
## [param p_on_hint] [code]func(text: String) -> void[/code]。
func attach(p_panel: Control, p_item_box: VBoxContainer, p_on_equip: Callable,
		p_on_unequip: Callable, p_on_hint: Callable) -> void:
	if _panel != null or p_panel == null:
		return
	_panel = p_panel
	_item_box = p_item_box
	_on_equip = p_on_equip
	_on_unequip = p_on_unequip
	_on_hint = p_on_hint
	_ghost = GhostScript.new()
	_panel.add_child(_ghost)
	_picker = PickerScript.new()
	_picker.call(&"attach", _panel)
	_picker.connect(&"chosen", _on_picker_chosen)
	_picker.connect(&"cancelled", _on_picker_cancelled)


## 指定当前小节（刷新时调用——决定拖拽是否接线）。
func set_section(p_section_id: String) -> void:
	_section_id = p_section_id
	cancel_all()


## 当前是否装佩节（面板据此决定行文案与提示语）。
func is_equip_section() -> bool:
	return _section_id == SECTION_TECHNIQUE or _section_id == SECTION_ARTIFACT


## 列表是否打开（面板据此决定输入事件先喂谁、以及提示文案）。
func is_picker_open() -> bool:
	return _picker != null and bool(_picker.call(&"is_open"))


## 指定装佩节的主语（面板刷新时同步名册首位——见 [member _target_character_id]）。
func set_target_character(p_character_id: int) -> void:
	_target_character_id = p_character_id


## 当前装佩节指向的道友（面板据此给行文案取「已装备 / 可装备」）。
func target_character_id() -> int:
	return _target_character_id


## 刷新后接上可拖行的按下（只对装佩条目行生效——其余行不承诺拖拽）。[br]
## [br][b]为什么只接 [code]button_down[/code] 而不接 [code]button_up[/code][/b]：
## 拖出按钮后松手，按钮根本收不到 [code]button_up[/code]——手势会卡在「按下中」，
## 下一次移动仍会起幽灵。释放一律由面板的 [method Control._input] 收
## （[method _handle_button]），那条路径与指针在哪无关。[br]
## [br][b]为什么不给整块列表接[/b]：角色行与只读行拖起来没有语义——接了它们就等于
## 承诺一个不存在的操作（同布局模块对「无载荷行不做按钮」的口径）。
func bind_rows(p_rows: Array) -> void:
	if not is_equip_section():
		return
	for row: Variant in p_rows:
		if not (row is Button):
			continue
		var payload: Dictionary = LayoutScript.row_payload(row)
		if str(payload.get(RowsScript.KEY_KIND, "")) != RowsScript.KIND_EQUIP_ENTRY:
			continue
		(row as Button).button_down.connect(press_row.bind(row))


## 面板刷新前收尾（取消手势 + 关列表——旧行即将被换掉）。[br]
## [br][b]为什么必须收[/b]：拖拽状态里存着上一批行的载荷；不取消的话，刷新后这些
## 引用指向已被释放的节点（先例：已释放对象与 null 比较相等，判空判不出来）。
func cancel_all() -> void:
	_drag.call(&"cancel")
	_dragged_last = false
	_end_ghost()
	if _picker != null:
		_picker.call(&"close")


# ═══════════════════════════════════════════════════════════════════════════════
# 输入事件（面板 [method Control._input] 转发——早于 GUI 派发，拖出按钮也收得到）
# ═══════════════════════════════════════════════════════════════════════════════

## 处理一条输入事件。[br]
## [br][b]返回[/b]：是否应当消费（面板据此标记事件已处理）。[br]
## [br][b]为什么不消费鼠标按键[/b]：条目行是 [Button]，它的按下 / 点击由引擎的 GUI
## 派发驱动；本层若在 [method Control._input] 里吃掉左键，按钮的
## [signal BaseButton.pressed] 就永远不会发，「点击 → 打开列表」那条路直接断掉。
## 故本层只[b]观察[/b]按键（起拖拽 / 收拖拽），消费仅限「列表内导航」与「Esc 中断
## 拖拽」两类——它们确实是本层的语义。[br]
## [br][b]拖拽期为什么仍要放行动作键[/b]：拖拽中玩家要能按 Esc 取消（那是唯一的中断
## 手段）；其余按键原样放行，面板的游标照常工作。
func handle_event(p_event: InputEvent) -> bool:
	if is_picker_open():
		return bool(_picker.call(&"handle_event", p_event))
	if _panel == null:
		return false
	if p_event.is_action_pressed(&"ui_cancel") and _gesture_active():
		cancel_all()
		return true
	if not is_equip_section():
		return false
	if p_event is InputEventMouseMotion:
		_handle_motion(p_event as InputEventMouseMotion)
	elif p_event is InputEventMouseButton:
		_handle_button(p_event as InputEventMouseButton)
	return false


## 是否处于一次手势中（按压或拖拽——Esc 中断的判据）。
func _gesture_active() -> bool:
	return bool(_drag.call(&"is_pressed")) or bool(_drag.call(&"is_dragging"))


## 移动——越过阈值起幽灵，之后跟手 + 算落点高亮。
func _handle_motion(p_event: InputEventMouseMotion) -> void:
	if not bool(_drag.call(&"is_pressed")):
		return
	var pos: Vector2 = p_event.global_position
	if bool(_drag.call(&"move", pos)):
		_begin_ghost(pos)
	if bool(_drag.call(&"is_dragging")):
		_follow(pos)


## 左键[b]释放[/b]——收一次手势（按下由行按钮的 [signal BaseButton.button_down] 起）。[br]
## [br][b]为什么在这里收而不是等 [signal BaseButton.button_up][/b]：拖出按钮后松手，
## 按钮收不到 [code]button_up[/code]，手势会卡在「按下中」——下一次移动仍会起幽灵。
func _handle_button(p_event: InputEventMouseButton) -> void:
	if p_event.button_index != MOUSE_BUTTON_LEFT or p_event.pressed:
		return
	if not bool(_drag.call(&"is_pressed")):
		return
	_finish_press(p_event.global_position)


## 行被按下（[signal BaseButton.button_down]）——可能是一次拖拽的开始。[br]
## [br][b]不可拖的行直接不收[/b]：载荷种类对不上时 [code]press[/code] 返回假，
## 本层随即对手势失去兴趣（后续移动也不会起幽灵）。
func press_row(p_button: Button) -> void:
	if _panel == null or p_button == null or not is_instance_valid(p_button):
		return
	_drag.call(&"press", LayoutScript.row_payload(p_button),
			_panel.get_global_mouse_position())


## 释放——按手势结果分流：拖拽走落点解析，未拖则什么也不做（点击归按钮自己的出口）。[br]
## [br][b]未拖为什么什么都不做[/b]：8px 之内的松手是一次点击，它的语义（打开「装入哪位
## 道友」列表）归面板的行出口；本层重复解释一次，就会让同一次点击被处理两遍。
func _finish_press(p_global_pos: Vector2) -> void:
	var outcome: Dictionary = _drag.call(&"release")
	if not bool(outcome.get("dragged", false)):
		return
	_dragged_last = true
	_end_ghost()
	var resolved: Dictionary = DragScript.resolve_drop(outcome.get("payload", {}),
			_target_at(p_global_pos))
	match int(resolved.get("drop", DragScript.DROP_NONE)):
		DragScript.DROP_EQUIP:
			_emit_equip(resolved.get("payload", {}),
					int(resolved.get("character_id", -1)))
		DragScript.DROP_UNEQUIP:
			_emit_unequip(int((resolved.get("payload", {}) as Dictionary)
					.get(RowsScript.KEY_BINDING_ID, -1)))
		_:
			_hint(TEXT_DROP_INVALID)


## 上一次手势是否拖拽（面板的行出口据此抑制「刚拖完又当成点击」）。
func dragged_last() -> bool:
	return _dragged_last


## 清掉「上一次是拖拽」的标记（面板的行出口消费过之后调用）。
func clear_dragged_flag() -> void:
	_dragged_last = false


# ═══════════════════════════════════════════════════════════════════════════════
# 点击 / 键盘路径：跨区块列表
# ═══════════════════════════════════════════════════════════════════════════════

## 某条装佩条目被确认（回车 / 点击）——打开「装入哪位道友」列表。[br]
## [br][b]为什么不直接装给首个角色[/b]：装给谁是玩家的决定；替他选一个等于把一个
## 可撤销的操作变成需要事后纠正的操作。[br]
## [br][b]已装备的条目在列表顶部多一项「卸下」[/b]：键盘 / 手柄玩家没有鼠标落点，
## 拖回栏位区那条路对他们不存在——列表若不提供卸下项，这套输入设备上就[b]根本没有
## 卸下入口[/b]（需求 2 的动作只有一条路径可达）。选项里带上 [code]binding_id[/code]，
## 与拖拽路径落到同一个出口。
func open_picker(p_payload: Dictionary, p_model: RefCounted) -> void:
	if _picker == null or p_model == null or p_payload.is_empty():
		return
	_picker_pending = p_payload.duplicate(true)
	var title: String = "%s「%s」" % [TEXT_PICKER_TITLE, str(p_payload.get("name", ""))]
	var options: Array = _unequip_option(p_payload)
	options.append_array(RowsScript.option_rows(p_model))
	_picker.call(&"open", options, title, RowsScript.TEXT_OPTION_HINT)


## 「卸下」选项（已装备条目才有——可装备的条目本来就在行囊里）。[br]
## [br][b]为什么把 [code]binding_id[/code] 放进选项载荷[/b]：列表选中后要靠它定位
## 那一条绑定；回读 [member _picker_pending] 也行，但那样「选项自带答案」这条性质
## 就丢了——选项载荷越自洽，列表被重建时越不容易拿错。
func _unequip_option(p_payload: Dictionary) -> Array:
	if not bool(p_payload.get("equipped", false)):
		return []
	var binding_id: int = int(p_payload.get(RowsScript.KEY_BINDING_ID, -1))
	if binding_id < 0:
		return []
	return [{
		"text": RowsScript.TEXT_UNEQUIP_OPTION,
		"payload": {
			RowsScript.KEY_KIND: RowsScript.KIND_UNEQUIP,
			RowsScript.KEY_BINDING_ID: binding_id,
		},
	}]


## 列表的选项文本（测试与提示语用——列表里有哪些道友）。
func picker_texts() -> Array:
	if _picker == null:
		return []
	return _picker.call(&"option_texts")


## 列表游标当前所在行（-1 = 无）。
func picker_focus_index() -> int:
	if _picker == null:
		return -1
	return int(_picker.call(&"focus_index"))


## 测试用：确认列表第 [param p_index] 项（走列表自己的出口——与键盘回车同一条）。
func press_picker_row(p_index: int) -> void:
	if _picker != null:
		_picker.call(&"press_row", p_index)


## 测试用：按下列表的「取消」（与 Esc 同一条出口）。
func press_picker_cancel() -> void:
	if _picker != null:
		_picker.call(&"press_cancel")


## 幽灵控件（拖拽反馈的实证——测试与截图取证都读它）。
func ghost() -> Control:
	return _ghost


# ═══════════════════════════════════════════════════════════════════════════════
# 内部
# ═══════════════════════════════════════════════════════════════════════════════

## 起幽灵（首次越过阈值时）。[br]
## [br][b]为什么不按下就起[/b]：8px 之内还可能是点击——玩家按一下想看详情却看到
## 幽灵跟手，那是把点击误报成拖拽。
func _begin_ghost(p_global_pos: Vector2) -> void:
	var payload: Dictionary = _drag.call(&"dragged_payload")
	_ghost.call(&"begin_drag", str(payload.get("name", "")), p_global_pos)
	_hint(TEXT_DRAG_HINT % str(payload.get("name", "")))


## 幽灵跟手 + 落点高亮（无效落点不高亮——高亮是「松手会生效」的唯一承诺）。
func _follow(p_global_pos: Vector2) -> void:
	_ghost.call(&"move_ghost", p_global_pos)
	var resolved: Dictionary = DragScript.resolve_drop(
			_drag.call(&"dragged_payload"), _target_at(p_global_pos))
	_ghost.call(&"set_drop_rect", _rect_of(resolved)
			if int(resolved.get("drop", DragScript.DROP_NONE)) != DragScript.DROP_NONE
			else GhostScript.NO_RECT)


## 收幽灵（幂等）。
func _end_ghost() -> void:
	if _ghost != null:
		_ghost.call(&"end_drag")


## 坐标处的行载荷（无命中 / 无载荷返回空字典）。
func _payload_at(p_global_pos: Vector2) -> Dictionary:
	var row: Node = _row_at(p_global_pos)
	return LayoutScript.row_payload(row) if row != null else {}


## 坐标命中的行（无命中 null）。
func _row_at(p_global_pos: Vector2) -> Node:
	if _item_box == null or not is_instance_valid(_item_box):
		return null
	for child: Node in _item_box.get_children():
		if child is Control and (child as Control).get_global_rect().has_point(p_global_pos):
			return child
	return null


## 松手处的落点描述（空字典 = 无效落点）。[br]
## [br][b]角色行优先于栏位区[/b]：角色行本身也落在列表区内，若先判栏位区，落在角色行
## 上会被误判成「卸下」——顺序反了会让「装给谁」这条路径永远不可达。[br]
## [br][b]栏位区 = 整块列表区[/b]（含滚动容器）：拖拽的语义是「把东西从栏位里拎出来」，
## 松回列表区任何位置都算放回——这一片就是需求里的「栏位区」。
func _target_at(p_global_pos: Vector2) -> Dictionary:
	var payload: Dictionary = _payload_at(p_global_pos)
	if str(payload.get(RowsScript.KEY_KIND, "")) == RowsScript.KIND_CHARACTER:
		return {RowsScript.KEY_KIND: KIND_CHARACTER,
				"character_id": int(payload.get("character_id", -1))}
	if _slot_area().has_point(p_global_pos):
		return {RowsScript.KEY_KIND: KIND_SLOT_AREA}
	return {}


## 栏位区矩形（滚动容器优先——列表行少时条目盒不会撑满，用它的矩形会缺一块）。
func _slot_area() -> Rect2:
	if _item_box == null or not is_instance_valid(_item_box):
		return Rect2()
	var parent: Node = _item_box.get_parent()
	if parent is Control and is_instance_valid(parent):
		return (parent as Control).get_global_rect()
	return _item_box.get_global_rect()


## 落点矩形（幽灵按它画高亮——落点自己回答「我在哪」，布局知识不外泄）。
func _rect_of(p_resolved: Dictionary) -> Rect2:
	if str(p_resolved.get(RowsScript.KEY_KIND, "")) != KIND_CHARACTER:
		return _slot_area()
	var character_id: int = int(p_resolved.get("character_id", -1))
	if _item_box == null or not is_instance_valid(_item_box):
		return GhostScript.NO_RECT
	for child: Node in _item_box.get_children():
		if not (child is Control):
			continue
		var payload: Dictionary = LayoutScript.row_payload(child)
		if str(payload.get(RowsScript.KEY_KIND, "")) == RowsScript.KIND_CHARACTER \
				and int(payload.get("character_id", -1)) == character_id:
			return (child as Control).get_global_rect()
	return GhostScript.NO_RECT


## 列表选中了某项——角色 = 装入，卸下项 = 卸下（两个出口同形）。
func _on_picker_chosen(p_payload: Dictionary) -> void:
	match str(p_payload.get(RowsScript.KEY_KIND, "")):
		RowsScript.KIND_CHARACTER:
			_emit_equip(_picker_pending, int(p_payload.get("character_id", -1)))
		RowsScript.KIND_UNEQUIP:
			_emit_unequip(int(p_payload.get(RowsScript.KEY_BINDING_ID, -1)))
	_picker_pending = {}


## 列表被取消——什么也不做（焦点归还由面板的游标复位负责）。
func _on_picker_cancelled() -> void:
	_picker_pending = {}


## 发出装佩意图（面板转发给宿主结算）。
func _emit_equip(p_payload: Dictionary, p_character_id: int) -> void:
	if p_character_id >= 0 and _on_equip.is_valid():
		_on_equip.call(p_payload, p_character_id)


## 发出卸下意图。
func _emit_unequip(p_binding_id: int) -> void:
	if p_binding_id >= 0 and _on_unequip.is_valid():
		_on_unequip.call(p_binding_id)


## 提示出口（未注入 → 静默）。
func _hint(p_text: String) -> void:
	if _on_hint.is_valid():
		_on_hint.call(p_text)

extends RefCounted
## CharacterEquipDrag —— 装佩条目的拖拽手势（同节内拖动 + 落点解析）。[br]
## [br][b]职责[/b]：把「按住某条装佩条目行 → 移动 ≥8px → 松手」翻译成一次意图——[br]
##   · 松在[b]同一个装佩节[/b]的另一行上 → 什么也不做（本层无重排语义，如实不生效）；[br]
##   · 松在[b]本节的空白区[/b]（栏位区）→ [b]卸下[/b]（已装备条目才有此语义）；[br]
##   · 松在[b]角色行[/b]上（跨区块）→ 装入该道友（但角色行在另一节不同时可见，
##     故生产路径由 [code]CharacterEquipPicker[/code] 兜底，本层只在同屏可见时命中）。[br]
## [br][b]为什么判定收在这里[/b]：「松手落在谁身上」是几行 if，但它的边界（阈值、
## 无效落点、同节内 vs 跨区块）恰恰是最容易被手测糊过去的部分——抽成纯逻辑后可以
## 零 UI 依赖断言（同 [code]CombatGestureModel[/code] 的拆分理由）。[br]
## [br][b]不做结算[/b]（ADR-0031 §2）：本层只发「要把这条装给谁 / 卸下哪条」的意图，
## 合法性判定与中文原因全在结算层（[code]CharacterEquip[/code]）。[br]
## [br][b]零轮询[/b]：无 [code]_process()[/code]——拖拽由鼠标事件的移动驱动。[br]
##
## 来源: design/ux/interaction-patterns.md §装备拖拽（Equip Drag）、ADR-0031 §2、
## 先例 [code]combat_gesture_model.gd[/code]（按压/拖拽状态机）、
## [code]combat_drag_rules.gd[/code]（8px 阈值单一定义处）。

## 拖拽启动阈值（与手牌拖拽同一个数字——玩家只该记一个阈值）。
const DragRules := preload("res://src/ui/combat/shared/combat_drag_rules.gd")

## 松手落在哪里——[method resolve_drop] 的返回种类。
const DROP_NONE: int = 0      ## 无效落点（不执行、不吞输入）
const DROP_EQUIP: int = 1     ## 落在角色行上 → 装给该角色
const DROP_UNEQUIP: int = 2   ## 落在本节栏位区 → 卸下

## 载荷键（与 [code]CharacterEquipRows[/code] 的产出对应）。
const KEY_KIND: String = "kind"
const KEY_BINDING_ID: String = "binding_id"
const KEY_CHARACTER_ID: String = "character_id"

## 是否已按下。
var _pressed: bool = false
## 按下的行载荷（空字典 = 没按在可拖行上）。
var _payload: Dictionary = {}
## 按下位置（全局坐标——与释放位置同一坐标系）。
var _press_pos: Vector2 = Vector2.ZERO
## 是否已越过阈值（= 幽灵该出现了）。
var _dragging: bool = false


## 按下某一行。[param p_payload] 该行的载荷（来自行元数据）。[br]
## [br][b]返回[/b]：这次按压是否可能变成拖拽（载荷是装佩条目才算——纯信息行不参与）。
func press(p_payload: Dictionary, p_global_pos: Vector2) -> bool:
	_pressed = true
	_press_pos = p_global_pos
	_payload = p_payload if _is_draggable(p_payload) else {}
	_dragging = false
	return not _payload.is_empty()


## 移动——返回「本次移动是否刚刚越过拖拽阈值」（只报一次，同手牌拖拽口径）。
func move(p_global_pos: Vector2) -> bool:
	if not _pressed or _dragging or _payload.is_empty():
		return false
	if not DragRules.should_start(_press_pos, p_global_pos):
		return false
	_dragging = true
	return true


## 释放——清空状态并回答「这次是点击还是拖拽」，以及「被拖的是哪一条」。[br]
## [br][b]返回[/b]: [code]{kind, payload}[/code]——[code]kind[/code] 为
## [code]DragRules.is_click(_dragging)[/code] 的反面判断（拖拽 = true）。
func release() -> Dictionary:
	var out: Dictionary = {
		"dragged": _dragging,
		"payload": _payload.duplicate(true),
	}
	cancel()
	return out


## 取消（右键 / Esc / 关闭面板）——清空状态，不产生释放事件。
func cancel() -> void:
	_pressed = false
	_dragging = false
	_payload = {}


## 是否处于拖拽中（视觉层据此决定幽灵的去留）。
func is_dragging() -> bool:
	return _dragging


## 本次按压是否有可能拖起来（测试探针）。
func is_pressed() -> bool:
	return _pressed


## 被拖条目的载荷（无则空字典）。
func dragged_payload() -> Dictionary:
	return _payload


## 解析落点——[param p_target] 是松手处命中的目标描述。[br]
## [br][param p_target] 形状
## [code]{kind, character_id, slot_type}[/code]：[br]
##   · [code]kind = "character"[/code] → 落在角色行（装给 [code]character_id[/code]）；[br]
##   · [code]kind = "slot_area"[/code] → 落在某槽类的栏位区（卸下）；[br]
##   · 其余 / 空字典 → 无效落点。[br]
## [br][b]返回[/b]: [code]{drop, payload, character_id, slot_type}[/code]——
## [code]drop[/code] 为 [constant DROP_NONE] 时调用方不执行任何动作。[br]
## [br][b]卸下只对已装备条目成立[/b]：把一条「可装备」的条目拖到栏位区没有意义
## （它本来就在行囊里），如实判为无效落点而不是静默成功。
static func resolve_drop(p_payload: Dictionary, p_target: Dictionary) -> Dictionary:
	var out: Dictionary = {
		"drop": DROP_NONE,
		"payload": p_payload,
		"character_id": -1,
		"slot_type": int(p_payload.get("slot_type", -1)),
	}
	if p_payload.is_empty() or not _is_draggable(p_payload):
		return out
	match str(p_target.get(KEY_KIND, "")):
		"character":
			var character_id: int = int(p_target.get(KEY_CHARACTER_ID, -1))
			if character_id < 0:
				return out
			out["drop"] = DROP_EQUIP
			out["character_id"] = character_id
			return out
		"slot_area":
			if not bool(p_payload.get("equipped", false)):
				return out
			if int(p_payload.get(KEY_BINDING_ID, -1)) < 0:
				return out
			out["drop"] = DROP_UNEQUIP
			return out
	return out


## 这一条载荷是否可以拖（有种类标记 = 来自装佩节）。
static func _is_draggable(p_payload: Dictionary) -> bool:
	return str(p_payload.get(KEY_KIND, "")) != ""

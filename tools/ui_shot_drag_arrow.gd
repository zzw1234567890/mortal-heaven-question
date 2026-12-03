extends Node
## ui_shot_drag_arrow —— 拖拽方向箭头的视觉取证（本轮三张图）。[br]
## [br][b]为什么要单独取证[/b]：单元与集成用例断言的是「状态是第几档」，
## 而本轮真正没被覆盖的是[b]画出来的那一笔[/b]——箭尾是否真的细、三角头是否实心、
## 灰色无效档的小叉有没有压在箭头末端上、落点框是圈住了卡片还是糊在卡缘上。
## 这些只有像素能回答。[br]
## [br][b]为什么不用 headless[/b]：同 [code]ui_shot_combat.gd[/code] 头部注记——
## headless 下 [code]root.get_texture()[/code] 拿不到真实渲染结果，而本工具要看的
## 就是玩家实际看到的画面。[br]
## [br][b]运行[/b]（非 headless）：[br]
## [code]Godot_v4.6.3-stable_win64.exe res://tools/ui_shot_drag_arrow.tscn[/code][br]
## [br][b]三张图各考什么[/b]：[br]
##   · [code]ui_shot_drag_arrow_valid[/code]：可放置——松石青箭头 + 目标卡粗环；[br]
##   · [code]ui_shot_drag_arrow_zone[/code]：合法落点区——松石青箭头 + 手牌带细框；[br]
##   · [code]ui_shot_drag_arrow_invalid[/code]：无效——灰箭头 + 末端小叉（不与箭头重叠）。[br]
## [br][b]色值取自真主题[/b]：本工具跑在项目主题（[code]theme/main.tres[/code]）下，
## 故 [code]get_theme_color[/code] 走的是真 [code]GamePalette[/code]——截图里的青色
## 就是 art-bible §4.1 的松石青，不是兜底 hex。三张图同时打印读到的色值，
## 「主题没接上」与「画错了」在读数上是两件事。[br]
## [br][b]真件而非桩的那部分[/b]：手牌区是[b]真 [code]HandArea[/code][/b]（箭头起点由它
## 算）、角色卡是[b]真 [code]CharacterStatusCard[/code][/b]（粗环圈的是它的全局矩形）。
## 只有命中测试与落点判据用桩——那是 [code]CombatInputLayer[/code] 的职责，
## 本工具考的是箭头的画法。
##
## 来源: 本轮任务书（拖拽箭头提示——参考《月圆之夜》）、
## .claude/docs/coding-standards.md（UI 变更以截图验证）、
## 先例 tools/ui_shot_equip_bonus.gd（真件 + 真主题的取证装置）。

const OUT_DIR: String = "res://tools/"

const VisualScript := preload("res://src/ui/combat/interaction/combat_drag_visual.gd")
const ArrowRules := preload("res://src/ui/combat/shared/drag_arrow_rules.gd")
const HandAreaScript := preload("res://src/ui/combat/layout/hand_area.gd")
const CharacterCardScript := preload("res://src/ui/combat/layout/character_status_card.gd")
const PortraitScript := preload("res://src/ui/identity_select/identity_portrait_resolver.gd")

## 我方 / 敌方角色（虚拟 ID——不与存档交互）。
const ALLY_ID: int = 777
const ENEMY_ID: int = 888
## 卡 ID 段（本工具独立，不与别处冲突）。
const ID_BASE: int = 9100
## 被拖的那张牌的槽位下标（挑中间一张，两侧都有邻牌才看得出弧形）。
const DRAGGED_INDEX: int = 2

var _holder: Control = null


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	await get_tree().process_frame
	await _run()
	get_tree().quit()


func _run() -> void:
	await _shoot(ArrowRules.STATE_VALID_TARGET, "ui_shot_drag_arrow_valid",
			"可放置（松石青 + 目标卡粗环）")
	await _shoot(ArrowRules.STATE_VALID_ZONE, "ui_shot_drag_arrow_zone",
			"合法落点区（松石青 + 手牌带细框）")
	await _shoot(ArrowRules.STATE_INVALID, "ui_shot_drag_arrow_invalid",
			"无效（灰箭头 + 末端小叉）")
	print("[shot-arrow] 完成，三张图在 " + ProjectSettings.globalize_path(OUT_DIR))


## 摆一屏 → 起拖 → 指向这一档的落点 → 读数 → 截图。[br]
## [br][param p_state] 要考的那一档（决定指针停在哪、落点框圈什么）。
func _shoot(p_state: int, p_name: String, p_label: String) -> void:
	await _clear()
	_force_window_size(1920, 1080)

	_holder = Control.new()
	_holder.name = "DragArrowShotHolder"
	_holder.size = Vector2(1920, 1080)
	add_child(_holder)

	# ① 真手牌区（箭头起点由它算——几何真源 HandArcRules）。
	var area: Control = HandAreaScript.new()
	area.name = "HandArea"
	area.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_holder.add_child(area)
	area.call(&"set_reduce_motion", true)  # 直跳终态——中心不落在动画中间态上
	await _settle(4)
	var cards: Array = _hand_cards()
	area.call(&"apply_hand", cards)
	await _settle(6)

	# ② 真角色卡（粗环圈的是它的全局矩形）。
	var ally: Control = _make_character_card("林渊", Vector2(320.0, 300.0), true)
	var enemy: Control = _make_character_card("山魈", Vector2(1360.0, 240.0), false)
	_holder.add_child(ally)
	_holder.add_child(enemy)
	await _settle(6)

	# ③ 视觉层（真件：门面给真手牌区与真角色卡矩形，判据给桩）。
	var facade: RefCounted = _facade(area, ally, enemy)
	var provider: RefCounted = _provider(p_state)
	var visual: RefCounted = VisualScript.new()
	visual.call(&"attach", _holder, facade, provider)

	var card_id: int = ID_BASE + DRAGGED_INDEX
	var from: Vector2 = area.call(&"card_center_global", card_id)
	var to: Vector2 = _pointer_for(p_state, area, ally)
	visual.call(&"begin", card_id, from)
	# 拖拽中：多走一帧，模拟真实跟手（指针从起手点滑到落点）。
	for step: int in range(1, 4):
		var t: float = float(step) / 3.0
		visual.call(&"follow", card_id, from.lerp(to, t))
		await _settle(1)
	await _settle(4)

	_print_reading(p_label, p_state, visual, from, to)
	await _capture(p_name)
	visual.call(&"end")


## 三张图的读数（起点 / 终点 / 状态 / 框 / 色值）——「主题没接上」与「画错了」
## 在读数上是两件事，故色值单独打。
func _print_reading(p_label: String, p_state: int, p_visual: RefCounted,
		p_from: Vector2, p_to: Vector2) -> void:
	var arrow: Control = p_visual.call(&"arrow")
	print("[shot-arrow] %s" % p_label)
	print("[shot-arrow]   状态=%d（期望 %d）｜可见=%s" % [
			int(p_visual.call(&"arrow_state")), p_state,
			str(p_visual.call(&"arrow_visible"))])
	print("[shot-arrow]   起点=%s｜终点=%s" % [str(p_from), str(p_to)])
	print("[shot-arrow]   落点框=%s" % str(p_visual.call(&"arrow_rect")))
	print("[shot-arrow]   可放置色=%s｜无效色=%s" % [
			str(arrow.call(&"success_color")), str(arrow.call(&"invalid_color"))])


# ═══════════════════════════════════════════════════════════════════════════════
# 夹具
# ═══════════════════════════════════════════════════════════════════════════════

## 指针落在哪（按这一档选）——可放置指向我方卡，合法区指向手牌带，无效指向空处。
func _pointer_for(p_state: int, p_area: Control, p_ally: Control) -> Vector2:
	if p_state == ArrowRules.STATE_VALID_TARGET:
		return p_ally.get_global_rect().get_center()
	if p_state == ArrowRules.STATE_VALID_ZONE:
		# 落点取带内[b]远离被拖那张牌[/b]的一点（带左侧），不是带中心——
		# 带中心与被拖卡的中心几乎重合（同一条手牌带的中央），箭头会短到只剩一个尖，
		# 那张图就只证到了框、证不到箭头。取带内左侧既仍在区内，又能画出整支箭头。
		var zone: Rect2 = p_area.call(&"hand_drop_rect")
		return Vector2(zone.position.x + 260.0, zone.get_center().y)
	# 空处——避开我方卡、敌方卡与手牌带三者（画面上部中间的空档）。
	return Vector2(880.0, 200.0)


## 门面——真手牌区 + 真角色卡的[b]全局矩形[/b]；命中测试按矩形算。[br]
## [br][b]为什么矩形现取而不是摆好之后记一份[/b]：粗环圈的必须是卡[b]此刻[/b]的
## 全局矩形——记一份就成第二个几何真源，卡一挪位置框就圈错。
class FacadeStub extends RefCounted:
	var area: Control = null
	var ally: Control = null
	var enemy: Control = null

	func hand_area() -> Variant:
		return area

	func ally_at(p_global_pos: Vector2) -> int:
		if ally != null and ally.get_global_rect().has_point(p_global_pos):
			return ALLY_ID
		return -1

	func enemy_at(p_global_pos: Vector2) -> int:
		if enemy != null and enemy.get_global_rect().has_point(p_global_pos):
			return ENEMY_ID
		return -1

	func target_rect(p_character_id: int) -> Rect2:
		if p_character_id == ALLY_ID and ally != null:
			return ally.get_global_rect()
		if p_character_id == ENEMY_ID and enemy != null:
			return enemy.get_global_rect()
		return Rect2()


## 判据桩——「这张卡对那个人生不生效」由 [param allow] 决定（本工具只考画法，
## 判据本身在集成用例里锁）。[br]
## [br][b]为什么名字给「煞气斩」而不是空串[/b]：幽灵上的卡名会画进截图——
## 空名会退成「卡片 N」，截图看起来像取数断了。
class ProviderStub extends RefCounted:
	var allow: bool = false

	func card_name_of(_p_card_instance_id: int) -> String:
		return "煞气斩"

	func is_valid_drop_target(_p_card_instance_id: int, p_character_id: int) -> bool:
		return allow and p_character_id == ALLY_ID


## 门面——真手牌区 + 真角色卡（矩形现取）。
func _facade(p_area: Control, p_ally: Control, p_enemy: Control) -> RefCounted:
	var out: FacadeStub = FacadeStub.new()
	out.area = p_area
	out.ally = p_ally
	out.enemy = p_enemy
	return out


## 判据桩——只在这一档「可放置」时放行（与 [method _pointer_for] 搭配）。
func _provider(p_state: int) -> RefCounted:
	var out: ProviderStub = ProviderStub.new()
	out.allow = p_state == ArrowRules.STATE_VALID_TARGET
	return out


## 一张真角色卡（描边由卡自己画——粗环画在它外面一圈）。
func _make_character_card(p_name: String, p_pos: Vector2, p_front: bool) -> Control:
	var card: Control = CharacterCardScript.new()
	card.set(&"portrait", PortraitScript.portrait_for("lin_yuan"))
	card.call(&"apply_name", p_name)
	card.call(&"apply_hp", 32, 45)
	card.call(&"apply_atk", 24)
	card.call(&"set_front_row", p_front)
	card.position = p_pos
	card.size = card.custom_minimum_size
	return card


## 手牌快照（结构同 CombatHandSnapshot.build 的输出）。
func _hand_cards() -> Array:
	var names: Array[String] = ["基础攻击", "简易护盾", "煞气斩", "冰棱刺", "回春丹"]
	var out: Array = []
	for i: int in range(names.size()):
		out.append({
			"card_instance_id": ID_BASE + i,
			"name": names[i],
			"cost": i % 3,
			"rarity": (i % 3) + 1,
			"type": 1,
			"affordable": true,
		})
	return out


# ═══════════════════════════════════════════════════════════════════════════════
# 通用工具
# ═══════════════════════════════════════════════════════════════════════════════

func _force_window_size(p_w: int, p_h: int) -> void:
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(Vector2i(p_w, p_h))
	var window: Window = get_window()
	window.content_scale_size = Vector2i(p_w, p_h)
	window.size = Vector2i(p_w, p_h)


func _clear() -> void:
	if _holder != null and is_instance_valid(_holder):
		_holder.queue_free()
		_holder = null
	await get_tree().process_frame


func _settle(p_frames: int) -> void:
	for _i: int in range(maxi(p_frames, 1)):
		await get_tree().process_frame
	await RenderingServer.frame_post_draw


func _capture(p_name: String) -> void:
	var image: Image = get_tree().root.get_texture().get_image()
	var path: String = OUT_DIR + p_name + ".png"
	var err: int = image.save_png(path)
	print("[shot-arrow] %s -> %s (%dx%d, err=%d)" % [
			p_name, path, image.get_width(), image.get_height(), err])

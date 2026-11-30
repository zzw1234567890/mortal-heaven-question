extends Node
## ui_shot_equip_bonus —— 装备加成与悬停浮窗的视觉取证（本轮三张图）。[br]
## [br][b]为什么是场景而非 [code]-s[/code] 脚本[/b]：同 [code]ui_shot_combat.gd[/code]
## 头部注记——[code]-s[/code] 下 Autoload 只是运行时节点、编译期没有全局标识符，
## 而本工具要用真实的 [code]BindingManager[/code] 算出真加成。[br]
## [br][b]为什么不用 headless[/b]：headless 下 [code]root.get_texture()[/code] 拿不到
## 真实渲染结果，本轮要看的就是玩家实际看到的浮窗与槽位插画。[br]
## [br][b]运行[/b]（非 headless）：[br]
## [code]Godot_v4.6.3-stable_mono_win64.exe res://tools/ui_shot_equip_bonus.tscn[/code][br]
## [br][b]三张图各考什么[/b]：[br]
##   · [code]ui_shot_equip_bonus_hand[/code]：手牌悬停——卡名 / 类型与费用 / 描述 / 效果行；[br]
##   · [code]ui_shot_equip_bonus_slot[/code]：槽位悬停——那一件自己的名字与加成，
##     且[b]每一格画的是它自己那张卡的插画[/b]（老板 2026-11-30 的诉求）；[br]
##   · [code]ui_shot_card_tooltip[/code]：角色卡整卡悬停——全部属性 + 汇总加成 + 其它效果。[br]
## [br][b]加成是真算的[/b]：往 [code]BindingManager[/code] 里真绑两张卡，浮窗上的数字
## 由 [code]BindingBonusSummary[/code] 现算——不是渲染时手写的假数，否则这三张图
## 只能证明「字画得出来」，证明不了「装上去真的加」。
##
## 来源: 本轮任务（装备加成生效 + 效果可读 + 槽位显示各自插画）。

const OUT_DIR: String = "res://tools/"

const CardScript := preload("res://src/ui/combat/layout/hand_card.gd")
const HandAreaScript := preload("res://src/ui/combat/layout/hand_area.gd")
const CharacterCardScript := preload("res://src/ui/combat/layout/character_status_card.gd")
const PortraitScript := preload("res://src/ui/identity_select/identity_portrait_resolver.gd")
const TooltipScript := preload("res://src/ui/combat/interaction/combat_hover_tooltip.gd")
const TextScript := preload("res://src/ui/combat/shared/combat_tooltip_text.gd")
const BonusSummaryScript := preload("res://src/feature/binding/binding_bonus_summary.gd")

## 取证用的槽位绑定三元组（角色 777 = 林渊，虚拟 ID 不与存档交互）。
const HERO_ID: int = 777
## 功法槽类型 / 法宝槽类型（与 [code]BindingSlot[/code] 同值）。
const SLOT_GONGFA: int = 0
const SLOT_FABAO: int = 1
## 绑上去的两件真模板（功法是治疗类，法宝是平加成类——正好各考一条浮窗分支）。
const GONGFA_ID: StringName = &"ku_mu_feng_chun_jue"
const FABAO_ID: StringName = &"artifact_ji_chu_fa_qi"
## 绑定时用的卡实例 ID（绑定系统只做索引，不校验实例是否在收藏里）。
const GONGFA_INSTANCE: int = 9001
const FABAO_INSTANCE: int = 9002

var _holder: Control = null


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	await _await_templates()
	_bind_fixture()
	await _run()
	get_tree().quit()


func _run() -> void:
	await _shoot_hand_tooltip()
	await _shoot_slot_tooltip()
	await _shoot_card_tooltip()
	print("[shot-equip] 完成，三张图在 " + ProjectSettings.globalize_path(OUT_DIR))


# ═══════════════════════════════════════════════════════════════════════════════
# ① 手牌悬停：卡名 / 类型与费用 / 描述 / 每条效果
# ═══════════════════════════════════════════════════════════════════════════════

func _shoot_hand_tooltip() -> void:
	await _clear()
	_force_window_size(1920, 1080)
	_begin_holder()
	var area: Control = HandAreaScript.new()
	area.name = "HandArea"
	area.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_holder.add_child(area)
	await _settle(4)
	var cards: Array = _hand_cards()
	area.call(&"apply_hand", cards)
	await _settle(4)
	# 悬停第 3 张（法宝「基础法器」——有平加成，浮窗上会多一行「攻击 +3」）。
	var hovered: int = 2
	area.call(&"set_hovered_card",
			int((cards[hovered] as Dictionary).get("card_instance_id", -1)))
	await _settle(8)
	var card_node: Control = area.call(&"get_card", hovered) as Control
	var template: Variant = _template(StringName(str((cards[hovered] as Dictionary)["card_kind"])))
	var lines: Array = TextScript.hand_card_lines(cards[hovered], template)
	var cursor: Vector2 = card_node.get_global_rect().position + Vector2(120.0, -20.0)
	await _show_tooltip(lines, cursor)
	print("[shot-equip] 手牌浮窗行数=%d 首行=%s 卡节点左上=%s"
			% [lines.size(), str(lines[0]) if lines.size() > 0 else "-",
			str(card_node.get_global_rect().position)])
	await _capture("ui_shot_equip_bonus_hand")


# ═══════════════════════════════════════════════════════════════════════════════
# ② 槽位悬停：只有这一件（且每格画各自的插画）
# ═══════════════════════════════════════════════════════════════════════════════

func _shoot_slot_tooltip() -> void:
	await _clear()
	_force_window_size(1920, 1080)
	_begin_holder()
	var card: Control = _make_hero_card(0)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 40)
	row.position = Vector2(160.0, 260.0)
	_holder.add_child(row)
	row.add_child(card)
	await _settle(8)
	var bonus: Dictionary = _slot_bonus(SLOT_GONGFA)
	var record: Variant = _record_of(HERO_ID, SLOT_GONGFA)
	var name_text: String = _slot_card_name(record)
	var lines: Array = TextScript.slot_lines(name_text, bonus)
	# 浮窗贴在第 0 格图标右侧（几何问角色卡自己——与画出来的是同一个函数）。
	var slot_rect: Rect2 = card.call(&"binding_slot_rect_local", SLOT_GONGFA, 0)
	var cursor: Vector2 = card.get_global_rect().position \
			+ slot_rect.position + Vector2(slot_rect.size.x + 26.0, 0.0)
	await _show_tooltip(lines, cursor)
	print("[shot-equip] 槽位浮窗行=%s 该格加成=%s 左栏画的是=%s"
			% [str(lines), str(bonus), str(card.call(&"slot_card_kinds", true))])
	await _capture("ui_shot_equip_bonus_slot")


# ═══════════════════════════════════════════════════════════════════════════════
# ③ 角色卡整卡悬停：全部属性 + 汇总加成 + 其它效果
# ═══════════════════════════════════════════════════════════════════════════════

func _shoot_card_tooltip() -> void:
	await _clear()
	_force_window_size(1920, 1080)
	_begin_holder()
	var card: Control = _make_hero_card(0)
	# 再放两张同类卡证明「每格插画各不相同」不是只对一张卡成立。
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 40)
	row.position = Vector2(160.0, 300.0)
	_holder.add_child(row)
	row.add_child(card)
	for i: int in [1, 2]:
		var other: Control = _make_hero_card(i)
		row.add_child(other)
	await _settle(8)
	var bonus: Dictionary = BonusSummaryScript.for_character(HERO_ID)
	var base_atk: int = 24
	var lines: Array = TextScript.character_lines("林渊", {"current": 32, "max": 45},
			base_atk + int(bonus.get("atk", 0)), 10 + int(bonus.get("def", 0)), bonus)
	var extra: String = TextScript.extra_line_of(bonus)
	if not extra.is_empty():
		lines.append(extra)
	var cursor: Vector2 = card.get_global_rect().position \
			+ Vector2(card.size.x + 24.0, 40.0)
	await _show_tooltip(lines, cursor)
	print("[shot-equip] 整卡浮窗行=%s 汇总加成=%s（基础攻击 %d）"
			% [str(lines), str(bonus), base_atk])
	await _capture("ui_shot_card_tooltip")


# ═══════════════════════════════════════════════════════════════════════════════
# 夹具：真绑定 + 造卡
# ═══════════════════════════════════════════════════════════════════════════════

## 等真模板读完（[code]CardSystem[/code] 是异步加载目录的）。[br]
## [br][b]为什么必须等[/b]：本工具的加成走 [code]BindingBonusSummary[/code]，
## 而它要按模板 ID 查模板算数值——模板没就绪时加成会静默算成 0，
## 截图上就是一行「无加成」的假图。
func _await_templates() -> void:
	for _i: int in range(600):
		if _template(GONGFA_ID) != null and _template(FABAO_ID) != null:
			return
		await get_tree().process_frame
	push_warning("[shot-equip] 卡牌模板未就绪——加成会算成 0")


## 往绑定表里真绑两张卡（先清干净，重复运行不留上一轮的残留）。[br]
## [br][b]为什么不造一个「假的加成字典」[/b]：本组截图要证的是「装上去真的加」，
## 手写的数字只能证明字画得出来。
func _bind_fixture() -> void:
	var manager: Node = _autoload(&"BindingManager")
	if manager == null:
		push_warning("[shot-equip] 无 BindingManager——加成会算成 0")
		return
	for raw: Variant in manager.call(&"get_binding_ids_by_character", HERO_ID):
		manager.call(&"remove_binding", int(raw))
	var gongfa: Dictionary = manager.call(&"bind_card", GONGFA_INSTANCE, GONGFA_ID,
			HERO_ID, SLOT_GONGFA, &"", &"lin_yuan")
	var fabao: Dictionary = manager.call(&"bind_card", FABAO_INSTANCE, FABAO_ID,
			HERO_ID, SLOT_FABAO, &"", &"lin_yuan")
	print("[shot-equip] 绑定结果 功法=%s 法宝=%s"
			% [str(gongfa.get("success")), str(fabao.get("success"))])


## 一张林渊角色卡（两侧槽位格按 [param p_seed] 换不同卡种——三张卡三套插画）。
func _make_hero_card(p_seed: int) -> Control:
	var kinds_gongfa: Array[StringName] = [GONGFA_ID, &"han_yu_lun_hui_gong",
			&"huan_hua_mi_zong_bu"]
	var kinds_fabao: Array[StringName] = [FABAO_ID, &"artifact_zhong_pin_fa_qi",
			&"artifact_shang_pin_fa_qi"]
	var card: Control = CharacterCardScript.new()
	card.size = card.custom_minimum_size
	card.set(&"portrait", PortraitScript.portrait_for("lin_yuan"))
	card.call(&"apply_name", "林渊")
	card.call(&"apply_hp", 32, 45)
	card.call(&"apply_atk", 24)
	card.call(&"set_front_row", true)
	card.call(&"set_bindings", 1, 1)
	card.call(&"set_binding_cards",
			[kinds_gongfa[p_seed]] as Array, [kinds_fabao[p_seed]] as Array)
	return card


## 手牌快照（结构同 [code]CombatHandSnapshot.build[/code] 的输出，多一个 card_kind）。
func _hand_cards() -> Array:
	var specs: Array = [
		[&"basic_attack", "基础攻击", 0, 1],
		[GONGFA_ID, "枯木逢春诀", 1, 1],
		[FABAO_ID, "基础法器", 1, 2],
		[&"jian_yi_hu_dun", "简易护盾", 1, 5],
		[&"pill_hui_chun_dan", "回春丹", 0, 3],
	]
	var out: Array = []
	for i: int in range(specs.size()):
		var spec: Array = specs[i]
		out.append({
			"card_instance_id": 100 + i,
			"name": str(spec[1]),
			"cost": int(spec[2]),
			"rarity": (i % 3) + 1,
			"type": int(spec[3]),
			"target_type": &"",
			"card_kind": spec[0],
			"affordable": true,
		})
	return out


## 某槽位那一件自己的加成（与角色整卡走同一段内部实现）。
func _slot_bonus(p_slot_type: int) -> Dictionary:
	var manager: Node = _autoload(&"BindingManager")
	if manager == null:
		return {"atk": 0, "def": 0, "extra": {}}
	var slot: Dictionary = _slot_of(HERO_ID, p_slot_type)
	var bridge: RefCounted = _equip_bridge()
	if bridge == null:
		return {"atk": 0, "def": 0, "extra": {}}
	var binding_id: int = int(bridge.call(&"binding_at_slot", HERO_ID, p_slot_type,
			int(slot.get("slot_index", 0))))
	return BonusSummaryScript.for_binding(binding_id, manager)


## 该角色某槽类第 0 格在绑定表里对应的记录（取卡名与槽下标）。
func _record_of(p_character_id: int, p_slot_type: int) -> Variant:
	var manager: Node = _autoload(&"BindingManager")
	if manager == null:
		return null
	for raw: Variant in manager.call(&"get_binding_ids_by_character", p_character_id):
		var record: Variant = manager.call(&"get_binding", int(raw))
		if record != null and int(record.get(&"slot_type")) == p_slot_type:
			return record
	return null


## 槽位那一件的名字——绑定记录的 [code]card_name[/code] 为空时按模板 ID 反查。[br]
## [br][b]为什么要反查[/b]：绑定系统自己不给这两个字段赋值
## （[code]binding_serializer[/code] 头注释写明它们保持默认空值），只读第一级的话
## 浮窗与幽灵文字永远写着「已装备」——本工具截图里就会是一张假图。
func _slot_card_name(p_record: Variant) -> String:
	if p_record == null:
		return ""
	var stored: String = str(p_record.get(&"card_name")).strip_edges()
	if not stored.is_empty():
		return stored
	var template: Variant = _template(StringName(str(p_record.get(&"card_template_id"))))
	if template == null:
		return ""
	return str(template.get("name"))


## 该角色某槽类第 0 格的 [code]{slot_index}[/code]（绑定记录里现读）。
func _slot_of(p_character_id: int, p_slot_type: int) -> Dictionary:
	var record: Variant = _record_of(p_character_id, p_slot_type)
	if record == null:
		return {}
	return {"slot_index": int(record.get(&"slot_index"))}


## 装佩适配层（槽位三元组 → 绑定 ID 的唯一判定处）。
func _equip_bridge() -> RefCounted:
	var script: GDScript = load("res://src/feature/inventory/combat_equip_bridge.gd")
	var bridge: RefCounted = script.new()
	bridge.call(&"setup", _autoload(&"CombatSystem"), _autoload(&"CardSystem"),
			_autoload(&"BindingManager"), null)
	return bridge


# ═══════════════════════════════════════════════════════════════════════════════
# 通用工具
# ═══════════════════════════════════════════════════════════════════════════════

## 模板取数（Autoload 缺失 / 未加载返回 null）。
func _template(p_id: StringName) -> Variant:
	var cards: Node = _autoload(&"CardSystem")
	if cards == null or not cards.has_method(&"get_template"):
		return null
	return cards.call(&"get_template", p_id)


func _begin_holder() -> void:
	_holder = Control.new()
	_holder.name = "EquipBonusShotHolder"
	_holder.size = Vector2(1920, 1080)
	add_child(_holder)


## 建浮窗并显示这几行（浮窗挂在 holder 下，坐标即 holder 坐标）。[br]
## [br][b]为什么要 await 够帧数[/b]：[code]show_lines[/code] 只置 [code]visible[/code] 并
## [code]queue_redraw()[/code]，本帧的绘制已经发生过了——紧接着取 [code]root.get_texture()[/code]
## 拿到的是上一帧的图，浮窗一个字都不会有。其余造卡路径都有 [code]_settle[/code]，
## 唯独浮窗没有，这就是三张图「数据通了、渲染没出来」的原因。
func _show_tooltip(p_lines: Array, p_cursor: Vector2) -> void:
	var tip: Control = TooltipScript.new()
	_holder.add_child(tip)
	tip.call(&"show_lines", p_lines, p_cursor)
	await _settle(3)
	print("[shot-equip] 浮窗诊断 visible=%s in_tree=%s size=%s global_rect=%s 宿主rect=%s"
			% [str(tip.visible), str(tip.is_visible_in_tree()), str(tip.size),
			str(tip.get_global_rect()), str(_holder.get_global_rect())])
	await _settle(2)


func _autoload(p_node_name: StringName) -> Node:
	var tree: SceneTree = get_tree()
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null(NodePath(String(p_node_name)))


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
	print("[shot-equip] %s -> %s (%dx%d, err=%d)"
			% [p_name, path, image.get_width(), image.get_height(), err])

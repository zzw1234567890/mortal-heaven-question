extends Node
## ui_shot_card_stat —— 「卡面数值跟随装备 + 减伤带百分号」的视觉取证（本轮三张图）。[br]
## [br][b]为什么是场景而非 [code]-s[/code] 脚本[/b]：同 [code]ui_shot_equip_bonus.gd[/code]
## 头部注记——[code]-s[/code] 下 Autoload 只是运行时节点、编译期没有全局标识符。[br]
## [br][b]为什么不用 headless[/b]：headless 下 [code]root.get_texture()[/code] 拿不到
## 真实渲染结果，本轮要看的就是玩家实际看到的那张卡与那个浮窗。[br]
## [br][b]运行[/b]（非 headless）：[br]
## [code]Godot_v4.6.3-stable_win64.exe res://tools/ui_shot_card_stat.tscn[/code][br]
## [br][b]三张图各考什么[/b]：[br]
##   · [code]ui_shot_card_stat_before[/code]：装上前的角色卡（攻击 24）；[br]
##   · [code]ui_shot_card_stat_after[/code]：同一张卡装上 +3 法宝后的样子（攻击 27）
##     ——[b]两张图上的数字必须不一样[/b]，这正是老板报的那一条；[br]
##   · [code]ui_shot_card_stat_tooltip[/code]：悬停整卡的浮窗，含「其它效果：减伤 15%」。[br]
## [br][b]走的是生产链路[/b]：卡不是手写 [code]apply_atk(27)[/code] 造出来的，而是
## [code]ActorStageRoster[/code] 经 [code]CombatActorReader[/code] 现读
## [code]CombatRosterState.get_atk[/code] 建出来的——截图上的 27 是真算出来的。
## 手写一个 27 只能证明「字画得出来」。[br]
##
## 来源: 本轮任务书第 1/2 条、[code]combat_actor_reader.gd[/code] §attack、
## [code]actor_stage_roster.gd[/code] §refresh_bindings。

const OUT_DIR: String = "res://tools/"

const CS_SCRIPT := preload("res://src/feature/combat_system.gd")
const ReaderScript := preload("res://src/ui/combat/layout/combat_actor_reader.gd")
const RosterScript := preload("res://src/ui/combat/layout/actor_stage_roster.gd")
const TooltipScript := preload("res://src/ui/combat/interaction/combat_hover_tooltip.gd")
const TextScript := preload("res://src/ui/combat/shared/combat_tooltip_text.gd")

## 取证用的虚拟角色 ID（不与存档交互）。
const HERO_ID: int = 777
## 装佩用的槽类（与 [code]BindingRecord.BindingSlot[/code] 同值）。
const SLOT_GONGFA: int = 0
const SLOT_FABAO: int = 1
## 上场的角色卡模板（真模板——名字与立绘都从它来）。
const HERO_TEMPLATE: StringName = &"lin_yuan"
## 有平加成的法宝（模板 [code]effect_value = 3[/code]）与减伤功法（[code]value = 15[/code]）。
const FABAO_ID: StringName = &"artifact_ji_chu_fa_qi"
const REDUCE_ID: StringName = &"huan_hua_mi_zong_bu"
## 灌注给该角色的基础数值——老板报的场景是「攻击 24→27」，与 +3 的法宝正好对上。
const BASE_ATK: int = 24
const BASE_HP: int = 32
const BASE_DEF: int = 10

## 战斗系统（独立实例——不污染 Autoload）、取数入口、建卡器。
var cs: Node = null
var reader: RefCounted = null
var roster: RefCounted = null
var _holder: Control = null
var _hero_card: Control = null
## 三个卡实例 ID（角色本体 / 法宝 / 减伤功法）。
var _hero_instance: int = -1
var _fabao_instance: int = -1
var _reduce_instance: int = -1


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	await _await_templates()
	_make_instances()
	await _run()
	get_tree().quit()


func _run() -> void:
	await _setup_battle()
	await _shoot_card("ui_shot_card_stat_before", "装上法宝前")
	_bind(FABAO_ID, _fabao_instance, SLOT_FABAO, "法宝「基础法器」")
	_bind(REDUCE_ID, _reduce_instance, SLOT_GONGFA, "功法「幻花迷踪步」")
	_shoot_diagnostics("两件都装上后")
	await _shoot_card("ui_shot_card_stat_after", "装上两件后")
	await _shoot_tooltip()
	print("[shot-stat] 完成，三张图在 " + ProjectSettings.globalize_path(OUT_DIR))


# ═══════════════════════════════════════════════════════════════════════════════
# ① 开战前置：状态表种子 + 取数入口 + 真实建卡
# ═══════════════════════════════════════════════════════════════════════════════

## 建一场「只有这张角色卡」的战场：状态表种子 → 取数入口装配 → 卡节点建出来。[br]
## [br][b]为什么不挂整个 [code]combat_scene.tscn[/code][/b]：本工具要看的是
## [b]卡面与浮窗[/b]，整场景会带进顶栏 / 手牌 / 按钮把它挤小；同
## [code]ui_shot_equip_bonus.gd[/code] 的取舍——只搭被测的那一件。[br]
## [br][b]但数据通路是生产的[/b]：[code]CombatRosterState[/code] 种子、
## [code]CombatActorReader[/code] 现读、[code]ActorStageRoster[/code] 建卡
## ——三样一字不改。
func _setup_battle() -> void:
	cs = CS_SCRIPT.new()
	var stats: Dictionary = {
		HERO_ID: {"max_hp": BASE_HP, "current_hp": BASE_HP,
				"atk": BASE_ATK, "defense": BASE_DEF},
	}
	cs.call(&"get_roster_state").call(&"seed_player_field",
			[{"character_id": HERO_ID, "is_front": true}], stats, _autoload(&"CardSystem"))
	reader = ReaderScript.new()
	reader.call(&"setup", cs, null, _autoload(&"CardSystem"))
	roster = RosterScript.new(reader)
	_begin_holder()
	var bucket: Array[Control] = []
	roster.call(&"build_side", [{"character_id": HERO_ID, "is_front": true}], _holder, bucket)
	_hero_card = roster.call(&"get_card", HERO_ID) as Control
	if _hero_card == null:
		push_error("[shot-stat] 角色卡没建出来——后面的图都是空的")
		return
	# 卡挪到画面中间偏上，四周留白（截图放大看数字）。
	_hero_card.position = Vector2(260.0, 240.0)
	await _settle(8)


# ═══════════════════════════════════════════════════════════════════════════════
# ② 角色卡：装上前后各一张（两张图上的数字必须不同）
# ═══════════════════════════════════════════════════════════════════════════════

## 截当前卡面，并把「卡上那行字」原样打出来（报告里要贴的就是这一行）。[br]
func _shoot_card(p_name: String, p_stage: String) -> void:
	if _hero_card == null:
		return
	await _settle(6)
	var stat_label: Label = _hero_card.get_node_or_null("StatLabel") as Label
	var name_label: Label = _hero_card.get_node_or_null("NameLabel") as Label
	print("[shot-stat] %s（%s）卡面数值行=「%s」名牌=「%s」 atk_value=%d hp=%d/%d 卡矩形=%s"
			% [p_name, p_stage,
			stat_label.text if stat_label != null else "-",
			name_label.text if name_label != null else "-",
			int(_hero_card.get(&"atk_value")),
			int(_hero_card.get(&"current_hp")), int(_hero_card.get(&"max_hp")),
			str(_hero_card.get_global_rect())])
	await _capture(p_name)


## 关掉仪器式的核对：卡面上的数 / 取数入口的数 / 状态表的数三处应逐位一致。[br]
## [br][b]为什么三处都打[/b]：本轮的病根正是「浮窗对、卡面不刷」——只打一处时
## 那两张图看着都「有数字」，分不出哪一处是旧的。
func _shoot_diagnostics(p_stage: String) -> void:
	var roster_state: RefCounted = cs.call(&"get_roster_state")
	var bonus: Dictionary = roster_state.call(&"get_equipped_bonus", HERO_ID)
	print("[shot-stat] %s：取数入口 attack=%d hp=%s 状态表 get_atk=%d 装备加成=%s"
			% [p_stage, int(reader.call(&"attack", HERO_ID)),
			str(reader.call(&"hp", HERO_ID)),
			int(roster_state.call(&"get_atk", HERO_ID)), str(bonus)])


# ═══════════════════════════════════════════════════════════════════════════════
# ③ 浮窗：整卡悬停（含「其它效果：减伤 15%」）
# ═══════════════════════════════════════════════════════════════════════════════

## 悬停整卡的浮窗——行由 [code]CombatTooltipText[/code] 拼，数值全部现读（同
## [code]CombatHoverInfo._character_lines[/code] 的口径）。[br]
## [br][b]为什么这里要手拼而不是挂整个 [code]CombatHoverInfo[/code][/b]：那一层还要
## 输入层、命中测试与槽位适配一整串依赖；本工具要证的只有「浮窗上那行字带 %」。[br]
func _shoot_tooltip() -> void:
	if _hero_card == null:
		return
	var roster_state: RefCounted = cs.call(&"get_roster_state")
	var bonus: Dictionary = roster_state.call(&"get_equipped_bonus", HERO_ID)
	var lines: Array = TextScript.character_lines(
			str(reader.call(&"display_name", HERO_ID)),
			reader.call(&"hp", HERO_ID),
			int(reader.call(&"attack", HERO_ID)),
			int(roster_state.call(&"get_defense", HERO_ID)), bonus)
	var extra: String = TextScript.extra_line_of(bonus)
	if not extra.is_empty():
		lines.append(extra)
	var cursor: Vector2 = _hero_card.get_global_rect().position \
			+ Vector2(_hero_card.size.x + 28.0, 40.0)
	var tip: Control = TooltipScript.new()
	_holder.add_child(tip)
	tip.call(&"show_lines", lines, cursor)
	await _settle(6)
	print("[shot-stat] 浮窗（%d 行）：" % lines.size())
	for line: Variant in lines:
		print("    「%s」" % str(line))
	await _capture("ui_shot_card_stat_tooltip")


# ═══════════════════════════════════════════════════════════════════════════════
# 夹具
# ═══════════════════════════════════════════════════════════════════════════════

## 等真模板读完（[code]CardSystem[/code] 是异步加载目录的）。[br]
## [br][b]为什么必须等[/b]：加成走 [code]BindingBonusSummary[/code]，它按模板 ID
## 查模板算数值——模板没就绪时加成会静默算成 0，截图上就是一张「装了也没加」的假图。
func _await_templates() -> void:
	for _i: int in range(600):
		if _template(HERO_TEMPLATE) != null and _template(FABAO_ID) != null \
				and _template(REDUCE_ID) != null:
			return
		await get_tree().process_frame
	push_warning("[shot-stat] 卡牌模板未就绪——加成与减伤都会算成 0")


## 造三个卡实例并塞进 GSM 收藏。[br]
## [br][b]为什么要塞收藏[/b]：[code]CardSystem.get_template_by_instance_id[/code]
## 只认场上角色与 GSM 收藏两处——不塞的话取数入口查不到模板，
## 卡面既没有名字也没有立绘。本工具跑完即退出进程，不写存档。
func _make_instances() -> void:
	_hero_instance = _create(&"lin_yuan")
	_fabao_instance = _create(FABAO_ID)
	_reduce_instance = _create(REDUCE_ID)
	print("[shot-stat] 卡实例 角色=%d 法宝=%d 减伤=%d"
			% [_hero_instance, _fabao_instance, _reduce_instance])


func _create(p_template_id: StringName) -> int:
	var inst: Variant = _autoload(&"CardSystem").call(&"create_instance", p_template_id)
	if inst == null:
		push_error("[shot-stat] 造卡失败：%s" % p_template_id)
		return -1
	var cid: int = int(inst.get(&"card_instance_id"))
	GameStateManager.collection["owned_cards"].append({
		"card_instance_id": cid, "template_id": str(p_template_id), "level": 1,
		"inscriptions": [], "breakthrough_layers": 0, "binding_target_id": &"",
		"acquired_chapter": 0, "acquired_event_id": &"", "acquired_method": 0,
	})
	return cid


## 往绑定表里真绑一件，并[b]立刻重下发一次卡面[/b]（这正是本轮第 1 条的修复）。[br]
## [br][b]为什么刷新的调用点在这里[/b]：生产里它由
## [code]combat_scene_interaction._on_equip_committed[/code] 触发；本工具不挂场景，
## 手工走这一个信号之后的那一步——[b]但被调的是生产代码本身[/b]（[method
## ActorStageRoster.refresh_bindings]），不是测试里另写的一段下发逻辑。
func _bind(p_template_id: StringName, p_instance: int, p_slot: int,
		p_label: String) -> void:
	var manager: Node = _autoload(&"BindingManager")
	if manager == null:
		push_error("[shot-stat] 无 BindingManager——加成会算成 0")
		return
	manager.call(&"cache_slot_limits", GameStateManager.RealmLevel.GOLDEN_CORE)
	var result: Dictionary = manager.call(&"bind_card", p_instance, p_template_id,
			HERO_ID, p_slot, &"", &"lin_yuan")
	print("[shot-stat] 装上%s：success=%s reason=%s"
			% [p_label, str(result.get("success")), str(result.get("reason", ""))])
	var refreshed: int = int(roster.call(&"refresh_bindings"))
	print("[shot-stat] 装后刷新了 %d 张卡" % refreshed)


# ═══════════════════════════════════════════════════════════════════════════════
# 通用工具
# ═══════════════════════════════════════════════════════════════════════════════

func _template(p_id: StringName) -> Variant:
	var cards: Node = _autoload(&"CardSystem")
	if cards == null or not cards.has_method(&"get_template"):
		return null
	return cards.call(&"get_template", p_id)


func _begin_holder() -> void:
	_force_window_size(1920, 1080)
	_holder = Control.new()
	_holder.name = "CardStatShotHolder"
	_holder.size = Vector2(1920, 1080)
	add_child(_holder)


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


func _settle(p_frames: int) -> void:
	for _i: int in range(maxi(p_frames, 1)):
		await get_tree().process_frame
	await RenderingServer.frame_post_draw


func _capture(p_name: String) -> void:
	var image: Image = get_tree().root.get_texture().get_image()
	var path: String = OUT_DIR + p_name + ".png"
	var err: int = image.save_png(path)
	print("[shot-stat] %s -> %s (%dx%d, err=%d)"
			% [p_name, path, image.get_width(), image.get_height(), err])

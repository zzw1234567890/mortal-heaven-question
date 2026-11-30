class_name ActorStageRoster
extends RefCounted
## ActorStageRoster —— 战场角色卡的节点表与建卡（DEBT-CUI-007-2 同类拆分）。
##
## [b]职责[/b]：持有「角色 ID → 角色卡节点」与左右两行数组——建卡（初始 HP/ATK
## 快照）、注册进反馈编排器、阵亡摘除、清场、命中测试。[br]
## [br][b]为什么单独成文件[/b]：[code]combat_actor_stage.gd[/code] 加上「当前操作角色 /
## 手牌快照 / 出牌门面」后超过单文件 300 行软上限；节点表与建卡是独立的一摊事，
## 与信号订阅、施法者状态无关。[br]
## [br][b]零状态所有权[/b]（ADR-0031 §2）：[member cards] 是 UI 节点表，不是游戏状态
## 副本；HP/ATK 建卡瞬间经取数入口现读一次。[br][b]零轮询[/b]：全部由装配台显式驱动。
##
## 来源: combat-ui-layout Story 002、ADR-0031、DEBT-CUI-007-2。

## 角色卡脚本（按需 new——同 CombatLayout 的组件装配先例）。
const CardScript: GDScript = preload("res://src/ui/combat/layout/character_status_card.gd")
## 立绘解析（同一套归一索引，身份页与战斗卡共用）。
const PortraitScript: GDScript = preload("res://src/ui/identity_select/identity_portrait_resolver.gd")

## 角色 ID → 卡节点（UI 节点表）。
var cards: Dictionary = {}
## 敌方卡（按建卡顺序——命中测试的逆序依据）。
var enemy_cards: Array[Control] = []
## 我方卡（按建卡顺序）。
var ally_cards: Array[Control] = []

## 取数入口（HP/ATK/名册——装配台注入）。
var _reader: RefCounted = null
## 反馈编排器（可空——为空时只建卡不注册）。
var _coordinator: Control = null


## 构造——注入取数入口。
func _init(p_reader: RefCounted) -> void:
	_reader = p_reader


## 绑定反馈编排器（已建卡补注册）。
func bind_coordinator(p_coordinator: Control) -> void:
	_coordinator = p_coordinator
	for character_id: int in cards.keys():
		_register(character_id)


## 单侧建卡（entries 形状：[code][{character_id, is_front}][/code]）。
func build_side(p_entries: Variant, p_container: Control,
		p_bucket: Array[Control]) -> void:
	if not (p_entries is Array) or p_container == null:
		return
	for entry: Variant in p_entries:
		if not (entry is Dictionary):
			continue
		var character_id: int = int((entry as Dictionary).get("character_id", -1))
		if character_id < 0:
			continue
		var card: Control = _spawn(character_id,
				bool((entry as Dictionary).get("is_front", true)), p_container)
		if card != null:
			p_bucket.append(card)


## 清空全部卡（先注销再释放——防编排器持悬空引用）。
func clear() -> void:
	for character_id: int in cards.keys():
		if _coordinator != null and _coordinator.has_method(&"unregister_card"):
			_coordinator.call(&"unregister_card", character_id)
		var card: Control = cards[character_id] as Control
		if card != null and is_instance_valid(card):
			if card.get_parent() != null:
				card.get_parent().remove_child(card)
			card.queue_free()
	cards.clear()
	ally_cards.clear()
	enemy_cards.clear()


## 阵亡摘除——从节点表与两行数组里移除（卡节点本身由编排器做淡出）。[br]
## [b]返回[/b]: 该角色是否曾在本表里。
func forget(p_character_id: int) -> bool:
	if not cards.has(p_character_id):
		return false
	var card: Variant = cards[p_character_id]
	cards.erase(p_character_id)
	for bucket: Array in [ally_cards, enemy_cards]:
		for i: int in range(bucket.size() - 1, -1, -1):
			var entry: Variant = bucket[i]
			if entry == card or entry == null or not is_instance_valid(entry):
				bucket.remove_at(i)
	return true


## 查询角色卡（已释放返回 null——防调用方拿悬空引用）。
func get_card(p_character_id: int) -> Control:
	var card: Variant = cards.get(p_character_id)
	if card == null or not is_instance_valid(card):
		return null
	if not (card is Control):
		return null
	return card


## 重读全部在场角色的数值与绑定计数并写回卡面（装佩 / 卸下之后调用）。[br]
## [br][b]为什么整表刷而不是只刷那一个角色[/b]：层数不多（上限两侧各若干），
## 而绑定表是 Autoload——卸下的卡可能落到别的角色身上、叠层数也会变；
## 逐个精算「谁变了」不值这个复杂度，漏刷的代价却是玩家看到卡面与绑定不一致。[br]
## [br][b]数值（HP / ATK）与计数一起下发[/b]：平加成经
## [code]CombatRosterState.get_atk[/code] 计入结算，而卡面上的那个数字此前只在建卡
## 时读过一次——装上一件 +3 的法宝后浮窗与伤害都变了、卡面纹丝不动
## （老板 2026-11-30：「角色卡上显示的生命值 / 攻击力没有跟着变」）。
## 两样必须同一次下发：分两处各写一遍，将来加一项数值时总有一处忘记跟着改。[br]
## [br][b]取数仍走取数入口[/b]（[code]hp[/code] / [code]attack[/code] /
## [code]binding_counts[/code]）——本类不直接读战斗 / 绑定系统，与建卡时同一条链路
## （零状态所有权，ADR-0031 §2）。[br]
## [b]返回[/b]: 刷新的卡数（取数入口不可用时为 0）。
func refresh_bindings() -> int:
	if _reader == null:
		return 0
	var refreshed: int = 0
	for character_id: int in cards.keys():
		var card: Control = get_card(character_id)
		if card == null:
			continue
		_apply_stats(card, character_id)
		if _reader.has_method(&"binding_counts"):
			var bindings: Dictionary = _reader.call(&"binding_counts", character_id)
			card.call(&"set_bindings", int(bindings.get("gongfa", 0)),
					int(bindings.get("fabao", 0)))
		_apply_slot_cards(card, character_id)
		refreshed += 1
	return refreshed


## 已建卡数量（两侧合计）。
func count() -> int:
	return cards.size()


## 命中测试——全局坐标下的敌方角色 ID；无命中 -1。
func enemy_at(p_global_pos: Vector2) -> int:
	return _hit(enemy_cards, p_global_pos)


## 命中测试——全局坐标下的我方角色 ID；无命中 -1。
func ally_at(p_global_pos: Vector2) -> int:
	return _hit(ally_cards, p_global_pos)


## 某角色卡的全局矩形（拖拽落点高亮用；无卡 / 未建卡返回空矩形）。[br]
## [br][b]为什么由节点表回答「我在哪」[/b]：角色卡的位置是排布算出来的，只有
## 持有节点的这一层知道；让战场层各自算一遍会与真实布局漂移（高亮框套歪）。[br]
## [br][b]空矩形 = 不高亮[/b]：调用方（[code]CombatDragVisual[/code]）据此撤掉高亮，
## 与「落点无效」是同一个视觉后果——本来也不该有框。
func target_rect(p_character_id: int) -> Rect2:
	var card: Control = get_card(p_character_id)
	if card == null:
		return Rect2()
	return card.get_global_rect()


# === 内部 =====================================================================

## 建一张卡：初始渲染快照（HP/ATK）+ 注册。
func _spawn(p_character_id: int, p_is_front: bool, p_container: Control) -> Control:
	var card: Control = CardScript.new()
	card.name = "ActorCard%d" % p_character_id
	p_container.add_child(card)
	# 非容器父节点不会自动撑开子节点——显式落到最小尺寸（120×168 基准），
	# 否则排布与飘字起点都会按 0×0 计算。
	card.size = card.custom_minimum_size
	cards[p_character_id] = card
	card.call(&"set_front_row", p_is_front)
	_apply_stats(card, p_character_id)
	# 显示名：敌方此前只有头像，玩家分不清同色敌人谁是谁——名与 HP 条绑在一张卡上，
	# 玩家才能读懂「这条血是谁的」。解析口径由取数入口转发（播报与卡面同源）；
	# 取数入口是旧版（无 display_name）时静默跳过——名牌留空，血量照常显示。
	if _reader.has_method(&"display_name"):
		card.call(&"apply_name", str(_reader.call(&"display_name", p_character_id)))
	# 立绘：角色卡上阵后要看得见人（老板 2026-11-28 反馈「角色卡上阵后也要展示图片」）。
	# 卡种 ID → 立绘走 IdentityPortraitResolver 的归一索引（资产名与 card_id 不逐字相等）；
	# 查不到就保持 null，卡面画占位色块，不抛错。
	if _reader.has_method(&"card_id"):
		var portrait_card_id: String = str(_reader.call(&"card_id", p_character_id))
		if not portrait_card_id.is_empty():
			card.set(&"portrait", PortraitScript.portrait_for(portrait_card_id))
	# 功法 / 法宝栏计数（L2 侧栏）。绑定系统缺失时是 0，卡面画空槽。
	if _reader.has_method(&"binding_counts"):
		var bindings: Dictionary = _reader.call(&"binding_counts", p_character_id)
		card.call(&"set_bindings", int(bindings.get("gongfa", 0)),
				int(bindings.get("fabao", 0)))
	_apply_slot_cards(card, p_character_id)
	_register(p_character_id)
	return card


## 把 HP / ATK 现读到的那两个数写到卡上（建卡与装佩刷新共用这一处）。[br]
## [br][b]为什么与建卡同一段[/b]：建卡那次也要「HP 优先读战斗系统，读不到再回退
## 模板 / 条目 max_hp」——刷新的取数口径若另写一遍，装上法宝后卡面走的会是另一套
## （少了回退或多了臆造），两条路的数字迟早分叉。[br]
## [br][b]值没变就不写[/b]：卡上的 [code]apply_hp[/code] 每次都 kill 重建 HP 过渡
## Tween（批量伤害免抖条款）——装一件与血量无关的法宝不该让正在跑的血条动画
## 从头来一遍。数值未变时一个字都不动，视觉完全静止。[br]
## [br][b]取数入口缺席时静默跳过[/b]（旧桩只有名册方法）：卡保持建卡时的初值，
## 不抛错、不写 0。
func _apply_stats(p_card: Control, p_character_id: int) -> void:
	if _reader == null:
		return
	if _reader.has_method(&"attack"):
		var atk: int = int(_reader.call(&"attack", p_character_id))
		if int(p_card.get(&"atk_value")) != atk:
			p_card.call(&"apply_atk", atk)
	if not _reader.has_method(&"hp"):
		return
	# HP 优先读战斗系统（开战已种子），读不到再回退模板 / 条目 max_hp，
	# 避免首帧「0/0 等刷新」的闪烁。
	var hp: Dictionary = _reader.call(&"hp", p_character_id)
	var current: int = int(hp.get("current", 0))
	var max_hp: int = int(hp.get("max", 0))
	if max_hp <= 0 and _reader.has_method(&"base_hp"):
		max_hp = int(_reader.call(&"base_hp", p_character_id))
		current = maxi(current, max_hp)
	if int(p_card.get(&"current_hp")) == current \
			and int(p_card.get(&"max_hp")) == max_hp:
		return
	p_card.call(&"apply_hp", current, max_hp)


## 把「每一格装的是哪张卡」写到卡上（卡面据此为每格画各自的插画）。[br]
## [br][b]取数走取数入口[/b]（[code]binding_slot_cards[/code]）——本类不直接读
## 绑定系统（零状态所有权，ADR-0031 §2），与计数是同一条链路。[br]
## [br][b]取数入口不提供时的降级[/b]：什么都不写，卡面的卡种数组保持空 ——
## 画笔退回占位图标（[code]画不出是哪张 ≠ 那一格是空的[/code]：计数照旧来自
## [method refresh_bindings]，槽位个数不受影响）。[br]
## [br][b]为什么建卡与刷新共用本方法[/b]：卡种数组与计数必须同一次下发——
## 分两处各写一遍，将来加一格槽位时总有一处忘记跟着改（症状是「装了却不显示图」）。
func _apply_slot_cards(p_card: Control, p_character_id: int) -> void:
	if _reader == null or not _reader.has_method(&"binding_slot_cards"):
		return
	var slot_cards: Variant = _reader.call(&"binding_slot_cards", p_character_id)
	if not (slot_cards is Dictionary):
		return
	var map: Dictionary = slot_cards
	p_card.call(&"set_binding_cards", map.get("gongfa", []), map.get("fabao", []))


## 注册到反馈编排器（编排器未注入时静默跳过——建卡仍可独立测试）。
func _register(p_character_id: int) -> void:
	if _coordinator == null or not _coordinator.has_method(&"register_card"):
		return
	_coordinator.call(&"register_card", p_character_id, cards.get(p_character_id))


## 逆序命中（视觉上层优先——重叠时玩家点到的是上面那张）。
func _hit(p_row: Array[Control], p_global_pos: Vector2) -> int:
	for i: int in range(p_row.size() - 1, -1, -1):
		var card: Control = p_row[i]
		if not is_instance_valid(card):
			continue
		if card.get_global_rect().has_point(p_global_pos):
			return _id_of(card)
	return -1


## 卡节点 → 角色 ID（查不到 -1）。
func _id_of(p_card: Control) -> int:
	for character_id: int in cards.keys():
		if cards[character_id] == p_card:
			return character_id
	return -1

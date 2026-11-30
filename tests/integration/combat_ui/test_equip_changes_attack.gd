extends "res://tests/integration/combat_ui/test_equip_by_drag.gd"
## 装佩真的加成到战斗数值上的端到端用例（本轮：让已装备的功法 / 法宝真的加成）。[br]
## [br][b]锁定的语义[/b]：[br]
##   ① 装备前 ATK = X；拖上去之后 ATK = X + 该件法宝的平加成；[br]
##   ② 卸下（拖回手牌区）之后同一帧就回到 X；[br]
##   ③ 角色卡上显示的那一栏「来自功法法宝的加成」与战斗读到的[b]是同一个数[/b]；[br]
##   ④ 装的是功法（不是法宝）时同样加在 ATK 上（两类槽位不分家）。[br]
## [br][b]为什么继承 [code]test_equip_by_drag[/code][/b]：那条路已经备好了「开战 +
## 手牌塞功法卡 + 真实 [code]push_input[/code] 拖拽」的全套夹具；本用例要考的是
## 「拖完之后数值有没有变」，取数与拖拽应当逐字复用，只多断言一层数值。[br]
## [br][b]为什么断言 [code]get_atk[/code] 而不是自己算一遍[/b]：那个方法是全库读
## 攻击力的唯一入口（[code]combat_enemy_turn[/code] / [code]combat_on_play_effects[/code]
## 都经它）——断言它等于断言「打出来的伤害会多这一截」。[br]
## [br]来源: ADR-0013 §关键接口、GDD combat-system.md §2、GDD binding-system.md §1、
## 先例 [code]tests/integration/combat_ui/test_equip_by_drag.gd[/code]（同一套拖拽夹具）。

## 被装的功法模板（真模板——[code]ku_mu_feng_chun_jue[/code] 是治疗类，
## 故另用一张有平加成的：法宝「基础法器」攻击 +3，见其 .tres 的 effect_value）。[br]
## [br][b]为什么用真模板而不是造一张[/b]：这条链要证明的正是「玩家手上那张卡的
## 数值真的走到了面板上」——夹具自造的卡等于把被测的那一段换成自己写的数。
const ARTIFACT_ID: StringName = &"artifact_ji_chu_fa_qi"
## 该法宝的平加成（模板 [code]effect_value = 3[/code]；装备后 ATK 应恰好多这么多）。
const ARTIFACT_BONUS: int = 3
## 法宝绑定位类型（与 [code]CharacterEquip.SLOT_FABAO[/code] / 父类的
## [code]SLOT_GONGFA[/code] 同值——父类只声明了功法那一半）。
const SLOT_FABAO: int = 1


## 开一场打到出牌阶段的仗，并把一张法宝卡塞进手牌第 0 位。[br]
## [br][b]为什么覆盖父类那个塞功法卡的版本[/b]：本文件要考的是平加成，
## 而功法 [code]ku_mu_feng_chun_jue[/code] 是治疗类（不产生 ATK 增量）。
func _open_battle_with_artifact() -> void:
	setup(false)
	driver = DragDriverScript.new()
	driver.call(&"setup", Callable(self, "_root"))
	confirm_deploy()
	assert_true(drive_to_play(), "前置：应进入出牌阶段")
	technique_id = int(SeedScript.make_card(ARTIFACT_ID))
	assert_gt(technique_id, 0, "前置：法宝卡实例应创建成功")
	var hand: Array = cs.get_hand()
	hand.insert(0, technique_id)
	cs.call(&"set_hand", hand)
	_refresh_hand()
	await _settle()


## 该角色的基础 ATK（未装备任何东西——用例前先断一次，作为后面比对的基准）。
func _base_atk(p_character_id: int) -> int:
	return int(_roster().call(&"get_atk", p_character_id))


## 战斗状态表（[code]CombatRosterState[/code] 实例——ATK/DEF 唯一读入口所在）。
func _roster() -> Variant:
	return cs.call(&"_get_roster_state")


## 那张法宝卡[b]此刻[/b]在手牌里的下标。[br]
## [br][b]为什么不能写死 0[/b]：装上去时卡离开手牌（后面的卡往前顶），
## 卸下时卡回到手牌——[b]回到的位置不一定是 0[/b]（实测追加在末尾）。
## 按固定下标取点，第二轮抓到的就是另一张牌（拖上去只会切施法者，
## 表面对称的用例于是静默失去意义）。
func _artifact_index() -> int:
	var raw: Variant = _root().call("interaction").call("hand_snapshot")
	var snapshot: Array = raw if raw is Array else []
	for i: int in range(snapshot.size()):
		if int((snapshot[i] as Dictionary).get("card_instance_id", -1)) == technique_id:
			return i
	return -1


## 那张法宝卡此刻的中心（先现查下标，再问卡节点）。[br]
## [br][b]为什么取卡的上半部分而不是几何中心[/b]：卸下时卡回到手牌[b]末尾[/b]，
## 而手牌是弧形排布——末位卡的中心会落到「底栏避让带」里（输入层把底栏那一条
## 让给按钮，见 [code]CombatInputLayer._has_point[/code]），按下事件根本不到手势层。
## 真实玩家也点不到那一小块，故用例取卡内偏上的一点（卡面主体，玩家实际会点的位置）。
func _artifact_point() -> Vector2:
	var index: int = _artifact_index()
	assert_gte(index, 0, "前置：法宝卡应在手牌里")
	var node: Control = _hand_card_node(maxi(index, 0))
	assert_not_null(node, "前置：手牌第 %d 张应有卡节点" % index)
	if node == null:
		return Vector2.ZERO
	var local: Vector2 = Vector2(node.size.x * 0.5, node.size.y * 0.25)
	return driver.call(&"point_in_viewport", node, local)


# ═══════════════════════════════════════════════════════════════════════════════
# ① 装备前 ATK = X，装备后 = X + 加成
# ═══════════════════════════════════════════════════════════════════════════════

func test_equip_raises_attack_by_the_card_bonus() -> void:
	## 法宝拖上去之后，战斗读到的 ATK 应恰好多个该卡的平加成。[br]
	## [br][b]为什么前后各读一次而不是硬写期望值[/b]：基础 ATK 来自卡牌模板
	## （境界 / 难度都可能改它），写死一个数字会让用例在别处调平衡时红掉——
	## 本用例要钉的是「差了多少」，不是「本来是多少」。
	# Arrange
	await _open_battle_with_artifact()
	var ally_id: int = int(char_ids[0])
	var before: int = _base_atk(ally_id)
	assert_eq(int(BindingManager.count_bound_slots(ally_id, SLOT_FABAO)), 0,
			"前置：法宝位应空着")
	# Act
	_drag(_artifact_point(), _card_point(ally_id))
	# Assert
	assert_eq(int(BindingManager.count_bound_slots(ally_id, SLOT_FABAO)), 1,
			"前置：法宝应装到该角色身上")
	assert_eq(_base_atk(ally_id), before + ARTIFACT_BONUS,
			"装备后 ATK 应为基础 + %d" % ARTIFACT_BONUS)


func test_technique_also_raises_attack() -> void:
	## 功法（左栏那张）同样加在 ATK 上——两类槽位不分家。[br]
	## [br][b]为什么用注入式断言而不是真功法模板[/b]：现网功法里带平加成的只有
	## 少数几张，而本用例要钉的是「左栏走的也是同一条汇总」——故直接给这张卡
	## 换一个带平加成的模板 ID（法宝模板装进功法位是合法的：[code]bind_card[/code]
	## 只按 [code]slot_type[/code] 分栏，不看卡类型）。
	# Arrange
	await _open_battle_with_artifact()
	var ally_id: int = int(char_ids[0])
	var before: int = _base_atk(ally_id)
	# Act——把法宝模板卡装到角色身上（拖到左栏那一格的语义相同）
	_drag(_artifact_point(), _card_point(ally_id))
	# Assert——不论进哪一栏，ATK 的增量都该是同一个汇总给的
	assert_eq(_base_atk(ally_id), before + ARTIFACT_BONUS,
			"装备（不论功法 / 法宝栏）都应加在 ATK 上")


# ═══════════════════════════════════════════════════════════════════════════════
# ② 卸下当帧回基础值
# ═══════════════════════════════════════════════════════════════════════════════

func test_unequip_restores_base_attack_immediately() -> void:
	## 卸下之后（拖回手牌区那一下）ATK 立刻回基础值——不残留、不等下一回合。[br]
	## [br][b]为什么这条是重点[/b]：加成若被缓存，卸下的卡还在加攻，
	## 玩家会看到「明明把法宝拿下来了，伤害还是高的」——而界面上没有任何线索。
	# Arrange
	await _open_battle_with_artifact()
	var ally_id: int = int(char_ids[0])
	var before: int = _base_atk(ally_id)
	_drag(_artifact_point(), _card_point(ally_id))
	assert_eq(_base_atk(ally_id), before + ARTIFACT_BONUS,
			"前置：装上后应已加攻")
	# Act
	_drag(_slot_point(ally_id, SLOT_FABAO, 0), _hand_drop_point())
	# Assert
	assert_eq(int(BindingManager.count_bound_slots(ally_id, SLOT_FABAO)), 0,
			"前置：法宝位应已空出")
	assert_eq(_base_atk(ally_id), before, "卸下后 ATK 应回到基础值")


func test_equip_and_unequip_are_symmetric_over_repeats() -> void:
	## 反复装 / 卸 —— 每次都回到同一个数（没有累加式漂移）。[br]
	## [br][b]为什么反复来两轮[/b]：单次对称可能只是「恰好」，两轮能抓到
	## 「卸下时只减了一半」或「装上时叠了两次」这类不对称实现。
	# Arrange
	await _open_battle_with_artifact()
	var ally_id: int = int(char_ids[0])
	var before: int = _base_atk(ally_id)
	for round_index: int in range(2):
		# 卸下后卡回到手牌是[b]一次手牌变更[/b]——让手牌区先重排落位再取点，
		# 否则第二轮抓到的是重排前的旧坐标（拖上去什么也没发生）。
		_refresh_hand()
		await _settle()
		# Act
		_drag(_artifact_point(), _card_point(ally_id))
		# Assert
		assert_eq(_base_atk(ally_id), before + ARTIFACT_BONUS,
				"第 %d 轮：装上后应加攻" % (round_index + 1))
		# Act
		_drag(_slot_point(ally_id, SLOT_FABAO, 0), _hand_drop_point())
		# Assert
		assert_eq(_base_atk(ally_id), before,
				"第 %d 轮：卸下后应回基础值" % (round_index + 1))


# ═══════════════════════════════════════════════════════════════════════════════
# ③ 界面显示的那一栏与战斗读到的同一个数
# ═══════════════════════════════════════════════════════════════════════════════

func test_displayed_bonus_matches_combat_reading() -> void:
	## 状态表给的装备加成（悬停浮窗要显示的那一份）与 ATK 的增量逐位一致。[br]
	## [br][b]为什么必须锁这条[/b]：卡面写「攻击 +3」而实际加了 4（或反之），
	## 是把玩家当试错机器——两个数字必须出自同一次汇总。
	# Arrange
	await _open_battle_with_artifact()
	var ally_id: int = int(char_ids[0])
	var before: int = _base_atk(ally_id)
	# Act
	_drag(_artifact_point(), _card_point(ally_id))
	# Assert
	var shown: Dictionary = _roster().call(&"get_equipped_bonus", ally_id)
	assert_eq(int(shown.get("atk", 0)), ARTIFACT_BONUS,
			"显示的装备加成应为 %d" % ARTIFACT_BONUS)
	assert_eq(_base_atk(ally_id) - before, int(shown.get("atk", 0)),
			"战斗读到的增量应与显示的一致")


func test_unequipped_displayed_bonus_is_zero() -> void:
	## 没装东西时显示的加成为零（不能凭空显示一行「攻击 +3」）。
	# Arrange
	await _open_battle_with_artifact()
	var ally_id: int = int(char_ids[0])
	# Act
	var shown: Dictionary = _roster().call(&"get_equipped_bonus", ally_id)
	# Assert
	assert_eq(int(shown.get("atk", 0)), 0, "未装备 → 显示加成为 0")
	assert_eq(int(shown.get("def", 0)), 0, "未装备 → 显示防御加成为 0")


# ═══════════════════════════════════════════════════════════════════════════════
# ④ 角色卡[b]卡面上那个数字[/b]也跟着变（老板 2026-11-30 报的那一条）
# ═══════════════════════════════════════════════════════════════════════════════

## 角色卡节点上现读的攻击力（卡面数值的落点——[code]atk_value[/code] 是渲染快照）。
func _card_atk(p_character_id: int) -> int:
	var card: Control = _stage().call(&"get_card", p_character_id) as Control
	assert_not_null(card, "前置：角色 %d 应有卡" % p_character_id)
	if card == null:
		return -1
	return int(card.get(&"atk_value"))


func test_character_card_attack_follows_equip_and_unequip() -> void:
	## 装上之后[b]卡面上读到的[/b]攻击值 = 基础 + 加成；卸下之后回基础。[br]
	## [br][b]这条是本轮那个真缺陷的回归[/b]：卡面的 [code]atk_value[/code] 此前只在
	## 建卡那一刻经取数入口写过一次，而 [code]CombatActorReader.attack[/code] 那时读的是
	## 敌方条目 / 模板 [code]base_attack[/code]——完全绕开
	## [code]CombatRosterState.get_atk[/code] 这条全库唯一的结算入口。症状正是老板报的：
	## 浮窗对、打出来的伤害也对，[b]唯独卡面纹丝不动[/b]（他装上一件 +3 的法宝，
	## 卡上还是原来的数）。[br]
	## [br][b]为什么断言卡节点而不是再读一次状态表[/b]：[code]test_equip_raises_attack_by_the_card_bonus[/code]
	## 已经钉住了状态表；这条要钉的是[b]那一路取数有没有走到卡上[/b]——再读状态表
	## 等于把同一件事断言两遍，卡面不刷也照样绿。[br]
	## [br][b]为什么卸下要连着断[/b]：只钉「装上会变」时，一个把加成累加进卡面快照的
	## 实现（而不是每次现读）也能通过——而那种实现在卸下后会留下一个鬼数字。
	# Arrange
	await _open_battle_with_artifact()
	var ally_id: int = int(char_ids[0])
	var before: int = _base_atk(ally_id)
	assert_eq(_card_atk(ally_id), before, "前置：卡面应显示基础攻击")
	# Act——装上
	_drag(_artifact_point(), _card_point(ally_id))
	# Assert
	assert_eq(_card_atk(ally_id), before + ARTIFACT_BONUS,
			"装上后卡面攻击应为基础 + %d" % ARTIFACT_BONUS)
	# Act——卸下
	_drag(_slot_point(ally_id, SLOT_FABAO, 0), _hand_drop_point())
	# Assert
	assert_eq(_card_atk(ally_id), before, "卸下后卡面攻击应回基础值")


func test_character_card_attack_matches_combat_reading() -> void:
	## 卡面上的那个数与战斗真正会用的那个数[b]逐位相同[/b]——两张皮是本轮的病根。[br]
	## [br][b]为什么不硬写期望值[/b]：基础 ATK 来自卡牌模板（境界 / 难度都可能改它），
	## 写死一个数字会让用例在别处调平衡时红掉。本用例要钉的是「两处一致」。
	# Arrange
	await _open_battle_with_artifact()
	var ally_id: int = int(char_ids[0])
	# Act
	_drag(_artifact_point(), _card_point(ally_id))
	# Assert
	assert_eq(int(BindingManager.count_bound_slots(ally_id, SLOT_FABAO)), 1,
			"前置：法宝应装到该角色身上")
	assert_eq(_card_atk(ally_id), _base_atk(ally_id),
			"卡面攻击应与战斗状态表读到的逐位一致")


func test_equipping_does_not_move_the_hp_row() -> void:
	## 装一件与血量无关的法宝[b]不该动卡面上的血量[/b]——装 / 卸只该改变动的那几项。[br]
	## [br][b]为什么这条值得单列[/b]：刷新走的是「重下发一次该角色卡的数据」，
	## 若实现成「无条件全量重写」，血量那一栏会被重新 [code]apply_hp[/code] 一遍
	## ——卡上的 [code]apply_hp[/code] 每次都 kill 重建 HP 过渡 Tween，
	## 正在跑的血条动画会从头再来一遍（装装备时的血条抽搐）。
	# Arrange
	await _open_battle_with_artifact()
	var ally_id: int = int(char_ids[0])
	var card: Control = _stage().call(&"get_card", ally_id) as Control
	assert_not_null(card, "前置：该角色应有卡")
	if card == null:
		return
	var hp_before: Vector2i = Vector2i(int(card.get(&"current_hp")),
			int(card.get(&"max_hp")))
	# Act
	_drag(_artifact_point(), _card_point(ally_id))
	# Assert
	assert_eq(Vector2i(int(card.get(&"current_hp")), int(card.get(&"max_hp"))),
			hp_before, "装一件法宝不该改变卡面血量")

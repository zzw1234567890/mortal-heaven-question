extends "res://tests/unit/inventory/character_equip_fixture.gd"
## CharacterEquip 单元测试（一）：装佩成功路径、槽位与类型判定。[br]
## [br][b]装置见 [character_equip_fixture.gd][/b]；拒绝路径与中文文案的用例在
## [code]test_character_equip_refusal.gd[/code]（两个文件共用装置，各自回 300 行内）。[br]
##
## 覆盖需求 1（角色面板的功法/法宝栏 → 拖到角色卡 = 装到该角色槽位，经 BindingManager
## 公开接口、不直接改存档）与需求 2（已装备可卸载）的执行侧。
##
## 来源: 本轮任务书第 1-2 条、ADR-0013 §关键接口、GDD binding-system.md §1。


# ═══════════════════════════════════════════════════════════════════════════════
# 类型 → 槽位映射（纯函数——面板与结算层共用的那一份）
# ═══════════════════════════════════════════════════════════════════════════════

func test_slot_mapping_covers_technique_and_artifact_only() -> void:
	## 功法进功法位、法宝进法宝位；其余类型没有槽位（返回 -1，不是「默认功法位」）。
	assert_eq(EquipScript.slot_type_of(CARD_TYPE_TECHNIQUE), SLOT_GONGFA, "功法 → 功法位")
	assert_eq(EquipScript.slot_type_of(CARD_TYPE_ARTIFACT), SLOT_FABAO, "法宝 → 法宝位")
	for other: int in [CARD_TYPE_CHARACTER, CARD_TYPE_PILL, 3, 5, -1]:
		assert_eq(EquipScript.slot_type_of(other), -1,
				"类型 %d 不该有槽位" % other)
		assert_false(EquipScript.is_equippable(other), "类型 %d 不可装佩" % other)


func test_slot_name_is_chinese_and_unknown_is_empty() -> void:
	## 槽位中文名是界面与文案共用的那一份；未登记返回空串（不臆造词条）。
	assert_eq(EquipScript.slot_name(SLOT_GONGFA), "功法", "功法位中文名")
	assert_eq(EquipScript.slot_name(SLOT_FABAO), "法宝", "法宝位中文名")
	assert_eq(EquipScript.slot_name(9), "", "未登记的槽位没有名字")


# ═══════════════════════════════════════════════════════════════════════════════
# 装佩成功
# ═══════════════════════════════════════════════════════════════════════════════

func test_equip_technique_binds_through_the_public_api() -> void:
	## 装一门功法：走 [code]bind_card[/code] 公开面，写入落在桩的绑定表上，
	## 且中文结果句里同时有物品名、角色名与槽位名（玩家据此确认装到了哪）。
	# Arrange
	add_item_template("tech_qing_feng", "清风剑诀", CARD_TYPE_TECHNIQUE)
	set_slot_limit(SLOT_GONGFA, 2)
	# Act
	var result: Dictionary = equip.call(&"equip",
			entry("tech_qing_feng", [501], CARD_TYPE_TECHNIQUE, "清风剑诀"), CHAR_A)
	# Assert
	assert_true(bool(result["ok"]), "装佩应成功")
	assert_true(bool(result["changed"]), "绑定表应真的动了")
	assert_eq(binding.bindings.size(), 1, "恰一条绑定")
	var record: Dictionary = binding.bindings.values()[0]
	assert_eq(int(record["bound_character_id"]), CHAR_A, "绑到指定的那位")
	assert_eq(int(record["slot_type"]), SLOT_GONGFA, "进了功法位")
	assert_eq(int(record["card_instance_id"]), 501, "绑的是那个实例")
	var message: String = str(result["message"])
	assert_true(message.contains("清风剑诀"), "文案含物品名: %s" % message)
	assert_true(message.contains("林渊"), "文案含角色名: %s" % message)
	assert_true(message.contains("功法位"), "文案含槽位名: %s" % message)


func test_equip_artifact_goes_to_fabao_slot() -> void:
	## 法宝进法宝位——类型 → 槽位这条映射在真实调用里也成立（不是只有纯函数对）。
	# Arrange
	add_item_template("artifact_yu_jian", "御剑符", CARD_TYPE_ARTIFACT)
	set_slot_limit(SLOT_FABAO, 2)
	# Act
	var result: Dictionary = equip.call(&"equip",
			entry("artifact_yu_jian", [601], CARD_TYPE_ARTIFACT), CHAR_B)
	# Assert
	assert_true(bool(result["ok"]), "装佩应成功")
	var record: Dictionary = binding.bindings.values()[0]
	assert_eq(int(record["slot_type"]), SLOT_FABAO, "进了法宝位")
	assert_true(str(result["message"]).contains("法宝位"), "文案说清是哪个位")


func test_equip_caches_slot_limits_before_binding() -> void:
	## 装佩前按当前境界补一次槽位上限缓存。[br]
	## [br][b]为什么这条必须锁住[/b]：不补缓存时 [code]BindingManager[/code] 会退回
	## [code]DEFAULT_SLOT_LIMIT = 1[/code]——境界 5 该有 3 个功法位却只能装 1 个，
	## 且界面上没有任何线索说明为什么第二个装不上。
	# Arrange
	add_item_template("tech_a", "甲诀", CARD_TYPE_TECHNIQUE)
	# Act
	equip.call(&"equip", entry("tech_a", [502]), CHAR_A)
	# Assert
	assert_eq(binding.cache_calls, 1, "装佩前应补一次上限缓存")
	assert_eq(int(gsm.player.get("realm", 0)), 5, "缓存读的是当前境界")


func test_equip_same_template_stacks_until_limit() -> void:
	## 同名功法再装一张：走 [code]stack_card[/code]（递增叠层，不占新槽位）。[br]
	## [br][b]本条锁的是「问对了问题」[/b]：叠层的判据在绑定系统，本模块只需在
	## [code]can_bind[/code] 说 [code]can_stack[/code] 时走叠层而不是报槽满。
	# Arrange
	add_item_template("tech_a", "甲诀", CARD_TYPE_TECHNIQUE, 3, 3)
	# Act
	equip.call(&"equip", entry("tech_a", [502]), CHAR_A)
	var second: Dictionary = equip.call(&"equip", entry("tech_a", [503]), CHAR_A)
	# Assert
	assert_true(bool(second["ok"]), "第二张应叠上去")
	assert_eq(binding.bindings.size(), 1, "仍是同一条绑定（未占新槽位）")
	var record: Dictionary = binding.bindings.values()[0]
	assert_eq(int(record["stack_count"]), 2, "叠到 2 张")
	assert_true(str(second["message"]).contains("2"), "文案报出叠后张数")


func test_equip_picks_an_instance_that_is_not_bound_yet() -> void:
	## 同名两张、其中一张已装在别人身上 → 装的是[b]空闲的那一张[/b]。[br]
	## [br][b]为什么必须挑[/b]：列表把同名合并成一行「名称 ×2」，直接取首张会撞上
	## 绑定系统的 [code]card_already_bound[/code]——玩家的观感是「明明还有一张却装不上」。
	# Arrange
	add_item_template("tech_a", "甲诀", CARD_TYPE_TECHNIQUE)
	set_slot_limit(SLOT_GONGFA, 3)
	binding.by_card[502] = CHAR_B
	binding.bindings[91] = {"binding_id": 91, "card_instance_id": 502,
			"card_template_id": "tech_a", "bound_character_id": CHAR_B,
			"slot_type": SLOT_GONGFA, "slot_index": 0, "stack_count": 1,
			"stack_slots": [502], "card_name": "", "card_rarity": 0}
	# Act
	var result: Dictionary = equip.call(&"equip", entry("tech_a", [502, 503]), CHAR_A)
	# Assert
	assert_true(bool(result["ok"]), "应装成功")
	var record: Dictionary = binding.bindings[binding.next_id - 1]
	assert_eq(int(record["card_instance_id"]), 503, "装的是未被绑走的那一张")
	assert_eq(int(binding.get_character_by_card(502)), CHAR_B, "原来的绑定未被动过")


# ═══════════════════════════════════════════════════════════════════════════════
# 卸下（需求 2：已装备的可以卸回）
# ═══════════════════════════════════════════════════════════════════════════════

func test_unequip_removes_the_binding_and_returns_the_card() -> void:
	## 卸下：调 [code]remove_binding[/code]（[b]不是[/b]覆盖路径），实例退回「未绑定」，
	## 中文结果句说清卸了什么、从谁身上、哪个位空出来了。
	# Arrange
	add_item_template("tech_a", "甲诀", CARD_TYPE_TECHNIQUE)
	equip.call(&"equip", entry("tech_a", [502]), CHAR_A)
	var binding_id: int = int(binding.bindings.keys()[0])
	# Act
	var result: Dictionary = equip.call(&"unequip", binding_id)
	# Assert
	assert_true(bool(result["ok"]), "卸下应成功")
	assert_true(bool(result["changed"]), "绑定表应真的动了")
	assert_eq(binding.removals, [binding_id], "走的是 remove_binding")
	assert_eq(binding.bindings.size(), 0, "绑定已清")
	assert_eq(int(binding.get_character_by_card(502)), -1, "卡回到未绑定状态")
	var message: String = str(result["message"])
	assert_true(message.contains("甲诀"), "文案含物品名: %s" % message)
	assert_true(message.contains("林渊"), "文案含角色名: %s" % message)
	assert_true(message.contains("行囊"), "文案说明回到了行囊: %s" % message)


func test_unequip_does_not_discard_the_card() -> void:
	## 卸下[b]不把卡推进弃牌堆[/b]——本模块刻意不用会触发
	## [code]card_discard_cb[/code] 的覆盖路径（用错了卡就永久少一张）。[br]
	## [br][b]断言「覆盖路径一次都没被走过」[/b]：真实实现里只有覆盖会弃牌，
	## 于是「没有覆盖调用」等价于「没有弃牌」——比去桩里模拟弃牌回调更贴近真实。
	# Arrange
	add_item_template("tech_a", "甲诀", CARD_TYPE_TECHNIQUE)
	equip.call(&"equip", entry("tech_a", [502]), CHAR_A)
	# Act
	equip.call(&"unequip", int(binding.bindings.keys()[0]))
	# Assert
	assert_eq(binding.overwrites, [], "卸下不应走覆盖路径（那会弃掉卡）")
	assert_eq(binding.removals.size(), 1, "只调了一次移除")
	assert_eq(int(binding.get_character_by_card(502)), -1, "卡回到了行囊侧（未绑定）")

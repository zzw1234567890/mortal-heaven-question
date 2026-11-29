extends "res://tests/unit/inventory/character_equip_fixture.gd"
## CharacterEquip 单元测试（二）：拒绝路径与中文文案。[br]
## [br][b]装置见 [character_equip_fixture.gd][/b]；成功路径与槽位映射的用例在
## [code]test_character_equip.gd[/code]（两个文件共用装置，各自回 300 行内）。[br]
## [br][b]本文件锁的是需求 2 的后半句[/b]：「槽满 / 类型不匹配必须给出中文原因并拒绝」
## ——拒绝必须是[b]可读的一句中文[/b]，且绑定表一字未动。[br]
##
## 来源: 本轮任务书第 2 条、ADR-0031 §2（拒绝文案由结算层给、界面只显示）。


## 断言「这次调用什么也没动」——拒绝路径的公共检查（每条拒绝用例都该满足）。
func assert_untouched() -> void:
	assert_eq(binding.bindings.size(), 0, "被拒的调用不应建任何绑定")
	assert_eq(binding.by_card.size(), 0, "被拒的调用不应占用任何卡")
	assert_eq(binding.overwrites, [], "被拒的调用不应走覆盖路径")


# ═══════════════════════════════════════════════════════════════════════════════
# 类型不符
# ═══════════════════════════════════════════════════════════════════════════════

func test_pill_entry_is_refused_with_chinese_reason() -> void:
	## 丹药没有功法/法宝位——拒绝并给中文原因（不是静默无反应、也不是崩）。
	# Arrange
	add_item_template("pill_x", "玉灵丹", CARD_TYPE_PILL)
	# Act
	var result: Dictionary = equip.call(&"equip",
			entry("pill_x", [701], CARD_TYPE_PILL, "玉灵丹"), CHAR_A)
	# Assert
	assert_false(bool(result["ok"]), "丹药装不上")
	assert_false(bool(result["changed"]), "changed 应为假")
	assert_eq(str(result["message"]), EquipScript.TEXT_NOT_EQUIPPABLE,
			"用结算层那条统一文案")
	assert_true(str(result["message"]).contains("功法"), "文案说清只能装功法与法宝")
	assert_untouched()


func test_character_entry_is_refused_too() -> void:
	## 角色卡走同一条拒绝路径——一个 [code]slot_type < 0[/code] 判据覆盖全部非装佩类型。
	# Act
	var result: Dictionary = equip.call(&"equip",
			entry("lin_yuan", [702], CARD_TYPE_CHARACTER, "林渊"), CHAR_A)
	# Assert
	assert_false(bool(result["ok"]), "角色卡装不上")
	assert_eq(str(result["message"]), EquipScript.TEXT_NOT_EQUIPPABLE, "同一条文案")
	assert_untouched()


# ═══════════════════════════════════════════════════════════════════════════════
# 槽满
# ═══════════════════════════════════════════════════════════════════════════════

func test_full_slot_is_refused_with_character_and_slot_names() -> void:
	## 槽位已满 → 拒绝，中文原因里[b]既说清是谁的哪个位[/b]，也说了下一步怎么办。[br]
	## [br][b]为什么文案要带角色名与槽位名[/b]：多角色阵容里只说「槽位已满」，
	## 玩家不知道该卸谁身上的哪一件。
	# Arrange
	add_item_template("tech_a", "甲诀", CARD_TYPE_TECHNIQUE)
	add_item_template("tech_b", "乙诀", CARD_TYPE_TECHNIQUE)
	set_slot_limit(SLOT_GONGFA, 1)
	assert_true(bool(equip.call(&"equip", entry("tech_a", [711]), CHAR_A)["ok"]),
			"前置：第一个装得下")
	# Act
	var result: Dictionary = equip.call(&"equip", entry("tech_b", [712]), CHAR_A)
	# Assert
	assert_false(bool(result["ok"]), "第二个应被拒")
	assert_false(bool(result["changed"]), "changed 应为假")
	var message: String = str(result["message"])
	assert_eq(message, EquipScript.TEXT_SLOT_FULL % ["林渊", "功法"],
			"应套用槽满模板")
	assert_true(message.contains("林渊"), "文案含角色名: %s" % message)
	assert_true(message.contains("卸下"), "文案给出下一步动作: %s" % message)
	assert_eq(binding.bindings.size(), 1, "只有原本那一条绑定，未新增")


func test_stack_limit_reached_gets_its_own_message() -> void:
	## 同名叠满（[code]stack_limit_reached[/code]）与「槽位满」是两回事：
	## 前者卸一件同名也未必腾得出位置，故有自己的句子——不套用槽满那句。[br]
	## [br][b]为什么必须是两条文案[/b]：真实场景里前者是「这门口诀我练满了」，
	## 后者是「功法位不够」；给同一句话会让玩家按错误的方式去纠正。
	# Arrange
	add_item_template("tech_a", "甲诀", CARD_TYPE_TECHNIQUE, 3, 1)
	set_slot_limit(SLOT_GONGFA, 3)
	assert_true(bool(equip.call(&"equip",
			entry("tech_a", [721], CARD_TYPE_TECHNIQUE, "甲诀"), CHAR_A)["ok"]),
			"前置：第一张装得上")
	# Act
	var result: Dictionary = equip.call(&"equip",
			entry("tech_a", [722], CARD_TYPE_TECHNIQUE, "甲诀"), CHAR_A)
	# Assert
	assert_false(bool(result["ok"]), "叠满后应被拒")
	assert_eq(str(result["message"]), EquipScript.TEXT_ALREADY_THERE % "甲诀",
			"应给「装不下更多同名」那句")
	assert_ne(str(result["message"]), EquipScript.TEXT_SLOT_FULL % ["林渊", "功法"],
			"不该套用槽满文案")


# ═══════════════════════════════════════════════════════════════════════════════
# 缺失 / 脏数据
# ═══════════════════════════════════════════════════════════════════════════════

func test_entry_without_instance_is_refused() -> void:
	## 条目没有可动的实例（脏存档 / 全被绑走）→ 中文原因，不白建一条空绑定。
	# Arrange
	add_item_template("tech_a", "甲诀", CARD_TYPE_TECHNIQUE)
	# Act
	var result: Dictionary = equip.call(&"equip", entry("tech_a", []), CHAR_A)
	# Assert
	assert_false(bool(result["ok"]), "无实例应被拒")
	assert_eq(str(result["message"]), EquipScript.TEXT_NO_INSTANCE, "给「没有实物」那句")
	assert_untouched()


func test_unknown_template_is_refused() -> void:
	## 模板查不到（脏存档里的老 ID）→ 中文原因；不猜名字、不建绑定。
	# Act
	var result: Dictionary = equip.call(&"equip",
			entry("tech_ghost", [731], CARD_TYPE_TECHNIQUE, "无名诀"), CHAR_A)
	# Assert
	assert_false(bool(result["ok"]), "未知模板应被拒")
	assert_eq(str(result["message"]), EquipScript.TEXT_NO_TEMPLATE, "给「来历不可考」那句")
	assert_untouched()


func test_unknown_character_is_refused() -> void:
	## 目标角色查不到（阵亡清位后残留的行）→ 中文原因，不建绑定。
	# Arrange
	add_item_template("tech_a", "甲诀", CARD_TYPE_TECHNIQUE)
	set_slot_limit(SLOT_GONGFA, 2)
	# Act
	var result: Dictionary = equip.call(&"equip", entry("tech_a", [741]), 99999)
	# Assert
	assert_false(bool(result["ok"]), "查无此人应被拒")
	assert_eq(str(result["message"]), EquipScript.TEXT_NO_CHARACTER, "给「查无此位道友」那句")
	assert_untouched()


## 绑定系统缺席的结算层（覆盖 [code]_resolve_binding_manager[/code] 返回 null 的那种世界）。[br]
## [br][b]为什么不用「注入 null」来构造[/b]：GUT 跑在真实项目里，[code]/root/BindingManager[/code]
## 这个 Autoload 一定注册着——注入 null 只会让它回落到真实的绑定管理器，装佩照常成功，
## 「链路未就绪」那条分支根本走不到（先例：本工程多次记过「测试态下 Autoload 真实注册」
## 这个坑）。覆写解析口是唯一能真正走到该分支的办法。[br]
## [br][b]覆写失效会怎样[/b]：若哪天解析口改名，本类就不再拦得住，真实 Autoload 接手、
## 装佩成功——用例会以「拿到了成功文案」而失败，不会静默通过。
class ManagerlessEquip:
	extends "res://src/feature/inventory/character_equip.gd"

	func _resolve_binding_manager() -> Node:
		return null


func test_missing_binding_manager_degrades_with_message() -> void:
	## 绑定系统不在场（装配点漏接 / Autoload 未注册）→ 明确的「链路未就绪」，
	## 而不是「装上去没反应」。[br]
	## [br][b]为什么这条要单独锁[/b]：装配点漏接依赖不会报错，只会静默失效——
	## 玩家看到的失败形态就是「点了没反应」，界面上没有任何线索（先例见
	## [code]main_menu_overlays.gd[/code] 里那条注记）。
	# Arrange
	var bare: RefCounted = ManagerlessEquip.new(gsm, cards, null)
	add_item_template("tech_a", "甲诀", CARD_TYPE_TECHNIQUE)
	# Act
	var result: Dictionary = bare.call(&"equip", entry("tech_a", [751]), CHAR_A)
	# Assert
	assert_false(bool(result["ok"]), "无绑定系统应被拒")
	assert_false(bool(result["changed"]), "changed 应为假")
	assert_eq(str(result["message"]), EquipScript.TEXT_LINK_MISSING,
			"给「链路未就绪」那句")
	assert_untouched()


func test_binding_manager_falls_back_to_the_autoload_when_not_injected() -> void:
	## 未注入时的回落契约：解析口交回的[b]正是那个 Autoload 节点[/b]。[br]
	## [br][b]为什么值得单测[/b]：装配点漏接依赖本身不报错——回落是唯一的兜底，
	## 一旦这条回落被改坏（比如忘了 [code]_autoload[/code]），生产上就是全程
	## 「链路未就绪」而测试全绿（若只按「注入桩」测的话）。
	# Arrange
	var bare: RefCounted = EquipScript.new(gsm, cards, null)
	# Act
	var resolved: Node = bare.call(&"_resolve_binding_manager")
	# Assert
	assert_eq(resolved, get_node_or_null(^"/root/BindingManager"),
			"未注入时应回落到 /root/BindingManager")


func test_bind_failure_is_reported_in_chinese() -> void:
	## 绑定系统自己拒绝（[code]success = false[/code]）→ 中文原因；
	## 不把「系统说不行」当成成功。[br]
	## [br]构造方式：实例已被绑走（桩按真实语义回 [code]card_already_bound[/code]）。
	# Arrange
	add_item_template("tech_a", "甲诀", CARD_TYPE_TECHNIQUE)
	binding.by_card[761] = CHAR_B
	# Act
	var result: Dictionary = equip.call(&"equip", entry("tech_a", [761]), CHAR_A)
	# Assert
	assert_false(bool(result["ok"]), "被绑走的实例装不上")
	assert_eq(str(result["message"]), EquipScript.TEXT_NO_INSTANCE,
			"没有空闲实例 → 给「没有实物」那句")


# ═══════════════════════════════════════════════════════════════════════════════
# 卸下：无此绑定
# ═══════════════════════════════════════════════════════════════════════════════

func test_unequip_unknown_binding_is_refused() -> void:
	## 卸一个不存在的绑定（面板刷新前的残留行）→ 中文原因、不改任何数据。
	# Act
	var result: Dictionary = equip.call(&"unequip", 4242)
	# Assert
	assert_false(bool(result["ok"]), "不存在的绑定卸不动")
	assert_false(bool(result["changed"]), "changed 应为假")
	assert_eq(str(result["message"]), EquipScript.TEXT_NOT_BOUND, "给「已不在身上」那句")
	assert_eq(binding.removals, [], "不该调 remove_binding")


func test_unequip_without_manager_degrades_with_message() -> void:
	## 卸下同样要区分「链路未就绪」与「这件不在身上」（构造方式同装佩那条：
	## 覆写解析口，而不是注入 null——见 [ManagerlessEquip] 注记）。
	# Arrange
	var bare: RefCounted = ManagerlessEquip.new(gsm, cards, null)
	# Act
	var result: Dictionary = bare.call(&"unequip", 1)
	# Assert
	assert_false(bool(result["ok"]), "无绑定系统卸不动")
	assert_false(bool(result["changed"]), "changed 应为假")
	assert_eq(str(result["message"]), EquipScript.TEXT_LINK_MISSING, "给「链路未就绪」那句")
	assert_eq(binding.removals, [], "不该碰真实绑定表")

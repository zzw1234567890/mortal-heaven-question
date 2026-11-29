extends "res://tests/unit/inventory/character_equip_fixture.gd"
## CharacterEquip 公开面锁定守卫——拆分重构前置护栏。
##
## [b]为什么需要这条守卫[/b]：[code]src/feature/inventory/character_equip.gd[/code]（322 行）
## 要按职责拆成继承链。拆分的唯一硬约束是「对外面逐位不变」——方法名、形参个数与名字、
## 默认参数、返回值类型、[b]static 与否[/b]、类级字段、类级常量、入口路径。危险在于
## [b]编译器不会替我们发现断链[/b]：
##   · 外部按[b]路径[/b]取这个类（[code]character_equip_rows.gd[/code] /
##     [code]inventory_screens_host.gd[/code] / [code]main_menu_overlays.gd[/code] /
##     集成装置与本装置自身的 [code]preload[/code]）；
##   · 集成装置按名写 [code]host.character_equip[/code]，测试按名调
##     [code]equip.call(&"equip", ...)[/code] / [code]unequip[/code]；
##   · 面板按 [code]EquipScript.SLOT_GONGFA[/code] / [code]SLOT_FABAO[/code] /
##     [code]slot_name(...)[/code] / 九条 [code]TEXT_*[/code] 静态取常量；
##   · [code]test_character_equip_refusal.gd[/code] 里有一个
##     [code]ManagerlessEquip extends "…/character_equip.gd"[/code] 的覆写子类
##     （覆写 [code]_resolve_binding_manager[/code]）——[b]覆写点必须仍可按名解析[/b]。
##
## [b]本类的形态[/b]：[b]0 信号 / 15 常量 / 3 实例字段 / 23 方法[/b]，其中 7 个是
## [code]static func[/code]（探针实测 flags = 33）：[code]slot_type_of[/code] /
## [code]is_equippable[/code] / [code]slot_name[/code] / [code]_stack_limit[/code] /
## [code]_failed[/code] / [code]_autoload[/code] / [code]type_name[/code]——它们被
## 面板与测试[b]按 Script 直调[/b]（[code]EquipScript.slot_name(...)[/code]），
## 搬段时漏掉 [code]static[/code] 关键字即「Cannot call non-static function … directly」。
##
## [b]链序的硬约束（本轮实测）[/b]：三个解析口 [code]_resolve_*[/code] 被
## [method equip] / [method unequip] 与内部辅助共同调用，故必须落[b]祖先段[/b]；
## [method _binding_name] 调 [method _template_of]、[method _character_name] 与
## [method _character_card_id] 调 [method _character_template]、两者又调
## [code]_resolve_card_system[/code]——被调方一律在本段或祖先段。
##
## [b]怎么锁「整条继承链的面」[/b]：反射沿 [method Script.get_base_script] 走遍全链再合并
## ——拆分前链长 1（单文件），拆分后链长 N，两种形态下合并结果必须逐位相同。[b]不锁[/b]
## 函数体实现、注释、成员落在哪个文件——那些正是拆分要动的东西。
##
## 来源: .claude/docs/coding-standards.md §文件行数限制（300 行软上限）、
## ADR-0013 §关键接口、ADR-0031 §2、GDD binding-system.md §1、GDD card-system.md §卡牌类型。

const EQUIP_SCRIPT := preload("res://src/feature/inventory/character_equip.gd")

## 入口路径——五处 [code]preload[/code] 逐字依赖它。
const EXPECTED_PATH: String = "res://src/feature/inventory/character_equip.gd"
## 本类不声明 [code]class_name[/code]。
const EXPECTED_GLOBAL_NAME: String = ""
## 原生基类——链尾必须是 [RefCounted] 的直接后继。
const EXPECTED_NATIVE_BASE: StringName = &"RefCounted"
## 段文件命名前缀——每段都落在同目录且以此开头（链尾即 EXPECTED_PATH 本身）。
const SEGMENT_PATH_PREFIX: String = "res://src/feature/inventory/character_equip"

## 方法快照——[code]{方法名: [形参个数, [形参名], [形参类型], 默认参数, 返回值类型, 是否 static]}[/code]，
## 按反射实测登记。类型都是 [enum Variant.Type] 的整数值
## （0 = Variant、1 = bool、2 = int、4 = String、21 = StringName、24 = Object、27 = Dictionary）。
const EXPECTED_METHODS: Dictionary = {
	# 构造与后置注入
	"_init": [3, ["p_gsm", "p_card_system", "p_binding_manager"], [24, 24, 24],
			[null, null, null], 0, false],
	"set_dependencies": [3, ["p_gsm", "p_card_system", "p_binding_manager"],
			[24, 24, 24], [], 0, false],
	# 映射（纯函数——面板与结算层共用）
	"slot_type_of": [1, ["p_card_type"], [2], [], 2, true],
	"is_equippable": [1, ["p_card_type"], [2], [], 1, true],
	"slot_name": [1, ["p_slot_type"], [2], [], 4, true],
	"type_name": [1, ["p_card_type"], [2], [], 4, true],
	# 对外：装佩 / 卸下
	"equip": [2, ["p_entry", "p_character_id"], [27, 2], [], 27, false],
	"unequip": [1, ["p_binding_id"], [2], [], 27, false],
	# 内部辅助
	"_first_free_instance": [2, ["p_manager", "p_instance_ids"], [24, 0], [], 2, false],
	"_bound": [4, ["p_result", "p_item_name", "p_character_name", "p_slot_type"],
			[27, 4, 4, 2], [], 27, false],
	"_stacked": [3, ["p_result", "p_item_name", "p_character_name"], [27, 4, 4], [], 27, false],
	"_cache_slot_limits": [1, ["p_manager"], [24], [], 0, false],
	"_character_name": [1, ["p_character_id"], [2], [], 4, false],
	"_character_card_id": [1, ["p_character_id"], [2], [], 21, false],
	"_character_template": [1, ["p_character_id"], [2], [], 0, false],
	"_template_of": [1, ["p_template_id"], [21], [], 0, false],
	"_binding_name": [1, ["p_record"], [0], [], 4, false],
	"_stack_limit": [1, ["p_template"], [0], [], 2, true],
	"_failed": [1, ["p_message"], [4], [], 27, true],
	# 解析口
	"_resolve_gsm": [0, [], [], [], 24, false],
	"_resolve_card_system": [0, [], [], [], 24, false],
	"_resolve_binding_manager": [0, [], [], [], 24, false],
	"_autoload": [1, ["p_node_name"], [21], [], 24, true],
}

## 实例字段快照——[code]{字段名: 类型整数值}[/code]（全部挂 24 = Object）。
const EXPECTED_FIELDS: Dictionary = {
	"gsm": 24, "card_system": 24, "binding_manager": 24,
}

## 数值 / 词条常量——[code]{常量名: 期望值}[/code]。
const EXPECTED_VALUE_CONSTANTS: Dictionary = {
	"CARD_TYPE_TECHNIQUE": 1,
	"CARD_TYPE_ARTIFACT": 2,
	"SLOT_GONGFA": 0,
	"SLOT_FABAO": 1,
	"DEFAULT_STACK_LIMIT": 3,
}
## 九条玩家可见文案（本地化豁免——面板逐字显示，本模块是唯一来源）。逐字锁死：
## 少一句、改一个标点都是「玩家看到的拒绝理由变了」。
const EXPECTED_TEXT_CONSTANTS: Dictionary = {
	"TEXT_NOT_EQUIPPABLE": "只有功法与法宝能装入道友之身——这件装不上。",
	"TEXT_NO_INSTANCE": "这件物品没有可动的实物——装不上身。",
	"TEXT_NO_TEMPLATE": "这件物品的来历已不可考——装不上身。",
	"TEXT_NO_CHARACTER": "查无此位道友——无法装佩。",
	"TEXT_SLOT_FULL": "%s 的%s位已满——先卸下一件再来。",
	"TEXT_ALREADY_THERE": "这一位道友身上已装不下更多的「%s」了。",
	"TEXT_LINK_MISSING": "装佩链路未就绪——绑定系统不在场。",
	"TEXT_BIND_FAILED": "此刻气机不畅，「%s」未能装佩上身。",
	"TEXT_NOT_BOUND": "这件法器已不在该道友身上——无需卸下。",
}
## 槽位类型 → 中文名（界面与文案共用这一处）。
const EXPECTED_SLOT_NAMES: Dictionary = {0: "功法", 1: "法宝"}
## 链上常量总数——1 个 preload + 5 个数值 + 1 张槽位表 + 9 条文案 = 16。
const EXPECTED_CONSTANT_COUNT: int = 16

## 覆写点——[code]test_character_equip_refusal.gd[/code] 的子类覆写它，
## 必须仍在整条链上可按名解析（否则那个用例会静默落到真实 Autoload 上）。
const EXPECTED_OVERRIDE_POINTS: Array[String] = ["_resolve_binding_manager"]

const METHOD_FLAG_STATIC: int = 32


# ═══════════════════════════════════════════════════════════════════════════════
# 链式反射工具——沿 [method Script.get_base_script] 合并整条继承链的面
# ═══════════════════════════════════════════════════════════════════════════════

func _chain() -> Array[Script]:
	var scripts: Array[Script] = []
	var cur: Script = EQUIP_SCRIPT as Script
	while cur != null:
		scripts.append(cur)
		cur = cur.get_base_script()
	return scripts


func _merged_methods() -> Dictionary:
	var merged: Dictionary = {}
	for sc: Script in _chain():
		for m: Dictionary in sc.get_script_method_list():
			merged[String(m["name"])] = m
	return merged


func _merged_fields() -> Dictionary:
	var merged: Dictionary = {}
	for sc: Script in _chain():
		for p: Dictionary in sc.get_script_property_list():
			if int(p["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE == 0:
				continue
			merged[String(p["name"])] = int(p.get("type", 0))
	return merged


func _merged_constants() -> Dictionary:
	var merged: Dictionary = {}
	for sc: Script in _chain():
		for key: Variant in sc.get_script_constant_map():
			merged[String(key)] = sc.get_script_constant_map()[key]
	return merged


func _read_source(p_path: String) -> String:
	var f: FileAccess = FileAccess.open(p_path, FileAccess.READ)
	if f == null:
		return ""
	return f.get_as_text()


# ═══════════════════════════════════════════════════════════════════════════════
# 1. 入口与链形态
# ═══════════════════════════════════════════════════════════════════════════════

func test_entry_path_native_base_and_global_name_unchanged() -> void:
	var sc: Script = EQUIP_SCRIPT as Script
	assert_not_null(sc, "character_equip.gd 必须可 preload")
	assert_eq(sc.resource_path, EXPECTED_PATH, "入口路径是五处 preload 的接缝字面量，不得变")
	assert_eq(sc.get_instance_base_type(), EXPECTED_NATIVE_BASE,
		"链尾必须仍是 RefCounted 的直接后继")
	assert_eq(sc.get_global_name(), EXPECTED_GLOBAL_NAME, "本类不声明 class_name")


func test_all_chain_segments_live_in_inventory_dir_with_expected_prefix() -> void:
	for sc: Script in _chain():
		assert_true(sc.resource_path.begins_with(SEGMENT_PATH_PREFIX),
			"每段都必须落在同目录且以 character_equip 开头，实测: %s" % sc.resource_path)
		assert_true(FileAccess.file_exists(sc.resource_path),
			"段文件必须存在: %s" % sc.resource_path)


# ═══════════════════════════════════════════════════════════════════════════════
# 2. 方法面：23 个方法的形参 / 默认参数 / 返回值类型 / static 与否逐位不变
# ═══════════════════════════════════════════════════════════════════════════════

func test_method_face_locked() -> void:
	assert_eq(EXPECTED_METHODS.size(), 23, "方法快照应 23 个")
	var table: Dictionary = _merged_methods()
	var checked: int = 0
	for method_name: String in EXPECTED_METHODS:
		var expected: Array = EXPECTED_METHODS[method_name]
		assert_true(table.has(method_name), "方法 %s 应存在（拆分后不得丢）" % method_name)
		if not table.has(method_name):
			continue
		var entry: Dictionary = table[method_name]
		var args: Array = entry.get("args", [])
		var arg_names: Array = []
		var arg_types: Array = []
		for a: Dictionary in args:
			arg_names.append(String(a["name"]))
			arg_types.append(int(a["type"]))
		assert_eq(args.size(), int(expected[0]), "方法 %s 形参个数应不变" % method_name)
		assert_eq(arg_names, expected[1], "方法 %s 形参名应逐位不变" % method_name)
		assert_eq(arg_types, expected[2], "方法 %s 形参类型应不变" % method_name)
		assert_eq(entry.get("default_args", []), expected[3],
			"方法 %s 默认参数应逐位不变" % method_name)
		assert_eq(int((entry.get("return", {}) as Dictionary).get("type", 0)),
			int(expected[4]), "方法 %s 返回值类型应不变" % method_name)
		var is_static: bool = int(entry.get("flags", 0)) & METHOD_FLAG_STATIC != 0
		assert_eq(is_static, bool(expected[5]),
			"方法 %s 的 static 与否应不变（7 个静态成员不得被实例化）" % method_name)
		checked += 1
	assert_eq(checked, EXPECTED_METHODS.size(), "方法快照应全部比对到")


func test_no_untracked_methods() -> void:
	var untracked: Array[String] = []
	for method_name: String in _merged_methods():
		if not EXPECTED_METHODS.has(method_name) and not untracked.has(method_name):
			untracked.append(method_name)
	assert_eq(untracked.size(), 0, "不应出现未登记的方法：%s" % str(untracked))


func test_seven_static_members_callable_on_the_script_itself() -> void:
	# 静态面是「按 Script 直调」的契约（面板与测试都这么用）——static 一旦被搬丢，
	# 这里立刻红。
	var sc: Script = EQUIP_SCRIPT as Script
	assert_eq(int(sc.call(&"slot_type_of", 1)), 0, "功法卡应映射到功法位")
	assert_eq(int(sc.call(&"slot_type_of", 2)), 1, "法宝卡应映射到法宝位")
	assert_true(bool(sc.call(&"is_equippable", 2)), "法宝可装佩")
	assert_eq(str(sc.call(&"slot_name", 0)), "功法", "槽位中文名")
	assert_eq(str(sc.call(&"type_name", 1)), "功法", "词条转发应走 Catalog 的译名")
	assert_eq(int(sc.call(&"_stack_limit", {"stack_limit": 0})), 3,
		"未声明上限时应取默认值")


func test_override_point_reachable_by_name() -> void:
	# 拒绝路径的 ManagerlessEquip 覆写这个口——拆段若把它搬丢或改名，那个用例会静默
	# 落到真实 Autoload 上（装佩照常成功），不再是「链路未就绪」。
	var inst: RefCounted = EquipScript.new(gsm, cards, binding)
	for method_name: String in EXPECTED_OVERRIDE_POINTS:
		assert_true(inst.has_method(method_name),
			"覆写点应可按名解析: %s" % method_name)


# ═══════════════════════════════════════════════════════════════════════════════
# 3. 字段面与常量面
# ═══════════════════════════════════════════════════════════════════════════════

func test_instance_fields_locked() -> void:
	var found: Dictionary = _merged_fields()
	for field_name: String in EXPECTED_FIELDS:
		assert_true(found.has(field_name), "实例字段 %s 应存在" % field_name)
		if not found.has(field_name):
			continue
		assert_eq(int(found[field_name]), int(EXPECTED_FIELDS[field_name]),
			"实例字段 %s 类型应不变" % field_name)
	assert_eq(found.size(), EXPECTED_FIELDS.size(),
		"脚本实例字段应恰好 %d 个：%s" % [EXPECTED_FIELDS.size(), str(found.keys())])


func test_fields_not_staticized() -> void:
	# 两个实例互不影响——若拆分时把 var 误写成 static var，此处立刻变红。
	var a: RefCounted = EquipScript.new(null, null, null)
	var b: RefCounted = EquipScript.new(null, null, null)
	a.set("gsm", gsm)
	a.set("binding_manager", binding)
	assert_null(b.get("gsm"), "另一实例的 gsm 不受影响")
	assert_null(b.get("binding_manager"), "另一实例的 binding_manager 不受影响")


func test_no_static_var_in_any_segment_source() -> void:
	# 反射看不见 static var（实测 get_script_property_list 只列实例字段），
	# 故 static 化只能靠逐段读源码行来抓——[code]static func[/code] 是本类既有形态，排除。
	for sc: Script in _chain():
		var path: String = sc.resource_path
		var text: String = _read_source(path)
		assert_ne(text, "", "应能读到段源码: %s" % path)
		var offenders: Array[String] = []
		var lines: PackedStringArray = text.split("\n")
		for i: int in lines.size():
			var stripped: String = lines[i].strip_edges()
			if stripped.begins_with("static ") and not stripped.begins_with("static func"):
				offenders.append("%s:%d %s" % [path, i + 1, stripped])
		assert_eq(offenders.size(), 0, "链上不得出现 static var：%s" % str(offenders))


func test_value_and_text_constants_locked() -> void:
	var consts: Dictionary = _merged_constants()
	for const_name: String in EXPECTED_VALUE_CONSTANTS:
		assert_true(consts.has(const_name), "常量 %s 应存在" % const_name)
		if not consts.has(const_name):
			continue
		assert_eq(int(consts[const_name]), int(EXPECTED_VALUE_CONSTANTS[const_name]),
			"常量 %s 值应不变" % const_name)
	for const_name: String in EXPECTED_TEXT_CONSTANTS:
		assert_true(consts.has(const_name), "文案常量 %s 应存在" % const_name)
		if not consts.has(const_name):
			continue
		assert_eq(str(consts[const_name]), str(EXPECTED_TEXT_CONSTANTS[const_name]),
			"文案常量 %s 应逐字不变" % const_name)
	assert_true(consts.has("SLOT_NAMES"), "SLOT_NAMES 应存在")
	if consts.has("SLOT_NAMES"):
		assert_eq(consts["SLOT_NAMES"], EXPECTED_SLOT_NAMES, "槽位词条表应逐键逐项不变")
	var catalog: Script = consts.get("CatalogScript") as Script
	assert_not_null(catalog, "CatalogScript 应仍是 Script")
	if catalog != null:
		assert_eq(catalog.resource_path,
			"res://src/feature/inventory/inventory_catalog.gd", "词条口径应仍指向同一脚本")
	assert_eq(consts.size(), EXPECTED_CONSTANT_COUNT,
		"链上常量应恰好 %d 个：%s" % [EXPECTED_CONSTANT_COUNT, str(consts.keys())])


# ═══════════════════════════════════════════════════════════════════════════════
# 4. 面仍然可用：走一趟真实装佩 / 卸下（装置已把桩接上）
# ═══════════════════════════════════════════════════════════════════════════════

func test_face_still_works_end_to_end() -> void:
	# 装 → 卸一整圈：拆段若把解析口与结算口分到「祖先调后代」的位置，脚本创建期就红；
	# 把校验搬丢则在运行期红（会把不该装的装上去）。
	add_item_template("tech_face", "面锁诀", CARD_TYPE_TECHNIQUE)
	set_slot_limit(SLOT_GONGFA, 2)
	var result: Dictionary = (equip as RefCounted).call(&"equip",
			entry("tech_face", [9901], CARD_TYPE_TECHNIQUE, "面锁诀"), CHAR_A)
	assert_true(bool(result["ok"]), "装佩应成功")
	assert_true(bool(result["changed"]), "绑定表应真的动了")
	assert_true(str(result["message"]).contains("面锁诀"), "文案应含物品名")
	assert_eq(binding.bindings.size(), 1, "恰一条绑定")

	# 不可装的类型仍被第一道门拦住（校验全在动手之前）。
	var refused: Dictionary = (equip as RefCounted).call(&"equip",
			entry("tech_face", [9902], CARD_TYPE_PILL, "面锁诀"), CHAR_A)
	assert_false(bool(refused["ok"]), "丹药不可装佩")
	assert_eq(str(refused["message"]), EquipScript.TEXT_NOT_EQUIPPABLE, "给「装不上」那句")
	assert_eq(binding.bindings.size(), 1, "被拒时绑定表一字未动")

	# 卸下：走 remove_binding（不是覆盖路径），卡原样退回。
	var binding_id: int = int(binding.bindings.keys()[0])
	var removed: Dictionary = (equip as RefCounted).call(&"unequip", binding_id)
	assert_true(bool(removed["ok"]), "卸下应成功")
	assert_eq(binding.removals, [binding_id], "走的是 remove_binding")
	assert_eq(binding.overwrites, [], "卸下不应走覆盖路径（那会弃掉卡）")
	assert_eq(binding.bindings.size(), 0, "绑定已清")

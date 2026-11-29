extends "res://tests/unit/inventory/character_status_model_fixture.gd"
## CharacterStatusModel 公开面锁定守卫——拆分重构前置护栏。
##
## [b]为什么需要这条守卫[/b]：[code]src/feature/inventory/character_status_model.gd[/code]（305 行）
## 要按职责拆成继承链。拆分的唯一硬约束是「对外面逐位不变」——方法名、形参个数与名字、
## 默认参数、返回值类型、[b]static 与否[/b]、类级字段、类级常量、入口路径。危险在于
## [b]编译器不会替我们发现断链[/b]：
##   · 外部按[b]路径[/b]取这个类（[code]character_status_screen.gd[/code] /
##     [code]main_menu.gd[/code] / [code]main_menu_overlays.gd[/code] /
##     [code]inventory_screens_fixture.gd[/code] / 本装置自身的 [code]preload[/code]）；
##   · 本类[b]不带 [code]class_name[/code][/b]（[code]get_global_name()[/code] 实测空串），
##     故路径就是全部身份；
##   · [code]refusal[/code] 之外的调用点大量按名分派（[code]call(&"realm_status")[/code] /
##     [code]model.attributes()[/code]），名字打错只是运行期失效。
##
## [b]本类的形态[/b]：[b]0 信号 / 6 常量 / 6 实例字段 / 24 方法[/b]，其中
## [code]_format_value[/code] 与 [code]_autoload[/code] 是 [code]static func[/code]
## （探针实测 flags = 33 = [constant METHOD_FLAG_NORMAL]|[constant METHOD_FLAG_STATIC]），
## 其余 22 个是实例方法（flags = 1）。[b]static 化是本轮最容易被搬错的属性[/b]——
## [code]_autoload[/code] 被各解析口静态调用、[code]_format_value[/code] 被
## [method attributes] 静态调用，搬段时若漏掉 [code]static[/code] 关键字，
## 脚本创建期即失败（错误会指向调用点所在的段，极具误导）。
##
## [b]链序的硬约束（本轮实测）[/b]：[method _init] 与 [method set_dependencies] 只做赋值，
## 不调任何本类方法——它们落链尾只是「入口留原文件」的惯例；真正钉死链序的是解析口：
## [method realm_table] 调 [method _resolve_realm_system]、[method _player_field] 调
## [method _resolve_gsm]、[method characters] 调五个解析口——被调方必须在[b]本段或祖先段[/b]。
##
## [b]怎么锁「整条继承链的面」[/b]：反射沿 [method Script.get_base_script] 走遍全链再合并
## ——拆分前链长 1（单文件），拆分后链长 N，两种形态下合并结果必须逐位相同。[b]不锁[/b]
## 函数体实现、注释、成员落在哪个文件——那些正是拆分要动的东西。
##
## 来源: .claude/docs/coding-standards.md §文件行数限制（300 行软上限）、
## ADR-0010 §境界值所有权、ADR-0001 §第一层数据读取、ADR-0031 §2、
## GDD realm-system.md §2、GDD combat-system.md §7、GDD deployment-system.md §10。

const MODEL_SCRIPT := preload("res://src/feature/inventory/character_status_model.gd")

## 入口路径——五处 [code]preload[/code] 逐字依赖它。
const EXPECTED_PATH: String = "res://src/feature/inventory/character_status_model.gd"
## 本类不声明 [code]class_name[/code]（惰性子模块惯例）。
const EXPECTED_GLOBAL_NAME: String = ""
## 原生基类——链尾必须是 [RefCounted] 的直接后继。
const EXPECTED_NATIVE_BASE: StringName = &"RefCounted"
## 段文件命名前缀——每段都落在同目录且以此开头（链尾即 EXPECTED_PATH 本身）。
const SEGMENT_PATH_PREFIX: String = "res://src/feature/inventory/character_status_model"

## 方法快照——[code]{方法名: [形参个数, [形参名], [形参类型], 默认参数, 返回值类型, 是否 static]}[/code]，
## 按反射实测登记。类型都是 [enum Variant.Type] 的整数值
## （0 = Variant、1 = bool、2 = int、4 = String、21 = StringName、24 = Object、
## 27 = Dictionary、28 = Array）。
const EXPECTED_METHODS: Dictionary = {
	# 构造与后置注入
	"_init": [2, ["p_gsm", "p_realm_system"], [24, 24], [null, null], 0, false],
	"set_dependencies": [5, ["p_gsm", "p_card_system", "p_realm_system",
			"p_deployment_system", "p_binding_manager"], [24, 24, 24, 24, 24],
			[null], 0, false],
	# 境界与修为
	"realm_status": [0, [], [], [], 27, false],
	"player_realm": [0, [], [], [], 2, false],
	"realm_name": [1, ["p_level"], [2], [], 4, false],
	"max_realm_level": [0, [], [], [], 2, false],
	# 属性
	"attributes": [0, [], [], [], 28, false],
	"attributes_source": [0, [], [], [], 27, false],
	# 角色
	"characters": [0, [], [], [], 28, false],
	"dead_count": [0, [], [], [], 2, false],
	"character_detail": [1, ["p_character_id"], [2], [], 27, false],
	"equip_entries": [2, ["p_character_id", "p_slot_type"], [2, 2], [], 28, false],
	# 内部
	"_roster_entry": [1, ["p_character_id"], [2], [], 27, false],
	"_template_by_instance": [1, ["p_character_id"], [2], [], 0, false],
	"_format_value": [1, ["p_value"], [0], [], 4, true],
	"_player_field": [2, ["p_key", "p_fallback"], [4, 0], [], 0, false],
	"realm_table": [0, [], [], [], 27, false],
	# 解析口
	"_resolve_gsm": [0, [], [], [], 24, false],
	"_resolve_card_system": [0, [], [], [], 24, false],
	"_resolve_realm_system": [0, [], [], [], 24, false],
	"_resolve_deployment_system": [0, [], [], [], 24, false],
	"_resolve_binding_manager": [0, [], [], [], 24, false],
	"_resolve_hp_carryover": [0, [], [], [], 24, false],
	"_autoload": [1, ["p_node_name"], [21], [], 24, true],
}

## 实例字段快照——[code]{字段名: 类型整数值}[/code]（全部挂 24 = Object）。
const EXPECTED_FIELDS: Dictionary = {
	"gsm": 24, "card_system": 24, "realm_system": 24,
	"deployment_system": 24, "binding_manager": 24, "hp_carryover": 24,
}

## 常量快照——[code]{常量名: 期望资源路径}[/code]（六个 preload 常量）。
const EXPECTED_PRELOAD_CONSTANTS: Dictionary = {
	"CatalogScript": "res://src/feature/inventory/inventory_catalog.gd",
	"RosterScript": "res://src/feature/inventory/character_roster.gd",
	"EquipEntriesScript": "res://src/feature/inventory/character_equip_entries.gd",
	"HpScript": "res://src/feature/combat/combat_hp_carryover.gd",
	"RealmSystemScript": "res://src/core/realm_system.gd",
}
## 词条常量——境界名不在属性列表里重复。
const EXPECTED_REALM_NAME_KEY: String = "name"
## 链上常量总数——5 个 preload + 1 条词条 = 6。
const EXPECTED_CONSTANT_COUNT: int = 6

const METHOD_FLAG_STATIC: int = 32


# ═══════════════════════════════════════════════════════════════════════════════
# 链式反射工具——沿 [method Script.get_base_script] 合并整条继承链的面
# ═══════════════════════════════════════════════════════════════════════════════

func _chain() -> Array[Script]:
	var scripts: Array[Script] = []
	var cur: Script = MODEL_SCRIPT as Script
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
	var sc: Script = MODEL_SCRIPT as Script
	assert_not_null(sc, "character_status_model.gd 必须可 preload")
	assert_eq(sc.resource_path, EXPECTED_PATH, "入口路径是五处 preload 的接缝字面量，不得变")
	assert_eq(sc.get_instance_base_type(), EXPECTED_NATIVE_BASE,
		"链尾必须仍是 RefCounted 的直接后继")
	assert_eq(sc.get_global_name(), EXPECTED_GLOBAL_NAME, "本类不声明 class_name")


func test_all_chain_segments_live_in_inventory_dir_with_expected_prefix() -> void:
	for sc: Script in _chain():
		assert_true(sc.resource_path.begins_with(SEGMENT_PATH_PREFIX),
			"每段都必须落在同目录且以 character_status_model 开头，实测: %s" % sc.resource_path)
		assert_true(FileAccess.file_exists(sc.resource_path),
			"段文件必须存在: %s" % sc.resource_path)


# ═══════════════════════════════════════════════════════════════════════════════
# 2. 方法面：24 个方法的形参 / 默认参数 / 返回值类型 / static 与否逐位不变
# ═══════════════════════════════════════════════════════════════════════════════

func test_method_face_locked() -> void:
	assert_eq(EXPECTED_METHODS.size(), 24, "方法快照应 24 个")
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
			"方法 %s 的 static 与否应不变（_autoload / _format_value 必须仍是 static）" % method_name)
		checked += 1
	assert_eq(checked, EXPECTED_METHODS.size(), "方法快照应全部比对到")


func test_no_untracked_methods() -> void:
	var untracked: Array[String] = []
	for method_name: String in _merged_methods():
		if not EXPECTED_METHODS.has(method_name) and not untracked.has(method_name):
			untracked.append(method_name)
	assert_eq(untracked.size(), 0, "不应出现未登记的方法：%s" % str(untracked))


func test_two_static_helpers_callable_on_the_script_itself() -> void:
	# 静态面是「按 Script 直调」的契约：[method _autoload] 被各解析口静态调用、
	# [method _format_value] 被 [method attributes] 静态调用——static 一旦被搬丢，
	# 这里立刻红（反射表能看出 flags，但直调能顺带证明解析仍然成功）。
	var sc: Script = MODEL_SCRIPT as Script
	assert_eq(int(sc.call(&"_format_value", 7)), 7, "_format_value 应可按 Script 直调")
	assert_eq(str(sc.call(&"_format_value", 7.25)), "7.25", "浮点保留两位")
	# [_autoload] 也按 Script 直调：查不到的名字返回 null 而不抛错（无 Autoload 的环境）。
	# 注意[b]不能[/b]用 [code]Script.has_method[/code] 判它在不在——该口只认本段声明的
	# static 方法，[code]static var[/code] 与祖先段的静态方法都看不见（探针实测）。
	assert_null(sc.call(&"_autoload", &"NoSuchAutoloadForTheLockTest"),
		"_autoload 对查不到的名字应返回 null（不抛错）")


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
	var a: RefCounted = ModelScript.new(null, null)
	var b: RefCounted = ModelScript.new(null, null)
	a.set("gsm", gsm)
	a.set("binding_manager", gsm)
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


func test_constants_locked() -> void:
	var consts: Dictionary = _merged_constants()
	for const_name: String in EXPECTED_PRELOAD_CONSTANTS:
		assert_true(consts.has(const_name), "preload 常量 %s 应存在" % const_name)
		if not consts.has(const_name):
			continue
		var dep: Script = consts[const_name] as Script
		assert_not_null(dep, "常量 %s 应仍是 Script" % const_name)
		if dep == null:
			continue
		assert_eq(dep.resource_path, str(EXPECTED_PRELOAD_CONSTANTS[const_name]),
			"常量 %s 应仍指向同一脚本" % const_name)
	assert_true(consts.has("REALM_NAME_KEY"), "REALM_NAME_KEY 应存在")
	if consts.has("REALM_NAME_KEY"):
		assert_eq(str(consts["REALM_NAME_KEY"]), EXPECTED_REALM_NAME_KEY,
			"境界名键应逐字不变")
	assert_eq(consts.size(), EXPECTED_CONSTANT_COUNT,
		"链上常量应恰好 %d 个：%s" % [EXPECTED_CONSTANT_COUNT, str(consts.keys())])


# ═══════════════════════════════════════════════════════════════════════════════
# 4. 面仍然可用：走一趟真实取数（装置已把桩接上）
# ═══════════════════════════════════════════════════════════════════════════════

func test_face_still_works_end_to_end() -> void:
	# 境界 / 属性 / 角色三条取数路径各走一次——拆段若把解析口与取数口分到
	# 「祖先调后代」的位置，脚本创建期就红；把逻辑搬丢则在运行期红。
	gsm.player = {"realm": 2, "cultivation": 300, "max_cultivation": 1500}
	var status: Dictionary = (model as RefCounted).call(&"realm_status")
	assert_eq(int(status["realm"]), 2, "境界应现读 GSM")
	assert_eq(str(status["cultivation_text"]), "300 / 1500", "修为行应带上限")

	var rows: Array = (model as RefCounted).call(&"attributes")
	assert_gt(rows.size(), 0, "当前境界应有属性行")
	assert_true((model as RefCounted).call(&"realm_name", 2) != "",
		"境界名应能从境界表取到")
	assert_eq(int((model as RefCounted).call(&"max_realm_level")),
		RealmScript.realm_table.size(), "最高境界应等于境界表条目数")

	add_character(0, 9101, "lin_yuan", 10, 3)
	var entries: Array = (model as RefCounted).call(&"characters")
	assert_eq(entries.size(), 1, "名册里的一名角色应出一行")
	assert_eq(int((model as RefCounted).call(&"dead_count")), 0, "未标记阵亡时应为 0")
	# 详情投影要读模板的 cost——装置造的最小模板没带它，这里补齐后再走一次
	# （详情里每个数都来自别人的地盘，本模型的活只是把它们收在一处）。
	(cards.by_instance[9101] as Dictionary)["cost"] = 0
	var detail: Dictionary = (model as RefCounted).call(&"character_detail", 9101)
	assert_false(detail.is_empty(), "在册角色的详情不应为空")
	assert_eq(str(detail.get("type_name", "")), "角色", "类型名应走词条口径的翻译")
	assert_true((model as RefCounted).call(&"character_detail", 99999).is_empty(),
		"查无此人应返回空字典")

extends GutTest
## InventoryScreensHost 公开面锁定守卫——拆分重构前置护栏。
##
## [b]为什么需要这条守卫[/b]：[code]src/ui/inventory/inventory_screens_host.gd[/code]（321 行）
## 要按职责拆成继承链。拆分的唯一硬约束是「对外面逐位不变」——方法名、形参个数与名字、
## 默认参数、返回值类型、类级字段、类级常量、入口路径。危险在于[b]编译器不会替我们发现
## 断链[/b]：
##   · 外部按[b]路径[/b]取这个类（[code]main_menu_overlays.gd[/code] 的
##     [code]InventoryScreensHostScript.new()[/code]）与按[b]全局名[/b]标注类型
##     （[code]class_name InventoryScreensHost[/code]，本文件 1 行 + 类文档都引用它）；
##   · [code]_build[/code] 在构造期按名接线（[code]_tab_button.pressed.connect(_on_tab_pressed)[/code]），
##     并按 [code]has_signal[/code] / [code]has_method[/code] 逐条探测两页的意图出口——
##     祖先段引用不到后代段的方法或信号名，解析期或运行期即失效；
##   · 集成装置（[code]inventory_screens_fixture.gd[/code]）直接按名写
##     [code]host.inventory_model[/code] / [code]host.status_model[/code] /
##     [code]host.character_equip[/code] 与读 [code]host.page(0)[/code]。
##
## [b]本类的形态[/b]：[b]0 信号 / 9 常量 / 10 实例字段 / 25 方法[/b]，其中
## [code]input_manager[/code] 是带 getter/setter 的属性（反射里多出
## [code]@input_manager_getter[/code] / [code]@input_manager_setter[/code] 两条合成方法，
## 它们由属性块所在的那一段产出——属性块搬段时这两条必须跟着一起出现）。[b]0 个 static[/b]
## （方法 flags 全为 1），故「链首承载 static / 默认参数引用的常量」两条约束在本类为空约束；
## 需要落链首的是[b]常量与字段[/b]（各段方法体全靠它们）。
##
## [b]链序的硬约束（本轮实测）[/b]：[method _init] 要调 [method _build]、[method _build] 要调
## [method _add_page] 与 [method _update_tab_text]——故 [method _init] 与 [method _build]
## 必须同段或被调方在[b]祖先段[/b]，[method _init] 只能落链尾。
##
## [b]怎么锁「整条继承链的面」[/b]：反射沿 [method Script.get_base_script] 走遍全链再合并
## ——拆分前链长 1（单文件），拆分后链长 N，两种形态下合并结果必须逐位相同。[b]不锁[/b]
## 函数体实现、注释、成员落在哪个文件——那些正是拆分要动的东西。
##
## 来源: .claude/docs/coding-standards.md §文件行数限制（300 行软上限）、
## ADR-0031 §1/§2、.claude/rules/ui-code.md、先例 [code]settings_panel.gd[/code]。

const HOST_SCRIPT := preload("res://src/ui/inventory/inventory_screens_host.gd")
const INVENTORY_MODEL_SCRIPT := preload("res://src/feature/inventory/inventory_model.gd")
const STATUS_MODEL_SCRIPT := preload("res://src/feature/inventory/character_status_model.gd")

## 入口路径——[code]main_menu_overlays.gd[/code] 按这一串字符 [code]preload[/code]，逐字不变。
const EXPECTED_PATH: String = "res://src/ui/inventory/inventory_screens_host.gd"

## 全局类名——类文档与两处注记按此名引用，拆到哪一段都得留着它。
const EXPECTED_GLOBAL_NAME: StringName = &"InventoryScreensHost"

## 原生基类——链尾必须是 [Control] 的直接后继。
const EXPECTED_NATIVE_BASE: StringName = &"Control"

## 段文件命名前缀——每段都落在同目录且以此开头（链尾即 EXPECTED_PATH 本身）。
const SEGMENT_PATH_PREFIX: String = "res://src/ui/inventory/inventory_screens_host"

## 方法快照——[code]{方法名: [形参个数, [形参名], [形参类型], 默认参数, 返回值类型, 是否 static]}[/code]，
## 按反射实测登记。类型都是 [enum Variant.Type] 的整数值
## （0 = void/NIL、1 = bool、2 = int、4 = String、24 = Object、27 = Dictionary、28 = Array）。
## [b]形参名也锁[/b]：调用点按位置传参，但 [code]call(&"name", ...)[/code] 与文档按名读语义。
const EXPECTED_METHODS: Dictionary = {
	# 属性合成方法（由 [member input_manager] 那块产出——属性块搬段时此两条跟着走）
	"@input_manager_getter": [0, [], [], [], 24, false],
	"@input_manager_setter": [1, ["value"], [24], [], 0, false],
	# 生命周期
	"_init": [0, [], [], [], 0, false],
	"_exit_tree": [0, [], [], [], 0, false],
	# 对外（主菜单与集成用例按名调用）
	"open": [0, [], [], [], 0, false],
	"close": [0, [], [], [], 0, false],
	"is_open": [0, [], [], [], 1, false],
	"show_page": [1, ["p_index"], [2], [], 0, false],
	"page_index": [0, [], [], [], 2, false],
	"tab_text": [0, [], [], [], 4, false],
	"page": [1, ["p_index"], [2], [], 24, false],
	"press_tab": [0, [], [], [], 0, false],
	# 键盘与页签
	"_input": [1, ["p_event"], [24], [], 0, false],
	"_cycle_tab": [1, ["p_delta"], [2], [], 0, false],
	"_on_tab_pressed": [0, [], [], [], 0, false],
	# 控件树
	"_build": [0, [], [], [], 0, false],
	"_add_page": [3, ["p_page", "p_model", "p_name"], [24, 24, 4], [], 0, false],
	# 两页意图的结算与回填（面板只发意图——ADR-0031 §2）
	"_on_item_use_requested": [1, ["p_entry"], [27], [], 0, false],
	"_resolve_pill_use": [0, [], [], [], 24, false],
	"_on_equip_requested": [2, ["p_payload", "p_target_character_id"], [27, 2], [], 0, false],
	"_on_unequip_requested": [1, ["p_binding_id"], [2], [], 0, false],
	"_settle_equip": [1, ["p_result"], [27], [], 0, false],
	"_resolve_equip": [0, [], [], [], 24, false],
	# 内部
	"_inject_model": [1, ["p_index"], [2], [], 0, false],
	"_update_tab_text": [0, [], [], [], 0, false],
}

## 实例字段快照——[code]{字段名: 类型整数值}[/code]。拆分后仍是[b]实例[/b]字段
## （不得因搬文件误写成 [code]static var[/code]），类型也不得变。
const EXPECTED_FIELDS: Dictionary = {
	"inventory_model": 24, "status_model": 24, "input_manager": 24,
	"pill_use": 24, "character_equip": 24,
	"_tab_button": 24, "_tab_index": 2, "_pages": 28,
	"_input_manager": 24, "_lock": 24,
}

## 常量快照——[code]{常量名: 期望值/期望资源路径}[/code]。字符串常量逐字锁；
## preload 常量锁到路径（方法体全靠它们取值，路径漂移即接缝断裂）。
const EXPECTED_TEXT_CONSTANTS: Dictionary = {
	"LOCK_SOURCE": "inventory_screens",
	"TEXT_TITLE": "行囊与道友",
	"TEXT_TAB_HINT": "   （Tab 换页）",
}
const EXPECTED_PRELOAD_CONSTANTS: Dictionary = {
	"InventoryScript": "res://src/ui/inventory/inventory_screen.gd",
	"StatusScript": "res://src/ui/inventory/character_status_screen.gd",
	"PillUseScript": "res://src/feature/inventory/inventory_pill_use.gd",
	"EquipScript": "res://src/feature/inventory/character_equip.gd",
	"InputLockScript": "res://src/ui/inventory/inventory_input_lock.gd",
}
## 页签文案表（顺序即页序）。
const EXPECTED_TAB_TEXTS: Array = ["背包", "角色状态"]
## 链上常量总数——3 条词条 + 1 张页签表 + 5 个 preload = 9。
const EXPECTED_CONSTANT_COUNT: int = 9

## 消费者接缝——[code]main_menu_overlays.gd[/code] 源码里必须仍含这一串路径字面量
## （该 preload 跨两行书写，故只锁路径本身）。
const CONSUMER_PATH: String = "res://src/ui/main_menu/main_menu_overlays.gd"
const CONSUMER_SEAM_LITERAL: String = \
	'"res://src/ui/inventory/inventory_screens_host.gd"'

const METHOD_FLAG_STATIC: int = 32


func before_all() -> void:
	pass


# ═══════════════════════════════════════════════════════════════════════════════
# 链式反射工具——沿 [method Script.get_base_script] 合并整条继承链的面
# ═══════════════════════════════════════════════════════════════════════════════

## 走遍继承链收集脚本（链尾在前、首段在后）。
func _chain() -> Array[Script]:
	var scripts: Array[Script] = []
	var cur: Script = HOST_SCRIPT as Script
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
	var sc: Script = HOST_SCRIPT as Script
	assert_not_null(sc, "inventory_screens_host.gd 必须可 preload")
	assert_eq(sc.resource_path, EXPECTED_PATH, "入口路径是装配点的接缝字面量，不得变")
	assert_eq(sc.get_instance_base_type(), EXPECTED_NATIVE_BASE,
		"链尾必须仍是 Control 的直接后继")
	assert_eq(sc.get_global_name(), EXPECTED_GLOBAL_NAME,
		"class_name 必须保留（类文档与注记按此名引用）")


func test_all_chain_segments_live_in_inventory_dir_with_expected_prefix() -> void:
	var paths: Array[Script] = _chain()
	assert_gt(paths.size(), 0, "链至少一段")
	for sc: Script in paths:
		assert_true(sc.resource_path.begins_with(SEGMENT_PATH_PREFIX),
			"每段都必须落在同目录且以 inventory_screens_host 开头，实测: %s" % sc.resource_path)
		assert_true(FileAccess.file_exists(sc.resource_path),
			"段文件必须存在: %s" % sc.resource_path)


func test_consumer_seam_literal_unchanged() -> void:
	var src: String = _read_source(CONSUMER_PATH)
	assert_ne(src, "", "必须能读到消费者源码")
	assert_true(src.contains(CONSUMER_SEAM_LITERAL),
		"main_menu_overlays.gd 仍须按这一行字面量装配宿主: 实测缺失 [%s]" % CONSUMER_SEAM_LITERAL)


# ═══════════════════════════════════════════════════════════════════════════════
# 2. 方法面：25 个方法的形参 / 默认参数 / 返回值类型 / static 与否逐位不变
# ═══════════════════════════════════════════════════════════════════════════════

func test_method_face_locked() -> void:
	assert_eq(EXPECTED_METHODS.size(), 25, "方法快照应 25 个")
	var table: Dictionary = _merged_methods()
	var checked: int = 0
	for method_name: String in EXPECTED_METHODS:
		var expected: Array = EXPECTED_METHODS[method_name]
		assert_true(table.has(method_name),
			"方法 %s 应存在（拆分后不得丢）" % method_name)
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
			"方法 %s 的 static 与否应不变（本类应全为实例方法）" % method_name)
		checked += 1
	assert_eq(checked, EXPECTED_METHODS.size(), "方法快照应全部比对到")


func test_no_untracked_methods() -> void:
	var untracked: Array[String] = []
	for method_name: String in _merged_methods():
		if not EXPECTED_METHODS.has(method_name) and not untracked.has(method_name):
			untracked.append(method_name)
	assert_eq(untracked.size(), 0, "不应出现未登记的方法：%s" % str(untracked))


func test_wired_callbacks_reachable_by_name() -> void:
	# [method _build] 按名接线 [_on_tab_pressed]，[method _add_page] 按名转发三个意图出口——
	# 拆段时祖先段引用不到后代段的方法会直接解析错，故这些名字必须可按名解析。
	var inst: Control = HOST_SCRIPT.new()
	add_child_autofree(inst)
	for method_name: String in ["_on_tab_pressed", "_on_item_use_requested",
			"_on_equip_requested", "_on_unequip_requested", "_update_tab_text", "_add_page"]:
		assert_true(inst.has_method(method_name),
			"按名接线的回调应可按名解析: %s" % method_name)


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
	var a: Control = HOST_SCRIPT.new()
	add_child_autofree(a)
	var b: Control = HOST_SCRIPT.new()
	add_child_autofree(b)
	a.set("_tab_index", 1)
	a.set("inventory_model", INVENTORY_MODEL_SCRIPT.new(null, null))
	assert_eq(int(b.get("_tab_index")), 0, "另一实例的 _tab_index 不受影响")
	assert_null(b.get("inventory_model"), "另一实例的 inventory_model 不受影响")


func test_no_static_var_in_any_segment_source() -> void:
	# 反射看不见 static var（实测 get_script_property_list 只列实例字段），
	# 故 static 化只能靠逐段读源码行来抓——[code]static func[/code] 是既有形态，排除。
	for sc: Script in _chain():
		var path: String = sc.resource_path
		assert_ne(path, "", "链上每一段都应有 resource_path")
		var text: String = _read_source(path)
		assert_ne(text, "", "应能读到段源码: %s" % path)
		var offenders: Array[String] = []
		var lines: PackedStringArray = text.split("\n")
		for i: int in lines.size():
			var stripped: String = lines[i].strip_edges()
			if stripped.begins_with("static ") and not stripped.begins_with("static func"):
				offenders.append("%s:%d %s" % [path, i + 1, stripped])
		assert_eq(offenders.size(), 0, "链上不得出现 static var：%s" % str(offenders))


func test_text_constants_locked() -> void:
	var consts: Dictionary = _merged_constants()
	for const_name: String in EXPECTED_TEXT_CONSTANTS:
		assert_true(consts.has(const_name), "常量 %s 应存在" % const_name)
		if not consts.has(const_name):
			continue
		assert_eq(str(consts[const_name]), str(EXPECTED_TEXT_CONSTANTS[const_name]),
			"常量 %s 值应不变" % const_name)
	assert_true(consts.has("TAB_TEXTS"), "TAB_TEXTS 应存在")
	if consts.has("TAB_TEXTS"):
		assert_eq(consts["TAB_TEXTS"], EXPECTED_TAB_TEXTS, "页签文案表应逐项不变")


func test_preload_constants_locked() -> void:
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
	assert_eq(consts.size(), EXPECTED_CONSTANT_COUNT,
		"链上常量应恰好 %d 个：%s" % [EXPECTED_CONSTANT_COUNT, str(consts.keys())])


# ═══════════════════════════════════════════════════════════════════════════════
# 4. 面仍然可用：构造（[_init] → [_build] 全链）与换页
# ═══════════════════════════════════════════════════════════════════════════════

func test_default_state_and_page_cycle_still_work() -> void:
	# 构造即隐藏（先例 SettingsPanel）、两页已挂、页签行已建——
	# 拆段若把 [_init] 与 [_build] 分到「祖先调后代」的位置，脚本创建期就红。
	var host: Control = HOST_SCRIPT.new()
	add_child_autofree(host)
	host.set("inventory_model", INVENTORY_MODEL_SCRIPT.new(null, null))
	host.set("status_model", STATUS_MODEL_SCRIPT.new(null, null))

	assert_false(host.visible, "挂载即隐藏（靠 open() 才显示）")
	assert_eq(int(host.page_index()), 0, "起手停在背包页")
	assert_not_null(host.page(0), "背包页应已挂上")
	assert_not_null(host.page(1), "角色状态页应已挂上")
	assert_eq(host.page(1).name, "StatusPage", "页节点名由 _add_page 设定")
	assert_true(host.tab_text().contains("[背包]"), "当前页用方括号标记: %s" % host.tab_text())

	host.open()
	assert_true(host.is_open(), "open() 后应处于打开态")
	host.press_tab()
	assert_eq(int(host.page_index()), 1, "页签点击应切下一页")
	assert_true(host.tab_text().contains("[角色状态]"),
		"换页后标记应跟着走: %s" % host.tab_text())
	assert_true(host.page(0).visible == false, "非当前页应隐藏")
	host.close()
	assert_false(host.is_open(), "close() 后应回到关闭态（留树复用）")

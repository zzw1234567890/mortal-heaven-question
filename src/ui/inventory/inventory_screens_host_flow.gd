## InventoryScreensHost 访问与结算面（继承链第二段）——[b]开关 / 换页 / 两页意图[/b]。
##
## [b]本层职责[/b]：宿主「能被问什么」与「页面发来的意图怎么办」。[br]
##   · 开关与查询（[method open] / [method close] / [method is_open] / [method page] /
##     [method page_index] / [method tab_text] / [method press_tab]）——主菜单与集成用例按名
##     调用，一律[b]不触及内部控件路径[/b]；[br]
##   · 换页（[method show_page]）——每次换页都把宿主当前持有的模型补交给目标页
##     （模型的赋值可能晚于建页，理由见 [method _inject_model]）；[br]
##   · 键盘换页（[method _input] / [method _cycle_tab] / [method _on_tab_pressed]）——
##     Tab 与 Shift+Tab 走同一个出口，其余键（左右、Esc）留给当前页；[br]
##   · 两页意图的结算与回填（[method _on_item_use_requested] / [method _on_equip_requested] /
##     [method _on_unequip_requested] / [method _settle_equip] / 两个 [code]_resolve_*[/code]）
##     ——面板只发意图，本宿主交给结算层再把系统给的文案原样回填（ADR-0031 §2）；[br]
##   · 离屏兜底（[method _exit_tree]）——输入锁在退场时释放（防「面板被外部释放、锁留在
##     栈上」）。
##
## [b]本层为什么排在链尾之前[/b]：链尾的 [method _build] / [method _add_page] 反过来要调
## 本段的 [method close]（[code]connect(&"back_requested", close)[/code] 是裸标识符）与三个
## 意图回调，GDScript 解析期只认本段或祖先段——故这一组必须在它们之前。
##
## 来源: ADR-0031 §1/§2、.claude/rules/ui-code.md、
## 先例 [code]shop_screen_access.gd[/code]。

extends "res://src/ui/inventory/inventory_screens_host_contract.gd"


func _exit_tree() -> void:
	_lock.call(&"release")


# ═══════════════════════════════════════════════════════════════════════════════
# 对外
# ═══════════════════════════════════════════════════════════════════════════════

## 打开界面（幂等：已打开时只刷新，不重复申请输入锁）。[br]
## [br]每次打开都让两页现读——关闭期间玩家可能刚打完一场（生命与收藏都变了）。
func open() -> void:
	visible = true
	_lock.call(&"acquire")
	show_page(_tab_index)

## 关闭界面——隐藏但[b]留树[/b]（复用式单例，重开不重建控件）。[br]
## [br]输入锁在这里释放：关闭是「玩家离开这一层」，锁不该留到下次打开。
func close() -> void:
	visible = false
	_lock.call(&"release")


## 是否处于打开态（主菜单据此决定「再点一次是开还是关」）。
func is_open() -> bool:
	return visible


## 切到第 [param p_index] 页（越界夹到合法范围——不崩），并刷新该页。[br]
## [br]换页只刷新目标页：另一页在返回时刷新即可（少一次无用读取）。
func show_page(p_index: int) -> void:
	if _pages.is_empty():
		return
	_tab_index = clampi(p_index, 0, _pages.size() - 1)
	for index: int in range(_pages.size()):
		var page: Control = _pages[index]
		page.visible = index == _tab_index
		if index == _tab_index:
			_inject_model(index)
			page.call(&"refresh")
	_update_tab_text()


## 当前页下标。
func page_index() -> int:
	return _tab_index


## 页签文本（含当前页标记与换页提示）。
func tab_text() -> String:
	return _tab_button.text


## 取某一页（测试与主菜单的取数口——[code]0[/code] 背包 / [code]1[/code] 角色状态）。
func page(p_index: int) -> Control:
	if p_index < 0 or p_index >= _pages.size():
		return null
	return _pages[p_index]


## 测试用：按页签（切到下一页）。
func press_tab() -> void:
	_tab_button.emit_signal(&"pressed")


# ═══════════════════════════════════════════════════════════════════════════════
# 键盘（页签切换——Tab 与 Shift+Tab 都走同一个「下一页 / 上一页」出口）
# ═══════════════════════════════════════════════════════════════════════════════



## 背包页请求使用某一条目——交给结算层，然后把结果文案回填给面板。[br]
## [br][b]面板不参与判断[/b]：用得成用不成、为什么用不成，全是结算层给的
## [code]message[/code]；本宿主只做两件事——把句子显示出来、在真的消耗掉时刷新
## （[code]consumed[/code] 为真才刷新：无谓的刷新会把玩家的游标弹回首行）。[br]
## [br][b]先取文案再刷新[/b]：刷新会重置提示文案（模型缺失/空态都会改写它），
## 顺序反了玩家就看不到系统给的那句话。
func _on_item_use_requested(p_entry: Dictionary) -> void:
	var page: Control = page(0)
	var result: Dictionary = _resolve_pill_use().call(&"use_entry", p_entry)
	var message: String = str(result.get("message", ""))
	if bool(result.get("consumed", false)):
		page.call(&"refresh")
	page.call(&"show_message", message)


## 丹药结算层——注入优先，否则本地 new（它自己去找 Autoload）。
func _resolve_pill_use() -> RefCounted:
	if pill_use != null:
		return pill_use
	return PillUseScript.new()


## 角色状态页请求把某条装给某位道友——交给结算层，再把结果文案回填给面板。[br]
## [br][b]与丹药同一条链路[/b]（见类文档「为什么结算在这里」）：面板不参与判断，
## 用得成用不成、为什么用不成全是结算层给的 [code]message[/code]；[code]changed[/code]
## 为真才刷新（无谓的刷新会把玩家的游标弹回首行）。[br]
## [br][b]先取文案再刷新[/b]：刷新会重置提示文案（模型缺失/空态都会改写它），
## 顺序反了玩家就看不到系统给的那句话。
func _on_equip_requested(p_payload: Dictionary, p_target_character_id: int) -> void:
	_settle_equip(_resolve_equip().call(&"equip", p_payload, p_target_character_id))


## 角色状态页请求卸下某个绑定——同一条链路。
func _on_unequip_requested(p_binding_id: int) -> void:
	_settle_equip(_resolve_equip().call(&"unequip", p_binding_id))


## 回填结算结果（装 / 卸共用——两者的返回形状一致）。
func _settle_equip(p_result: Dictionary) -> void:
	var page: Control = page(1)
	if page == null:
		return
	var message: String = str(p_result.get("message", ""))
	if bool(p_result.get("changed", false)):
		page.call(&"refresh")
	page.call(&"show_message", message)


## 装佩结算层——注入优先，否则本地 new（它自己去找 Autoload）。
func _resolve_equip() -> RefCounted:
	if character_equip != null:
		return character_equip
	return EquipScript.new()


## 把宿主当前持有的模型交给某一页。[br]
## [br][b]为什么每次 [method show_page] 都要再交一次[/b]：模型的赋值可能晚于建页
## ——主菜单先 [code]new[/code] 宿主、再赋 [code]inventory_model[/code] /
## [code]status_model[/code]，而建页发生在宿主的 [code]_init[/code] 里（那时字段还是
## null）。若只认建页那一刻的注入，生产路径会整页走「链路未就绪」的降级分支，
## 而测试路径因为「先赋字段后建页」恰好掩盖了这个顺序问题。每次换页补接线，
## 两条路径就都对了——且仍不缓存快照（读的永远是当前字段）。
func _inject_model(p_index: int) -> void:
	var page: Control = _pages[p_index]
	if not page.has_method(&"set_model"):
		return
	var model: RefCounted = inventory_model if p_index == 0 else status_model
	if model != null:
		page.call(&"set_model", model)


## 页签文本——当前页用方括号括起（同分类栏的双通道标记口径：文字承载状态）。
func _update_tab_text() -> void:
	var parts: Array = []
	for index: int in range(TAB_TEXTS.size()):
		var label: String = str(TAB_TEXTS[index])
		parts.append("[%s]" % label if index == _tab_index else label)
	_tab_button.text = TEXT_TITLE + "：" + "  ".join(parts) + TEXT_TAB_HINT

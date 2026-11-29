class_name InventoryScreensHost
extends "res://src/ui/inventory/inventory_screens_host_flow.gd"
## InventoryScreensHost —— 从主菜单打开的「背包 + 角色状态」双页界面（纯代码构建 UI）。[br]
## [br][b]为什么要一个宿主而不是两个按钮两个铺满层[/b]：两个界面共用同一次打开的
## 生命周期（同一次 Esc 拦截、同一次「返回主菜单」），分两个顶层铺满层会让
## 「返回」的归属变得含糊。本宿主自己带一列窄页签：[b]点页签或按 Tab 换页[/b]，
## 方向键左右仍归各页自己用（背包用它切分类）。[br]
## [br][b]与设置面板的关系[/b]：打开/关闭的形态与 [code]SettingsPanel[/code] 同源
## （主菜单 [code]add_child[/code] 一个覆盖层、[code]visible=false[/code] 起手、
## 复用式单例、[code]_exit_tree[/code] 兜底释放输入锁），但[b]不继承它[/b]：
## 设置面板是 [code]TabContainer[/code] + 逐标签控件树，与这里的两页只读面板没有
## 可复用部分，硬套继承只会让两边都变形。[br]
## [br][b]输入锁用 InputManager.push_lock[/b]（与设置面板同一把）：本宿主的面板是
## 只读的，不需要节点图那种「冻结舞台」语义；锁的作用是让 Esc 的语义在本层收敛，
## 释放走 [code]_exit_tree[/code] 兜底（防「面板被外部释放、锁留在栈上」）。[br]
## [br][b]为什么要 [method InputManager.has_lock] 再 pop[/b]：见
## [code]inventory_input_lock.gd[/code]——[code]InputManager[/code] 连接了
## [code]SceneTree.tree_changed[/code] 并在回调里清空整个锁栈，而本界面每次刷新
## 增删行都会触发一次 [code]tree_changed[/code]；「查询再弹」让日志保持干净。[br]
## [br][b]输入锁拆出去了[/b]：[code]inventory_input_lock.gd[/code] 只做
## 「申请 / 释放 / 兜底」三件事，本宿主留一句转发（拆因见文件行数上限）。[br]
## [br][b]为什么结算（用丹药）在这里而不在面板里[/b]：面板只发
## [signal InventoryScreen.item_use_requested]（「玩家确认了这一行」），由本宿主
## 交给 [code]InventoryPillUse[/code] 结算，再把系统给的文案回填给面板——与
## 商店面板（[code]ShopPanelScreen[/code] 发 [code]purchase_requested[/code]、
## [code]ShopNodePresenter[/code] 调系统）是同一处拆分：面板一旦直调系统，就会
## 长成第二处「谁改了存档」的现场（ADR-0031 §2）。[br]
## [br][b]零状态所有权[/b]（ADR-0031 §2）：本宿主不持有任何玩法数据——每次
## [method open] 都让两页现读（存档在面板关闭期间可能已经变了）。[br]
## [br][b]文案本地化豁免[/b]：与 inventory_screen / character_status_screen 同源口径。
##
## 来源: ADR-0031 §1/§2、.claude/rules/ui-code.md、
## 先例 [code]settings_panel.gd[/code]（主菜单内覆盖层 + 输入锁）、
## [code]shop_node_presenter.gd[/code]（面板发意图、宿主调系统）、
## [code]inventory_screen.gd[/code] / [code]character_status_screen.gd[/code]。


func _init() -> void:
	name = "InventoryScreensHost"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false  # 挂载即隐藏（先例 SettingsPanel：靠 open() 才显示）
	_lock = InputLockScript.new(LOCK_SOURCE, input_manager)
	_build()




## 输入事件——Tab 换页；其余（左右键、Esc）交给当前页自己处理。[br]
## [br][b]为什么不拦左右键[/b]：背包页要用它切分类——宿主抢走就等于把页内的
## 交互废掉。宿主的层级是「页的容器」，不该越过页去解释页内的方向语义。[br]
## [br][b]消费即拦断[/b]：Tab 在引擎里是默认的焦点切换键，本层吃掉它才能让
## 「换页」优先于「把焦点挪到下一个按钮」。Esc 由当前页处理并消费（本宿主不重复）。
func _input(p_event: InputEvent) -> void:
	if not visible:
		return
	if not p_event.is_action_pressed(&"ui_focus_next") \
			and not p_event.is_action_pressed(&"ui_focus_prev"):
		return
	_cycle_tab(1 if p_event.is_action_pressed(&"ui_focus_next") else -1)
	get_viewport().set_input_as_handled()


## 切到相邻页（环绕——只有两页）。[br]
## [br]每一页切走前刷新目标页，故「刚炼成的丹」在换页时立刻可见。
func _cycle_tab(p_delta: int) -> void:
	if _pages.is_empty():
		return
	show_page((_tab_index + p_delta + _pages.size()) % _pages.size())


## 页签被点击——切到下一页（鼠标路径与键盘路径同一出口）。
func _on_tab_pressed() -> void:
	_cycle_tab(1)


# ═══════════════════════════════════════════════════════════════════════════════
# 内部
# ═══════════════════════════════════════════════════════════════════════════════

## 构建：遮罩 + 页签行 + 两页（每页自带标题与「返回」，故宿主不重复画标题）。
func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)

	var bar := HBoxContainer.new()
	bar.name = "TabBar"
	bar.set_anchors_preset(Control.PRESET_TOP_LEFT)
	bar.offset_left = 24.0
	bar.offset_top = 16.0
	bar.offset_right = 624.0
	bar.offset_bottom = 56.0
	add_child(bar)

	_tab_button = Button.new()
	_tab_button.name = "TabButton"
	_tab_button.custom_minimum_size = Vector2(560.0, 40.0)
	_tab_button.focus_mode = Control.FOCUS_ALL
	_tab_button.pressed.connect(_on_tab_pressed)
	bar.add_child(_tab_button)
	_update_tab_text()

	_add_page(InventoryScript.new(), inventory_model, "InventoryPage")
	_add_page(StatusScript.new(), status_model, "StatusPage")


## 挂一页并接上它的「返回」出口（返回 = 关闭整个界面，两页同一语义）。[br]
## [br][b]各页用自己的意图信号[/b]（见类文档「为什么结算在这里」）：背包页发
## [code]item_use_requested[/code]，角色状态页发 [code]equip_requested[/code] /
## [code]unequip_requested[/code]——用 [method Node.has_signal] 逐个判一下再连，
## 宿主不该假设每一页都有同一套信号。
func _add_page(p_page: Control, p_model: RefCounted, p_name: String) -> void:
	p_page.name = p_name
	if p_model != null and p_page.has_method(&"set_model"):
		p_page.call(&"set_model", p_model)
	p_page.visible = false
	p_page.connect(&"back_requested", close)
	if p_page.has_signal(&"item_use_requested"):
		p_page.connect(&"item_use_requested", _on_item_use_requested)
	if p_page.has_signal(&"equip_requested"):
		p_page.connect(&"equip_requested", _on_equip_requested)
	if p_page.has_signal(&"unequip_requested"):
		p_page.connect(&"unequip_requested", _on_unequip_requested)
	add_child(p_page)
	_pages.append(p_page)

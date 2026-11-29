extends "res://tests/integration/inventory_ui/inventory_screens_fixture.gd"
## 角色状态页「功法 / 法宝」装佩流程的端到端测试（真实 Autoload + 真实存档 + 真实控件）。[br]
## [br][b]覆盖本轮四条需求的界面侧[/b]：[br]
##   ① 功法 / 法宝栏列出「已装备 + 可装备」，确认后经宿主交结算层装到该角色；[br]
##   ② 已装备的可卸下（拖回栏位区 / 列表里的「卸下」项两条路）；[br]
##   ④ 拖拽有幽灵与落点高亮、无效落点不生效。[br]
## [br][b]需求 ③（战斗拖拽）不在本文件[/b]：它在
## [code]tests/unit/combat_ui/test_combat_drop_ally_target.gd[/code] 与
## [code]test_combat_drag_visual.gd[/code]（纯类，不需要真场景）。[br]
## [br][b]装置见 [inventory_screens_fixture.gd][/b]——本文件复用它的真实存档种子与
## 绑定表清理。[br]
## [br][b]为什么是集成而不是单元[/b]：这条链跨五层（面板 → 交互接线 → 宿主 →
## 结算层 → 绑定系统）外加真实模板注册表；只测结算层会漏掉「装佩节的行根本取不到
## 已装备条目」这类接线缺陷（本仓库有先例）。
##
## 来源: 本轮任务书第 1-2/4 条、design/ux/interaction-patterns.md §装备拖拽（Equip Drag）、
## ADR-0013（绑定系统公开面）、ADR-0031 §2（零状态所有权）。


# ═══════════════════════════════════════════════════════════════════════════════
# 需求 ①：功法栏的取数与装入
# ═══════════════════════════════════════════════════════════════════════════════

func test_technique_section_lists_owned_technique_as_equippable() -> void:
	## 手上有一门功法 → 功法节把它列为「可装备」。[br]
	## [br][b]为什么断言「可装备」这三个字[/b]：状态写进文本（不靠颜色单独区分），
	## 而这三个字正是 [code]CharacterEquipRows[/code] 的产出——界面与文案同源。
	# Arrange
	give_character(0, CHAR_INSTANCE_A, 10, 10)
	var card_id: int = give_card(TECHNIQUE_ID)
	assert_true(card_id > 0, "前置：功法卡应入收藏")
	# Act
	open_page(1)
	_open_equip_section(0)  # 功法
	var rows: Array = rows_of(status_page())
	# Assert
	assert_eq(rows.size(), 1, "应恰有一条可装备条目")
	assert_true(str(rows[0]).contains("可装备"), "状态应写进文本: %s" % str(rows[0]))
	assert_true(str(rows[0]).contains("功法位"), "应写明进哪个槽位: %s" % str(rows[0]))


func test_equipped_technique_shows_as_equipped_and_stays_listed() -> void:
	## 已装在身上的功法[b]照样列出来[/b]并标「已装备」。[br]
	## [br][b]为什么必须列出来[/b]：装上去的东西从栏里消失了，玩家会以为它丢了——
	## 而卸下它的入口也就无处可寻。[br]
	## [br][b]装在用的是同一个实例[/b]：读到的「已装备」段来自绑定表，
	## 「可装备」段按实例反查把已绑走的那张排除——用同一个实例才验得到这条排除。
	# Arrange
	give_character(0, CHAR_INSTANCE_A, 10, 10)
	var card_id: int = give_card(TECHNIQUE_ID)
	assert_true(card_id > 0, "前置：功法卡应入收藏")
	assert_true(bind_technique(CHAR_INSTANCE_A, card_id) > 0, "前置：应装得上")
	# Act
	open_page(1)
	_open_equip_section(0)
	var rows: Array = rows_of(status_page())
	# Assert
	assert_eq(rows.size(), 1, "已装备的那一条应在列表里（且不出现在可装备段）")
	assert_true(str(rows[0]).contains("已装备"), "应标为已装备: %s" % str(rows[0]))


func test_confirming_an_entry_opens_the_target_picker() -> void:
	## 确认一条可装备条目 → 弹出「装入哪位道友」列表（跨区块的正路）。[br]
	## [br][b]为什么不直接装给第一个角色[/b]：装给谁是玩家的决定；替他选一个等于把
	## 一个可撤销的操作变成需要事后纠正的操作。
	# Arrange
	give_character(0, CHAR_INSTANCE_A, 10, 10)
	give_card(TECHNIQUE_ID)
	open_page(1)
	_open_equip_section(0)
	# Act
	status_page().call(&"press_row", 0)
	# Assert
	assert_true(_equip().call(&"is_picker_open"), "应弹出装佩对象列表")
	assert_eq(_equip().call(&"picker_texts").size(), 1, "列表里应有一位可选道友")


func test_picking_an_ally_equips_through_the_settlement_layer() -> void:
	## 在列表里选人 → 界面走宿主 → 结算层 → [b]真实加入绑定表[/b]，
	## 且面板上出现结算层给的中文结果句。[br]
	## [br][b]这条是本轮需求 1 的落地断言[/b]：不直接改存档，全程经
	## [code]BindingManager[/code] 公开面。
	# Arrange
	give_character(0, CHAR_INSTANCE_A, 10, 10)
	var card_id: int = give_card(TECHNIQUE_ID)
	open_page(1)
	_open_equip_section(0)
	status_page().call(&"press_row", 0)
	# Act——选中列表里的第一位道友
	_equip().call(&"press_picker_row", 0)
	# Assert
	assert_eq(int(BindingManager.get_character_by_card(card_id)), CHAR_INSTANCE_A,
			"那张功法应已绑到该道友身上")
	var message: String = str(status_page().call(&"message_text"))
	assert_true(message.contains("已装入"), "面板应显示结算层给的句子: %s" % message)


func test_equip_result_message_comes_from_the_settlement_layer() -> void:
	## 结果句[b]逐字来自结算层[/b]（界面不改写、不自拼）。[br]
	## [br][b]为什么值得锁[/b]：界面自己拼一句「装好了」会与结算层的口径分叉——
	## 拒绝时的那句中文原因（槽满 / 类型不符）正是玩家唯一的线索，不能在面板层被覆盖。
	# Arrange
	give_character(0, CHAR_INSTANCE_A, 10, 10)
	give_card(TECHNIQUE_ID)
	open_page(1)
	_open_equip_section(0)
	status_page().call(&"press_row", 0)
	# Act
	_equip().call(&"press_picker_row", 0)
	var expected: String = "「枯木逢春诀」已装入 林渊 的功法位。"
	# Assert
	assert_eq(str(status_page().call(&"message_text")), expected,
			"面板显示的应是结算层原句")


# ═══════════════════════════════════════════════════════════════════════════════
# 需求 ②：卸下（键盘可达的那条路）
# ═══════════════════════════════════════════════════════════════════════════════

func test_picker_offers_unequip_for_an_equipped_entry() -> void:
	## 已装备条目的列表里[b]第一项是「卸下」[/b]——键盘 / 手柄玩家没有鼠标落点，
	## 这是他们唯一的卸下入口。[br]
	## [br][b]为什么必须排在首位[/b]：上下键从头开始按，卸下是最常做的动作
	## （装上发现不对立刻换）；埋在道友列表后面等于每次都要多按几下。
	# Arrange
	give_character(0, CHAR_INSTANCE_A, 10, 10)
	give_card(TECHNIQUE_ID)
	assert_true(bind_technique(CHAR_INSTANCE_A, 7102) > 0, "前置：应装得上")
	open_page(1)
	_open_equip_section(0)
	# Act
	status_page().call(&"press_row", 0)
	var texts: Array = _equip().call(&"picker_texts")
	# Assert
	assert_eq(texts.size(), 2, "已装备条目：卸下项 + 一位道友")
	assert_true(str(texts[0]).contains("卸下"), "首项应是卸下: %s" % str(texts[0]))


func test_picker_has_no_unequip_option_for_an_unequipped_entry() -> void:
	## 还没装上的条目[b]没有卸下项[/b]——它本来就在行囊里，给一个卸下选项是
	## 承诺一个不成立的动作。
	# Arrange
	give_character(0, CHAR_INSTANCE_A, 10, 10)
	give_card(TECHNIQUE_ID)
	open_page(1)
	_open_equip_section(0)
	# Act
	status_page().call(&"press_row", 0)
	var texts: Array = _equip().call(&"picker_texts")
	# Assert
	assert_eq(texts.size(), 1, "只有道友一项")
	assert_false(str(texts[0]).contains("卸下"), "不该出现卸下项: %s" % str(texts[0]))


func test_picking_unequip_removes_the_binding_through_the_settlement_layer() -> void:
	## 选「卸下」→ 真实绑定表里那一条消失，卡回到未绑定，面板给中文结果句。[br]
	## [br][b]为什么断言 [code]get_character_by_card[/code] 回到 -1[/b]：绑定表被清掉
	## 但反查索引没清，是这套三索引实现里最隐蔽的一类失同步——单看「绑定表少了一条」
	## 看不出来。
	# Arrange
	give_character(0, CHAR_INSTANCE_A, 10, 10)
	var card_id: int = give_card(TECHNIQUE_ID)
	assert_true(bind_technique(CHAR_INSTANCE_A, card_id) > 0, "前置：应装得上")
	open_page(1)
	_open_equip_section(0)
	status_page().call(&"press_row", 0)
	# Act——首项是「卸下」
	_equip().call(&"press_picker_row", 0)
	# Assert
	assert_eq(BindingManager.get_character_by_card(card_id), -1, "卡应回到未绑定状态")
	assert_eq(BindingManager.get_binding_ids_by_character(CHAR_INSTANCE_A).size(), 0,
			"该道友身上不应再有绑定")
	var message: String = str(status_page().call(&"message_text"))
	assert_true(message.contains("已从"), "面板应显示卸下的结果句: %s" % message)


func test_unequip_option_is_cancellable() -> void:
	## 列表按 Esc 取消 → 绑定表一字未动，面板留着。[br]
	## [br][b]为什么锁「什么都没发生」[/b]：取消路径若误发意图，玩家的东西会在他
	## 以为「刚关掉一个列表」的时候被卸下来。
	# Arrange
	give_character(0, CHAR_INSTANCE_A, 10, 10)
	var card_id: int = give_card(TECHNIQUE_ID)
	assert_true(bind_technique(CHAR_INSTANCE_A, card_id) > 0, "前置：应装得上")
	open_page(1)
	_open_equip_section(0)
	status_page().call(&"press_row", 0)
	# Act
	_equip().call(&"press_picker_cancel")
	# Assert
	assert_false(bool(_equip().call(&"is_picker_open")), "列表应关掉")
	assert_eq(BindingManager.get_character_by_card(card_id), CHAR_INSTANCE_A,
			"绑定应原样保留")


# ═══════════════════════════════════════════════════════════════════════════════
# 需求 ④：拖拽反馈（幽灵 + 落点高亮 / 无效落点不生效）
# ═══════════════════════════════════════════════════════════════════════════════

func test_dragging_an_entry_shows_a_ghost_with_its_name() -> void:
	## 按住条目行移动 ≥8px → 出现幽灵，且写着条目名。[br]
	## [br][b]为什么要求有名字[/b]：空幽灵与「没在拖」在屏上分不出来——玩家会以为
	## 拖拽没起来，再按一次。
	# Arrange
	give_character(0, CHAR_INSTANCE_A, 10, 10)
	give_card(TECHNIQUE_ID)
	open_page(1)
	_open_equip_section(0)
	# Act + Assert——拖起来但[b]不松手[/b]（松手才会收幽灵）
	await _settle_layout()
	_start_drag(0)
	assert_true(bool(_ghost().call(&"is_dragging")), "应有幽灵在显示")
	assert_eq(str(_ghost().call(&"ghost_text")), "枯木逢春诀", "幽灵上应是条目名")


func test_dragging_back_to_the_slot_area_highlights_and_unequips() -> void:
	## 拖动已装备条目 → 栏位区高亮（说明「松手会卸下」）→ 松手真的卸下。[br]
	## [br][b]这条同时验两件事[/b]：落点高亮与释放判定走的是同一个判据——
	## 高亮了却不生效是最伤信任的形态。
	# Arrange
	give_character(0, CHAR_INSTANCE_A, 10, 10)
	var card_id: int = give_card(TECHNIQUE_ID)
	assert_true(bind_technique(CHAR_INSTANCE_A, card_id) > 0, "前置：应装得上")
	open_page(1)
	_open_equip_section(0)
	# Act
	await _settle_layout()
	_start_drag(0)
	_move_over_slot_area()
	# Assert——高亮出现在栏位区上（松手前就要看得见）
	assert_true(bool(_ghost().call(&"has_highlight")), "栏位区上应亮起落点")
	assert_eq(_ghost().call(&"highlight_rect"), _slot_area_rect(), "高亮的正是栏位区")
	_release_drag(Vector2.ZERO, true)
	assert_eq(BindingManager.get_character_by_card(card_id), -1, "松回栏位区应卸下")


func test_invalid_drop_does_not_execute_and_shows_a_hint() -> void:
	## 落在无效处（栏位区之外、也没有角色行）→ 不执行、给可读提示。[br]
	## [br][b]「不吞掉输入」的含义[/b]：无效落点要留下可读的后果（一句提示），
	## 而不是静默无反应——后者正是本轮要消灭的失败形态。
	# Arrange
	give_character(0, CHAR_INSTANCE_A, 10, 10)
	var card_id: int = give_card(TECHNIQUE_ID)
	assert_true(bind_technique(CHAR_INSTANCE_A, card_id) > 0, "前置：应装得上")
	open_page(1)
	_open_equip_section(0)
	# Act——松手在列表区之外（面板左上角）
	await _settle_layout()
	_start_drag(0)
	_release_drag(Vector2(2, 2))
	# Assert
	assert_eq(BindingManager.get_character_by_card(card_id), CHAR_INSTANCE_A,
			"无效落点不该卸下")
	assert_true(str(status_page().call(&"message_text")).contains("放不下"),
			"应给一句可读提示: %s" % str(status_page().call(&"message_text")))


func test_unequipped_entry_dropped_on_slot_area_does_nothing() -> void:
	## 把[b]还没装[/b]的条目拖到栏位区 → 无效（它本来就在行囊里，没有「卸下」可言）。[br]
	## [br][b]为什么不能静默成功[/b]：界面会显示「卸下了」而绑定表一字未动——
	## 玩家的认知与存档分叉。
	# Arrange
	give_character(0, CHAR_INSTANCE_A, 10, 10)
	give_card(TECHNIQUE_ID)
	open_page(1)
	_open_equip_section(0)
	# Act
	await _settle_layout()
	_start_drag(0)
	_move_over_slot_area()
	# Assert——无效落点连高亮都不该有（高亮是「松手会生效」的唯一承诺）
	assert_false(bool(_ghost().call(&"has_highlight")), "未装备的条目拖到栏位区不该高亮")
	_release_drag(Vector2.ZERO, true)
	assert_eq(BindingManager.get_binding_ids_by_character(CHAR_INSTANCE_A).size(), 0,
			"不该凭空建出绑定")
	assert_true(str(status_page().call(&"message_text")).contains("放不下"),
			"应给一句可读提示")


func test_drag_does_not_turn_into_a_picker_click() -> void:
	## 拖完那一下[b]不弹出列表[/b]——松手时光标可能仍在行内，行按钮会照常发
	## [signal BaseButton.pressed]。[br]
	## [br][b]为什么必须抑制[/b]：不抑制的观感是「拖完又蹦出一个列表」，
	## 玩家得先关掉它才能继续。
	# Arrange
	give_character(0, CHAR_INSTANCE_A, 10, 10)
	var card_id: int = give_card(TECHNIQUE_ID)
	assert_true(bind_technique(CHAR_INSTANCE_A, card_id) > 0, "前置：应装得上")
	open_page(1)
	_open_equip_section(0)
	# Act——拖回栏位区
	await _settle_layout()
	_start_drag(0)
	_release_drag(Vector2.ZERO, true)
	# Assert
	assert_false(bool(_equip().call(&"is_picker_open")), "拖完不该弹出列表")


# ═══════════════════════════════════════════════════════════════════════════════
# 小节与空态
# ═══════════════════════════════════════════════════════════════════════════════

func test_equip_section_with_nothing_owned_shows_chinese_empty_text() -> void:
	## 行囊里没有可装的功法 → 中文空态（与「属性为空」不是同一句）。
	# Arrange
	give_character(0, CHAR_INSTANCE_A, 10, 10)
	# Act
	open_page(1)
	_open_equip_section(0)
	# Assert
	var message: String = str(status_page().call(&"message_text"))
	assert_false(message.strip_edges().is_empty(), "应有空态文案")
	assert_true(message.contains("功法"), "文案应指向功法栏: %s" % message)


func test_equip_hint_teaches_both_paths() -> void:
	## 装佩节的提示语[b]同时说明回车装入与拖动卸下[/b]——两条路都要让玩家知道。[br]
	## [br][b]为什么提示语也算验收[/b]：只有一条路可达时，另一套输入设备的玩家
	## 会以为功能不存在。
	# Arrange
	give_character(0, CHAR_INSTANCE_A, 10, 10)
	give_card(TECHNIQUE_ID)
	# Act
	open_page(1)
	_open_equip_section(0)
	# Assert
	var hint: String = str(status_page().call(&"message_text"))
	assert_true(hint.contains("回车"), "提示应说清回车做什么: %s" % hint)
	assert_true(hint.contains("拖动"), "提示应说清拖动做什么: %s" % hint)


# ═══════════════════════════════════════════════════════════════════════════════
# 内部：驱动装佩节的交互（面板直调，不依赖真实鼠标坐标）
# ═══════════════════════════════════════════════════════════════════════════════

## 切到装佩节（[param p_extra] 为在角色节之后还要右移几次：0 功法 / 1 法宝）。
func _open_equip_section(p_extra: int) -> void:
	status_page().call(&"_move_section", 3 + p_extra)


## 装佩节的交互接线（面板内部持有——测试通过面板的公开探针取）。[br]
## [br][b]为什么开一个小探针而不是让用例去摸私有字段[/b]：面板的字段名属于实现细节，
## 用例直接 [code]get("_equip")[/code] 会把「字段改名」变成一串测试红——而字段改名
## 本身不是缺陷。探针是公开面的一部分，改名时同步改一处即可。
func _equip() -> RefCounted:
	return status_page().call(&"equip_sections")


## 幽灵控件（拖拽反馈的实证）。
func _ghost() -> Control:
	return _equip().call(&"ghost")


## 放两帧让面板完成布局。[br]
## [br][b]为什么必须有这一步[/b]：控件树挂上之后，容器的位置与尺寸在
## [constant Control.NOTIFICATION_SORT_CHILDREN] 里才算出来——那一帧之前
## [code]get_global_rect()[/code] 全是 [code](0,0,0,0)[/code]。拿这样的矩形去算
## 落点，每次都会落在「哪儿也不是」的地方（先例：部署面板的 GridContainer 同款坑，
## 当时表现为「点第 0 张选中了最后一张」）。[br]
## [br]本文件里凡是[b]依赖真实坐标[/b]的用例（拖拽落点）都要先等它。
func _settle_layout() -> void:
	await get_tree().process_frame
	await get_tree().process_frame


## 从第 [param p_index] 行起拖（[b]不松手[/b]）——用于「拖起来之后屏上有什么」的断言。[br]
## [br][b]事件走 [method CharacterEquipSections.handle_event]（公开面）[/b]而不是直调
## 内部处理函数——面板就是这么把事件转发进来的，用例走同一条路，
## 「面板漏转发」这类接线缺陷才测得出来。[br]
## [br][b]为什么不用真实鼠标事件[/b]：这一层的断言全部落在「手势 → 意图 → 结算」上，
## 与坐标无关；真实鼠标事件的坐标在无头环境下还要另行搭一套几何
## （本仓库的取舍：真实输入路径由 [code]test_deploy_card_click.gd[/code] 一类
## 用例覆盖，这里不重复）。[br]
## [br][b]返回[/b]：该行的全局矩形（起点由它算，松手点也常按它给）。
func _start_drag(p_index: int) -> Rect2:
	var row: Node = _row_button(p_index)
	assert_not_null(row, "前置：第 %d 行应存在" % p_index)
	if row == null:
		return Rect2()
	var rect: Rect2 = (row as Control).get_global_rect()
	_equip().call(&"press_row", row)
	_equip().call(&"handle_event", _motion_event(rect.get_center() + Vector2(40, 0)))
	return rect


## 松手（配合 [method _start_drag]）。[param p_at] 为落点；[param p_in_area] 为真时
## 落在列表容器（栏位区）内。
func _release_drag(p_at: Vector2 = Vector2.ZERO, p_in_area: bool = false) -> void:
	_equip().call(&"handle_event",
			_release_event(_slot_area_point() if p_in_area else p_at))


## 把拖拽中的光标移到栏位区上（不松手——用于「高亮是否亮起」的断言）。
func _move_over_slot_area() -> void:
	_equip().call(&"handle_event", _motion_event(_slot_area_point()))


## 第 [param p_index] 个条目行按钮。
func _row_button(p_index: int) -> Node:
	var box: VBoxContainer = status_page().call(&"item_box")
	if box == null or p_index < 0 or p_index >= box.get_child_count():
		return null
	return box.get_child(p_index)


## 栏位区矩形（列表容器——见 [code]CharacterEquipSections._target_at[/code]）。
func _slot_area_rect() -> Rect2:
	var box: VBoxContainer = status_page().call(&"item_box")
	return (box.get_parent() as Control).get_global_rect()


## 栏位区内的一个点（矩形右下角内——行按钮只占上半部分高度）。[br]
## [br][b]为什么取右下角而不是某个行的位置[/b]：本用例要验的正是
## 「不落在任何行上、但仍在栏位区里」的那种松手。
func _slot_area_point() -> Vector2:
	var rect: Rect2 = _slot_area_rect()
	return Vector2(rect.position.x + rect.size.x - 4.0,
			rect.position.y + rect.size.y - 4.0)


## 鼠标移动事件（越过 8px 阈值）。
func _motion_event(p_pos: Vector2) -> InputEventMouseMotion:
	var event := InputEventMouseMotion.new()
	event.global_position = p_pos
	event.position = p_pos
	return event


## 左键释放事件。
func _release_event(p_pos: Vector2) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = false
	event.global_position = p_pos
	event.position = p_pos
	return event

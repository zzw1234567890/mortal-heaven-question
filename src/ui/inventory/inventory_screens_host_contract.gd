## InventoryScreensHost 声明面（继承链首段）——[b]9 常量 / 10 实例字段[/b]。
##
## [b]本层职责[/b]：整条链的[b]共享声明[/b]，[b]不含任何方法[/b]。[br]
##   · 5 条协作模块常量——背包页 / 角色状态页 / 丹药结算层 / 装佩结算层 / 输入锁持有者。
##     本宿主[b]一个字都不重造[/b]，这五条就是「谁提供什么」的接缝，路径逐字不动；[br]
##   · 1 条锁来源标识 + 3 条界面词条（标题 / 页签文案表 / 换页提示）——文案本地化豁免，
##     与 inventory_screen / character_status_screen 同源口径；[br]
##   · 10 个实例字段——5 个可注入依赖（集成装置按名 [code]set[/code] 进来）+ 3 个运行期
##     状态 + 2 个输入锁相关。[member input_manager] 是带 getter/setter 的属性，反射里那两条
##     [code]@input_manager_getter[/code] / [code]@input_manager_setter[/code] 合成方法由本段产出。
##
## [b]本层为什么落在链首[/b]：各段方法体全靠这些常量与字段，而 GDScript 解析期只认本段或
## [b]祖先段[/b]。声明面独立成段是既有先例（[code]shop_screen_contract.gd[/code] /
## [code]node_move_interactor_contract.gd[/code]）。
##
## [b]链序[/b]（祖先段裸标识符引用不到后代段成员）：[br]
## [code]  inventory_screens_host_contract.gd [/code] ← 本层：常量 / 字段[br]
## [code]  inventory_screens_host_flow.gd     [/code] ← 访问与结算面：开关 / 换页 / 两页意图[br]
## [code]  inventory_screens_host.gd          [/code] ← 链尾：键盘 / 控件树 / 构造[br]
##
## 来源: ADR-0031 §1/§2、.claude/rules/ui-code.md、
## 先例 [code]settings_panel.gd[/code]（主菜单内覆盖层 + 输入锁）。

extends Control



## 两页的脚本（宿主只负责挂载与接线——见上）。[br]
## [br][b]两个模型不经 preload[/b]：它们是外部注入的 RefCounted（装配点在主菜单 /
## 测试装置）——宿主自己 new 一个模型等于绕开注入、在无 Autoload 的环境里静默走降级分支。
const InventoryScript := preload("res://src/ui/inventory/inventory_screen.gd")
const StatusScript := preload("res://src/ui/inventory/character_status_screen.gd")
## 背包内使用丹药的结算层（本宿主是它在生产路径上的唯一调用方）。
const PillUseScript := preload("res://src/feature/inventory/inventory_pill_use.gd")
## 角色装佩 / 卸下的结算层（角色状态页的确认 → 走它；本宿主同样是唯一调用方）。
const EquipScript := preload("res://src/feature/inventory/character_equip.gd")
## 输入锁持有者（申请 / 释放 / 退场兜底——见类文档「输入锁拆出去了」）。
const InputLockScript := preload("res://src/ui/inventory/inventory_input_lock.gd")

## 锁来源标识——与设置面板同一把锁（同一时刻只该有一个全覆盖层）。
const LOCK_SOURCE: StringName = &"inventory_screens"

const TEXT_TITLE: String = "行囊与道友"
## 页签按钮文案（顺序即页序）。
const TAB_TEXTS: Array = ["背包", "角色状态"]
## 页签间的分隔文案（写进页签按钮行，说明还有别的页）。
const TEXT_TAB_HINT: String = "   （Tab 换页）"

## 依赖注入（测试可替换——null 时由各页自己去找 Autoload）。
var inventory_model: RefCounted = null
var status_model: RefCounted = null
## InputManager（写入同时转给锁持有者——该字段是既有注入口，不能悄悄失效）。[br]
## [br][b]为什么用背后字段[/b]：getter 里读同名属性在 GDScript 里会递归调自己，
## 必须落在一个私有字段上；setter 转发是必需的——生产路径在 [code]_init[/code]
## 之后才赋值，只认构造那一刻的注入会让锁永远拿不到管理器。
var input_manager: Node:
	get: return _input_manager
	set(value):
		_input_manager = value
		if _lock != null:
			_lock.call(&"set_input_manager", value)
## 丹药结算层（null 时本地 new——它自己去找 Autoload，全缺时其写入返回失败）。
var pill_use: RefCounted = null
## 装佩 / 卸下结算层（同上——注入优先，否则本地 new）。
var character_equip: RefCounted = null

var _tab_button: Button = null
var _tab_index: int = 0
var _pages: Array = []
## InputManager 的背后字段（见 [member input_manager]）。
var _input_manager: Node = null
## 输入锁持有者（[method _init] 创建——只做申请 / 释放 / 兜底）。
var _lock: RefCounted = null

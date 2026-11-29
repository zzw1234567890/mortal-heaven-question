## CharacterEquip 声明面（继承链首段）——[b]15 常量 / 3 实例字段[/b]。
##
## [b]本层职责[/b]：整条链的[b]共享声明[/b]，[b]不含任何方法[/b]。[br]
##   · 词条常量 [constant CatalogScript]——类型中文名的来源，本模块不另立词表；[br]
##   · 类型 / 槽位字面值（[constant CARD_TYPE_TECHNIQUE] / [constant CARD_TYPE_ARTIFACT] /
##     [constant SLOT_GONGFA] / [constant SLOT_FABAO]）与 [constant SLOT_NAMES]——
##     刻意不引那两个类：本模块要能在卡牌系统 / 绑定系统尚未加载时被解析；[br]
##   · [constant DEFAULT_STACK_LIMIT] 与九条玩家可见文案——本模块是这些句子的唯一来源，
##     面板逐字显示、不改写（文案本地化豁免，与 inventory_pill_use 同源口径）；[br]
##   · 3 个依赖注入字段——测试按名注入桩，生产由 [method set_dependencies]（链尾）接上。
##
## [b]本层为什么落在链首[/b]：各段方法体全靠这些常量（拒绝文案、槽位词条、类型映射），
## 而 GDScript 解析期只认本段或[b]祖先段[/b]。声明面独立成段是既有先例
## （[code]shop_screen_contract.gd[/code] / [code]formation_system_contract.gd[/code]）。
##
## [b]链序[/b]：[br]
## [code]  character_equip_contract.gd [/code] ← 本层：常量 / 字段[br]
## [code]  character_equip_flow.gd     [/code] ← 映射 / 装佩 / 卸下 / 内部辅助 / 解析口[br]
## [code]  character_equip.gd          [/code] ← 链尾：构造与后置注入[br]
##
## 来源: ADR-0013 §关键接口、ADR-0031 §2、GDD binding-system.md §1、
## 先例 [code]inventory_pill_use.gd[/code]（意图 → 结算 → 文案）。

extends RefCounted


## 词条口径（类型中文名——本模块不另立词表）。
const CatalogScript := preload("res://src/feature/inventory/inventory_catalog.gd")

## [code]CardTemplate.CardType[/code] / [code]BindingRecord.BindingSlot[/code] 的字面值。[br]
## [br][b]为什么不引那两个类[/b]：与 [code]InventoryCatalog.CATEGORIES[/code] 同源注记
## ——本模块要能在卡牌系统 / 绑定系统尚未加载时被解析（面板带着它一起 new）。
const CARD_TYPE_TECHNIQUE: int = 1
const CARD_TYPE_ARTIFACT: int = 2
const SLOT_GONGFA: int = 0
const SLOT_FABAO: int = 1
## 槽位类型 → 中文名（界面与文案共用这一处）。
const SLOT_NAMES: Dictionary = {SLOT_GONGFA: "功法", SLOT_FABAO: "法宝"}

## 默认同名叠加上限（模板未声明 [code]stack_limit[/code] 时——与 CardTemplate 默认值同）。
const DEFAULT_STACK_LIMIT: int = 3

## 结果文案（本模块是这些句子的唯一来源）。
const TEXT_NOT_EQUIPPABLE: String = "只有功法与法宝能装入道友之身——这件装不上。"
const TEXT_NO_INSTANCE: String = "这件物品没有可动的实物——装不上身。"
const TEXT_NO_TEMPLATE: String = "这件物品的来历已不可考——装不上身。"
const TEXT_NO_CHARACTER: String = "查无此位道友——无法装佩。"
const TEXT_SLOT_FULL: String = "%s 的%s位已满——先卸下一件再来。"
const TEXT_ALREADY_THERE: String = "这一位道友身上已装不下更多的「%s」了。"
const TEXT_LINK_MISSING: String = "装佩链路未就绪——绑定系统不在场。"
const TEXT_BIND_FAILED: String = "此刻气机不畅，「%s」未能装佩上身。"
const TEXT_NOT_BOUND: String = "这件法器已不在该道友身上——无需卸下。"


## 依赖注入（测试用桩；null 时按 Autoload 查找）。
var gsm: Node = null
var card_system: Node = null
var binding_manager: Node = null

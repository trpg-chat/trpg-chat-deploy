---
version: "alpha"
name: "TRPG Chat · 团录"
description: "TRPG Chat 的跨端界面规范。以暖纸色、墨色和砖红组织跑团记录、运营工具与桌面窗口。"
colors:
  canvas: "#EEE7DA"
  panel: "#FFF9EE"
  text: "#2D2C29"
  muted: "#655A4F"
  primary: "#8C3C2D"
  on-primary: "#FFF8F0"
  dice-panel: "#F5E4D2"
  dice-ink: "#773B25"
typography:
  body:
    fontFamily: '"Noto Sans SC", "PingFang SC", "Microsoft YaHei", system-ui, sans-serif'
    fontSize: 15px
    lineHeight: 1.65
    fontWeight: 400
  heading:
    fontFamily: '"Noto Serif SC", "Songti SC", "SimSun", serif'
    fontSize: 26px
    lineHeight: 1.4
    fontWeight: 650
  number:
    fontFamily: '"IBM Plex Mono", ui-monospace, monospace'
    fontSize: 14px
    lineHeight: 1.5
    fontWeight: 500
rounded:
  control: 6px
spacing:
  control: 8px
  group: 16px
  section: 24px
components:
  conversation:
    backgroundColor: "{colors.panel}"
    textColor: "{colors.text}"
    typography: "{typography.body}"
  navigation:
    backgroundColor: "{colors.canvas}"
    textColor: "{colors.muted}"
  primary-action:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.on-primary}"
    rounded: "{rounded.control}"
  dice-result:
    backgroundColor: "{colors.dice-panel}"
    textColor: "{colors.dice-ink}"
    rounded: "{rounded.control}"
    typography: "{typography.number}"
---

# TRPG Chat · 团录

## Overview

跑团频道既是实时聊天室，也是团后可以重读的记录。用暖纸色、墨色和宋体标题区分阅读页与目录。聊天 Web、运营后台与 Tauri 外壳共用配色、间距和交互层级。

## Colors

暖纸色用于工作区与目录，浅纸色用于正文和任务表面。砖红用于主要操作、当前项和焦点。普通文字使用墨色与次要墨色，掷骰旁注使用暖褐色底和深褐色前景。未读、确认结果和权限状态配合文字、图标或边线表达。常规文字对比至少 4.5:1，识别控件所依赖的边界与键盘焦点至少 3:1。

## Typography

频道标题与用于建立场景的标题可以使用宋体。消息正文、设置表单和审核表格采用中文无衬线，正文行高 1.65。骰式用等宽字体，骰点、时间和审核记录的数字使用等宽数字便于扫读。系统缺少首选字体时使用本地后备字体。

## Layout

- **桌面聊天**从左侧服务器和频道目录定位，进入频道后读取中间的单列正文。消息和输入区共享约 680px 的目标内容宽度。页眉左侧显示当前位置与返回大厅的入口，右侧保留团务、通知和频道操作。跑团工具按需打开，聊天上下文继续可见或可快速返回。
- **手机聊天**在页眉进入目录或频道面板，底部始终可达输入区。遵循安全区和软键盘的可视范围。触控主操作的有效目标至少 44 × 44px。
- **运营后台**以模块导航进入队列，常用状态与筛选放在队列上方，刷新在工具栏右侧。每行的查看或管理入口跟随操作对象。详情先交代对象和上下文，再展示处置选项，确认与取消在底部。
- **桌面外壳**沿用暖纸色窗口栏和砖红主操作。窗口按钮保持当前平台的排列，连接设置在输入区域附近展示错误与后续动作。
- **下载页**按操作系统列出安装包。宽屏将下载按钮和对应平台放在同一行，手机将按钮放在该平台说明下方。网页版入口留在页眉。

## Components

- **消息与掷骰**　作者、时间和正文按时间排列。掷骰旁注同时展示骰式、总值和逐骰结果。引用可跳回原消息，置顶和消息级操作保留在所属频道和消息的上下文中。
- **编辑器**　快捷掷骰放在输入框左侧，发送放在右侧。桌面 Enter 发送，Shift+Enter 换行。中文输入法确认候选时保留字词输入，触屏通过独立按钮发送。发送失败时保留草稿。
- **频道面板**　地图、资料、团务、公告、侧聊和弹幕依照频道能力与权限显示。只读提示与适用时的侧聊入口放在原输入区域。
- **审核表格**　在同一位置查看状态和行级操作。审核确认保留具体对象、原因和上下文，表单的反馈靠近触发操作。全服通知先预览再发布。
- **窗口操作**　桌面菜单与窗体控制保留系统行为，设置表单与网页控件采用相同的视觉层级。

## 人物卡与跑团状态

- 人物卡保存身份、基础属性、初始幸运、技能、装备、法术及背景，并展示由卡面计算的资源上限和起始值。跑团信息的「场次状态」保存当前生命、临时生命、当前理智、当前魔法、当前幸运、资源消耗和临时状态。
- 同一张人物卡可用于多个团。每个团的状态以本团及所属场次、角色为范围独立保存。首次在某团使用人物卡时，可以从卡面初始值建立本团状态。对本场状态的修改只作用于当前团的当前角色，已结束场次的记录保留供回看。
- 后续在跑团频道提供资源加减指令。指令读取本团当前场次选中的角色，支持生命、理智、魔法和幸运的有符号增量。执行前校验权限、场次和数值范围。成功后同步更新跑团信息，并在本团记录操作者、场次、角色、数值项目、变更量及前后数值。同一条已成功执行的指令在重试时只计一次。

## Do's and Don'ts

用 320px、390px、中宽和桌面视口检查长频道名、长消息、骰式、抽屉焦点、选字和软键盘。覆盖主持、玩家和观众。后台检查筛选、粗指针触控和处理结果的可读性。桌面检查连接设置、菜单与窗口控件在各平台的排列。

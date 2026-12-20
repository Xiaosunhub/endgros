extends Node
## Lightweight i18n. Keys are the original English UI strings, so any string
## that is not in the translation table simply renders as English — a missing
## translation can never break the UI. Strings with %d/%s placeholders keep
## the SAME placeholders in every language; call sites do `I18n.t(key) % args`.

signal language_changed

const LANG_EN := "en"
const LANG_ZH := "zh"

## Displayed in the settings language row (each name in its own language).
const LANGUAGES := [
	{"code": "en", "name": "English"},
	{"code": "zh", "name": "简体中文"},
]

var language := LANG_EN

## zh translations, keyed by the exact English source string.
const ZH := {
	# ---------- Title screen ----------
	"▶   PLAY": "▶   开始游戏",
	"≡   SONG LIBRARY": "≡   曲库",
	"?   TUTORIAL": "?   新手教程",
	"⚙   SETTINGS": "⚙   设置",
	"✕   QUIT": "✕   退出",
	"— R H Y T H M  O F  T H E  E N D —": "— 终 焉 之 律 —",
	"TEN KEYS 1-0  /  MOVING JUDGMENT LINE  /  NO MERCY": "十键 1-0  /  移动判定线  /  毫不留情",
	"KEYBOARD  1 2 3 4 5 6 7 8 9 0      TAP / DRAG / FLICK ON THE LINE": "键盘 1 2 3 4 5 6 7 8 9 0      点击 / 接住 / 滑键 落在判定线上",
	"Endgros  v%s  ·  TEN KEYS 1-0": "Endgros  v%s  ·  十键 1-0",
	"GITHUB  SONG  LIBRARY": "GITHUB  曲库",
	"Default song library is ready. Click Fetch index, then Download all.\nPaste another repo's api.github.com/.../contents URL to switch sources.":
		"默认曲库已就绪。点击“获取索引”，再点“下载全部”。\n粘贴其他仓库的 api.github.com/.../contents 地址即可切换来源。",
	"Base URL ending with /": "以 / 结尾的基础地址",
	"Save": "保存",
	"Fetch index": "获取索引",
	"Download all": "下载全部",
	"◀  Back": "◀  返回",
	"Saved.": "已保存。",
	"Enter a base URL first.": "请先输入基础地址。",
	"Fetching library.json...": "正在获取 library.json...",
	"Found %d songs. Click Download all.": "找到 %d 首歌曲，点击下载全部。",
	"Error: ": "错误：",
	"Downloading...": "正在下载...",
	"Downloaded %d packs. Ready to play.": "已下载 %d 个曲包，可以开始游戏。",
	"Downloaded %d. Errors: %s": "已下载 %d 个。错误：%s",
	"[%d/%d] %s": "[%d/%d] %s",

	# ---------- Debug ----------
	"DEBUG": "DEBUG",
	"DEBUG  MODE": "调 试 模 式",
	"Development tools. UNLOCK writes rank A records for every song and difficulty,\nwhich opens all chapters, hidden songs and locked difficulties. CLEAR restores the locks.":
		"开发工具。解锁会为每首歌的每个难度写入 A 评级，\n从而开放全部章节、隐藏曲与锁定难度。清除则恢复锁定。",
	"UNLOCK  EVERYTHING": "解 锁 全 部 内 容",
	"CLEAR  ALL  RECORDS": "清 除 全 部 记 录",
	"Songs: %d      Rank records: %d": "歌曲：%d      评级记录：%d",
	"UNLOCKED: %d records over %d songs. All chapters, hidden songs and difficulties are open.":
		"已解锁 %d 条记录（共 %d 首歌）。所有章节、隐藏曲与难度全部开放。",
	"CLEARED: %d records removed. Chapters and hidden songs are locked again.":
		"已清除 %d 条记录。章节与隐藏曲恢复锁定。",

	# ---------- Settings ----------
	"S E T T I N G S": "设 置",
	"Changes apply immediately and are saved automatically": "更改立即生效并自动保存",
	"MASTER VOLUME": "主音量",
	"JUDGE OFFSET": "判定偏移",
	"NOTE SPEED": "音符速度",
	"LANGUAGE": "语言",
	"JUDGE OFFSET: raise it if you tend to hit LATE, lower it if EARLY.\nNOTE SPEED: how fast notes travel toward the judgment line.":
		"判定偏移：如果你总是打晚了就调高，打早了就调低。\n音符速度：音符飞向判定线的快慢。",
	"◎  AUTO CALIBRATE OFFSET": "◎  自动校准偏移",
	"SHOW FPS": "显示帧率",
	"◉  ON": "◉  开",
	"○  OFF": "○  关",
	"◀  BACK": "◀  返回",

	# ---------- Song select ----------
	"SONG  SELECT": "选 曲",
	"FREE": "自由",
	"FREE PLAY": "自由模式",
	"◇  COMING SOON": "◇  即将推出",
	"▶  TAP AGAIN TO ENTER": "▶  再次点击进入",
	"🔒  LOCKED  —  %s": "🔒  未解锁 — %s",
	"🔒  LOCKED\n%s": "🔒  未解锁\n%s",
	"◀   BACK": "◀   返回",
	"↻   REFRESH": "↻   刷新",
	"LOADING  CHAPTER…": "正在加载章节…",
	"DIFFICULTY": "难度",
	"◀   CHAPTERS": "◀   章节",
	"NO PACKS": "暂无曲包",
	"No packs found.\nUse SONG LIBRARY on the title screen.": "没有找到曲包。\n请在标题界面打开曲库下载。",
	"No difficulties in this pack.": "该曲包没有难度。",
	# chapter names (GameConfig.CHAPTERS)
	"CHAPTER 1 · FIRST LIGHT": "第一章 · 初光",
	"CHAPTER 2 · NIGHTFALL": "第二章 · 夜幕",
	"CHAPTER 3 · AFTER DAWN": "第三章 · 破晓",
	"CHAPTER 4 · NEON STORM": "第四章 · 霓虹风暴",
	"CHAPTER 5 · CROSSFIRE": "第五章 · 交叉火力",
	"CHAPTER 6 · DEEP ECHO": "第六章 · 深渊回响",
	"CHAPTER 7 · SILVER WING": "第七章 · 银翼",
	"CHAPTER 8 · MIDNIGHT LAB": "第八章 · 午夜实验室",
	"CHAPTER 9 · STARFALL": "第九章 · 星陨",
	"CHAPTER 10 · FINALE": "第十章 · 终章",

	# ---------- Gameplay ----------
	"✕  QUIT": "✕  退出",
	"KEYS  1 - 0   |   ESC pause": "按键 1 - 0   |   ESC 暂停",
	"PAUSED": "已暂停",
	"▶  Resume": "▶  继续",
	"↺  Restart": "↺  重开",
	"✕  Quit": "✕  退出",
	"SWIPE!": "滑键！",
	"LOST": "中断",
	"CHORD x%d": "同押 x%d",
	"CHORD CHAIN %d": "同押连击 %d",
	"%d  COMBO": "%d  连击",

	# ---------- Result ----------
	"SCORE": "分数",
	"ACCURACY": "准确率",
	"MAX COMBO": "最大连击",
	"EARLY  %d        LATE  %d": "偏早 %d        偏晚 %d",
	"CHORD  %d groups   MAX x%d   CHAIN %d": "同押 %d 组   最大 x%d   连击 %d",
	"NEW BEST": "新纪录",
	"↻   RETRY": "↻   重试",
	"◀   SONG SELECT": "◀   选曲",

	# ---------- Tutorial ----------
	"TUTORIAL  %d / %d     %s": "教程 %d / %d     %s",
	"WELCOME": "欢迎",
	"TAP": "点击",
	"DRAG": "接住",
	"FLICK": "滑键",
	"HOLD": "长按",
	"CHORD": "同押",
	"WELCOME TO ENDGROS": "欢迎来到 ENDGROS",
	"Ten keys 1-0 light up the cells on the judgment line.\nMouse / touch also works. Press any number key to begin.":
		"数字键 1-0 点亮判定线上的格子。\n鼠标 / 触摸同样可用。按任意数字键开始。",
	"BLUE BAR  /  TAP": "蓝色条  /  点击",
	"Press a number key (1-0) or click the bar\nwhen it lands on the judgment line. Perfect: +/-80ms.":
		"当蓝色条落到判定线上时，按数字键（1-0）或点击它。Perfect：±80ms。",
	"YELLOW BAR  /  DRAG": "黄色条  /  接住",
	"Just HOLD a key down (or HOLD the mouse button)\nas the bar passes. No tapping needed. Perfect: +/-100ms.":
		"黄色条经过时，只需按住按键（或按住鼠标）即可，无需点击。Perfect：±100ms。",
	"PINK BAR  /  FLICK": "粉色条  /  滑键",
	"SWIPE it as it lands: press two adjacent number keys quickly\n(e.g. 1 then 2), or drag the mouse in ANY direction.\nA single click / key press doesn't count. Perfect: +/-140ms.":
		"落线时要“滑”：快速连按两个相邻数字键（如 1 然后 2），\n或朝任意方向拖动鼠标。\n单纯点一下/按一个键不算。Perfect：±140ms。",
	"LONG BLUE  /  HOLD": "长蓝条  /  长按",
	"Press and KEEP HOLDING until the tail clears the line.\nLet go early and it is LOST. A brief slip is forgiven.":
		"按住不要松，直到尾巴完全越过判定线。\n提前松开就会中断；短暂松手会被原谅。",
	"GOLD FLASH  /  CHORD": "金色闪光  /  同押",
	"When TWO bars land at once, press BOTH number keys together.\nChain chords without missing to build CHORD CHAIN.":
		"当两条音符同时落线时，同时按下两个数字键。\n连续同押不 Miss 即可累积同押连击。",
	"MISS — press two keys together": "MISS — 请同时按两个键",
	"MISS — try again": "MISS — 再试一次",
	"LOST — keep holding": "中断 — 请持续按住",
	"SWIPE: press two adjacent keys fast (1 then 2), or drag the mouse": "滑键：快速连按相邻两个键（1 然后 2），或拖动鼠标",

	# ---------- Loading ----------
	"LOADING": "加载中",
	"DIFFICULTY  %s": "难度  %s",
	"NOW LOADING…": "正在加载…",
	"TIP": "提示",
	"LOAD FAILED — %s": "加载失败 — %s",
	"Tap: click the bar as it crosses the line.": "点击：音符经过判定线时点一下。",
	"Drag: just catch it, no click needed.": "接住：经过时按住即可，无需点击。",
	"Flick: swipe in any direction.": "滑键：朝任意方向滑动。",
	"Hold: keep the key down until the tail.": "长按：按住直到尾巴完全越过。",

	# ---------- Calibration ----------
	"JUDGE  CALIBRATION": "判定校准",
	"✓  APPLY & SAVE": "✓  应用并保存",
	"↻  RETRY": "↻  重试",
	"Ready… tap SPACE on the beat": "准备…跟着节拍按空格",
	"Beat %d / %d      Sampled %d / %d": "节拍 %d / %d      已采样 %d / %d",
	"warm-up beat…": "热身拍…",
	"No valid taps captured, please retry": "没有采到有效点击，请重试",
	"Suggested JUDGE OFFSET = %+d ms": "建议判定偏移 = %+d ms",
	"Saved: JUDGE OFFSET = %+d ms": "已保存：判定偏移 = %+d ms",
	"Tap SPACE / click exactly on the beat": "在节拍音的瞬间按空格 / 点击",
	"Median of 8 samples; wild taps are ignored. Result is saved to JUDGE OFFSET in SETTINGS.":
		"取 8 次偏差的中位数，忽略明显按错的拍。结果会保存到设置中的判定偏移。",

	# ---------- GameConfig ----------
	"HD 达到 A 解锁": "达到 HD A 解锁",
	"IN 达到 A 解锁": "达到 IN A 解锁",
	"Clear %s with A or better (any difficulty) to unlock": "任意难度以 A 以上通关 %s 即可解锁",
}

func _ready() -> void:
	language = String(GameConfig.get_value("language", LANG_EN))
	if language != LANG_ZH:
		language = LANG_EN

## Translate a UI string. English source strings pass through unchanged.
func t(text: String) -> String:
	if language == LANG_ZH and ZH.has(text):
		return String(ZH[text])
	return text

func set_language(code: String) -> void:
	if code != LANG_EN and code != LANG_ZH:
		return
	if code == language:
		return
	language = code
	GameConfig.set_value("language", code)
	language_changed.emit()

func is_zh() -> bool:
	return language == LANG_ZH

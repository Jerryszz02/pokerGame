class_name MidnightViews
extends RefCounted

const NAMES := {
	"lantern":["窗边灯火","Window Light"], "moon":["月落长河","Moon River"],
	"rose":["酒红玫瑰","Wine Rose"], "crane":["青纸鹤","Paper Crane"],
	"fox":["狐面","Fox Mask"], "raven":["蚀日渡鸦","Eclipse Raven"],
	"watch":["午夜怀表","Midnight Watch"], "ivy":["常春藤绿","Ivy Green"],
	"tide":["深海潮汐","Deep Tide"], "fan":["绯红折扇","Crimson Fan"]}
const TASKS := {"days":["签到","Check in"],"hands":["结算手数","Hands played"],
	"reviews":["完整复盘","Full replays"],"rank":["摊牌最高牌型","Best showdown"],
	"best":["单手净赢","Best hand profit"],"total":["累计正收益","Total gains"],
	"peak":["结算筹码高点","Peak stack"]}

var host: Control
var views: PracticeViews
var store: PracticeStore
var greeting := ""

func _init(owner: Control) -> void:
	host = owner
	views = host.practice_views
	store = host.practice_store

static func t(zh: String, en: String) -> String:
	return zh if TranslationServer.get_locale().begins_with("zh") else en

static func label(pair: Array) -> String:
	return t(pair[0], pair[1])

static func texture(item: String, fallback: Texture2D) -> Texture2D:
	if item not in NAMES: return fallback
	var path := "res://assets/art/generated/midnight/%s/%s.png" % [Progression.category(item), item]
	return load(path) if ResourceLoader.exists(path) else fallback

func check_in() -> void:
	var before: int = store.state.progress.balance
	var warning := store.notice
	greeting = ""
	if store.check_in():
		greeting = t("签到 +%d", "Check-in +%d") % (store.state.progress.balance - before)
		store.notice = warning
	if store.recovered_entry:
		greeting = t("上场中断，已退 10 分和名额", "Interrupted game refunded +10")
		store.recovered_entry = false
	if not store.can_spend():
		greeting = t("临时或只读 · 暂停兑换和报名","Temporary/read-only · spending off")

func home(box: Control) -> void:
	var p: Dictionary = store.state.progress
	var info := t("余额 %d 分","%d points") % p.balance
	if not greeting.is_empty(): info += "  ·  " + greeting
	var title := views._label(info, 16, host.COLOR_BRASS)
	if not host.compact:
		title.custom_minimum_size.x = 260
		box.custom_minimum_size.x = 260
	box.add_child(title)
	if p.target not in p.owned:
		var remaining: int = Progression.PRICES[p.target] - p.balance
		var hint := t("还差 %d 分","%d to go") % remaining if remaining > 0 else t("可以解锁","Ready to unlock")
		var goal := views._label(label(NAMES[p.target]) + "  ·  " + hint,14)
		goal.autowrap_mode = TextServer.AUTOWRAP_OFF
		box.add_child(goal)
	var entries: BoxContainer = HBoxContainer.new() if host.compact else VBoxContainer.new()
	box.add_child(entries)
	for entry in [[t("任务","Tasks"),"Tasks",tasks],[t("收藏","Collection"),"Collection",collection],[t("十手夜场","Night Cup"),"Night",night]]:
		var button := views._button(entry[0],"Home"+entry[1],entry[2])
		button.custom_minimum_size = Vector2(0,46)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		entries.add_child(button)

func _page(title: String, id: String) -> Control:
	var page := views._page(title, id)
	page.footer.add_child(views._button(t("返回首页","Home"),"RewardsBack",host._show_menu))
	page.body.add_child(views._label(t("余额 %d 分","Balance  ·  %d points") % store.state.progress.balance,20,host.COLOR_BRASS))
	if not store.can_spend(): page.body.add_child(views._label(t("临时或只读存档，无法消费积分。","Temporary or read-only save. Spending disabled.")))
	elif OS.has_feature("web"): page.body.add_child(views._label(t("只保存在此浏览器。清理站点数据会丢失进度。","Local to this browser. Clearing site data erases progress."),14))
	views._store_notice(page.body)
	return page.body

func tasks() -> void:
	var body := _page(t("牌室任务","Tasks"), "TasksPage")
	var p: Dictionary = store.state.progress.duplicate(true)
	var day := maxi(Progression.today(), p.day)
	for weekly in [false,true]:
		var row := Progression.period(p, day, weekly)
		var header := t("每周 · 周一 00:00 重置","Weekly · resets Mon 00:00") if weekly else t("每日 · 本地 00:00 重置","Daily · resets at midnight")
		body.add_child(views._label(header,20,host.COLOR_BRASS))
		var rules := Progression.tasks(day, weekly)
		for key in rules:
			var rule: Array = rules[key]
			var earned := 0
			var next := ""
			for i in range(rule[0].size()):
				var token := "%s%d" % [key,i]
				if row.paid.has(token):
					earned += row.paid[token]
				elif next.is_empty():
					next = "%s / %s" % [_metric(key,row[key],row.stack),_metric(key,rule[0][i],row.stack)]
					if rule.size() == 3: next += t(" 或复盘 %d/%d"," or replay %d/%d") % [row.reviews,rule[2][i]]
					next += "  →  +%d" % rule[1][i]
			if next.is_empty(): next = t("已完成","Complete")
			body.add_child(views._label("%s  ·  %s +%d\n%s" % [label(TASKS[key]),t("已领","earned"),earned,next],16))
	body.add_child(views._label(t("仅计自由对战和练习的已保存手牌。复盘需看完每一步，每手只算一次。","Only saved Free Play and Practice hands count. Watch every step of each distinct replay."),15,host._muted_color()))

func _metric(key: String, value: int, stack: int) -> String:
	match key:
		"rank": return GameLocalization.present(HandEvaluator.RANK_NAMES[value]) if value > 0 else "—"
		"total","best": return "%.2f BB" % (value/100.0)
		"peak": return "%d%% (%d)" % [value,value*stack/100]
	return str(value)

func collection(item: String = "lantern") -> void:
	var body := _page(t("午夜牌室","Midnight Collection"),"CollectionPage")
	var p: Dictionary = store.state.progress
	var kind := Progression.category(item)
	var fallback: Texture2D = host.TABLE_TEXTURE if kind == "tables" else host._atlas_texture(host.CARD_COMPONENTS_TEXTURE,Rect2(735,40,330,455))
	var art: TextureRect = host._texture_rect(texture(item,fallback),TextureRect.STRETCH_KEEP_ASPECT_CENTERED)
	art.custom_minimum_size.y = 162 if host.compact else 200
	art.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	body.add_child(art)
	var title := label(NAMES[item])
	if item not in p.owned:
		if item == "watch":
			title += t(" · 正式场首胜"," · First ranked win")
		elif item in Progression.TROPHIES:
			title += t(" · 正式场 %d 胜"," · %d ranked wins") % Progression.TROPHIES[item]
		else:
			title += t(" · %d 分"," · %d points") % Progression.PRICES[item]
	body.add_child(views._label(title,20,host.COLOR_BRASS))
	var actions := HFlowContainer.new()
	body.add_child(actions)
	if item in p.owned:
		var equip := views._button(t("已装备","Equipped") if p[kind] == item else t("装备","Equip"),"EquipItem",func(): _change("equip",item,item))
		equip.disabled = p[kind] == item or not store.can_spend()
		actions.add_child(equip)
	elif item in Progression.PRICES:
		var buy := views._button(t("解锁","Unlock"),"BuyItem",func():
			var popup: PopupPanel = host._show_text_popup(t("确认解锁","Unlock item"),"%s\n%d → %d" % [label(NAMES[item]),p.balance,p.balance-Progression.PRICES[item]],"ConfirmUnlock")
			popup.get_child(0).add_child(views._button(t("确认兑换","Confirm purchase"),"ConfirmBuy",func():
				popup.hide()
				_change("buy",item,item))))
		buy.disabled = p.balance < Progression.PRICES[item] or not store.can_spend()
		actions.add_child(buy)
		var goal := views._button(t("设为目标","Set goal"),"SetGoal",func(): _change("target",item,item))
		goal.disabled = p.target == item or not store.can_spend()
		actions.add_child(goal)
	for group in ["backs","tables"]:
		body.add_child(views._label(t("卡背","Card backs") if group == "backs" else t("桌布","Table felt"),18,host.COLOR_BRASS))
		var grid := HFlowContainer.new()
		body.add_child(grid)
		var reset := views._button(t("默认","Default"),"Reset"+group,func(): _change("reset",group,item))
		reset.disabled = p[group] == "" or not store.can_spend()
		grid.add_child(reset)
		for key in NAMES:
			if Progression.category(key) != group: continue
			var button := views._button(("◆ " if p[group] == key else "")+label(NAMES[key]),"Preview_"+key,collection.bind(key))
			button.disabled = key == item
			grid.add_child(button)

func _change(action: String, value: String, preview: String) -> void:
	store.shop(action,value)
	collection(preview)

func _confirm_night() -> void:
	var p: Dictionary = store.state.progress.duplicate(true)
	var row := Progression.period(p, Progression.today(), true)
	var text := t("余额 %d → %d 分 · 本周剩余 %d → %d 场\n唯一第一到账 25，并列第一退 10。发牌后主动离开按认输处理，不退分或名额。","Balance %d → %d · Entries left %d → %d\nWin pays 25, tied first returns 10. Leaving after the deal forfeits the entry and points.") % [p.balance,p.balance-10,3-row.entries,2-row.entries]
	var popup: PopupPanel = host._show_text_popup(t("报名十手夜场","Enter Night Cup"),text,"ConfirmNight")
	popup.get_child(0).add_child(views._button(t("确认花费 10 分","Spend 10 points"),"ConfirmEntry",func():
		popup.hide()
		host._start_night(true)))

func night() -> void:
	var body := _page(t("十手夜场","Night Cup"),"NightPage")
	var p: Dictionary = store.state.progress.duplicate(true)
	var day := maxi(p.day,Progression.today())
	var row := Progression.period(p,day,true)
	body.add_child(views._label(t("本周剩余 %d/3 场 · 榜分 %d · 累计 %d 胜","%d/3 entries left · Score %d · %d career wins") % [3-row.entries,row.score,p.wins],18))
	body.add_child(views._label(t("3 名困难 AI · 1,000 筹码 · 10/20\n打满 10 手按筹码排名。出局或独赢全桌提前结束。","3 Hard AI · 1,000 chips · 10/20\nMost chips after 10 hands wins. Bust out or take the table to finish early."),16))
	var ranked := views._button(t("正式赛 · 10 分","Ranked · 10 points"),"EnterRanked",_confirm_night)
	ranked.disabled = not store.can_spend() or p.balance < 10 or row.entries >= 3 or p.active != "" or day != Progression.today()
	body.add_child(ranked)
	body.add_child(views._button(t("免费练习 · 不计分","Free practice · unranked"),"EnterNightPractice",func(): host._start_night(false)))
	body.add_child(views._label(t("正式赛到账 / 榜分\n独赢 25 / 3 · 并列第一 10 / 1 · 其余或认输 0 / 0\n首胜解锁午夜怀表，3 胜解锁绯红折扇。","Ranked payout / score\nWin 25 / 3 · Tied first 10 / 1 · Loss or forfeit 0 / 0\nWin once for Midnight Watch, three times for Crimson Fan."),16))
	var best := 0
	for key in p.periods:
		if key.begins_with("w"): best = maxi(best,p.periods[key].score)
	body.add_child(views._label(t("本机周成绩 · 周一重置\n个人最高 %d 榜分","Local results · resets Monday\nPersonal best · %d score") % best,18,host.COLOR_BRASS))
	var weeks: Array = p.periods.keys()
	weeks.sort()
	weeks.reverse()
	for key in weeks:
		if not key.begins_with("w"): continue
		var week: Dictionary = p.periods[key]
		if week.entries == 0: continue
		var date := Time.get_date_string_from_unix_time(int(key.substr(1))*86400)
		body.add_child(views._label(t("%s · %d 场 · %d 榜分","%s · %d entries · %d score") % [date,week.entries,week.score],16))

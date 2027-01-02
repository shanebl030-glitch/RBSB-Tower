## Concrete dialogs. Each is a small ModalDialog subclass with signals for the controller.
class_name Dialogs
extends RefCounted


class ConfirmDialog extends ModalDialog:
	signal confirmed
	signal cancelled

	func _init(title: String, message: String, confirm_text: String, cancel_text: String = "Cancel", danger: bool = false) -> void:
		super()
		name = "ConfirmDialog"
		add_title(title)
		add_text(message, "", 420)
		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_END
		row.add_theme_constant_override("separation", 10)
		content.add_child(row)
		var cancel := UiTheme.button(cancel_text)
		cancel.name = "CancelButton"
		cancel.pressed.connect(func() -> void:
			cancelled.emit()
			close())
		row.add_child(cancel)
		var ok := UiTheme.button(confirm_text, "DangerButton" if danger else "PrimaryButton")
		ok.name = "ConfirmButton"
		ok.pressed.connect(func() -> void:
			confirmed.emit()
			close())
		row.add_child(ok)

	func focus_first() -> void:
		if is_inside_tree():
			(content.find_child("CancelButton", true, false) as Control).grab_focus()


class MessageDialog extends ModalDialog:
	func _init(title: String, message: String) -> void:
		super()
		name = "MessageDialog"
		add_title(title)
		add_text(message, "", 440)
		add_button("OK", close, "PrimaryButton")


## F2/N2: Find. "Find Shano" first (the camera goes to him, or the dialog says where he is), then
## a name search: everyone whose name contains the text, Shano first, then by id, each row with
## role, place and activity so people sharing a name can be told apart. Choosing a row closes
## the dialog and shows that person. Nothing here changes the simulation.
class FindDialog extends ModalDialog:
	const MAX_ROWS := 50
	var _sim: TowerSim
	var _state: TowerState
	var _show_founder: Callable # () -> String: "" when shown, else why he cannot be
	var _choose: Callable # (person id) -> void
	var _query: LineEdit
	var _status: Label
	var _results: VBoxContainer

	func _init(sim: TowerSim, state: TowerState, show_founder: Callable, choose: Callable) -> void:
		super()
		name = "FindDialog"
		_sim = sim
		_state = state
		_show_founder = show_founder
		_choose = choose
		add_title("Find")
		var shano := add_button("Find Shano", _on_shano, "PrimaryButton")
		shano.name = "FindShanoButton"
		_follow_check = CheckBox.new()
		_follow_check.name = "FindFollowCheck"
		_follow_check.text = "Follow the person I choose (the view stays on them)"
		_follow_check.visible = false
		content.add_child(_follow_check)
		content.add_child(HSeparator.new())
		add_text("Or search by name (office workers and residents you have named, and Shano):", "DimLabel", 460)
		_query = LineEdit.new()
		_query.name = "FindQuery"
		_query.placeholder_text = "Name or part of a name"
		_query.max_length = TowerSim.MAX_NAME_LENGTH + 8
		_query.custom_minimum_size = Vector2(460, 0)
		_query.text_changed.connect(_on_query)
		_query.text_submitted.connect(func(_t: String) -> void:
			var first := _first_row()
			if first != null:
				first.pressed.emit())
		content.add_child(_query)
		_status = UiTheme.label("")
		_status.name = "FindStatus"
		_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_status.custom_minimum_size = Vector2(460, 0)
		content.add_child(_status)
		var scroll := ScrollContainer.new()
		scroll.custom_minimum_size = Vector2(460, 0)
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		content.add_child(scroll)
		_results = VBoxContainer.new()
		_results.name = "FindResults"
		_results.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scroll.add_child(_results)
		_scroll = scroll
		add_button("Close", close)
		add_credit()

	var _scroll: ScrollContainer
	var _follow_check: CheckBox

	## Follow Person: shows the "Follow the person I choose" tick, set to `on`; `changed` gets
	## every change (the game remembers it).
	func set_follow_choice(on: bool, changed: Callable) -> void:
		_follow_check.button_pressed = on
		_follow_check.visible = true
		_follow_check.toggled.connect(func(v: bool) -> void: changed.call(v))

	func _on_shano() -> void:
		var why: String = _show_founder.call()
		if why == "":
			close()
		else:
			_status.text = why

	func _first_row() -> Button:
		for c: Node in _results.get_children():
			if c is Button and not c.is_queued_for_deletion():
				return c
		return null

	func _on_query(text: String) -> void:
		for c: Node in _results.get_children():
			_results.remove_child(c)
			c.queue_free()
		var ids := _sim.find_people(text)
		if text.strip_edges() == "":
			_status.text = ""
		elif ids.is_empty():
			_status.text = "No one in the tower has a name containing \"%s\"." % text.strip_edges()
		else:
			_status.text = "%d found%s." % [ids.size(), " (showing the first %d)" % MAX_ROWS if ids.size() > MAX_ROWS else ""]
		for pid: int in ids.slice(0, MAX_ROWS):
			var p: Person = _sim.people[pid]
			var b := UiTheme.button(PersonStatus.result_line(_sim, _state, p))
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			b.custom_minimum_size = Vector2(440, 0)
			b.name = "FindResult%d" % pid
			b.pressed.connect(func() -> void:
				close()
				_choose.call(pid))
			_results.add_child(b)
		# Up to eight rows show without scrolling; more scroll.
		_scroll.custom_minimum_size.y = minf(float(_results.get_child_count()), 8.0) * 38.0


class MainMenu extends ModalDialog:
	const LOGO := "res://assets/branding/rbsb-tower-logo.png"
	signal new_game
	signal load_game
	signal settings
	signal controls
	signal about
	signal quit

	signal import_profile
	signal updates

	## `can_import`: this build keeps its data in the beta channel's own folder, so towers from the
	## standalone betas can be imported (PKG2).
	func _init(has_saves: bool, can_import: bool = false) -> void:
		super()
		name = "MainMenu"
		escape_closes = false
		set_dim(0.25)
		# Shano's logo (assets/branding, owner request 2026-12-30); the plain-text title only if it
		# is missing, so the name is never shown twice.
		var logo_tex := load(LOGO) as Texture2D if ResourceLoader.exists(LOGO) else null
		if logo_tex != null:
			var logo := TextureRect.new()
			logo.name = "Logo"
			logo.texture = logo_tex
			logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			logo.custom_minimum_size = Vector2(420, 84)
			logo.mouse_filter = Control.MOUSE_FILTER_PASS
			HoverTip.set_hint(logo, "RBSB-Tower") # the game's own hover hint (never engine tooltips)
			content.add_child(logo)
		else:
			var title := add_title("RBSB-Tower")
			title.name = "MenuTitle"
			title.add_theme_color_override("font_color", UiTheme.ACCENT)
			title.add_theme_font_size_override("font_size", 40)
			title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var sub := UiTheme.label("Tower construction · v%s" % ProjectSettings.get_setting("application/config/version"), "DimLabel", HORIZONTAL_ALIGNMENT_CENTER)
		content.add_child(sub)
		var build_text := BuildInfo.label()
		if InstallInfo.current().mode == InstallInfo.MODE_PACKAGE:
			build_text += " · beta package"
		var build := UiTheme.label(build_text, "DimLabel", HORIZONTAL_ALIGNMENT_CENTER)
		build.name = "BuildLabel"
		content.add_child(build)
		content.add_child(HSeparator.new())
		for spec: Array in [["New Game", new_game, "PrimaryButton"], ["Load Game", load_game, ""], ["Settings", settings, ""],
				["Updates", updates, ""], ["Controls", controls, ""], ["About & Credits", about, ""], ["Quit", quit, ""]]:
			var sig: Signal = spec[1]
			var b := add_button(spec[0], func() -> void: sig.emit(), spec[2])
			b.custom_minimum_size = Vector2(300, 40)
			if spec[0] == "New Game":
				b.name = "NewGameButton"
			if spec[1] == about:
				b.name = "AboutButton"
			if spec[0] == "Load Game":
				b.disabled = not has_saves
				if not has_saves:
					HoverTip.set_hint(b, "No saved games yet.")
				if can_import:
					var ib := add_button("Import from an Earlier Beta", func() -> void: import_profile.emit())
					ib.name = "ImportButton"
					ib.custom_minimum_size = Vector2(300, 40)
					HoverTip.set_hint(ib, "Copy towers from the earlier standalone betas into this game. Nothing in their folder is changed.")
		add_credit()


## PKG2: choose which towers to copy from an earlier standalone beta, and into which free slot.
## Nothing is chosen until the player chooses; occupied slots are never offered; the import itself
## (ProfileImport.run) checks everything again.
class ImportDialog extends ModalDialog:
	signal import_requested(choices: Dictionary, backups: Dictionary, settings: bool)
	signal choose_folder

	var _targets: Dictionary = {} # source slot -> OptionButton
	var _backup_targets: Dictionary = {} # source slot -> OptionButton for its separate backup (PKG2.1)
	var _settings_box: CheckBox
	var _import_b: Button
	var _note: Label

	func _init(source_shown: String, cands: Array, free: Array[int], settings_ok: bool) -> void:
		super()
		name = "ImportDialog"
		add_title("Import from an Earlier Beta")
		add_text("Towers in %s:" % source_shown, "DimLabel", 560)
		var any := false
		for c: ProfileImport.Candidate in cands:
			_targets[c.slot] = _add_row(c, "Slot %d" % c.slot, "", free)
			any = any or c.importable()
			if c.previous != null:
				_backup_targets[c.slot] = _add_row(c.previous, "Slot %d: its backup (optional)" % c.slot, "Backup", free)
		if not any:
			add_text("There is no tower here that this game can import.", "", 560)
		elif free.is_empty():
			add_text("All three of this game's slots are in use. An import never replaces a tower, so there is no room for one.", "", 560)
		if settings_ok:
			_settings_box = CheckBox.new()
			_settings_box.name = "ImportSettings"
			_settings_box.text = "Also import the earlier beta's settings (this game has none yet)"
			_settings_box.toggled.connect(func(_on: bool) -> void: _refresh())
			content.add_child(_settings_box)
		add_text("Before anything is copied, a backup of this game's saves is made. Nothing in the earlier beta's folder is changed, and a slot that is in use is never offered or replaced.", "DimLabel", 560)
		_note = UiTheme.label("", "DimLabel")
		_note.name = "ImportNote"
		_note.add_theme_color_override("font_color", UiTheme.NEGATIVE)
		content.add_child(_note)
		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_END
		row.add_theme_constant_override("separation", 8)
		content.add_child(row)
		var folder_b := UiTheme.button("Choose Folder…")
		folder_b.name = "ChooseFolderButton"
		HoverTip.set_hint(folder_b, "Import from another folder holding an earlier beta's saves folder.")
		folder_b.pressed.connect(func() -> void: choose_folder.emit())
		row.add_child(folder_b)
		_import_b = UiTheme.button("Import", "PrimaryButton")
		_import_b.name = "ImportNowButton"
		_import_b.pressed.connect(_on_import)
		row.add_child(_import_b)
		var close_b := UiTheme.button("Close")
		close_b.name = "CloseButton"
		close_b.pressed.connect(close)
		row.add_child(close_b)
		_refresh()

	## One source row: what the tower is, and where it should go (Skip until the player chooses).
	func _add_row(c: ProfileImport.Candidate, heading: String, suffix: String, free: Array[int]) -> OptionButton:
		var p := PanelContainer.new()
		p.name = "Source%d%s" % [c.slot, suffix]
		content.add_child(p)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		p.add_child(row)
		var text := VBoxContainer.new()
		text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		text.custom_minimum_size = Vector2(360, 0)
		row.add_child(text)
		text.add_child(UiTheme.label(heading, "HeadingLabel"))
		var dl := UiTheme.label(c.summary, "DimLabel")
		dl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		dl.custom_minimum_size = Vector2(360, 0)
		if c.status == ProfileImport.UNREADABLE or c.status == ProfileImport.NEWER:
			dl.add_theme_color_override("font_color", UiTheme.NEGATIVE)
		text.add_child(dl)
		var o := OptionButton.new()
		o.name = "Target%d%s" % [c.slot, suffix]
		o.add_item("Skip")
		for slot: int in free:
			o.add_item("Into slot %d" % slot)
			o.set_item_metadata(o.item_count - 1, slot)
		o.disabled = not c.importable() or free.is_empty()
		o.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		o.custom_minimum_size = Vector2(150, 0)
		o.item_selected.connect(func(_i: int) -> void: _refresh())
		row.add_child(o)
		return o

	static func _chosen(targets: Dictionary) -> Dictionary:
		var out := {}
		for from: int in targets:
			var o: OptionButton = targets[from]
			if o.selected > 0:
				out[from] = int(o.get_item_metadata(o.selected))
		return out

	func choices() -> Dictionary:
		return _chosen(_targets)

	## PKG2.1: {source slot: destination} for each slot's separate backup the player chose.
	func backup_choices() -> Dictionary:
		return _chosen(_backup_targets)

	func _refresh() -> void:
		var ch := choices()
		var bk := backup_choices()
		var seen := {}
		var clash := false
		for to: int in ch.values() + bk.values():
			clash = clash or seen.has(to)
			seen[to] = true
		_note.text = "Two towers can't go into the same slot." if clash else ""
		var settings := _settings_box != null and _settings_box.button_pressed
		_import_b.disabled = clash or (ch.is_empty() and bk.is_empty() and not settings)

	func _on_import() -> void:
		if not _import_b.disabled:
			import_requested.emit(choices(), backup_choices(), _settings_box != null and _settings_box.button_pressed)


class PauseMenu extends ModalDialog:
	signal resume
	signal save_game
	signal load_game
	signal settings
	signal controls
	signal about
	signal main_menu
	signal quit
	signal updates

	func _init() -> void:
		super()
		name = "PauseMenu"
		var title := add_title("Paused")
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		for spec: Array in [["Resume", resume, "PrimaryButton"], ["Save Game", save_game, ""], ["Load Game", load_game, ""],
				["Settings", settings, ""], ["Updates", updates, ""], ["Controls", controls, ""], ["About & Credits", about, ""],
				["Main Menu", main_menu, ""], ["Quit", quit, ""]]:
			var sig: Signal = spec[1]
			var b := add_button(spec[0], func() -> void: sig.emit(), spec[2])
			b.custom_minimum_size = Vector2(280, 38)
			if spec[1] == about:
				b.name = "AboutButton"
		add_credit()


## PKG3c: Updates. The installed version and how it is installed, and Install from File (a .deb
## with its signed description and signature beside it). Install from File is enabled only in the
## installed beta package with a release key; otherwise the dialog says why. There is no online
## check here: that is PKG4, and only if Shano turns it on.
class UpdatesDialog extends ModalDialog:
	signal install_from_file

	func _init(installed: String, build: String, mode_text: String, can_install: bool, why_not: String) -> void:
		super()
		name = "UpdatesDialog"
		add_title("Updates")
		add_text("Installed version: %s\nBuild: %s\nInstalled as: %s" % [installed, build, mode_text])
		content.add_child(HSeparator.new())
		var b := add_button("Install from File…", func() -> void: install_from_file.emit(), "PrimaryButton" if can_install else "")
		b.name = "InstallFromFileButton"
		b.custom_minimum_size = Vector2(300, 40)
		b.disabled = not can_install
		if not can_install:
			add_text(why_not, "DimLabel")
			HoverTip.set_hint(b, why_not)
		add_text("Choose the update's .deb file. Its signed description (.manifest.json) and signature (.sig) "
				+ "must be in the same folder. Your saves are backed up and checked with the new version first, "
				+ "and the system asks for the administrator password; the game never runs as administrator.", "DimLabel")
		add_button("Close", close)
		add_credit()


## PKG3c: what a verified update will do, before anything is done.
class UpdateConfirmDialog extends ModalDialog:
	signal install_requested

	func _init(manifest: Dictionary, installed: String, key_id: String, save_lines: PackedStringArray) -> void:
		super()
		name = "UpdateConfirmDialog"
		add_title("Install RBSB-Tower %s?" % manifest.version)
		add_text("Installed now: %s\nNew version: %s (signed; key %s…)" % [installed, manifest.version, key_id.substr(0, 16)])
		content.add_child(HSeparator.new())
		add_text("What's new:", "DimLabel")
		add_text(str(manifest.notes))
		content.add_child(HSeparator.new())
		var saves := "\n".join(save_lines) if not save_lines.is_empty() else "   (no saved games yet)"
		add_text(("Before anything is installed:\n• a backup of all your saves is made and kept;\n"
				+ "• the new version must open each save, or nothing is installed:\n%s\n"
				+ "• the system asks for the administrator password.") % saves)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		content.add_child(row)
		var ok := UiTheme.button("Install", "PrimaryButton")
		ok.name = "InstallButton"
		ok.pressed.connect(func() -> void: install_requested.emit())
		row.add_child(ok)
		var cancel := UiTheme.button("Cancel")
		cancel.name = "CancelButton"
		cancel.pressed.connect(close)
		row.add_child(cancel)
		add_credit()


## PKG3c: shown while the saves are checked and the system asks for the password. No buttons: the
## steps cannot be stopped half-way from here (cancel the password prompt instead).
class UpdateProgressDialog extends ModalDialog:
	func _init() -> void:
		super()
		name = "UpdateProgressDialog"
		escape_closes = false
		add_title("Installing the update…")
		add_text("Backing up your saves and checking them with the new version, then the system asks for the "
				+ "administrator password. To stop, cancel the password prompt.")


## PKG3c: installed. The running game's files have been replaced, so it only offers a restart or a
## quit; it never carries on over the new files.
class UpdateDoneDialog extends ModalDialog:
	signal restart_now
	signal quit_now

	func _init(version: String, snapshot_shown: String) -> void:
		super()
		name = "UpdateDoneDialog"
		escape_closes = false
		add_title("Update installed")
		add_text("RBSB-Tower %s is installed. Restart the game to use it.\n\nA backup of your saves from just before the update is in %s." % [version, snapshot_shown])
		var r := add_button("Restart Now", func() -> void: restart_now.emit(), "PrimaryButton")
		r.name = "RestartNowButton"
		var q := add_button("Quit", func() -> void: quit_now.emit())
		q.name = "QuitButton"
		add_credit()


class SaveLoadDialog extends ModalDialog:
	signal slot_chosen(slot: int, use_backup: bool)

	var saving: bool

	## `current_slot`: the slot the open tower belongs to (0 = none), marked "This tower".
	var current_slot: int = 0

	func _init(p_saving: bool, infos: Array[SaveStore.SlotInfo], folder: String, p_current_slot: int = 0) -> void:
		super()
		saving = p_saving
		current_slot = p_current_slot
		name = "SaveDialog" if saving else "LoadDialog"
		add_title("Save Game" if saving else "Load Game")
		for info: SaveStore.SlotInfo in infos:
			content.add_child(_slot_row(info))
		var where := add_text("Saves are stored in:\n%s" % folder, "DimLabel", 520)
		where.name = "FolderLabel"
		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_END
		content.add_child(row)
		var close_b := UiTheme.button("Close")
		close_b.name = "CloseButton"
		close_b.pressed.connect(close)
		row.add_child(close_b)

	func _slot_row(info: SaveStore.SlotInfo) -> PanelContainer:
		var p := PanelContainer.new()
		p.name = "Slot%d" % info.slot
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		p.add_child(row)
		var text := VBoxContainer.new()
		text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		text.custom_minimum_size = Vector2(300, 0)
		row.add_child(text)
		var heading := UiTheme.label("Slot %d" % info.slot, "HeadingLabel")
		if info.slot == current_slot:
			heading.text += " · This tower"
			heading.add_theme_color_override("font_color", UiTheme.ACCENT)
		text.add_child(heading)
		var detail := ""
		if not info.exists:
			detail = "Empty"
		elif info.valid:
			var when := Time.get_datetime_string_from_unix_time(info.saved_at_unix + _tz_offset_seconds(), true) if info.saved_at_unix > 0 else "unknown time"
			var named := " (%d named)" % info.named if info.named > 0 else ""
			detail = "%s · %d people%s · %d rooms · %s\nsaved %s" % [info.game_time, info.people, named,
					info.room_count, Money.format(info.balance), when]
		else:
			detail = "Cannot be loaded: %s" % info.error
			if info.backup_valid:
				detail += "\nA valid backup of the previous save is available."
		var dl := UiTheme.label(detail, "DimLabel")
		dl.name = "Detail"
		dl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		dl.custom_minimum_size = Vector2(300, 0)
		if info.exists and not info.valid:
			dl.add_theme_color_override("font_color", UiTheme.NEGATIVE)
		text.add_child(dl)
		if saving:
			var b := UiTheme.button("Save here", "PrimaryButton")
			b.name = "SaveButton"
			b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			b.pressed.connect(func() -> void: slot_chosen.emit(info.slot, false))
			row.add_child(b)
		else:
			var b := UiTheme.button("Load", "PrimaryButton")
			b.name = "LoadButton"
			b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			b.disabled = not info.valid
			b.pressed.connect(func() -> void: slot_chosen.emit(info.slot, false))
			row.add_child(b)
			if info.backup_valid:
				var bb := UiTheme.button("Load backup")
				bb.name = "LoadBackupButton"
				HoverTip.set_hint(bb, "Load the save that was in this slot before the most recent save.")
				bb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				bb.pressed.connect(func() -> void: slot_chosen.emit(info.slot, true))
				row.add_child(bb)
		return p

	static func _tz_offset_seconds() -> int:
		return int(Time.get_time_zone_from_system().get("bias", 0)) * 60


class SettingsDialog extends ModalDialog:
	signal changed

	var _body: ScrollContainer
	var _inner: VBoxContainer
	var _outer: VBoxContainer
	var _fitting := false

	func _init(settings: SettingsStore, people_sprites_installed: bool = false, people_note: String = SpritePeople.PLACEHOLDER_NOTE) -> void:
		super()
		name = "SettingsDialog"
		add_title("Settings")
		# The rows scroll when the window is short (a 720 px-high view holds them all only barely), so Close
		# always stays on screen: the rows are added to a scrolling body, Close below it (as AboutDialog).
		_body = ScrollContainer.new()
		_body.name = "SettingsBody"
		_body.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		content.add_child(_body)
		_inner = VBoxContainer.new()
		_inner.add_theme_constant_override("separation", 10)
		_body.add_child(_inner)
		_outer = content
		content = _inner
		_toggle("Fullscreen (F11)", settings.fullscreen, func(v: bool) -> void:
			settings.fullscreen = v
			changed.emit())
		_toggle("Vertical sync", settings.vsync, func(v: bool) -> void:
			settings.vsync = v
			changed.emit())
		_toggle("Show construction grid (G)", settings.show_grid, func(v: bool) -> void:
			settings.show_grid = v
			changed.emit())
		_toggle("Show frame rate", settings.show_fps, func(v: bool) -> void:
			settings.show_fps = v
			changed.emit())
		var names: Array[String] = []
		names.assign(SettingsStore.UI_SCALE_NAMES)
		_choice("Interface size", "InterfaceSizeChoice", names, SettingsStore.UI_SCALES.find(settings.ui_scale),
				"Smaller text and panels leave more room for the tower. The interface always fits the window.",
				func(i: int) -> void:
					settings.ui_scale = SettingsStore.UI_SCALES[i]
					changed.emit())
		var caps: Array[String] = []
		for c: int in SettingsStore.FPS_CAPS:
			caps.append("Off" if c == 0 else str(c))
		_choice("Frame rate cap", "FrameCapChoice", caps, SettingsStore.FPS_CAPS.find(settings.max_fps),
				"Limits frames per second to save power and heat. Vertical sync can limit it further.",
				func(i: int) -> void:
					settings.max_fps = SettingsStore.FPS_CAPS[i]
					changed.emit())
		# B1: People style. Classic is the rollback; a private build with the sets installed starts
		# with MakeHuman (owner decision 2026-12-30). A pick here is kept as the player's choice.
		var styles: Array[String] = ["Classic", "MakeHuman (preview)"]
		_choice("People style", "PeopleStyleChoice", styles, SettingsStore.PEOPLE_STYLES.find(settings.people_style),
				"Classic: the original drawn figures. MakeHuman (preview): pre-rendered 3D people, walking only.",
				func(i: int) -> void:
					settings.choose_people_style(SettingsStore.PEOPLE_STYLES[i])
					changed.emit())
		var note := people_note + " Sitting, sleeping and lift riders stay Classic for now."
		if not people_sprites_installed:
			var mh := content.find_child("PeopleStyleChoice1", true, false) as Button
			if mh != null:
				mh.disabled = true
			note = "MakeHuman people are not installed in this build, so Classic is used."
		var nl := add_text(note, "DimLabel", 360)
		nl.name = "PeopleStyleNote"
		# Stage 3 integration (James 8302881646): the 2.5D interiors, in development. Classic is today's drawing and
		# the rollback; the private development build starts on B. A pick here is kept as the player's choice.
		var looks: Array[String] = ["Classic", "2.5D A", "2.5D B"]
		_choice("Interiors (in development)", "InteriorStyleChoice", looks, InteriorDepth.STYLES.find(settings.interior_style),
				"Classic: the original flat rooms. 2.5D A: rooms with depth, tops only. 2.5D B: depth with side faces.",
				func(i: int) -> void:
					settings.choose_interior_style(InteriorDepth.STYLES[i])
					changed.emit())
		var il := add_text("In development: offices, cafés, flats and the Manager's Office only (lobbies, stairs and shafts "
				+ "stay Classic). Not final artwork.", "DimLabel", 360)
		il.name = "InteriorStyleNote"
		add_text("Settings are saved automatically.", "DimLabel", 360)
		content = _outer
		add_button("Close", close, "PrimaryButton")
		resized.connect(_fit_body)
		_inner.minimum_size_changed.connect(_fit_body)
		_fit_body.call_deferred()

	## All the rows when they fit, else what the window leaves after the title, Close, padding and a margin.
	func _fit_body() -> void:
		if not is_inside_tree() or _fitting:
			return
		_fitting = true
		for l: Node in _inner.find_children("*", "Label", true, false):
			var lab := l as Label
			lab.custom_minimum_size.y = 0.0
			lab.custom_minimum_size.y = ceilf(lab.get_minimum_size().y)
		var want := _inner.get_combined_minimum_size()
		var others := content.get_combined_minimum_size().y - _body.get_combined_minimum_size().y
		var pad := panel.get_theme_stylebox("panel").get_minimum_size().y
		var avail := size.y - others - pad - 32.0
		var bar := _body.get_v_scroll_bar().get_combined_minimum_size().x
		_body.custom_minimum_size = Vector2(want.x + bar + 4.0, clampf(ceilf(want.y) + 2.0, 80.0, maxf(80.0, avail)))
		_fitting = false

	func _toggle(text: String, value: bool, on_change: Callable) -> void:
		var c := CheckButton.new()
		c.text = text
		c.name = text.get_slice(" (", 0).replace(" ", "") + "Toggle"
		c.button_pressed = value
		c.focus_mode = Control.FOCUS_ALL
		c.toggled.connect(on_change)
		content.add_child(c)

	## A row of toggle buttons (no popup menus: see HoverTip for why the game creates no popups).
	## The buttons are named <node_name>0, <node_name>1, ...
	func _choice(text: String, node_name: String, items: Array[String], selected: int, hint: String, on_change: Callable) -> void:
		content.add_child(UiTheme.label(text))
		var row := HBoxContainer.new()
		row.name = node_name
		row.add_theme_constant_override("separation", 6)
		var group := ButtonGroup.new()
		for i in items.size():
			var b := UiTheme.button(items[i])
			b.name = "%s%d" % [node_name, i]
			b.toggle_mode = true
			b.button_group = group
			b.focus_mode = Control.FOCUS_ALL
			b.set_pressed_no_signal(i == maxi(selected, 0))
			HoverTip.set_hint(b, hint)
			b.pressed.connect(func() -> void: on_change.call(i))
			row.add_child(b)
		content.add_child(row)


## About & Credits (owner-approved content, Issue #4). The RBSB expansion and roles are
## kept word for word (the motto line was removed at the owner's request, 8064023051); the
## creator's name uses the owner's standing spelling. Human authorship
## and AI assistance are stated separately, and naming the AI and engine projects is said not to
## be an endorsement by them. The text scrolls when the window is small, so Close stays on screen.
class AboutDialog extends ModalDialog:
	const RBSB := "RBSB — Respect Between Solid Brothers"
	const CREDITS: Array = [
		["Shane BlackbuRn", "Creator & Creative Director"],
		["Claude (Anthropic)", "AI Development & Software Engineering"],
		["James (ChatGPT / OpenAI)", "AI Design, Quality Assurance & Technical Review"],
	]
	const BODY_W := 600.0

	var _body: ScrollContainer
	var _inner: VBoxContainer
	var _fitting := false

	## people_credit: the MakeHuman people attribution when they are installed ("" otherwise).
	func _init(people_credit: String = "") -> void:
		super()
		name = "AboutDialog"
		var t := add_title("RBSB-Tower")
		t.add_theme_color_override("font_color", UiTheme.ACCENT)
		var heading := UiTheme.label("About & Credits", "DimLabel")
		content.add_child(heading)
		_body = ScrollContainer.new()
		_body.name = "CreditsBody"
		_body.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		content.add_child(_body)
		_inner = VBoxContainer.new()
		_inner.add_theme_constant_override("separation", 10)
		_body.add_child(_inner)
		var rbsb := _text(RBSB, "HeadingLabel")
		rbsb.name = "RbsbLine"
		rbsb.add_theme_color_override("font_color", UiTheme.ACCENT)
		_inner.add_child(HSeparator.new())
		var ch := UiTheme.label("Credits", "HeadingLabel")
		ch.name = "CreditsHeading"
		_inner.add_child(ch)
		var grid := GridContainer.new()
		grid.name = "CreditRows"
		grid.columns = 2
		grid.add_theme_constant_override("h_separation", 24)
		grid.add_theme_constant_override("v_separation", 8)
		_inner.add_child(grid)
		for row: Array in CREDITS:
			grid.add_child(UiTheme.label(row[0]))
			var role := UiTheme.label(row[1], "DimLabel")
			role.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			role.custom_minimum_size = Vector2(320, 0)
			grid.add_child(role)
		grid.add_child(UiTheme.label("Godot Engine and third-party contributors"))
		var eng := UiTheme.label("Godot Engine %s (MIT licence, © Juan Linietsky, Ariel Manzur and Godot Engine contributors) and the components it bundles, including the Open Sans font (SIL OFL 1.1). Full notices below." % Engine.get_version_info()["string"], "DimLabel")
		eng.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		eng.custom_minimum_size = Vector2(320, 0)
		grid.add_child(eng)
		if not people_credit.is_empty():
			grid.add_child(UiTheme.label("MakeHuman people (preview)"))
			var pc := UiTheme.label(people_credit, "DimLabel")
			pc.name = "PeopleCredit"
			pc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			pc.custom_minimum_size = Vector2(320, 0)
			grid.add_child(pc)
		_text("Shane BlackbuRn is the human author of RBSB-Tower and decides what it is. Claude and James are AI assistants that helped build and review it under his direction. Naming Anthropic, OpenAI and the Godot Engine project here is an acknowledgement, not an endorsement by them.", "DimLabel")
		_inner.add_child(HSeparator.new())
		_text("Version %s (in development; not a release), %s" % [ProjectSettings.get_setting("application/config/version"), BuildInfo.label()], "DimLabel")
		var install := InstallInfo.current()
		_text("%s. Saves and settings: %s" % [install.summary(), install.shown_data_dir()], "DimLabel")
		if people_credit.is_empty():
			_text("An original 2D tower construction game. All artwork is drawn procedurally by the game itself; no third-party art, audio or code from other games is used.", "DimLabel")
		else:
			_text("An original 2D tower construction game. All artwork is drawn procedurally by the game itself, except the optional MakeHuman preview people, which are pre-rendered from the CC0 assets and motion credited above. No art, audio or code from other games is used.", "DimLabel")
		_text("Works fully offline. No accounts, telemetry, advertising or network access.", "DimLabel")
		var credit := _text(CREDIT, "HeadingLabel")
		credit.name = "CreditLine"
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		content.add_child(row)
		var notices := UiTheme.button("Third-party notices")
		notices.name = "ThirdpartynoticesButton"
		notices.pressed.connect(func() -> void: NoticesDialog.new().open_in(get_parent()))
		row.add_child(notices)
		var report := UiTheme.button("System report")
		report.name = "SystemreportButton"
		report.pressed.connect(func() -> void: SystemReportDialog.new().open_in(get_parent()))
		row.add_child(report)
		add_button("Close", close, "PrimaryButton")
		resized.connect(_fit_body)
		_inner.minimum_size_changed.connect(_fit_body)
		_fit_body.call_deferred()

	func _text(text: String, variation: String) -> Label:
		var l := UiTheme.label(text, variation)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size = Vector2(BODY_W, 0)
		_inner.add_child(l)
		return l

	## The whole text when it fits, else what the window leaves after the title, buttons, padding
	## and a margin (it then scrolls).
	func _fit_body() -> void:
		if not is_inside_tree() or _fitting:
			return
		_fitting = true
		# Whole-pixel label heights: fractional heights (e.g. 26.52 px) are summed for the minimum
		# size differently from how they are laid out, so the last line could end past the scroll
		# range (the same engine rounding HelpDialog works around).
		for l: Node in _inner.find_children("*", "Label", true, false):
			var lab := l as Label
			lab.custom_minimum_size.y = 0.0
			lab.custom_minimum_size.y = ceilf(lab.get_minimum_size().y)
		var want := _inner.get_combined_minimum_size()
		var others := content.get_combined_minimum_size().y - _body.get_combined_minimum_size().y
		var pad := panel.get_theme_stylebox("panel").get_minimum_size().y
		var avail := size.y - others - pad - 32.0
		var bar := _body.get_v_scroll_bar().get_combined_minimum_size().x
		_body.custom_minimum_size = Vector2(want.x + bar + 4.0, clampf(ceilf(want.y) + 2.0, 80.0, maxf(80.0, avail)))
		_fitting = false


## The engine's licence and every bundled component's copyright and licence (ThirdPartyNotices,
## identical to the package's THIRD-PARTY-NOTICES.txt). Scrolls; Esc or Close returns.
class NoticesDialog extends ModalDialog:
	var _scroll: ScrollContainer

	func _init() -> void:
		super()
		name = "NoticesDialog"
		add_title("Third-party notices")
		_scroll = ScrollContainer.new()
		_scroll.name = "NoticesScroll"
		_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		content.add_child(_scroll)
		var body := UiTheme.label(ThirdPartyNotices.text(), "DimLabel")
		body.name = "NoticesText"
		body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		body.custom_minimum_size = Vector2(640, 0)
		_scroll.add_child(body)
		add_text("Also in THIRD-PARTY-NOTICES.txt next to the game.", "DimLabel", 640)
		add_button("Close", close, "PrimaryButton")
		resized.connect(_fit)
		_fit.call_deferred()

	func _fit() -> void:
		if not is_inside_tree():
			return
		var others := content.get_combined_minimum_size().y - _scroll.get_combined_minimum_size().y
		var pad := panel.get_theme_stylebox("panel").get_minimum_size().y
		var avail := size.y - others - pad - 32.0
		var bar := _scroll.get_v_scroll_bar().get_combined_minimum_size().x
		_scroll.custom_minimum_size = Vector2(640.0 + bar + 4.0, clampf(avail, 80.0, 560.0))


## Shows SystemReport, with Copy and Save buttons (saved beside the game's saves; never sent).
class SystemReportDialog extends ModalDialog:
	var report: String
	var status: Label

	func _init(save_dir: String = "user://") -> void:
		super()
		name = "SystemReportDialog"
		add_title("System report")
		report = SystemReport.build()
		var scroll := ScrollContainer.new()
		scroll.custom_minimum_size = Vector2(620, 330)
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		content.add_child(scroll)
		var body := UiTheme.label(report, "DimLabel")
		body.name = "ReportText"
		body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		body.custom_minimum_size = Vector2(600, 0)
		scroll.add_child(body)
		status = add_text("Useful for hardware testing and bug reports. Nothing is sent anywhere.", "DimLabel", 620)
		status.name = "ReportStatus"
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		content.add_child(row)
		var copy := UiTheme.button("Copy to clipboard")
		copy.name = "CopyReportButton"
		copy.pressed.connect(func() -> void:
			DisplayServer.clipboard_set(report)
			status.text = "Copied to the clipboard.")
		row.add_child(copy)
		var save := UiTheme.button("Save to file")
		save.name = "SaveReportButton"
		save.pressed.connect(func() -> void:
			var path := SystemReport.save(report, save_dir)
			status.text = ("Saved to %s" % path) if path != "" else "Could not save the report (the folder is not writable).")
		row.add_child(save)
		add_button("Close", close, "PrimaryButton")


class HelpDialog extends ModalDialog:
	## The rows scroll when they do not fit the window (any size or UI scale), so Close stays on
	## screen however long the list grows.
	var _rows: ScrollContainer
	var _grid: GridContainer

	func _init() -> void:
		super()
		name = "HelpDialog"
		add_title("Controls")
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override("h_separation", 28)
		grid.add_theme_constant_override("v_separation", 5)
		_grid = grid
		_rows = ScrollContainer.new()
		_rows.name = "HelpRows"
		_rows.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		_rows.add_child(grid)
		content.add_child(_rows)
		for pair: Array in [
				["Left click", "Build / select / demolish (depending on tool)"],
				["Right click or Esc", "Cancel the current tool"],
				["Left drag (Select tool)", "Pan the view (a click without moving inspects)"],
				["Hold Space + left drag", "Pan the view with any tool (nothing is built)"],
				["Right or middle drag", "Pan the view"],
				["W A S D / arrow keys", "Pan the view"],
				["Mouse wheel / + and -", "Zoom in and out"],
				["Home", "Reset the view to the plot"],
				["Q", "Select tool"],
				["1 – 4", "Room tools"],
				["5 / 6", "Stairs / lift shaft (drag over the floors to serve)"],
				["7", "Manager's Office: Shano's own office, one per tower; his base while a lobby can reach it"],
				["Drag a lift's end handle", "Select tool: extend or shorten the shaft (preview first; Esc or right click cancels)"],
				["Lift inside a lobby", "A shaft may stand in a lobby; keep 2 free bays as its entrance. Click the shaft to reach the lobby"],
				["Lift through rooms", "Shafts may pass through cafés, offices and flats (they stay open), never through stairs; keep 3 clear bays between lifts"],
				["Lift floors (zoning)", "Under Stops at, click a floor to pass it (free, undoable). Ground floor and both ends always stop; nobody cut off"],
				["Move a stair flight", "Select it, press Move this flight (from $4,000), click a new place on its floors. Only when clear; nobody cut off"],
				["Stairs through rooms", "$2,000 extra per room passed; every room keeps every place and its way in, else refused"],
				["X or Delete", "Demolish tool (a connected lobby is removed as a whole)"],
				["Lunch breaks", "Office staff take one between 11:30 and 14:00, at staggered times; a café seats up to 16 for lunch, else they eat at their desks"],
				["Room lights", "On while someone is in; homes go dark while residents sleep. Cafés: interim hours 10:00–20:00"],
				["Green glow on stairs", "Emergency exit signs: a separate safety lighting layer, always on"],
				["Space (tap)", "Pause / resume time"],
				["[ and ]  (or , and .)", "Slower / faster (1×, 3×, 10×)"],
				["Ctrl+Z / Ctrl+Y", "Undo / redo"],
				["Ctrl+S / Ctrl+O", "Save / load"],
				["B", "Finances: accounts, occupancy and traffic"],
				["Ctrl+F / Find", "Find Shano (the view goes to him) or anyone you have named"],
				["Follow", "Person panel or Find: the view stays on them as they move. Stop, Esc, Home or a pan stops it"],
				["Click a person", "Select tool: who they are and what they are doing; name office workers and residents"],
				["G", "Toggle construction grid"],
				["F11", "Toggle fullscreen"],
				["F1", "This help"],
				["Esc (no tool active)", "Pause menu"]]:
			grid.add_child(UiTheme.label(pair[0]))
			grid.add_child(UiTheme.label(pair[1], "DimLabel"))
		add_button("Close", close, "PrimaryButton")
		resized.connect(_fit_rows)
		_grid.sort_children.connect(_cover_rows)
		_fit_rows.call_deferred()

	## Gives the rows their full height when it fits, else what the window leaves after the
	## title, the Close button, the panel's padding and a margin.
	func _fit_rows() -> void:
		if not is_inside_tree():
			return
		# Whole-pixel row heights: label heights are fractional (e.g. 20.875 px), and Godot's
		# GridContainer sums them for its minimum size differently from how it lays them out
		# (4.8 rounds each row up, 4.7.2 down), so the last row could end past the scroll range.
		for c: Node in _grid.get_children():
			var l := c as Control
			l.custom_minimum_size.y = 0.0
			l.custom_minimum_size.y = ceilf(l.get_minimum_size().y)
		var want := _grid.get_combined_minimum_size()
		var others := content.get_combined_minimum_size().y - _rows.get_combined_minimum_size().y
		var pad := panel.get_theme_stylebox("panel").get_minimum_size().y
		var avail := size.y - others - pad - 32.0
		var bar := _rows.get_v_scroll_bar().get_combined_minimum_size().x
		_rows.custom_minimum_size = Vector2(want.x + bar + 4.0, clampf(want.y, 80.0, maxf(80.0, avail)))

	## After each layout pass: if the rows really end below the grid's size, grow the grid to that
	## extent so the scroll range covers every row (a safety net for engine rounding).
	func _cover_rows() -> void:
		var extent := 0.0
		for c: Node in _grid.get_children():
			var ctl := c as Control
			extent = maxf(extent, ctl.position.y + ctl.size.y)
		if extent > _grid.size.y + 0.5:
			_grid.custom_minimum_size.y = ceilf(extent)
			_fit_rows.call_deferred()

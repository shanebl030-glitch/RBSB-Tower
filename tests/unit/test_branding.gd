## Shano's RBSB-Tower logo (owner request, 2026-12-30): shown at the top of the main menu and on
## the start-up splash. The logo replaces the plain-text menu title (which comes back only if the
## picture is missing) and carries the name as its hover hint; the splash fits any window size. Created By Shane BlackbuRn
extends TestCase

const LOGO := "res://assets/branding/rbsb-tower-logo.png"
const SPLASH := "res://assets/branding/rbsb-tower-splash.png"


func test_the_logo_is_a_shipped_resource_of_the_expected_shape() -> void:
	check(ResourceLoader.exists(LOGO), "the logo is imported as a game resource")
	var tex := load(LOGO) as Texture2D
	check(tex != null, "it loads as a texture")
	if tex == null:
		return
	check_eq(tex.get_width(), 1200, "1200 px wide")
	check(tex.get_height() > 150 and tex.get_height() < 300, "a wide name plate (%d px high)" % tex.get_height())


func test_the_main_menu_shows_the_logo_above_the_menu() -> void:
	var menu := Dialogs.MainMenu.new(false)
	tree.root.add_child(menu)
	await wait_frames(2)
	var logo := menu.find_child("Logo", true, false) as TextureRect
	check(logo != null, "the main menu has the logo")
	if logo != null:
		check(logo.texture != null and logo.texture.resource_path == LOGO, "showing Shano's logo")
		check_eq(HoverTip.hint_of(logo), "RBSB-Tower", "its name is its hover hint, for anyone who can't see it")
		check(logo.stretch_mode == TextureRect.STRETCH_KEEP_ASPECT_CENTERED, "never stretched out of shape")
		check(logo.size.y >= 60.0 and logo.size.y <= 140.0, "a sensible height in the menu (%.0f px)" % logo.size.y)
		var aspect := float(logo.texture.get_width()) / logo.texture.get_height()
		var drawn_w := minf(logo.size.x, logo.size.y * aspect)
		check(drawn_w >= 300.0, "drawn wide enough to read (%.0f px)" % drawn_w)
		var new_game := menu.find_child("NewGameButton", true, false) as Control
		if new_game != null:
			check(logo.get_global_rect().end.y <= new_game.get_global_rect().position.y, "above the buttons")
	var title := menu.find_child("MenuTitle", true, false) as Label
	check(title == null or not title.visible, "the logo replaces the plain-text title (no doubled name)")
	menu.queue_free()
	await wait_frames(1)


func test_the_start_up_splash_shows_the_logo_on_the_game_background() -> void:
	check(ProjectSettings.get_setting("application/boot_splash/show_image", false), "the splash shows an image")
	check_eq(str(ProjectSettings.get_setting("application/boot_splash/image", "")), SPLASH, "the logo's splash picture")
	# Keep (1): the 16:9 picture is scaled to fit the window keeping its shape, so the logo (half its
	# width, centred) is half the window wide at any size, including the 1024 px minimum.
	check_eq(int(ProjectSettings.get_setting("application/boot_splash/stretch_mode", 0)), 1, "scaled to fit, keeping its shape")
	var tex := load(SPLASH) as Texture2D
	check(tex != null and tex.get_width() == 1920 and tex.get_height() == 1080, "a 16:9 picture")
	if tex != null:
		var img := tex.get_image()
		check_eq(img.get_pixel(0, 0).a, 0.0, "transparent around the logo, so the dark background shows")
		check(img.get_pixel(960, 540).a > 0.9, "the logo in the middle")
	check_eq(ProjectSettings.get_setting("application/boot_splash/bg_color", Color.BLACK), Color(0.07, 0.09, 0.12, 1), "on the game's dark background")

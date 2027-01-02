## PKG1 (decisions D12/D14, James 8162255336): the game says how it is installed and where its data
## lives. A beta package install (dpkg-owned, under /opt/rbsb-tower-beta) keeps its data in its own
## per-user folder; a portable folder build keeps today's behaviour. The mode comes from the install
## location, never from a file that could be copied.
## Created By Shane BlackbuRn
extends TestCase


func test_a_beta_package_install_is_recognised_by_its_location() -> void:
	var i := InstallInfo.detect("/opt/rbsb-tower-beta/RBSB-Tower.x86_64", "/home/s/.local/share/RBSB-Tower-Beta")
	check_eq(i.mode, InstallInfo.MODE_PACKAGE, "package mode")
	check_eq(i.channel, InstallInfo.CHANNEL_BETA, "beta channel")
	check_eq(i.install_dir, "/opt/rbsb-tower-beta", "install folder")
	check_eq(i.data_dir, "/home/s/.local/share/RBSB-Tower-Beta", "data folder")
	check(i.data_is_separate(), "its data is the beta channel's own folder")


func test_anything_else_is_a_portable_folder() -> void:
	for exe: String in ["/home/s/Downloads/RBSB-Tower/b32/RBSB-Tower.x86_64", "/opt/rbsb-tower-betax/RBSB-Tower.x86_64",
			"/opt/rbsb-tower/RBSB-Tower.x86_64", "/tmp/opt/rbsb-tower-beta/RBSB-Tower.x86_64", "/opt/rbsb-tower-beta/../evil/RBSB-Tower.x86_64",
			"/opt/rbsb-tower-beta/sub/RBSB-Tower.x86_64", ""]:
		var i := InstallInfo.detect(exe, "/home/s/.local/share/RBSB-Tower")
		check_eq(i.mode, InstallInfo.MODE_PORTABLE, "portable: %s" % exe)
		check_eq(i.channel, "", "no channel for a portable folder: %s" % exe)


func test_home_folder_paths_are_shown_with_a_tilde_so_reports_stay_shareable() -> void:
	check_eq(InstallInfo.shown("/home/s/.local/share/RBSB-Tower-Beta", "/home/s"), "~/.local/share/RBSB-Tower-Beta", "data folder")
	check_eq(InstallInfo.shown("/home/s", "/home/s"), "~", "the home folder itself")
	check_eq(InstallInfo.shown("/home/sam/x", "/home/s"), "/home/sam/x", "only the real home folder is shortened")
	check_eq(InstallInfo.shown("/opt/rbsb-tower-beta", "/home/s"), "/opt/rbsb-tower-beta", "other folders unchanged")
	check_eq(InstallInfo.shown("/home/s/x", ""), "/home/s/x", "no HOME: unchanged")
	var port := InstallInfo.detect("/home/s/b32/RBSB-Tower.x86_64", "/home/s/b32/test-profile/RBSB-Tower", "/home/s")
	check_eq(port.summary(), "Portable folder (~/b32)", "a portable folder in the home folder")
	check_eq(port.shown_data_dir(), "~/b32/test-profile/RBSB-Tower", "its data folder")


func test_the_text_shown_in_about_and_the_system_report() -> void:
	var pkg := InstallInfo.detect("/opt/rbsb-tower-beta/RBSB-Tower.x86_64", "/home/s/.local/share/RBSB-Tower-Beta")
	check_eq(pkg.summary(), "Beta package (installed in /opt/rbsb-tower-beta)", "package summary")
	var port := InstallInfo.detect("/home/s/b32/RBSB-Tower.x86_64", "/home/s/b32/test-profile/RBSB-Tower")
	check_eq(port.summary(), "Portable folder (/home/s/b32)", "portable summary")
	check(not port.data_is_separate(), "a portable build shares the normal data folder layout")
	var me := InstallInfo.current()
	check(SystemReport.build().contains("Install: %s" % me.summary()), "the system report names the install")
	check(SystemReport.build().contains("Data folder: %s" % me.shown_data_dir()), "and the data folder (home shown as ~)")
	var about := Dialogs.AboutDialog.new()
	var texts: Array[String] = []
	for c: Node in about.find_children("*", "Label", true, false):
		texts.append((c as Label).text)
	var all := " ".join(texts)
	check(all.contains(me.summary()) and all.contains(me.shown_data_dir()), "About names the install and data folder")
	about.free()

## How this copy of the game is installed and where its data lives (PKG1, decisions D12/D14).
## - Beta package: the rbsb-tower-beta Debian package puts the game in /opt/rbsb-tower-beta (owned by
##   dpkg) with an override.cfg beside the binary that names the beta channel's own per-user data
##   folder, ~/.local/share/RBSB-Tower-Beta. Godot reads override.cfg only from the executable's
##   folder (checked: one in the working folder is ignored).
## - Portable folder: an extracted archive, today's behaviour (data in ~/.local/share/RBSB-Tower, or a
##   test profile when started with play-test-profile.sh).
## The mode is decided from the executable's location, never from a file that could be copied. The
## updater (PKG3) additionally asks dpkg before it does anything in package mode.
## Created By Shane BlackbuRn
class_name InstallInfo
extends RefCounted

const MODE_PACKAGE := "package"
const MODE_PORTABLE := "portable"
const CHANNEL_BETA := "beta"
const PACKAGE_DIR := "/opt/rbsb-tower-beta"
const BETA_DATA_NAME := "RBSB-Tower-Beta"

var mode: String = MODE_PORTABLE
var channel: String = ""
var install_dir: String = ""
var data_dir: String = ""
## The user's home folder; paths inside it are shown as "~/..." so the system report and About
## never carry the user name (the report is made to be shared).
var home: String = ""


static func detect(executable: String, user_data_dir: String, home_dir: String = "") -> InstallInfo:
	var i := InstallInfo.new()
	i.home = home_dir
	i.install_dir = executable.get_base_dir()
	i.data_dir = user_data_dir
	if i.install_dir == PACKAGE_DIR and not executable.contains("/../") and not executable.contains("/./"):
		i.mode = MODE_PACKAGE
		i.channel = CHANNEL_BETA
	return i


static func current() -> InstallInfo:
	return detect(OS.get_executable_path(), OS.get_user_data_dir(), OS.get_environment("HOME"))


## path with the home folder shown as "~" (only the real home folder, never a longer name).
static func shown(path: String, home_dir: String) -> String:
	var h := home_dir.trim_suffix("/")
	if h.is_empty() or h == "/":
		return path
	if path == h:
		return "~"
	if path.begins_with(h + "/"):
		return "~" + path.substr(h.length())
	return path


func shown_data_dir() -> String:
	return shown(data_dir, home)


func data_is_separate() -> bool:
	return data_dir.get_file() == BETA_DATA_NAME


func summary() -> String:
	if mode == MODE_PACKAGE:
		return "Beta package (installed in %s)" % install_dir
	return "Portable folder (%s)" % shown(install_dir, home)

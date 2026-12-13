#!/usr/bin/env bash
if [[ ${BASH_SOURCE[0]} != "$0" ]]; then
  echo 'Run bash taste.sh, do not source it.' >&2
  return 1
fi
set -euo pipefail
umask 077

fail() { printf 'taste: %s\n' "$1" >&2; exit 1; }
digest() {
  local sum
  sum=$(sha256sum < "$1")
  printf '%s' "${sum%% *}"
}

# shellcheck shell=bash
# shellcheck disable=SC2154

taste_tools() {
  local mode=${1-plan} arch name target repo tag asset member digest archive staged
  if [[ $# -gt 0 ]]; then shift; fi
  [[ $mode == plan || $mode == apply ]] || fail 'usage: taste tools [plan|apply] [names...]'
  [[ $(uname -s) == Linux ]] || fail 'the tool archives require Linux'
  arch=$(uname -m)
  case $arch in
    x86_64|aarch64) ;;
    *) fail "unsupported Linux architecture: $arch" ;;
  esac

  local bin_dir=$HOME/.local/bin
  [[ ! -L $HOME/.local && ! -L $bin_dir ]] || fail "refusing symlinked $bin_dir"
  [[ ! -e $HOME/.local || -d $HOME/.local ]] || fail "unsafe $HOME/.local"
  [[ ! -e $bin_dir || -d $bin_dir ]] || fail "unsafe $bin_dir"

  local -a names
  if [[ $# == 0 ]]; then
    names=(starship zoxide fd rg atuin btop fzf)
  else
    names=("$@")
  fi
  for name in "${names[@]}"; do
    case $name in starship|zoxide|fd|rg|atuin|btop|fzf) ;; *) fail "unknown tool: $name" ;; esac
  done

  for name in "${names[@]}"; do
    target=$bin_dir/$name
    if command -v "$name" >/dev/null 2>&1; then
      printf 'taste-tools: %s: available (%s), leaving it unchanged\n' "$name" "$(command -v "$name")"
    elif [[ -L $target ]]; then
      fail "refusing symlinked $target"
    elif [[ -e $target ]]; then
      printf 'taste-tools: %s: present at %s, leaving it unchanged\n' "$name" "$target"
    elif [[ $mode == plan ]]; then
      printf 'taste-tools: %s: would install its pinned upstream release\n' "$name"
    else
      printf 'taste-tools: %s: will install its pinned upstream release\n' "$name"
    fi
  done
  [[ $mode == plan ]] && return 0

  local dep
  for dep in curl tar gzip ln; do
    command -v "$dep" >/dev/null 2>&1 || fail "missing dependency: $dep"
  done
  mkdir -p -- "$bin_dir"
  [[ -d $bin_dir && -w $bin_dir ]] || fail "cannot write $bin_dir"

  local amd64 arm64 url
  for name in "${names[@]}"; do
    target=$bin_dir/$name
    if command -v "$name" >/dev/null 2>&1 || [[ -e $target || -L $target ]]; then continue; fi
    member=$name
    case $name in
      starship)
        repo=starship/starship; tag=v1.28.0
        asset=starship-$arch-unknown-linux-musl
        amd64=fbb1a6b10f148b0cc7a174601430d0f29b80df2a115f2ab2cfc3b1c744df0e04
        arm64=d29296faadd11db877086492dca0a3e8bb042ddaf9c3501323102a35ea20a499
        ;;
      zoxide)
        repo=ajeetdsouza/zoxide; tag=v0.11.0
        asset=zoxide-0.11.0-$arch-unknown-linux-musl
        amd64=566b8401ac2bf1bb8e3c7f823fc7061624b86ad330862ba99bcebd478dce19b0
        arm64=e45793bd38b9ef8aedfda080180a8e34a34ff09a66b0c01f4c610d7ef0ee1bf5
        ;;
      fd)
        repo=sharkdp/fd; tag=v10.5.2
        asset=fd-v10.5.2-$arch-unknown-linux-musl
        member=$asset/fd
        amd64=7e2d07fa2b8807642aaec67b7e2972a9fbe4db26fcb340a7372392db42b26694
        arm64=63ea52cb31586e6d98efa2f06d73d542f16c7d0c4af0f07b579aaf9714cf907a
        ;;
      rg)
        repo=BurntSushi/ripgrep; tag=16.0.0
        asset=ripgrep-16.0.0-$arch-unknown-linux-musl
        member=$asset/rg
        amd64=54268ab4643c00a290a29b0086066d64b3f56236dd805ec64629a86f9bd29fd0
        arm64=374f1886be881e8e8683d7107278f7af1b6017fda75eb97de71f5783f42b0110
        ;;
      atuin)
        repo=atuinsh/atuin; tag=v18.28.0
        asset=atuin-$arch-unknown-linux-musl
        member=$asset/atuin
        amd64=f497f5c9af88c45f2015683330d292939ede572283f86b11bf97102d221e0119
        arm64=8848770807b2a9916d644ab84353f6f897b00ed5f9607d9c06b00d24d48621ba
        ;;
      btop)
        repo=aristocratos/btop; tag=v1.4.8
        asset=btop-$arch-unknown-linux-musl
        member=./btop/bin/btop
        amd64=af589cf82cc9ea9c29ce050b9239a13bef2d1492256d476156e1054a42ce89ad
        arm64=95328e26ab08f42033af26628e2d169206a5a420f35669ce17459ef85114c14c
        ;;
      fzf)
        repo=junegunn/fzf; tag=v0.75.0
        asset=fzf-0.75.0-linux_amd64
        if [[ $arch == aarch64 ]]; then asset=fzf-0.75.0-linux_arm64; fi
        amd64=0d6640f83582d991cf429754baad64b07e3a4e439a6019670f4b91da1314141c
        arm64=bd0717badb6a5620387e014bb94209aac4d9eab6ab77b5348eabb0833aeb4d59
        ;;
    esac
    if [[ $arch == x86_64 ]]; then digest=$amd64; else digest=$arm64; fi
    url=https://github.com/$repo/releases/download/$tag/$asset.tar.gz
    archive=$work/$asset.tar.gz
    curl -q --proto '=https' --proto-redir '=https' -fsSL --max-time 120 -o "$archive" "$url"
    printf '%s  %s\n' "$digest" "$archive" | sha256sum -c - >/dev/null || fail "SHA-256 mismatch for $asset"
    staged=$(mktemp "$bin_dir/.taste-$name.XXXXXXXX")
    tar -xOzf "$archive" "$member" > "$staged" || { rm -f -- "$staged"; fail "cannot extract $name"; }
    chmod 700 "$staged"
    ln -T -- "$staged" "$target" || { rm -f -- "$staged"; fail "refusing to replace $target"; }
    rm -f -- "$staged"
    printf 'taste-tools: installed %s\n' "$target"
  done
}

# Do not run even the candidate's plan until the operator supplies a trusted digest.
taste_update() {
  local url=https://raw.githubusercontent.com/mi-skam/taste-snapshot/main/taste.sh
  local latest=$work/latest sha
  if [[ $# != 0 ]]; then
    [[ $# == 2 && $1 == apply && $2 =~ ^[0-9a-f]{64}$ ]] || fail 'usage: taste update [apply SHA256]'
  fi
  curl -q --proto '=https' --proto-redir '=https' --max-time 45 --max-filesize 1048576 \
    -fsSL -o "$latest" "$url"
  sha=$(digest "$latest")
  printf 'current: %s\nlatest:  %s\n' "$(digest "$work/installer")" "$sha"
  if [[ $# != 0 && $sha != "$2" ]]; then fail 'latest SHA-256 does not match'; fi
  if cmp -s "$work/installer" "$latest"; then echo 'taste: already up to date'; return; fi
  LC_ALL=C diff -u --label current --label latest "$work/installer" "$latest" | cat -v || [[ $? == 1 ]]
  if [[ $# == 0 ]]; then
    echo 'Preview only. Check SHA-256 independently, then: taste update apply SHA256'
  else
    bash "$latest" apply
  fi
}


[[ $EUID != 0 && ${HOME-} == /* && -d $HOME ]] || fail 'use an ordinary account with an absolute HOME'
for tool in sha256sum cmp grep mktemp cp chmod cat mv rm mkdir head tail; do
  command -v "$tool" >/dev/null || fail "missing $tool"
done
case $0 in
  /*) self=$0 ;;
  *) self=$PWD/$0 ;;
esac
cd -- "$HOME"
work=$(mktemp -d .taste-stage.XXXXXXXX)
trap 'rm -rf -- "$work"' EXIT

# Standalone files carry their own checksum as a trailing comment. Strip the
# installed command's stamp before comparing it with a downloaded artifact.
unstamp() {
  local file=$1 target=$2 stamp
  stamp=$(tail -n 1 "$file")
  [[ $stamp == '# taste-sha256 '* || $stamp == '-- taste-sha256 '* ]] || return 1
  head -n -1 "$file" > "$target" || fail "cannot read $file"
  [[ $(digest "$target") == "${stamp##* }" ]] || fail "edited file: $file"
}
if ! unstamp "$self" "$work/installer"; then cp -- "$self" "$work/installer"; fi
mode=${1-plan}
case $mode in
  update) shift; taste_update "$@"; exit ;;
  tools) shift; taste_tools "$@"; exit ;;
  plan|apply) ;;
  *) fail 'usage: taste [plan|apply] [--remove] | update [apply SHA256] | tools [plan|apply] [NAME...]' ;;
esac
remove=false
if [[ $# -gt 1 ]]; then
  [[ $# == 2 && $2 == --remove ]] || fail 'unexpected argument'
  remove=true
fi

cat > "$work/atuin" <<'TASTE_atuin'
# Synced through the hosted server (api.atuin.sh) once a machine is logged in;
# without a login (the servers hold no secrets) it stays local.
auto_sync = true
sync_frequency = "5m"
search_mode = "fuzzy"
TASTE_atuin

cat > "$work/bash" <<'TASTE_bash'
case ":$PATH:" in
  *":$HOME/.local/bin:"*) ;;
  *) export PATH="$HOME/.local/bin:$PATH" ;;
esac
if [ -n "${BASH_VERSION-}" ] && [ -z "${__taste_bash-}" ]; then
  case $- in
    *i*)
      __taste_bash=1
      PS1='\[\e[1;31m\]\h\[\e[0m\] \w\$ '
      HISTSIZE=50000
      HISTCONTROL=ignoredups:ignorespace
      shopt -s histappend extglob
      export LESS='-R -F -X'
export LESSHISTFILE=-
alias ..='cd ..'
alias ...='cd ../..'
alias ....='cd ../../..'
alias .....='cd ../../../..'
alias rcd='cd "$(mktemp -d)"'
if command -v starship >/dev/null 2>&1; then eval "$(starship init bash)"; fi
if command -v zoxide >/dev/null 2>&1; then eval "$(zoxide init bash)"; fi
if command -v atuin >/dev/null 2>&1; then eval "$(atuin init bash --disable-up-arrow --disable-ai)"; fi

      ;;
  esac
fi
TASTE_bash

cat > "$work/btop" <<'TASTE_btop'
#? Config file for btop v.1.4.7

#* Name of a btop++/bpytop/bashtop formatted ".theme" file, "Default" and "TTY" for builtin themes.
#* Themes should be placed in "../share/btop/themes" relative to binary or "$HOME/.config/btop/themes"
color_theme = "Default"

#* If the theme set background should be shown, set to False if you want terminal background transparency.
theme_background = true

#* Sets if 24-bit truecolor should be used, will convert 24-bit colors to 256 color (6x6x6 color cube) if false.
truecolor = true

#* Set to true to force tty mode regardless if a real tty has been detected or not.
#* Will force 16-color mode and TTY theme, set all graph symbols to "tty" and swap out other non tty friendly symbols.
force_tty = false

#* Option to disable presets. Either the default preset, custom presets, or all presets.
#* "Off" All presets are enabled.
#* "Default" preset is disabled.#* "Custom" presets are disabled.#* "All" presets are disabled.
disable_presets = "Off"

#* Define presets for the layout of the boxes. Preset 0 is always all boxes shown with default settings. Max 9 presets.
#* Format: "box_name:P:G,box_name:P:G" P=(0 or 1) for alternate positions, G=graph symbol to use for box.
#* Use whitespace " " as separator between different presets.
#* Example: "cpu:0:default,mem:0:tty,proc:1:default cpu:0:braille,proc:0:tty"
presets = "cpu:1:default,proc:0:default cpu:0:default,mem:0:default,net:0:default cpu:0:block,net:0:tty"

#* Set to True to enable "h,j,k,l,g,G" keys for directional control in lists.
#* Conflicting keys for h:"help" and k:"kill" is accessible while holding shift.
vim_keys = false

#* Disable all mouse events.
disable_mouse = false

#* Rounded corners on boxes, is ignored if TTY mode is ON.
rounded_corners = true

#* Use terminal synchronized output sequences to reduce flickering on supported terminals.
terminal_sync = true

#* Default symbols to use for graph creation, "braille", "block" or "tty".
#* "braille" offers the highest resolution but might not be included in all fonts.
#* "block" has half the resolution of braille but uses more common characters.
#* "tty" uses only 3 different symbols but will work with most fonts and should work in a real TTY.
#* Note that "tty" only has half the horizontal resolution of the other two, so will show a shorter historical view.
graph_symbol = "braille"

# Graph symbol to use for graphs in cpu box, "default", "braille", "block" or "tty".
graph_symbol_cpu = "default"

# Graph symbol to use for graphs in gpu box, "default", "braille", "block" or "tty".
graph_symbol_gpu = "default"

# Graph symbol to use for graphs in cpu box, "default", "braille", "block" or "tty".
graph_symbol_mem = "default"

# Graph symbol to use for graphs in cpu box, "default", "braille", "block" or "tty".
graph_symbol_net = "default"

# Graph symbol to use for graphs in cpu box, "default", "braille", "block" or "tty".
graph_symbol_proc = "default"

#* Manually set which boxes to show. Available values are "cpu mem net proc" and "gpu0" through "gpu5", separate values with whitespace.
shown_boxes = "cpu mem net proc"

#* Update time in milliseconds, recommended 2000 ms or above for better sample times for graphs.
update_ms = 2000

#* Processes sorting, "pid" "program" "arguments" "threads" "user" "memory" "cpu lazy" "cpu direct",
#* "cpu lazy" sorts top process over time (easier to follow), "cpu direct" updates top process directly.
proc_sorting = "cpu lazy"

#* Reverse sorting order, True or False.
proc_reversed = false

#* Show processes as a tree.
proc_tree = false

#* Use the cpu graph colors in the process list.
proc_colors = true

#* Use a darkening gradient in the process list.
proc_gradient = true

#* If process cpu usage should be of the core it's running on or usage of the total available cpu power.
proc_per_core = false

#* Show process memory as bytes instead of percent.
proc_mem_bytes = true

#* Show cpu graph for each process.
proc_cpu_graphs = true

#* Use /proc/[pid]/smaps for memory information in the process info box (very slow but more accurate)
proc_info_smaps = false

#* Show proc box on left side of screen instead of right.
proc_left = false

#* (Linux) Filter processes tied to the Linux kernel(similar behavior to htop).
proc_filter_kernel = false

#* Should the process list follow the selected process when detailed view is open.
proc_follow_detailed = true

#* In tree-view, always accumulate child process resources in the parent process.
proc_aggregate = false

#* Should cpu and memory usage display be preserved for dead processes when paused.
keep_dead_proc_usage = false

#* Sets the CPU stat shown in upper half of the CPU graph, "total" is always available.
#* Select from a list of detected attributes from the options menu.
cpu_graph_upper = "Auto"

#* Sets the CPU stat shown in lower half of the CPU graph, "total" is always available.
#* Select from a list of detected attributes from the options menu.
cpu_graph_lower = "Auto"

#* If gpu info should be shown in the cpu box. Available values = "Auto", "On" and "Off".
show_gpu_info = "Auto"

#* Toggles if the lower CPU graph should be inverted.
cpu_invert_lower = true

#* Set to True to completely disable the lower CPU graph.
cpu_single_graph = false

#* Show cpu box at bottom of screen instead of top.
cpu_bottom = false

#* Shows the system uptime in the CPU box.
show_uptime = true

#* Shows the CPU package current power consumption in watts. Requires running `make setcap` or `make setuid` or running with sudo.
show_cpu_watts = true

#* Show cpu temperature.
check_temp = true

#* Which sensor to use for cpu temperature, use options menu to select from list of available sensors.
cpu_sensor = "Auto"

#* Show temperatures for cpu cores also if check_temp is True and sensors has been found.
show_coretemp = true

#* Set a custom mapping between core and coretemp, can be needed on certain cpus to get correct temperature for correct core.
#* Use lm-sensors or similar to see which cores are reporting temperatures on your machine.
#* Format "x:y" x=core with wrong temp, y=core with correct temp, use space as separator between multiple entries.
#* Example: "4:0 5:1 6:3"
cpu_core_map = ""

#* Which temperature scale to use, available values: "celsius", "fahrenheit", "kelvin" and "rankine".
temp_scale = "celsius"

#* Use base 10 for bits/bytes sizes, KB = 1000 instead of KiB = 1024.
base_10_sizes = false

#* Show CPU frequency.
show_cpu_freq = true

#* Draw a clock at top of screen, formatting according to strftime, empty string to disable.
#* Special formatting: /host = hostname | /user = username | /uptime = system uptime
clock_format = "%X"

#* Update main ui in background when menus are showing, set this to false if the menus is flickering too much for comfort.
background_update = true

#* Custom cpu model name, empty string to disable.
custom_cpu_name = ""

#* Optional filter for shown disks, should be full path of a mountpoint, separate multiple values with whitespace " ".
#* Only disks matching the filter will be shown. Prepend exclude= to only show disks not matching the filter. Examples: disk_filter="/boot /home/user", disks_filter="exclude=/boot /home/user"
disks_filter = ""

#* Show graphs instead of meters for memory values.
mem_graphs = true

#* Show mem box below net box instead of above.
mem_below_net = false

#* Count ZFS ARC in cached and available memory.
zfs_arc_cached = true

#* If swap memory should be shown in memory box.
show_swap = true

#* Show swap as a disk, ignores show_swap value above, inserts itself after first disk.
swap_disk = true

#* If mem box should be split to also show disks info.
show_disks = true

#* Filter out non physical disks. Set this to False to include network disks, RAM disks and similar.
only_physical = true

#* Read disks list from /etc/fstab. This also disables only_physical.
use_fstab = true

#* Setting this to True will hide all datasets, and only show ZFS pools. (IO stats will be calculated per-pool)
zfs_hide_datasets = false

#* Set to true to show available disk space for privileged users.
disk_free_priv = false

#* Toggles if io activity % (disk busy time) should be shown in regular disk usage view.
show_io_stat = true

#* Toggles io mode for disks, showing big graphs for disk read/write speeds.
io_mode = false

#* Set to True to show combined read/write io graphs in io mode.
io_graph_combined = false

#* Set the top speed for the io graphs in MiB/s (100 by default), use format "mountpoint:speed" separate disks with whitespace " ".
#* Example: "/mnt/media:100 /:20 /boot:1".
io_graph_speeds = ""

#* Swap the positions of the upload and download speed graphs. When true, upload will be on top.
swap_upload_download = false

#* Set fixed values for network graphs in Mebibits. Is only used if net_auto is also set to False.
net_download = 100

net_upload = 100

#* Use network graphs auto rescaling mode, ignores any values set above and rescales down to 10 Kibibytes at the lowest.
net_auto = true

#* Sync the auto scaling for download and upload to whichever currently has the highest scale.
net_sync = true

#* Starts with the Network Interface specified here.
net_iface = ""

#* "True" shows bitrates in base 10 (Kbps, Mbps). "False" shows bitrates in binary sizes (Kibps, Mibps, etc.). "Auto" uses base_10_sizes.
base_10_bitrate = "Auto"

#* Show battery stats in top right if battery is present.
show_battery = true

#* Which battery to use if multiple are present. "Auto" for auto detection.
selected_battery = "Auto"

#* Show power stats of battery next to charge indicator.
show_battery_watts = true

#* Set loglevel for "~/.local/state/btop.log" levels are: "ERROR" "WARNING" "INFO" "DEBUG".
#* The level set includes all lower levels, i.e. "DEBUG" will show all logging info.
log_level = "WARNING"

#* Automatically save current settings to config file on exit.
save_config_on_exit = false

#* Measure PCIe throughput on NVIDIA cards, may impact performance on certain cards.
nvml_measure_pcie_speeds = true

#* Measure PCIe throughput on AMD cards, may impact performance on certain cards.
rsmi_measure_pcie_speeds = true

#* Horizontally mirror the GPU graph.
gpu_mirror_graph = true

#* Set which GPU vendors to show. Available values are "nvidia amd intel apple"
shown_gpus = "nvidia amd intel apple"

#* Custom gpu0 model name, empty string to disable.
custom_gpu_name0 = ""

#* Custom gpu1 model name, empty string to disable.
custom_gpu_name1 = ""

#* Custom gpu2 model name, empty string to disable.
custom_gpu_name2 = ""

#* Custom gpu3 model name, empty string to disable.
custom_gpu_name3 = ""

#* Custom gpu4 model name, empty string to disable.
custom_gpu_name4 = ""

#* Custom gpu5 model name, empty string to disable.
custom_gpu_name5 = ""
TASTE_btop

cat > "$work/git" <<'TASTE_git'
[alias]
	a = "add"
	aa = "add --all"
	bd = "branch -d"
	br = "branch"
	c = "commit"
	ca = "commit --amend"
	can = "commit --amend --no-edit"
	cm = "commit -m"
	cp = "cherry-pick"
	d = "diff"
	d- = "diff HEAD~1"
	ds = "diff --staged"
	f = "fetch"
	l1 = "log --oneline --graph --decorate"
	p = "push"
	pf = "push --force-with-lease"
	pl = "pull"
	rb = "rebase"
	ri = "rebase -i"
	rs = "restore --staged"
	s = "stash"
	st = "status"
	stl = "stash list"
	stp = "stash pop"
	sw = "switch"
	swc = "switch -c"
	wt = "worktree"
	wta = "worktree add"
	wtl = "worktree list"
	wtm = "worktree move"
	wtr = "worktree remove"
TASTE_git

cat > "$work/nvim" <<'TASTE_nvim'
vim.g.loaded_node_provider=0;vim.g.loaded_perl_provider=0;vim.g.loaded_ruby_provider=0;vim.g.loaded_python3_provider=0
-- experimental: ui2 - floating cmdline messages
local available, ui = pcall(require, "vim._core.ui2"); if available then ui.enable({}) end

vim.g.mapleader = " "

-- replaces selected text WITHOUT losing what you nanked
vim.keymap.set("x", "p", [["_dP]], { desc = "Paste over selection without losing yanked text" })

-- Delete text without saving it to any register
vim.keymap.set({"n", "v"}, "<leader>d", [["_d]], { desc = "Delete without yanking" })


-- Use <C-c> to escape the current mode
vim.keymap.set("i", "<C-c>", "<Esc>")
vim.keymap.set("n", "<C-c>", ":nohl<CR>", { desc = "Clear, search highlighting", silent = true })

-- Move lines up and down
vim.keymap.set("v", "J", ":m '>+1<CR>gv=gv", { desc = "Move lines down in visual selection" })
vim.keymap.set("v", "K", ":m '<-2<CR>gv=gv", { desc = "Move lines up in visual selection" })

-- Indent and keep selection
vim.keymap.set("v", "<", "<gv", { desc = "Unindent and keep selection" })
vim.keymap.set("v", ">", ">gv", { desc = "Indent and keep selection" })

-- Join the lines but keep the cursor's position
vim.keymap.set("n", "J", "mzJ`z", { desc = "Join lines without moving the cursor" })

-- ============================================================================
-- Dateiexplorer (netrw)
-- ============================================================================

vim.g.netrw_banner = 0 -- Banner im eingebauten Dateiexplorer ausblenden

-- ============================================================================
-- Darstellung
-- ============================================================================

vim.opt.number = true         -- Absolute Nummer auf der aktuellen Zeile
vim.opt.relativenumber = true -- Relative Nummern auf den anderen Zeilen
vim.opt.wrap = false          -- Lange Zeilen nicht visuell umbrechen
vim.opt.scrolloff = 8         -- Möglichst 8 Zeilen Abstand zum Fensterrand halten
vim.opt.signcolumn = "yes"    -- Zeichenspalte dauerhaft reservieren
vim.opt.laststatus = 3        -- Eine gemeinsame Statuszeile für alle Fenster
vim.opt.cmdheight = 0         -- Kommandozeile nur bei Bedarf anzeigen
vim.opt.termguicolors = true  -- RGB-Farben im unterstützten Terminal verwenden
vim.opt.guicursor = ""        -- Keine modusabhängige Cursorform vorgeben

-- ============================================================================
-- Einrückung und Tabs
-- ============================================================================

vim.opt.tabstop = 4       -- Vorhandene Tabulatoren als 4 Spalten darstellen
vim.opt.softtabstop = 4   -- Tab und Backspace arbeiten in 4er-Schritten
vim.opt.shiftwidth = 4    -- Automatische Einrückung und >> / <<: 4 Leerzeichen
vim.opt.expandtab = true  -- Beim Einfügen von Tabs Leerzeichen verwenden
vim.opt.smartindent = true -- Einfache, C-ähnliche automatische Einrückung
-- Dateityp-spezifische Einrückungsregeln können smartindent übersteuern.

-- ============================================================================
-- Suche und Ersetzen
-- ============================================================================

vim.opt.ignorecase = true    -- Groß-/Kleinschreibung bei der Suche ignorieren
vim.opt.smartcase = true     -- Bei Großbuchstaben im Suchmuster berücksichtigen
vim.opt.inccommand = "split" -- Ersetzungen live, bei Bedarf im Vorschaufenster

-- ============================================================================
-- Fensteraufteilung
-- ============================================================================

vim.opt.splitbelow = true -- Neue horizontale Splits unterhalb öffnen
vim.opt.splitright = true -- Neue vertikale Splits rechts öffnen

-- ============================================================================
-- Dateien und persistenter Undo-Verlauf
-- ============================================================================

vim.opt.swapfile = false -- Keine Swap-Dateien zur Wiederherstellung anlegen
vim.opt.backup = false   -- Nach dem Schreiben keine Backup-Datei behalten

vim.opt.undodir = vim.fn.stdpath("data") .. "/undo"
vim.opt.undofile = true -- Undo-Verlauf beim Speichern dauerhaft sichern
-- Undo ersetzt keine Wiederherstellung ungespeicherter Änderungen per Swap.

-- ============================================================================
-- Zwischenablage und Dateinamen
-- ============================================================================

if vim.fn.has("clipboard") == 1 then vim.opt.clipboard:append("unnamedplus") end -- Systemzwischenablage verwenden
-- Benötigt einen funktionierenden Clipboard-Provider (:checkhealth vim.provider).
-- Auch Löschoperationen können dadurch die Systemzwischenablage überschreiben.

vim.opt.isfname:append("@-@") -- Literales @ als Teil von Dateinamen erkennen

-- ============================================================================
-- Kopierten Text kurz hervorheben
-- ============================================================================

vim.api.nvim_create_autocmd("TextYankPost", {
    group = vim.api.nvim_create_augroup("HighlightYank", { clear = true }),
    desc = "Kopierten Text kurz hervorheben",
    callback = function()
        (vim.hl or vim.highlight).on_yank()
    end,
})
TASTE_nvim

cat > "$work/starship" <<'TASTE_starship'
add_newline = true
continuation_prompt = "[▸▹ ](dimmed white)"
format = """
($nix_shell$container$fill$git_metrics
)$cmd_duration$shlvl$shell$env_var$jobs$sudo$character"""
right_format = '([\[](dimmed white)${hostname}${localip}[\]](dimmed white) )$username$singularity$kubernetes$directory$vcsh$fossil_branch$git_branch$git_commit$git_state$git_status$hg_branch$pijul_channel$docker_context$package$c$cpp$cmake$cobol$daml$dart$deno$dotnet$elixir$elm$erlang$fennel$golang$guix_shell$haskell$haxe$helm$java$julia$kotlin$gradle$lua$nim$nodejs$ocaml$opa$perl$php$pulumi$purescript$python$raku$rlang$red$ruby$rust$scala$solidity$swift$terraform$vlang$vagrant$zig$buf$conda$pixi$meson$spack$memory_usage$aws$gcloud$openstack$azure$crystal$custom$status$os$battery$time'

[aws]
disabled = true
format = " [aws](italic) [$symbol $profile $region]($style)"
style = "bold blue"
symbol = "▲ "

[battery]
charging_symbol = "[↑](italic bold green)"
discharging_symbol = "↓"
empty_symbol = "▃"
format = "[ $percentage $symbol]($style)"
full_symbol = "█"
unknown_symbol = "░"

[[battery.display]]
style = "italic bold red"
threshold = 20

[[battery.display]]
style = "italic dimmed bright-purple"
threshold = 60

[[battery.display]]
style = "italic dimmed yellow"
threshold = 70

[buf]
format = " [buf](italic) [$symbol $version $buf_version]($style)"
symbol = "■ "

[c]
format = " [$symbol($version(-$name))]($style)"
symbol = "ℂ "

[character]
error_symbol = "[○](italic purple)"
format = "$symbol "
success_symbol = "[◎](bold italic bright-yellow)"
vimcmd_replace_one_symbol = "◌"
vimcmd_replace_symbol = "□"
vimcmd_symbol = "[■](italic dimmed green)"
vimcmd_visual_symbol = "▼"

[cmd_duration]
format = "[◄ $duration ](italic white)"

[conda]
format = " conda [$symbol$environment]($style)"
symbol = "◯ "

[cpp]
format = " [$symbol($version(-$name))]($style)"
symbol = "ℂ "

[dart]
format = " dart [$symbol($version )]($style)"
symbol = "◁◅ "

[deno]
format = " [deno](italic) [∫ $version](green bold)"
version_format = "${raw}"

[directory]
format = "[$path]($style)[$read_only]($read_only_style)"
home_symbol = "⌂"
read_only = " ◈"
repo_root_format = "[$before_root_path]($before_repo_root_style)[$repo_root]($repo_root_style)[$path]($style)[$read_only]($read_only_style) [△](bold bright-blue)"
repo_root_style = "bold blue"
style = "italic blue"
truncation_length = 2
truncation_symbol = "□ "
use_os_path_sep = true

[docker_context]
format = " docker [$symbol$context]($style)"
symbol = "◧ "

[elixir]
format = " exs [$symbol $version OTP $otp_version ]($style)"
symbol = "△ "

[elm]
format = " elm [$symbol($version )]($style)"
symbol = "◩ "

[env_var.VIMSHELL]
format = "[$env_value]($style)"
style = "green italic"

[fill]
symbol = " "

[gcloud]
disabled = true
format = "[$symbol$active]($style)"
symbol = "️🇬️ "

[git_branch]
format = " [$branch(:$remote_branch)]($style)"
ignore_branches = ["main", "master"]
only_attached = true
style = "italic bright-blue"
symbol = "[△](bold italic bright-blue)"
truncation_length = 11
truncation_symbol = "⋯"

[git_metrics]
added_style = "italic dimmed green"
deleted_style = "italic dimmed red"
disabled = false
format = "([▴$added]($added_style))([▿$deleted]($deleted_style))"
ignore_submodules = true

[git_status]
ahead = "[▴│[${count}](bold white)│](italic green)"
behind = "[▿│[${count}](bold white)│](italic red)"
conflicted = "[◪◦](italic bright-magenta)"
deleted = "[✕](italic red)"
diverged = "[◇ ▴┤[${ahead_count}](regular white)│▿┤[${behind_count}](regular white)│](italic bright-magenta)"
format = "([⎪$ahead_behind$staged$modified$untracked$renamed$deleted$conflicted$stashed⎥]($style))"
modified = "[●◦](italic yellow)"
renamed = "[◎◦](italic bright-blue)"
staged = "[▪┤[$count](bold white)│](italic bright-cyan)"
stashed = "[◃◈](italic white)"
style = "bold italic bright-blue"
untracked = "[◌◦](italic bright-yellow)"

[golang]
format = " go [$symbol($version )]($style)"
symbol = "∩ "

[haskell]
format = " hs [$symbol($version )]($style)"
symbol = "❯λ "

[hostname]
format = "[$hostname]($style)"
ssh_only = false
style = "bold red"

[java]
format = " java [${symbol}(${version} )]($style)"
symbol = "∪ "

[jobs]
format = "[$symbol$number]($style) "
style = "white"
symbol = "[▶](blue italic)"

[julia]
format = " jl [$symbol($version )]($style)"
symbol = "◎ "

[localip]
disabled = false
format = "[·$localipv4](dimmed magenta)"
ssh_only = true

[lua]
format = " [lua](italic) [${symbol}${version}]($style)"
style = "bold bright-yellow"
symbol = "⨀ "
version_format = "${raw}"

[memory_usage]
format = " mem [${ram}( ${swap})]($style)"
symbol = "▪▫▪ "

[nim]
format = " nim [$symbol($version )]($style)"
symbol = "▴▲▴ "

[nix_shell]
format = "[$symbol nix⎪$state⎪]($style) [$name](italic dimmed white)"
impure_msg = "[⌽](bold dimmed red)"
pure_msg = "[⌾](bold dimmed green)"
style = "bold italic dimmed blue"
symbol = "✶"
unknown_msg = "[◌](bold dimmed ellow)"

[nodejs]
detect_extensions = []
detect_files = ["package-lock.json", "yarn.lock"]
detect_folders = ["node_modules"]
format = " [node](italic) [◫ ($version)](bold bright-green)"
version_format = "${raw}"

[package]
format = " [pkg](italic dimmed) [$symbol$version]($style)"
style = "dimmed yellow italic bold"
symbol = "◨ "
version_format = "${raw}"

[pixi]
format = " pixi [$symbol$version ($environment )]($style)"
symbol = "■ "

[python]
format = " [py](italic) [${symbol}${version}]($style)"
style = "bold bright-yellow"
symbol = "[⌉](bold bright-blue)⌊ "
version_format = "${raw}"

[ruby]
format = " [rb](italic) [${symbol}${version}]($style)"
style = "bold red"
symbol = "◆ "
version_format = "${raw}"

[rust]
format = " [rs](italic) [$symbol$version]($style)"
style = "bold red"
symbol = "⊃ "
version_format = "${raw}"

[spack]
format = " spack [$symbol$environment]($style)"
symbol = "◇ "

[sudo]
disabled = false
format = "[$symbol]($style)"
style = "bold italic bright-purple"
symbol = "⋈┈"

[swift]
format = " [sw](italic) [${symbol}${version}]($style)"
style = "bold bright-red"
symbol = "◁ "
version_format = "${raw}"

[time]
disabled = true
format = "[ $time]($style)"
style = "italic dimmed white"
time_format = "%R"
utc_time_offset = "local"

[username]
disabled = false
format = "[⭘ $user]($style) "
show_always = false
style_root = "purple bold italic"
style_user = "bright-yellow bold italic"
TASTE_starship

cat > "$work/zsh" <<'TASTE_zsh'
case ":$PATH:" in
  *":$HOME/.local/bin:"*) ;;
  *) export PATH="$HOME/.local/bin:$PATH" ;;
esac
if [[ -o interactive ]]; then
  PROMPT='%F{red}%m%f %~ %# '
  # Up and down search the history for the typed prefix; Home, End and Delete
# in every terminal's encoding.
autoload -Uz up-line-or-beginning-search down-line-or-beginning-search
zle -N up-line-or-beginning-search
zle -N down-line-or-beginning-search
bindkey '^[[A' up-line-or-beginning-search
bindkey '^[[B' down-line-or-beginning-search
bindkey '^[OA' up-line-or-beginning-search
bindkey '^[OB' down-line-or-beginning-search
bindkey '^[[H' beginning-of-line
bindkey '^[OH' beginning-of-line
bindkey '^[[1~' beginning-of-line
bindkey '^[[F' end-of-line
bindkey '^[OF' end-of-line
bindkey '^[[4~' end-of-line
bindkey '^[[3~' delete-char

  export LESS='-R -F -X'
export LESSHISTFILE=-
alias ..='cd ..'
alias ...='cd ../..'
alias ....='cd ../../..'
alias .....='cd ../../../..'
alias rcd='cd "$(mktemp -d)"'
if command -v starship >/dev/null 2>&1; then eval "$(starship init zsh)"; fi
if command -v zoxide >/dev/null 2>&1; then eval "$(zoxide init zsh)"; fi
if command -v atuin >/dev/null 2>&1; then eval "$(atuin init zsh --disable-up-arrow --disable-ai)"; fi

fi
TASTE_zsh


# Bash reads only the first matching login file. Do not mask an existing one.
login=.profile
for file in .bash_profile .bash_login; do
  if [[ -e $file || -L $file ]]; then login=$file; break; fi
done

block() {
  if [[ $remove == false ]]; then
    printf '# >>> taste %s\n' "$(digest "$1")"
    cat "$1"
    printf '# <<< taste\n'
  fi
}

# Only replace a complete block whose contents still match what we installed.
render() {
  local file=$1 payload=$2 line checksum='' seen=false
  while IFS= read -r line || [[ -n $line ]]; do
    case $line in
      '# >>> taste'*)
        [[ $seen == false && $line =~ ^'# >>> taste '[0-9a-f]{64}$ ]] || fail "bad marker in $file"
        seen=true
        checksum=${line##* }
        : > "$work/old"
        ;;
      '# <<< taste'*)
        [[ $line == '# <<< taste' && -n $checksum && $(digest "$work/old") == "$checksum" ]] || fail "edited block in $file"
        block "$payload"
        checksum=''
        ;;
      *)
        if [[ -n $checksum ]]; then
          printf '%s\n' "$line" >> "$work/old"
        else
          printf '%s\n' "$line"
        fi
        ;;
    esac
  done
  [[ -z $checksum ]] || fail "unterminated block in $file"
  if [[ $seen == false ]]; then block "$payload"; fi
}

changed=()
# Reject symlinks in existing path components, not just at the leaf.
stage() {
  local file=$1 payload=$work/$2 kind=$3 parent=$1 source=/dev/null dest=$work/new/$1
  while [[ $parent == */* ]]; do
    parent=${parent%/*}
    [[ ! -L $parent && ( ! -e $parent || -d $parent ) ]] || fail "refusing $parent"
  done
  [[ ! -L $file && ( ! -e $file || ( -f $file && -O $file && -w $file ) ) ]] || fail "refusing $file"
  mkdir -p "${dest%/*}"
  if [[ -e $file ]]; then source=$file; fi
  if [[ $kind == block ]]; then
    if IFS= read -r -d '' _ < "$source"; then fail "not a text file: $file"; fi
    render "$file" "$payload" < "$source" > "$dest"
    if [[ $remove == true ]] && ! grep -q '^# >>> taste ' "$source"; then return; fi
  else
    if [[ -e $file ]] && ! unstamp "$file" "$work/old"; then
      if grep -Eq '^(#|--) taste-sha256 ' "$file"; then fail "edited file: $file"; fi
      [[ $file != .local/bin/taste ]] || fail "unmanaged command: $file"
      printf 'keep unmanaged: %s\n' "$file"
      return
    fi
    if [[ $remove == true ]]; then
      [[ -e $file ]] || return 0
    else
      cat "$payload" > "$dest"
      printf '%s taste-sha256 %s\n' "$kind" "$(digest "$payload")" >> "$dest"
    fi
  fi
  if [[ -e $dest ]] && cmp -s "$source" "$dest"; then return; fi
  changed+=("$file")
}

stage .bashrc bash block
stage "$login" bash block
stage .zshrc zsh block
stage .gitconfig git block
stage .config/starship.toml starship '#'
stage .config/atuin/config.toml atuin '#'
stage .config/nvim/init.lua nvim '--'
stage .config/btop/btop.conf btop '#'
stage .local/bin/taste installer '#'

if [[ ${#changed[@]} == 0 ]]; then echo 'taste: already up to date'; exit 0; fi
for file in "${changed[@]}"; do printf '%s: %s\n' "$mode" "$file"; done
if [[ $mode == plan ]]; then exit 0; fi
backup=$(mktemp -d .taste-backup.XXXXXXXX)
printf 'taste: originals in %s\n' "$backup"
for file in "${changed[@]}"; do
  dest=$work/new/$file
  if [[ $file == */* ]]; then mkdir -p "${file%/*}" "$backup/${file%/*}"; fi
  if [[ -e $file && -e $dest ]]; then
    cp -p -- "$file" "$backup/$file"
    chmod --reference="$file" "$dest"
  fi
done
if [[ $remove == false ]]; then chmod 700 "$work/new/.local/bin/taste"; fi
for file in "${changed[@]}"; do
  if [[ -e $work/new/$file ]]; then
    mv -- "$work/new/$file" "$file"
  else
    mv -- "$file" "$backup/$file"
  fi
done

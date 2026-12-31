# Which group a package of packages/sources is moved with. Sourced by
# scripts/bump-sources.sh and scripts/open-notices.sh.
#
# The groups:
#   hyprland    the hyprwm libraries, Hyprland, its companions and glaze,
#               moved together because hyprutils changes its soname often and
#               the pieces are only known to work as a set
#   quickshell  cpptrace and QuickShell
#   gliff       the remote desktop

group_of() {  # $1: package name; prints its group, or nothing
    case "$1" in
        hyprwayland-scanner | hyprutils | hyprlang | hyprwire | hyprland-protocols | hyprcursor | \
            hyprgraphics | aquamarine | glaze | hyprland | hyprtoolkit | \
            xdg-desktop-portal-hyprland | hyprland-guiutils)
            echo hyprland ;;
        cpptrace | quickshell) echo quickshell ;;
        gliff) echo gliff ;;
    esac
}

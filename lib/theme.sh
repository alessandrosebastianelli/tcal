# Theme: dark background and a soft multi-tone palette (256 colors).
# Set THEME=none in the config to keep the terminal's own colors.
C_TITLE='1;38;5;111'   # blue
C_HEAD='38;5;80'       # teal
C_WEEKEND='38;5;211'   # pink
C_TODAY='1;38;5;234;48;5;215'  # dark on amber
THEME="${THEME:-night}"
# Change default foreground/background (OSC 10/11); every screen and submenu inherits them.
theme_on() { [ "$THEME" = none ] || printf '\033]10;#c8d0e8\007\033]11;#161925\007'; }
theme_off() { [ "$THEME" = none ] || printf '\033]110\007\033]111\007'; }

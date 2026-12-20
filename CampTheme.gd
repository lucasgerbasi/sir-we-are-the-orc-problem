extends RefCounted

# Color palette shared by the custom-drawn UI nodes (ability slots, reticle,
# gate meter, arsenal tree). Every regular panel, label and button gets its
# look from the Theme resource at res://ui/theme.tres.

const BG_DARK := Color("#121417")
const BG_PANEL := Color("#1a1d23")
const BG_BUTTON := Color("#262a33")
const BG_BUTTON_HOVER := Color("#353b47")
const BG_BUTTON_PRESSED := Color("#1e2128")
const BG_BUTTON_DISABLED := Color("#15181e")

const BORDER := Color("#3a404d")
const BORDER_FOCUSED := Color("#5b667a")
const BORDER_ACTIVE := Color("#7d8ba1")

const TEXT := Color("#e6e8eb")
const TEXT_MUTED := Color("#8b93a0")
const TEXT_DISABLED := Color("#4d535e")
const ACCENT := Color("#9bb5d6")
const DANGER := Color("#d6655c")
const SUCCESS := Color("#6cb876")

# Backwards compatibility constants for existing scripts
const INK := TEXT
const MUTED := TEXT_MUTED
const GOLD := ACCENT
const GREEN := SUCCESS
const DARK := BG_DARK

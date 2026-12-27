class_name BoardGraphics
extends RefCounted
## Stable profile IDs. Classic and Mint Flash keep their original hand-painted geometry.

enum { CLASSIC, MINT, PANTHER, KOI, GHOST, SUNSET, VIPER, PANDA, ORBIT, KRAKEN }
const STARTERS := [CLASSIC, PANTHER, KOI, GHOST, SUNSET, VIPER]
const PRIZES := {BridgeTrial.COURSE: PANDA, BridgeTrial.SPLIT: ORBIT, BridgeTrial.RELAY: KRAKEN}
const NAMES := [
	"Classic", "Mint Flash", "Blackout", "Koi Tide", "Ghost Track",
	"Sunset Strip", "Viper", "Pit Crew", "Orbit", "Kraken",
]
const STRIPES := [
	Color("#b53921"), Color("#58ffda"), Color("#ffcc14"), Color("#20d6fc"), Color("#fc38be"),
	Color("#ff625d"), Color("#afff18"), Color("#ef3326"), Color("#bb82ff"), Color("#ff8637"),
]
const SHEETS := [
	preload("res://assets/street/boards/frequency.png"),
	preload("res://assets/street/boards/afterhours.png"),
]


static func sheet(design: int) -> Texture2D:
	if design < PANTHER or design > KRAKEN:
		return null
	return SHEETS[0 if design < VIPER else 1]


## Each sheet contains four upright prints. Inset the long edges for mip filtering.
static func region(design: int) -> Rect2:
	return Rect2(((design - PANTHER) % 4) * 0.25 + 0.008, 0.0, 0.234, 1.0)

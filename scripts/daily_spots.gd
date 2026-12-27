class_name DailySpots
extends RefCounted
## UTC calendar shared by the challenge and practice. Sixteen spots keep
## familiar lines moving to different weekdays on each trip around the city.

const START_DAY := 20814 # 2026-12-27 UTC

# In calendar order. Each entry pairs an authored line with a local skyline,
# a suggested way through it and three targets for one banked combo.
const SPOTS := {
	"Brooklyn Banks": {"style": "bridge", "hint": "Flip between the two rails.", "medals": [750, 3500, 8000]},
	"West Court": {"style": "court", "hint": "Roll onto the curb and flip out.", "medals": [500, 2000, 5000]},
	"Mercado": {"style": "market", "hint": "Manual between the two banks.", "medals": [400, 1800, 4000]},
	"Sunset Ditch": {"style": "sunset", "hint": "Grab over the first spine.", "medals": [400, 2000, 4500]},
	"Pier 7": {"style": "pier", "hint": "Save a flip for the end of the long rail.", "medals": [1000, 4000, 8000]},
	"Night Arcade": {"style": "arcade", "hint": "Jump from the curb to the rail.", "medals": [700, 3000, 7500]},
	"Canal Street": {"style": "canal", "hint": "Grab above the bank, then aim for the rail.", "medals": [500, 2000, 5000]},
	"The Reservoir": {"style": "basin", "hint": "Transfer the spine and ride the curb.", "medals": [400, 1800, 4000]},
	"East River": {"style": "canal", "hint": "Try to grind all three rails in one line.", "medals": [750, 4000, 10000]},
	"Bus Depot": {"style": "court", "hint": "Flip off the bank into a manual.", "medals": [500, 2000, 5000]},
	"Plaza Roja": {"style": "market", "hint": "Ride the curb into the first bank.", "medals": [600, 2500, 6000]},
	"Venice Beach": {"style": "sunset", "hint": "Take the far lane for a rail and a curb.", "medals": [500, 2000, 5000]},
	"Ferry Terminal": {"style": "pier", "hint": "Link the high rail to the low curb.", "medals": [750, 3500, 8000]},
	"Parking Garage": {"style": "arcade", "hint": "Spin off the middle bank.", "medals": [400, 1800, 4000]},
	"Chinatown": {"style": "bridge", "hint": "Catch both curbs in one line.", "medals": [600, 3000, 7000]},
	"Flood Channel": {"style": "basin", "hint": "Grind the rail, then transfer the spine.", "medals": [700, 3000, 6500]},
}

# Sky colors run from horizon to zenith, followed by the distant buildings.
const STYLES := {
	"bridge": {
		"venue": ParkGoals.NYC, "color": Color("#ffc660"),
		"sky": ["#ffdf8f", "#ff8973", "#675196", "#905275"],
		"paint": {"floor": "#59617d", "pipe_ride": "#278e93", "ramp_ride": "#dc7457", "deck": "#ffc660", "rail": "#70ffef"},
	},
	"court": {
		"venue": ParkGoals.YARD, "color": Color("#ff9075"),
		"sky": ["#fff6bd", "#79ddec", "#4584db", "#6392bb"],
		"paint": {"floor": "#b05454", "pipe_ride": "#225888", "ramp_ride": "#319ebb", "deck": "#ffc975"},
	},
	"market": {
		"venue": ParkGoals.MEXICO, "color": Color("#74f0db"),
		"sky": ["#ffe89e", "#ffa16c", "#8e5999", "#bb6477"],
		"paint": {"floor": "#c77559", "pipe_ride": "#42b4ac", "ramp_ride": "#2c9c9e", "deck": "#ffc074"},
	},
	"sunset": {
		"venue": ParkGoals.PARK, "color": Color("#ff9ac1"),
		"sky": ["#ffde82", "#f0557b", "#4c397e", "#b35277"],
		"paint": {"floor": "#736c9c", "pipe_ride": "#ef7864", "ramp_ride": "#e05485", "deck": "#ffb372"},
	},
	"pier": {
		"venue": ParkGoals.HARBOR, "color": Color("#94e8ff"),
		"sky": ["#fff6c7", "#84e0da", "#4583c8", "#5fa4be"],
		"paint": {"floor": "#687fa3", "pipe_ride": "#3394a3", "ramp_ride": "#ec8358", "deck": "#e5b16f", "rail": "#fff49c"},
	},
	"arcade": {
		"venue": ParkGoals.MALL, "color": Color("#fb94ec"), "moonlit": true,
		"sky": ["#e08ae2", "#6350ba", "#1e2257", "#504180"],
		"paint": {"floor": "#59577c", "pipe_ride": "#b64ebe", "ramp_ride": "#3896be", "deck": "#fa9aab", "rail": "#ff7cee"},
	},
	"canal": {
		"venue": ParkGoals.NYC, "color": Color("#8de7ec"), "moonlit": true,
		"sky": ["#75f2ea", "#3064ab", "#161944", "#256091"],
		"paint": {"floor": "#3d4a68", "pipe_ride": "#447d96", "ramp_ride": "#7058bf", "deck": "#a992f2", "rail": "#85fcff"},
	},
	"basin": {
		"venue": ParkGoals.BOWLS, "color": Color("#b9b2ff"), "moonlit": true,
		"sky": ["#d8a9eb", "#6251ab", "#201b52", "#634995"],
		"paint": {"floor": "#646397", "pipe_ride": "#567bc5", "ramp_ride": "#b3518e", "deck": "#65ddcd"},
	},
}


static func day_now() -> int:
	return floori(Time.get_unix_time_from_system() / 86400.0)


static func for_day(day: int) -> Dictionary:
	var title: String = SPOTS.keys()[posmod(day - START_DAY, SPOTS.size())]
	var spot: Dictionary = SPOTS[title]
	var medals: Array[int] = []
	medals.assign(spot.medals)
	return {
		"name": title,
		"path": "res://levels/daily/%s.ssk" % title.to_snake_case(),
		"hint": spot.hint,
		"medals": medals,
		"color": STYLES[spot.style].color,
	}


static func style_for(title: String) -> Dictionary:
	match title:
		"Bridge Run":
			return STYLES.bridge
		"Neon Split":
			return STYLES.arcade
		"Pier Relay":
			return STYLES.pier
	return STYLES[SPOTS[title].style] if SPOTS.has(title) else {}

class_name SkateFeel
extends RefCounted
## Opt-in playtest. Each choice starts a fresh player, so Original inherits the
## actual scene defaults and a change never re-times a jump already in progress.

const HIGH_POP := 2
const PROFILES := [
	{
		"name": "Street", "pitch": 0.93,
		"tuning": {
			"max_speed_x": 420.0, "max_speed_z": 125.0, "accel": 820.0,
			"brake": 950.0, "ollie_accel": 145.0, "slope_accel": 2950.0,
			"ollie_charge_ms": 320.0, "ollie_height_flat": 118.0, "ollie_height_pipe": 165.0,
			"gravity_ms2": -28.0, "min_flip_charge": 0.52, "flip_duration": 0.51,
			"spin_rate": 6.55, "spin_land_settle": 0.35,
		},
	},
	{
		"name": "Heavy", "pitch": 0.82,
		"tuning": {
			"max_speed_x": 320.0, "max_speed_z": 98.0, "accel": 510.0,
			"brake": 680.0, "ollie_accel": 100.0, "slope_accel": 3550.0,
			"ollie_charge_ms": 450.0, "ollie_height_flat": 156.0, "ollie_height_pipe": 190.0,
			"gravity_ms2": -34.0, "min_flip_charge": 0.65, "flip_duration": 0.59,
			"spin_rate": 5.25, "spin_land_settle": 0.42,
		},
	},
	{
		"name": "High Pop", "pitch": 0.88, "fov_deg": 62.0,
		"tuning": {
			"max_speed_x": 408.0, "max_speed_z": 125.0, "accel": 785.0,
			"brake": 970.0, "ollie_accel": 160.0, "slope_accel": 2550.0,
			"ollie_charge_ms": 400.0, "ollie_height_flat": 170.0, "ollie_height_pipe": 210.0,
			"gravity_ms2": -24.0, "min_flip_charge": 0.52, "flip_duration": 0.71,
			"spin_rate": 6.1, "spin_land_settle": 0.38,
		},
	},
	{"name": "Original", "pitch": 1.0, "tuning": {}},
]


static func configure(player: Node, index: int) -> void:
	var tuning: Dictionary = PROFILES[index].tuning
	for field in tuning:
		player.set(field, tuning[field])

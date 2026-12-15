extends RefCounted

const MISSIONS := {
	1: {
		"id": 1, "title": "Signal Breach", "objective_type": "defend_objective",
		"briefing": "Defend the Relay Core through two waves.",
		"narrator_intro_event": "wave_start", "time_limit_s": 180,
		"waves": [
			[
				{"archetype": "drone", "count": 2, "spawn_zone": "N"},
				{"archetype": "vanguard", "count": 2, "spawn_zone": "S"},
			],
			[
				{"archetype": "drone", "count": 2, "spawn_zone": "NE"},
				{"archetype": "vanguard", "count": 2, "spawn_zone": "SW"},
				{"archetype": "titan_grunt", "count": 1, "spawn_zone": "S"},
				{"archetype": "saboteur", "count": 1, "spawn_zone": "NW"},
			],
		],
	},
	2: {
		"id": 2, "title": "Blackout Sabotage", "objective_type": "protect_nodes",
		"briefing": "Intercept saboteurs. Keep at least one Power Node online.",
		"narrator_intro_event": "objective_under_attack", "time_limit_s": 165,
		"waves": [
			[
				{"archetype": "saboteur", "count": 1, "spawn_zone": "NW"},
				{"archetype": "saboteur", "count": 1, "spawn_zone": "NE"},
				{"archetype": "drone", "count": 2, "spawn_zone": "S"},
				{"archetype": "vanguard", "count": 1, "spawn_zone": "N"},
			],
			[
				{"archetype": "saboteur", "count": 2, "spawn_zone": "SW"},
				{"archetype": "saboteur", "count": 2, "spawn_zone": "SE"},
				{"archetype": "drone", "count": 1, "spawn_zone": "N"},
				{"archetype": "vanguard", "count": 2, "spawn_zone": "S"},
			],
		],
	},
	3: {
		"id": 3, "title": "Guardian Protocol", "objective_type": "eliminate_all",
		"briefing": "Clear Civic Plaza and keep the Plaza Core online.",
		"narrator_intro_event": "wave_start", "time_limit_s": 150,
		"waves": [
			[
				{"archetype": "drone", "count": 2, "spawn_zone": "SE"},
				{"archetype": "vanguard", "count": 2, "spawn_zone": "NW"},
				{"archetype": "titan_grunt", "count": 1, "spawn_zone": "S"},
				{"archetype": "saboteur", "count": 1, "spawn_zone": "N"},
			],
			[
				{"archetype": "titan_grunt", "count": 2, "spawn_zone": "N"},
				{"archetype": "saboteur", "count": 1, "spawn_zone": "SW"},
				{"archetype": "saboteur", "count": 1, "spawn_zone": "NE"},
				{"archetype": "drone", "count": 2, "spawn_zone": "S"},
				{"archetype": "vanguard", "count": 1, "spawn_zone": "NW"},
				{"archetype": "vanguard", "count": 1, "spawn_zone": "SE"},
			],
		],
	},
}

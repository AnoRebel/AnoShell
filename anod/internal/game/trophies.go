// SPDX-License-Identifier: GPL-3.0-or-later
//
// The trophy list, the rank table and the unlock bonus rules are derived from
// dhrruvsharma's services/LockStats.qml (GPL-3.0).

package game

// Trophy is a definition; EarnedAt (RFC 3339) is set once it is in State.Trophies.
type Trophy struct {
	ID       string `json:"id"`
	Name     string `json:"name"`
	Desc     string `json:"desc"`
	Icon     string `json:"icon"`
	EarnedAt string `json:"earnedAt,omitempty"`
	// Hidden trophies show as "???" until earned.
	Hidden bool `json:"hidden"`
}

// Defs lists every trophy. The first 16 are dhrruvsharma's; the rest come from
// real machine events.
var Defs = []Trophy{
	{ID: "player_one", Name: "Player One", Desc: "Unlock for the first time", Icon: "sports_esports"},
	{ID: "night_owl", Name: "Night Owl", Desc: "Unlock between midnight and 5 AM", Icon: "nightlight"},
	{ID: "early_bird", Name: "Early Bird", Desc: "Unlock between 5 and 7 AM", Icon: "wb_twilight"},
	{ID: "weekend", Name: "Weekend Warrior", Desc: "Unlock on a Saturday or Sunday", Icon: "weekend"},
	{ID: "blink", Name: "Changed My Mind", Desc: "Unlock within 10 seconds of locking", Icon: "timer"},
	{ID: "well_rested", Name: "Well Rested", Desc: "Come back after 2+ hours away", Icon: "bedtime"},
	{ID: "speed_demon", Name: "Speed Demon", Desc: "Type your passcode at 8+ keys per second", Icon: "bolt"},
	{ID: "clutch", Name: "Clutch", Desc: "Unlock with a single life left", Icon: "favorite"},
	{ID: "perfectionist", Name: "Perfectionist", Desc: "10 flawless unlocks in a row", Icon: "verified"},
	{ID: "on_fire", Name: "On Fire", Desc: "Reach a 7-day streak", Icon: "local_fire_department"},
	{ID: "unstoppable", Name: "Unstoppable", Desc: "Reach a 30-day streak", Icon: "all_inclusive"},
	{ID: "centurion", Name: "Centurion", Desc: "Unlock 100 times", Icon: "military_tech"},
	{ID: "gatekeeper", Name: "Gatekeeper", Desc: "Unlock 1,000 times", Icon: "shield"},
	{ID: "double_digits", Name: "Double Digits", Desc: "Reach level 10", Icon: "stars"},
	{ID: "veteran", Name: "Veteran", Desc: "Reach level 25", Icon: "workspace_premium"},
	{ID: "legend", Name: "Legend", Desc: "Reach level 50", Icon: "diamond"},
	{ID: "uptime_week", Name: "Long Haul", Desc: "Stay up for a whole week", Icon: "schedule"},
	{ID: "hundred_hours", Name: "Hundred Hours", Desc: "100 hours of active use", Icon: "hourglass_top"},
	{ID: "full_update", Name: "Fully Patched", Desc: "Install a full system update", Icon: "system_update"},
	{ID: "focus_50", Name: "In The Zone", Desc: "Complete 50 focus sessions", Icon: "center_focus_strong"},
	{ID: "inbox_zero", Name: "Inbox Zero", Desc: "Clear every notification", Icon: "inbox"},
	{ID: "pi", Name: "Pi O'Clock", Desc: "Unlock at 3:14", Icon: "pi", Hidden: true},
	{ID: "respawn", Name: "Respawn", Desc: "Come back after a reboot", Icon: "restart_alt", Hidden: true},
}

type rank struct {
	level int
	name  string
}

var ranks = []rank{
	{1, "ROOKIE"}, {3, "LOCKPICK"}, {5, "KEYSMITH"}, {8, "CODEBREAKER"},
	{12, "GATEKEEPER"}, {16, "CIPHER KNIGHT"}, {20, "VAULT WARDEN"},
	{25, "SHADOW OPERATIVE"}, {30, "ARCHON"}, {40, "ASCENDANT"}, {50, "MYTHIC"},
}

// RankFor is the title of the highest rank at or below level.
func RankFor(level int) string {
	name := ranks[0].name
	for _, r := range ranks {
		if level >= r.level {
			name = r.name
		}
	}
	return name
}

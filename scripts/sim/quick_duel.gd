class_name QuickDuel
extends RefCounted
## One device, one course. Neither rider owns the local skate profile.
const TRIES := 3

var best: Array[int] = [0, 0]
var turns := 0
var lead := 0


func finished() -> bool:
	return turns == TRIES * 2


func player() -> int:
	return (lead + turns) % 2


func attempt() -> int:
	return mini(TRIES, 1 + (turns >> 1))


func bank(points: int) -> void:
	if finished():
		return
	best[player()] = maxi(best[player()], points)
	turns += 1


func rematch() -> void:
	if finished():
		best.fill(0)
		turns = 0
		lead = 1 - lead


func winner() -> int:
	if not finished() or best[0] == best[1]:
		return -1
	return 0 if best[0] > best[1] else 1

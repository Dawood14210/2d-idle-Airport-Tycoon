class_name StageData
extends Resource
## One upgradeable airport stage: check-in, security or boarding.
## Tune the numbers in data/stages/*.tres — no code changes needed.

## Stable key used everywhere ("checkin", "security", "boarding").
## Renaming the Display Name is safe; renaming this breaks saves later.
@export var stage_id: StringName = &"checkin"
@export var display_name: String = "Check-in"
## Passengers processed per second at level 1.
@export var base_rate: float = 0.5
## Cost of the FIRST upgrade (level 1 -> 2), in dollars.
@export var base_cost: float = 15.0
## Upgrade price multiplier per level already bought:
## cost = base_cost * cost_growth ^ (current_level - 1)
@export var cost_growth: float = 1.15
## Price of this stage's manager, who doubles its capacity (Stage 3).
@export var manager_cost: float = 1000.0

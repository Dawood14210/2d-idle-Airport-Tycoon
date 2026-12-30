class_name PlaneData
extends Resource
## One plane type. The stats live here; how many you OWN lives in GameState.

@export var plane_id: StringName = &"propeller"
@export var display_name: String = "Propeller"
## How many passengers per second this plane can carry.
@export var passengers_per_sec: float = 0.5
## Multiplies the fare. The fare uses the AVERAGE over the whole fleet.
@export var fare_multiplier: float = 1.0
## Purchase price in dollars (Stage 3 adds the buying UI).
@export var price: float = 250.0
## Wide-body jets need the second runway (Stage 4).
@export var needs_second_runway: bool = false
## Sprite on screen. Filled in Stage 2; empty until then.
@export var texture: Texture2D

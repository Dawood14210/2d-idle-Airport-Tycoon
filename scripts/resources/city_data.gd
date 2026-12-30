class_name CityData
extends Resource
## One airport city. Stage 1 only reads base_fare (from data/cities/skardu.tres);
## Stage 5 adds Islamabad and the prestige move rules.

@export var city_id: StringName = &"skardu"
@export var display_name: String = "Skardu"
## Dollars per passenger before plane multipliers. Spec: $5.
@export var base_fare: float = 5.0

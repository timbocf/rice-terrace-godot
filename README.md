# Rice Terraces (Godot)

A Godot 4 game about creating and maintaining an Asian rice terrace on the
side of a mountain.

The mountain runs from high (left) to low (right):

- **Forest** at the top - plant trees. The forest feeds the spring: more
  mature trees means more water in the canal, and a thick forest holds the
  slope together in heavy rain. Cutting trees gives wood but starves the
  spring.
- **Village** below the forest - build houses (10 wood). Villagers eat rice
  every day and give you labour to work with. Families move in when there's
  housing and rice to spare; they leave if the store runs dry.
- **Terraces** stepped down the slope - dig each step (3 labour), plant rice
  in the flooded paddy, keep it watered for about 12 days, and harvest when
  the heads turn gold.
- **Pond** at the bottom - where the canal ends up.

A **canal** carries spring water from the forest, past the village, down
every terrace step to the pond. Each terrace has a **sluice gate**: open it
to let water flow to the next step, close it to hold water back for the rice
(but a closed gate on an overfull paddy can burst the wall). Walls also
suffer in heavy rain when the forest is thin - repair them before they give
way and take the crop with them.

Seasons turn every 30 days: spring rains, summer growth and evaporation,
autumn's richer harvest, winter rest (no planting). Goals in the top-left
give you a path from a few starter terraces to a full mountainside village.

## Run it

Open the folder in Godot 4.2+ and press Play, or:

```
godot --path .
```

## Controls

- **Mouse click** - use the selected tool on that part of the mountain
- **1-8** - choose tool (Plant Tree, Cut Tree, Build House, Dig Terrace,
  Plant Rice, Harvest, Repair Wall, Sluice Gate)
- **Space** - pause / resume; Pause/Play/Fast buttons set the speed
- **NEW** (press twice) - abandon the mountain and start over

The game auto-saves every day and on close, to Godot's `user://` folder
(`rice_terrace_save.json`).

## Layout

- `project.godot` - project settings
- `main.tscn` - one scene; everything hangs off the root Node2D
- `main.gd` - the whole game: mountain layout, water/canal simulation,
  rice growth, village economy, seasons, objectives, drawing and HUD
  (UI built in code). Run with `--selftest` for a headless smoke test that
  plays a scripted season and prints the outcome.

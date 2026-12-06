# Sound effects

From Nir's `audio.zip` (tools/ and effects/), prepared with:

```bash
python3 tools/prepare_sfx.py PATH/TO/audio     # run from the repo root
```

The script cuts each tool recording to one use, evens out the loudness and
writes the files here. Don't edit them by hand; rerun the script on new
recordings.

- `tools/<item id>.wav`: played when that tool is used (found by item id, like
  item icons, so a new tool only needs a file with the right name).
- `ui/`: `click` (any button), `hover` (button focus), `select` (hotbar),
  `confirm` (buy, sell, ship), `error` (an action that failed), `pickup`
  (harvest, catch, beach finds), `cancel` (not used yet).

## December additions

Made by `tools/prepare_new_audio.py "future-land-asset/audio new"` (needs
numpy and soundfile) from:
- Pixabay (Pixabay Content License, free to use): freesound_community
  (watering can, chainsaw, lawn mower), yodguard (axe strikes), lordsonny
  (rock break), magiaz (digging).
- Cozy Farm Free Sampler (CC0, Freesound.org / OpenGameArt.org).

Files:
- `tools/`: `watering_can`, `axe` and `axe_2` (picked at random), `hoe`,
  `sickle`, `stone` (the axe on a stone).
- `drones/`: engine loops while a drone works: `chainsaw`, `lawn_mower`, and
  `cultivator` (the mower slowed down).
- `effects/`: `coin` (selling), `coins` (the bin's overnight income),
  `splash` (the bobber lands), `reel` (a catch), `door` (going to bed),
  `knock` (reading the notice board), `lock` (for the saucer), `chicken`
  and `sheep` (the animals, when you collect or check on them),
  `step_grass`, `step_dirt`, `step_sand`, `step_stone`, `step_wood`.
- `ambience/`: `wind` (windy, snowy and leafy days), `crickets` (clear
  summer days), `frogs` (now and then on spring and summer nights).

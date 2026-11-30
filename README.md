# BG WinRate

A World of Warcraft: Forever addon that shows every player's battleground win rate beside the name on their nameplate, for both factions.

| Text | Meaning |
|---|---|
| `74% 57` | win rate (the colour is its tier) and number of games |
| `68%* 105` | all battlegrounds, for a player without games in the current one |
| `...` / `?` / `-` | waiting / no answer / no games |

## Features

- Win rate on nameplates, in battlegrounds (that battleground's games) and outside (all games)
- Colour tiers that can be set
- Team comparison in a battleground: average win rate of both teams
- Players met: games played with and against, in chat once a match and in the tooltip
- Minimap button and settings window with a live preview

## Languages

English, Deutsch, Français, Español, Português, Italiano, Русский, 简体中文, 繁體中文, 한국어. Only the English client has been tested in the game.

## Install

Put this folder into `World of Warcraft\_forever_\Interface\AddOns\` as `BGWinRate`, then `/reload` or restart the game.

## Commands

| Command | |
|---|---|
| `/bgwr` | status |
| `/bgwr options` | settings |
| `/bgwr toggle` | on or off |
| `/bgwr clear` | clear the stored win rates |
| `/bgwr plates` | friendly nameplates on, or back to how they were |

## Limits

- The game answers about one player at a time, so a full battleground takes a while.
- Win rates come from the game's own statistics of each player. Nothing is sent anywhere.

## Credits

Font: [Barlow](https://github.com/jpt/barlow), SIL Open Font License 1.1, renamed and reduced to Latin (`Media/BGWR-font-OFL.txt`).

## License

MIT, see `LICENSE`. The fonts are under the SIL Open Font License.

# BG WinRate

**See every player's battleground win rate right beside their name.** Friends and enemies, inside battlegrounds and out in the world.

For World of Warcraft: Forever.

![Win rates beside the names on nameplates](https://raw.githubusercontent.com/markchen1024/bg-winrate/main/.github/screenshots/nameplates.jpg)

## What you see

Beside the name on a player's nameplate:

| Text | Meaning |
|---|---|
| `74% 57` | Win rate and number of games. The colour tells you how good that is. |
| grey | Fewer than 10 games: too few to say much |
| `...` / `?` / `-` | Waiting / the game gave no answer / no battleground games |

Inside a battleground you see the win rate **of that battleground**. Everywhere else, of all of them.

## Features

- **Win rates on nameplates** for both factions, with colours you can set yourself against the real players you have met
- **Four looks to choose from**: joined to the health bar, a flat tag, plain text or a capsule
- **Team line**: the average win rate of your team and the enemy team, side by side, as soon as the match starts, with the healers, tanks and damage dealers of both
- **Enemy healers marked** with a large icon over their nameplate. They are found while the match runs: who healed more than they hit is a healer. Two buttons beside the team line mark your target by hand, and marks are shared with teammates who use the addon
- **Flag carriers marked** in Warsong Gulch, on both sides, from the battleground's own news
- **Matches**: every battleground you played, with both teams' win rates and healers, and how often the stronger team won
- **Players met before**: how often you played with or against someone and how it went, in chat at the start of a match and in the tooltip
- **Players list**: everybody the addon knows, searchable and sortable, with their win rate in each battleground, class, talents, role, faction and guild
- **Talents and roles**: read by inspecting players near you, with icons for tanks, healers, melee, ranged and casters, and for druids who carry flags
- **Likely premades**: three or more players of one guild on a team are pointed out
- **Overview** of your own battlegrounds
- A settings window with a live nameplate preview, and a minimap button

## Screenshots

In a battleground:

![Nameplates in a battleground](https://raw.githubusercontent.com/markchen1024/bg-winrate/main/.github/screenshots/battleground.jpg)

The team line, with the buttons that mark a healer or a flag carrier, and the list of a team:

![The team line](https://raw.githubusercontent.com/markchen1024/bg-winrate/main/.github/screenshots/team-line.png)

![The players of a team](https://raw.githubusercontent.com/markchen1024/bg-winrate/main/.github/screenshots/team-list.png)

Overview of the players the addon knows and of your own battlegrounds:

![Overview page](https://raw.githubusercontent.com/markchen1024/bg-winrate/main/.github/screenshots/overview.png)

Players list with class, talents, role and faction, and the win rate in each battleground:

![Players list](https://raw.githubusercontent.com/markchen1024/bg-winrate/main/.github/screenshots/players.png)

The matches you played:

![Matches page](https://raw.githubusercontent.com/markchen1024/bg-winrate/main/.github/screenshots/matches.png)

Nameplate settings with a live preview:

![Nameplate settings](https://raw.githubusercontent.com/markchen1024/bg-winrate/main/.github/screenshots/nameplate-settings.png)

## How it works

The addon asks the game for the public statistics of the players around you, the same numbers you can see by comparing achievements with them. It asks about one player at a time, so in a full battleground it takes a minute or so until everybody has a number.

Everything stays on your computer. Nothing is sent anywhere, and nothing is posted to chat for others to see. The one thing teammates get is the healers and flag carriers you know of, if they use the addon too; that can be switched off.

## Good to know

- Translated into Deutsch, Français, Español, Português, Italiano, Русский, 简体中文, 繁體中文 and 한국어. Only the English client has been tested in the game so far: please report anything that looks wrong.
- Friendly players only have a nameplate if friendly nameplates are on. The addon switches them on once; `/bgwr plates` puts your settings back.
- To find healers during a match the addon empties the game's damage meter when a battleground begins. If you read that meter across battlegrounds, switch this off on the Healers page.
- A win rate says how often a player's team won, not how well that player plays. Treat it as a hint.

## Commands

| Command | |
|---|---|
| `/bgwr options` | Settings (or click the minimap button) |
| `/bgwr toggle` | Show or hide the win rates |
| `/bgwr heal` | The player you target is a healer, or is none after all |
| `/bgwr` | Status |

## Feedback

Bugs and ideas: https://github.com/markchen1024/bg-winrate/issues

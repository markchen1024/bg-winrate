# BG WinRate

**See every player's battleground win rate right beside their name.** Friends and enemies, inside battlegrounds and out in the world. In a battleground the addon also compares the two teams, marks enemy healers and flag carriers, and tells your team where the flag is with one click or one key.

For World of Warcraft: Forever.

![Win rates beside the names on nameplates](https://raw.githubusercontent.com/markchen1024/bg-winrate/main/.github/screenshots/nameplates.jpg)

## What you see

Beside the name on a player's nameplate:

| Text | Meaning |
|---|---|
| `74% 57` | Win rate and number of games. The colour tells you how good that is. |
| `60%* 10` | With a star: of all battlegrounds, because the player has fewer than 10 games in this one |
| grey | Fewer than 10 games: too few to say much |
| `...` / `?` / `-` | Waiting / the game gave no answer / no battleground games |

Inside a battleground you see the win rate **of that battleground**. Everywhere else, of all of them.

![Nameplates in a battleground, with an enemy healer marked](https://raw.githubusercontent.com/markchen1024/bg-winrate/main/.github/screenshots/battleground.jpg)

## Features

- **Win rates on nameplates** for both factions, with colours you can set yourself against the real players you have met
- **Eight looks to choose from**: a slanted tag, a flat tag, plain text or a capsule, and four that match the nameplates of ElvUI, EllesmereUI, Plater and Platynator. Each stands where you want it: to the left or the right of the health bar, or of the name
- **Team line**: the average win rate of your team and the enemy team, side by side, as soon as the match starts, with the average PvP rank and the healers, tanks and damage dealers of both
- **Enemy healers marked** with a large icon over their nameplate. They are found while the match runs: who healed more than they hit is a healer. Two buttons beside the team line mark your target by hand, and marks are shared with teammates who use the addon
- **Flag carriers marked** in Warsong Gulch, on both sides, from the battleground's own news
- **Quick callouts** in Warsong Gulch, Arathi Basin and Darkspear Islands: a pad under the team line whose buttons tell the battleground chat where a flag carrier is, or how many enemies come to a node. One click or one key, no typing
- **Reputation**: after each game, what it gave with the battleground's faction and how many more games it is to Exalted
- **Matches**: every battleground you played, with both teams' win rates and healers, and how often the stronger team won
- **Players met before**: how often you played with or against someone and how it went, in chat at the start of a match and in the tooltip
- **Players list**: everybody the addon knows, searchable and sortable, with their win rate in each battleground, class, talents, role, PvP rank, faction and guild
- **Talents and roles**: read by inspecting players near you, with icons for tanks, healers, melee, ranged and casters, and for druids who carry flags
- **Likely premades**: three or more players of one guild on a team are pointed out
- **Overview** of your own battlegrounds
- A settings window with a live nameplate preview, and a minimap button

## The two teams

The team line stands at the top of the screen from the start of a match: the average win rate of both teams, how many players were counted, the average PvP rank, and the roles on each side. The two buttons beside it mark the player you target, as a healer or as the flag carrier.

![The team line](https://raw.githubusercontent.com/markchen1024/bg-winrate/main/.github/screenshots/team-line.png)

Point at a side for its players, each with their PvP rank. Where a player has no win rate, a word says why: no games, waiting, no answer, or not nearby (the game answers only about players whose nameplate is on your screen).

![The players of a team](https://raw.githubusercontent.com/markchen1024/bg-winrate/main/.github/screenshots/team-list.png)

## Quick callouts

A pad under the team line, in the three battlegrounds that have one. Every button is one message to the battleground chat. Nothing is said by itself: one press, one message.

**Warsong Gulch.** Both bases, laid out as the map is. Click a place and the team reads that the enemy flag carrier is there; right-click, that ours goes there. The words say whose the place is, and name the carrier when the addon knows who it is: `EFC Tunnelrat (Druid): our ramp`. Four more buttons say a whole sentence: the enemy healers by name, our carrier needs help, kill their carrier, defend the flag room.

![The pad of Warsong Gulch](https://raw.githubusercontent.com/markchen1024/bg-winrate/main/.github/screenshots/callouts-wsg.png)

**Arathi Basin.** Choose a node once and it stays chosen. Then one press tells how many come there, `Inc BS`, `Inc BS: 3`, `Inc BS: 5+`, or says `BS safe`, `BS needs help`, `BS taken`, `Attack BS`. A right click on any node tells at once that enemies come there.

![The pad of Arathi Basin](https://raw.githubusercontent.com/markchen1024/bg-winrate/main/.github/screenshots/callouts-ab.png)

**Darkspear Islands.** The pad of Arathi Basin with the four bases and the middle in its head, and one row more for the flag, which speaks of the node chosen too: `EFC going Tower`, `Our FC going Tower - escort`, `Flag is up - get it`.

![The pad of Darkspear Islands](https://raw.githubusercontent.com/markchen1024/bg-winrate/main/.github/screenshots/callouts-di.png)

Every button can have a key, set on the Callouts page of the settings. The keys are taken only inside the battleground they belong to, and do what they always did everywhere else. To try a pad without a match, use the button on that page or `/bgwr say test`: nothing is sent then, the pad shows what would be said. The `Size` under that button makes the pads smaller, with their words kept readable, and so does the corner at the bottom right of a pad, pulled as that of a chat window. A pad dragged by its foot, the line of text with the dots of a grip at its left end, stays where you let it go.

![The Callouts page of the settings](https://raw.githubusercontent.com/markchen1024/bg-winrate/main/.github/screenshots/callouts-settings.png)

## Reputation

After a game a line in your chat tells what it gave with the battleground's faction, and how many more games it is to Exalted:

`Darkspear Raiders: +99 this game. Neutral 1,468 of 3,000. 40,532 more to Exalted: about 489 games. A win gives 99, a loss 61.`

What a game gives is listed nowhere, so the addon measures it: your reputation when you enter a battleground and when you leave it. A lost game gives some too, so the games are counted as you win and lose them. The Reputation page of the window has all four battlegrounds.

![The Reputation page](https://raw.githubusercontent.com/markchen1024/bg-winrate/main/.github/screenshots/reputation.png)

## The window

`/bgwr options`, or a click on the minimap button.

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

Everything stays on your computer, and nothing is sent anywhere. The only words others read in chat are the callouts you press yourself. Teammates who use the addon too also get the healers and flag carriers you know of; that can be switched off.

## Good to know

- Translated into Deutsch, Français, Español, Português, Italiano, Русский, 简体中文, 繁體中文 and 한국어. Only the English client has been tested in the game so far: please report anything that looks wrong. The quick callouts can be written in any of these languages or in English, whatever the language of your game: choose one under Language on the Callouts page. Until you do, they are English on the servers of the Americas, Oceania and Europe.
- Friendly players only have a nameplate if friendly nameplates are on. The addon switches them on once; `/bgwr plates` puts your settings back.
- To find healers during a match the addon empties the game's damage meter when a battleground begins. If you read that meter across battlegrounds, switch this off on the Healers page.
- During a fight the game lets no addon change the buttons of a pad. So a pad is not shown, hidden or moved until the fight is over, and a callout made in a fight leaves out the carrier's name.
- Reputation from quests and Marks of Honor is not counted: with it you need fewer games than the addon says.
- A win rate says how often a player's team won, not how well that player plays. Treat it as a hint.

## Commands

| Command | |
|---|---|
| `/bgwr options` | Settings (or click the minimap button) |
| `/bgwr toggle` | Show or hide the win rates |
| `/bgwr heal` | The player you target is a healer, or is none after all |
| `/bgwr say test` | The callout pad on the screen wherever you are, to try it. `/bgwr say test ab` for that of Arathi Basin, `/bgwr say test di` for that of Darkspear Islands |
| `/bgwr rep` | Your reputation with the faction of each battleground, and the games left to Exalted |
| `/bgwr` | Status |

## Feedback

Bugs and ideas: https://github.com/markchen1024/bg-winrate/issues

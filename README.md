# BG WinRate

A World of Warcraft: Forever addon for battlegrounds. It shows every player's battleground win rate beside the name on their nameplate, compares the two teams, and marks enemy healers and flag carriers while the match runs.

![Win rates beside the names on nameplates](.github/screenshots/nameplates.jpg)

## Install

Put this folder into `World of Warcraft\_forever_\Interface\AddOns\` as `BGWinRate`, then `/reload` or restart the game.

## Win rates on nameplates

Both factions, in a battleground and outside. In a battleground the win rate is that of the battleground being played; outside, of all battlegrounds.

| Text | Meaning |
|---|---|
| `74% 57` | win rate and number of games; the colour is the tier of the win rate |
| `60%* 10` | with a star: of all battlegrounds, because the player has fewer than 10 games in this one |
| grey | fewer than 10 games: shown, but not counted for the team |
| `...` / `?` / `-` | waiting / no answer / no games |

![Nameplates in a battleground](.github/screenshots/battleground.jpg)

The tiers, their colours and the look of the tag are set in the window, with a preview that follows:

![Nameplate settings](.github/screenshots/nameplate-settings.png)

## In a battleground

**The team line.** A panel at the top of the screen with the average win rate of both teams, how many players were counted, the average PvP rank, and the roles on each side. Healers stand as `1+2`: one for sure and two who may be, the same players the nameplates mark. `?5` are five players whose role is not known. A dot marks a group of one guild. The two buttons mark the player you target, as a healer or as the flag carrier.

![The team line with its two mark buttons](.github/screenshots/team-line.png)

Pointing at a side lists its players, with PvP rank, role, talents, win rate and games. The ranks are those of the scoreboard, so they are there for both teams from the start:

![The players of a team](.github/screenshots/team-list.png)

A player without a win rate has the reason in its place:

| Text | Meaning |
|---|---|
| `no games` | the game answered: no battleground played |
| `waiting` | near you, and in the queue |
| `no answer` | the game was asked and did not answer; it is asked again |
| `not nearby` | never asked: the game answers only about players whose nameplate is on your screen |
| `off in settings` | the settings leave their side out |

**Enemy healers.** A large icon over the nameplate of a healer, a smaller and fainter one over a player whose class can heal and of whom nothing else is known. A healer is found by the first of these that tells:

1. You marked them, or a teammate with the addon did: the button beside the team line, or `/bgwr heal`.
2. In this match they healed more than they hit.
3. Their talents, read by inspecting. The game allows this for your own faction only.
4. In a match before they healed more than they hit.

**Flag carriers.** In Warsong Gulch a banner marks who carries a flag, on both sides, read from the battleground's own news. It goes when the flag is dropped, brought home or brought back. A second button beside the team line marks the target by hand.

**Quick callouts.** In Warsong Gulch a pad under the team line has both bases on it, laid out as the map is: the Alliance's at the top, the Horde's at the bottom, the middle between them. Each base has its five places as buttons, standing as they lie: before it the graveyard, the tunnel and the ramp, behind the tunnel the flag room, and the roof on the side of the ramp. A click on a place tells the battleground chat that the enemy flag carrier is there, a right click that ours goes there, and the words say whose the place is: `EFC: their roof`. The places of a base wear the colour of its faction along their foot, blue for the Alliance and red for the Horde, and in the corner they leave stands its banner with whose the base is, `Ours` or `Theirs`. A button just pressed is lit for a moment in the colour of the team that was spoken of, and the foot of the pad shows what was said. Who carries is named when the addon knows, the enemy with their class: `EFC Tunnelrat (Druid): our ramp`. In a fight the names are left out, `EFC: our ramp`: the game lets the buttons be changed only out of one, and the carrier may be another before it ends. Four more buttons say a whole sentence: the enemy healers by name, our carrier needs help, kill their carrier so that we can capture, defend the flag room.

![The pad of Warsong Gulch](.github/screenshots/callouts-wsg.png)

Each button can have a key, set on the Callouts page of the window: the key for the enemy carrier, the same key with Shift for ours. A place has one key for both bases, and the keys speak of one base at a time: that base is marked, with gold under its name, and the keys are written on its places. A click on the name of the other base goes to it, and so does one more key, the first on the Callouts page. The mouse needs none of this: every place of both bases is a button. The keys are taken only while you are in Warsong Gulch, and do what they always did everywhere else. Nothing is said by itself: one press, one message.

In Arathi Basin the pad is another. In its head stand the five nodes: `ST`, `LM`, `BS`, `GM`, `Farm`. A click on one chooses it, and it stays chosen, lit and with gold along its foot: the buttons under the head speak of it. Six tell that enemies come there, the first without a number and the others with one: `Inc BS`, `Inc BS: 3`, `Inc BS: 5+`. Four say a phrase: `BS safe`, `BS needs help`, `BS taken`, `Attack BS`. So who guards a node chooses it once and then tells of it with one press each time. A right click on a node tells at once that enemies come there, and leaves the node chosen as it is: for what you see on the way. A match begins with no node chosen, and until one is the buttons send nothing: a word about the wrong node is worse than none. Each of the fifteen buttons can have a key, set on the Callouts page under `Arathi Basin`: the key of a node chooses it, the same key with Shift tells that enemies come there. These keys are taken only while you are in Arathi Basin.

![The pad of Arathi Basin](.github/screenshots/callouts-ab.png)

In Darkspear Islands the pad is that of Arathi Basin with one row more. Its head has the four bases and the middle, where the flag stands: `Cove`, `Tower`, `Camp`, `Ruins`, `Mid`. The row under the phrases is of the flag, and speaks of the node chosen as all else does: `EFC` tells that the enemy flag carrier goes there (`EFC going Tower`), `Our FC` that ours does (`Our FC going Tower - escort`). Both name the node on their face, `EFC: Tower`, so that what a press will say is read before it. With `Mid` chosen they tell that the carrier is there (`EFC: Mid`), for no flag is carried to the middle. `Flag up` tells that the flag is up, and needs no node chosen. All else is as in Arathi Basin. Each of the eighteen buttons can have a key.

![The pad of Darkspear Islands](.github/screenshots/callouts-di.png)

From the start of a match to its end the game takes no chat message from an addon. So the buttons of the pad are of the game's own kind, each running a macro that writes the words to the battleground, as a macro of yours would. For the same reason the pad is not moved, shown or hidden during a fight: a change of its setting, or the team line dragged elsewhere, shows on it when the fight is over.

To try a pad without a match, the button beside its picture on the Callouts page, or `/bgwr say test` (`/bgwr say test ab` for that of Arathi Basin, `/bgwr say test di` for that of Darkspear Islands), puts it on the screen wherever you are, with its keys and with the names of a sample match. Nothing is sent then: the pad shows what would be said. The test ends by the same button, by the one beside the pad, or at the next loading screen.

A pad is as wide as the team line it stands under. If that is too much of your screen, the `Size` under the button on the Callouts page makes all three smaller, down to 60 of a hundred. The corner at the bottom right of a pad on the screen does the same: pull it, as with a chat window, and the foot tells the size; a right click on it brings the full size back. The corner works out of a fight only. A smaller pad keeps more of its words than of itself: the names on its buttons are written larger as it shrinks, as far as each row of buttons has room, so that they can still be read. And from 80 of a hundred down it is drawn plain: a button wears its colour in its ground and no longer as a line along its foot, for on a small pad those lines are too many. A size changed on the Callouts page in a fight is taken when the fight is over.

A pad stands under the team line and goes where that is dragged. To give it a place of its own, drag it by its foot, the line of text under its buttons, which has the dots of a grip at its left end and lights up under the mouse: it stays where you let it go, and the other two pads stand there too. A right click on the foot sends it back under the team line. Out of a fight only: in one the game holds the pad where it is. The pad tried without a match is dragged the same way, so the place can be chosen before a match.

![The Callouts page of the settings](.github/screenshots/callouts-settings.png)

**Players met.** Games played with and against a player, in chat once when a match starts and in the tooltip.

**Reputation.** After a game, a line in the chat tells what it gave with the battleground's faction and how many more games it is to Exalted: `Darkspear Raiders: +99 this game. Neutral 1,468 of 3,000. 40,532 more to Exalted: about 489 games. A win gives 99, a loss 61.` What a game gives is listed nowhere, so the addon measures it: your reputation when you enter a battleground and when you leave it, of every game played to its end. A lost game gives some too, so the games are counted as you win and lose them, not by wins alone. Reputation from quests and Marks of Honor comes outside a game and is not counted: with it, fewer games are needed. The Reputation page of the window has all four battlegrounds, and the switch for the line.

![The Reputation page](.github/screenshots/reputation.png)

## The window

`/bgwr options`, or a click on the minimap button.

Overview of the players the addon knows and of your own battlegrounds:

![Overview page](.github/screenshots/overview.png)

Players with class, talents, role and faction, the win rate in each battleground, and filters:

![Players list](.github/screenshots/players.png)

The matches you played, with the win rate and the healers of both teams, and how often the team with the higher win rate and the team with more healers won:

![Matches page](.github/screenshots/matches.png)

## Commands

| Command | |
|---|---|
| `/bgwr` | status |
| `/bgwr options` | settings |
| `/bgwr toggle` | on or off |
| `/bgwr heal` | the player you target is a healer, or is none after all |
| `/bgwr mark` | the healer icon on every nameplate for 20 seconds, to see it |
| `/bgwr flag` | who carries a flag, and what the battleground said lately |
| `/bgwr say` | what the callouts find: the keys set, what the game sends for a button, who carries |
| `/bgwr say test` | the callout pad on the screen wherever you are, to try it; again to take it off |
| `/bgwr say test ab` | the same for the pad of Arathi Basin |
| `/bgwr say test di` | the same for the pad of Darkspear Islands |
| `/bgwr rep` | your reputation with the faction of each battleground, and the games left to Exalted |
| `/bgwr texts` | for a text that is missing: all texts on the screen written down as the game measures them, to be read after `/reload`; then four tries to bring it back, three seconds apart, each said in chat, to see which does |
| `/bgwr plates` | friendly nameplates on, or back to how they were |
| `/bgwr clear` | clear the stored win rates |

## Limits

- The game answers about one player at a time, so a full battleground takes a while.
- Win rates come from the game's own statistics of each player. Nothing is sent anywhere; marks are told to teammates with the addon, and that can be switched off.
- To find healers during a match the game's damage meter is emptied when a battleground begins. Who reads that meter across battlegrounds, with another addon, can switch this off on the Healers page; healers are then found by the other rules only.
- Healers by what they healed are judged every 20 seconds, out of a fight, from a minute into the match.

## Languages

English, Deutsch, Français, Español, Português, Italiano, Русский, 简体中文, 繁體中文, 한국어. Only the English client has been tested in the game. The quick callouts are written in English, 简体中文 or 繁體中文: choose one under `Language` on the Callouts page. Until you do, they are English on the servers of the Americas, Oceania and Europe, and elsewhere in the language of your game, or English where it is none of the three.

## Credits

Font: [Barlow](https://github.com/jpt/barlow), SIL Open Font License 1.1, renamed and reduced to Latin (`Media/BGWR-font-OFL.txt`).

## License

MIT, see `LICENSE`. The fonts are under the SIL Open Font License.

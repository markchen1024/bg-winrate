# BG WinRate

## 0.14.1

- A callout pad at its smallest size has all its words. At 60 of a hundred some buttons stood empty: on the pad of Darkspear Islands the phrases and the row of the flag, and on any pad some words as a battleground was entered, until the pad was sized. The texts of a pad are laid out anew as it comes to the screen and once more half a second after it is shown, moved or sized, and after a loading screen

## 0.14.0

- How the win rate looks and where it stands are two settings now, each with a card of its own on the Nameplate page. Any style stands at any of four places: to the left or the right of the health bar, or of the name. Before, the style settled the place. Whoever has the addon already keeps both as they were
- To the right of the health bar the win rate stands past the level. Beside the name it is raised as far as it needs to stay off the health bar, however large it is set: before, a large one lay on the bar
- Four more looks for the win rate, each like the nameplates of an addon that draws its own: ElvUI (a dark box, the number in the colour), EllesmereUI (a flat box with a line along its foot as long as the rate is high), Plater (a narrow box with a strip in the colour) and Platynator (the whole box in the colour, in a thick edge). Where the addon is installed its own letters are used
- `Joined to the health bar` is called `Slanted tag`, and there is a little room between it and the bar. The tip of its slanted end lay on the bar, the more the larger the win rate was set
- With ElvUI, EllesmereUI, Plater or Platynator the win rate stands at the health bar or the name that addon shows, in every look. Before, it went by the game's own nameplate, which those addons hide
- The `Style` of the Nameplate page is chosen from a list: a click on the box opens it with all eight looks, the one in use marked. Before, every click went on to the next. A click elsewhere or Escape puts the list away
- You and one more player of your guild on your team are a group now, with a dot beside both names: of your own guild two are enough. Of any other guild it still takes three
- PvP ranks: the team line has the average rank of each team under its bar, and the list of a team has every player's before the name (`R8`), and the average at its top. They are read from the scoreboard, which has them of both teams from the start, however far away a player is. Who has no rank counts as 0. `PvP ranks` on the Battleground page switches them off
- The Players page has a column for the rank too, to be sorted by: the one a player had when you last met them in a battleground. It fills as you play: of players met before this version none is known yet
- The quick callouts can be written in another language than your game's: `Language` on the Callouts page, with English, Deutsch, Français, Español, Português, Italiano, Русский, 简体中文, 繁體中文 and 한국어. Until you choose one they write English on the servers of the Americas, Oceania and Europe, whatever the language of your game, so that the team can read them; on other servers they write the language of your game. Before, a Chinese game wrote Chinese on an American server. The buttons, the tooltips and the settings stay in the language of your game
- The callouts and the Reputation page are translated into Deutsch, Français, Español, Português, Italiano, Русский and 한국어 too: until now they were in English there. Please report a sentence a player would not say so

## 0.13.0

- The callout pads are made smaller and larger on the screen too: pull the corner at the bottom right of a pad, as with a chat window. The foot tells the size while you pull, from 100 down to 60 of a hundred, and it is the `Size` of the Callouts page: one for all three pads. A right click on the corner brings the full size back. Out of a fight only

## 0.12.0

- Reputation with the faction of each battleground, and how many more games it is to Exalted. What a game gives is listed nowhere, so it is measured: your reputation when you enter a battleground and when you leave it, of every game played to its end. A lost game gives some too, so the games are counted as you win and lose them. After a game a line in the chat tells what it gave and how many games are left; the new Reputation page of the window has Warsong Gulch, Arathi Basin, Darkspear Islands and Alterac Valley side by side, each with a bar to Exalted in the colour of the game's own reputation bar, yellow at Neutral and green from Friendly on, and `/bgwr rep` tells the same in the chat. Reputation from quests and Marks of Honor is not counted
- Quick callouts in Warsong Gulch: a pad under the team line with both bases on it, laid out as the map is: the Alliance's at the top, the Horde's at the bottom, the middle between them, and the five places of each base (graveyard, tunnel, ramp, flag room, roof) standing as they lie. A click on a place tells the battleground chat where the enemy flag carrier is, a right click where ours goes, and the words say whose the place is ("EFC: our ramp", "EFC: their roof"); the carrier is named when known, the enemy with their class, but not during a fight. The places of a base wear the colour of its faction, and beside them stands its banner with whose the base is, Ours or Theirs. Four more buttons say a sentence: the enemy healers by name, our carrier needs help, kill their carrier, defend the flag room
- Each button can have a key, set on the new Callouts page of the settings: the key for the enemy carrier, the same key with Shift for ours. A place has one key for both bases: the keys speak of the base that is marked, and a click on the name of the other base, or one more key, the first on the Callouts page, goes to it. The keys are taken in Warsong Gulch only
- Quick callouts in Arathi Basin: a pad of its own under the team line. In its head stand the five nodes (ST, LM, BS, GM, Farm); a click chooses one, and it stays chosen. Six buttons under it tell that enemies come there, without a number or with one ("Inc BS", "Inc BS: 3", "Inc BS: 5+"), and four say a phrase: safe, needs help, taken, attack. A right click on a node tells at once that enemies come there and leaves the chosen node as it is. A match begins with no node chosen, and the buttons send nothing until one is
- Each of its fifteen buttons can have a key, set on the Callouts page under Arathi Basin: the key of a node chooses it, the same key with Shift tells that enemies come there. The keys are taken in Arathi Basin only. `/bgwr say test ab` puts this pad on the screen wherever you are
- Quick callouts in Darkspear Islands: the pad of Arathi Basin with the four bases and the middle in its head (Cove, Tower, Camp, Ruins, Mid), and one row more for the flag, which speaks of the node chosen as all else does: that the enemy flag carrier goes there ("EFC going Tower"), that ours does ("Our FC going Tower - escort"), and that the flag is up, which needs no node. The two of a carrier name the node on their face ("EFC: Tower")
- Each of its eighteen buttons can have a key, set on the Callouts page under Darkspear Islands. `/bgwr say test di` puts this pad on the screen wherever you are
- In a match the game takes no chat message from an addon, so the buttons of the pad are of the game's own kind and run a macro, as one of yours would. The game lets such buttons be changed only out of a fight: the words are laid on them beforehand, and the pad is not moved, shown or hidden until a fight is over
- Nothing is sent outside the battleground a pad is of: there it shows what would be said, as the sample on the settings page always does
- The pad can be tried without a match: a button on the Callouts page, or `/bgwr say test`, puts it on the screen wherever you are, with its keys and the names of a sample match. Nothing is sent then
- The pads can be made smaller: `Size` on the Callouts page, from 100 down to 60 of a hundred, for all three and for their samples on the page. A smaller pad stays under the middle of the team line, writes the names on its buttons larger as far as they have room, and from 80 of a hundred down is drawn plain: colours in the grounds of its buttons, no lines along their feet
- The pads can be moved: dragged by its foot, the line of text under its buttons, a pad stays where it is let go, and the other two stand there too. A right click on the foot sends it back under the team line. The foot has the dots of a grip at either end and lights up under the mouse. Out of a fight only
- The callouts speak English, 简体中文 and 繁體中文; the other languages get the English words for now
- `/bgwr say` tells what the callouts find: the keys set, what the game sends for a button, who carries
- The game now and then draws nothing of a text of the settings, though it measures it as drawn. So while the settings are open every text is laid out anew as it comes to the screen, and one the game measures as nothing until it is drawn. `/bgwr texts` writes down every text on the screen and then tries four ways to bring a missing one back, one after the other, so that the cause can be found
- The list of a team says why a player has no win rate, where it had `...` and `-`: no games, waiting (near, and in the queue), no answer (the game was asked and did not answer), not nearby (the game answers only about players whose nameplate is on your screen), or off in settings. Those players stand in that order under the rest
- The list of a team lets nothing through: it is the game's tooltip, and the pad under the team line showed through it, its words among the names

## 0.11.0

- Settings, Battleground page: the sample team line shows the healers who may be and the two mark buttons, a line explains what is on it, and the buttons can be switched off
- Warsong Gulch: who carries a flag is read from the battleground's own news and marked with a banner, on both sides, and the banner goes when the flag is dropped, brought home or brought back. /bgwr flag tells who carries and what was read
- The Healers page of the settings lists the rules by which a healer is found, in the order they apply
- Healers are found while the match runs: the names of the scoreboard, put in order by healing and by damage, are joined with the numbers of the game's damage meter. Who healed more than they hit is marked as a healer; who did not loses the mark of one who may heal. For this the damage meter is emptied when a battleground begins (setting: Find healers during the match)
- The team line counts healers as the nameplates mark them: "1+2" is one for sure and two who may be, and the list of players shows the same icons
- Two buttons beside the team line: mark the player you target as a healer, or, in Warsong Gulch, as the flag carrier. The carrier gets a banner over the nameplate; both marks are shared with teammates who use the addon
- Healers are learned from the game's own damage meter when a battleground is left: who healed more than they hit is a healer, and is marked as one from the start the next time you meet
- Players of one guild: you are counted with your own guild's group
- A team's average counts players from ten games on, not five: the same number under which a rate is grey, so that grey means not counted
- The team line and its list of players count the games of the battleground you are in, as the nameplates do, not those of all battlegrounds (setting: This battleground only). Who has fewer than ten games there is counted by all battlegrounds and carries a star, in the list and on the nameplate
- Matches: "higher win rate won" counts only matches whose rates were counted the way they are now
- The healer icon has no black shape behind it any more; who only may be a healer gets the same green icon, smaller and fainter, in place of the yellow one
- `/bgwr meter` looks at what the game's damage meter tells of healers

## 0.10.0

- The team line shows who plays what on both teams: healers first, then tanks, melee, ranged and casters, each with its count
- A dot and a number beside a team's name: so many of its players are of one guild, likely a premade
- New Matches page: every finished battleground with its result, both teams' win rates, healers and length, and how often the team with the higher win rate or with more healers won. Filters by battleground and by result
- Players and Matches are turned page by page; the role has a column of its own in the players list
- Settings window reworked: soft shadows, clearer colours, a new switch and slider knob, one row height and one kind of stripe throughout

## 0.9.0

- Enemy healers get a large icon over their nameplate in battlegrounds, so that they are found and attacked first (new Healers page in the settings, on by default, size adjustable)
- Players of a class that can heal, of whom nothing else is known, get a smaller yellow icon
- Healers are also told from the healing spells they cast, where the game shows them
- `/bgwr heal` marks the player you target as a healer, or takes the mark off; marks are shared with teammates who use the addon
- Optional: the game's own markers (skull, cross, ...) on enemy healers, for everybody on the team, when you lead or assist
- Who healed in a match is now remembered for every player on the scoreboard, not only for those with a win rate
- New painted icons for the five roles

## 0.8.0

- Players list: class, talents, role, faction and guild of each player, with filters for faction and role; the search finds guilds, classes and talents too
- Talents are read by inspecting players near you (not in combat): the main tree with its points, builds of two trees such as protection with retribution, and druids who carry flags
- Roles with icons of their own: tank, healer, melee, ranged and caster. Without talents, who healed in the last match counts as a healer
- Team line: point at a team to see who is counted, who has too few games and who was not asked about yet
- Likely premades: three or more players of one guild on a team, in chat and in the team line
- Players met before: one line for each player in chat, wins in green and losses in red; the enemy team is told of as soon as the scoreboard has it
- Players list: games with and against in two columns, and a scroll bar that can be dragged
- In a battleground win rates are renewed after 30 minutes, and idle time renews the oldest on screen
- Players without battleground games are forgotten after 7 days

## 0.7.0

- Win rate in the tooltip of a player you point at, also without nameplates
- The text on nameplates can be switched off
- Lowest level: players under it are left out, on nameplates and in the team line
- Inside a battleground only that battleground's win rate is shown, no longer all battlegrounds marked with a star
- Fixed: the team line lost one team while the scoreboard showed a single faction
- Fixed: the win rate overlapped the health bar, and was tinted on faded nameplates

## 0.6.0

First public release.

- Battleground win rate and number of games beside the name on every player nameplate, friends and enemies
- In a battleground the win rate of that battleground, elsewhere of all of them
- Win rates of fewer than 10 games in grey
- Team line: the average win rate of both teams, and a count of how often the higher team won
- Players met before: games with and against, in chat when a match starts and in the tooltip
- Settings window with an overview, a searchable list of players and colours you can set
- Four looks for the win rate: joined to the health bar, flat tag, text only, capsule
- Minimap button
- Works on game clients of any language; the window is translated into nine languages

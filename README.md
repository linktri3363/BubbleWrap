> [!CAUTION]
> # 🛑 DO NOT CONTACT ME IN GAME ABOUT THIRD-PARTY CONTENT OR ADD-ONS 🛑
> **This means no tells, no party chat, no linkshell chat. Do not bring it up in game at all.**

# BubbleWrap

Windower 4 addon for FFXI Geomancers. Pick a lobby bubble for each job in your party, then put them all up with one click in the Odyssey Sheol Gaol lobby.

- **Plans** hold one Indi- spell for each job, plus your own. Make one for each boss.
- **One click** casts them all with Entrust.
- **Entrust resets itself.** BubbleWrap changes your subjob at the Pilgrim Moogle between casts, then puts it back.
- **A status for each bubble** shows who has theirs and how long ago it went up.
- **Retry** casts only the ones that didn't go up.

By Linktri @ Asura.

## Install

1. Put the `BubbleWrap` folder in `Windower\addons\`.
2. Type `//lua load bubblewrap`.
3. To load it every time, add `lua load bubblewrap` to the end of `Windower\scripts\init.txt`.

## How to use it

1. Click the gold **Bub** button, or type `//bw`.
2. Click **Add My Party**. Each party member's job gets a row.
3. Click a **Bubble** box, then click a bubble. Point at a bubble to see what it does.
4. Pick your own bubble on the **GEO** row. It is cast last.
5. In the lobby, stand within 6 yalms of the Pilgrim Moogle and click **Start**.

| To do this | Do this |
|---|---|
| Clear a box | Right-click it |
| Add a job that isn't here yet | Click the empty **+ job** box |
| Change the order | Click **^** to move a row up |
| Pick a person by hand | Click the **Who** box until you see their name (blue = picked by hand) |
| Change plan | `<` and `>`, or scroll over the plan name |
| Change your own subjob | Turn **Change Subjob** off. BubbleWrap waits while you do it |

## Good to know

- Bubbles go up from top to bottom, so the **lowest one lasts longest**.
- Changing jobs removes **your own** buffs. Get songs and rolls after BubbleWrap finishes.
- Everyone needs to stay within 20 yalms of you.
- Players who are `/anon` don't show a job. Pick them with the Who box.
- Two of the same job? Add two rows. They go to two different people.
- It stops by itself if you leave the lobby.
- To practice, stand by a Nomad Moogle (Rabao, Norg, Selbina, Mhaura, Kazham, Nashmau, Tavnazian Safehold).

## Commands

| Command | What it does |
|---|---|
| `//bw` | Open or close the window |
| `//bw start [plan]` | Cast the plan on screen, or the one you name |
| `//bw retry` | Cast only the bubbles that didn't go up |
| `//bw stop` | Stop |
| `//bw plan <name>` | Switch to a plan |
| `//bw list` | List your plans |
| `//bw sub` | Turn the automatic subjob change on or off |
| `//bw button [reset]` | Show or hide the Bub button, or move it back |

`//bubblewrap` works too.

## Your files

Plans and settings are in `data/`. They are yours: updates never touch them.

## Tests

`pip install lupa`, then from this folder: `python tests/run.py tests/test_bubbles.lua`

## Thanks

The moogle and job change packets were worked out from JobChange by Sammeh and Akaden.

## License

MIT

# MishiMinimapButtonBag

A World of Warcraft 1.12 (Turtle WoW) addon that collects the buttons other addons attach to the minimap into one bag button.

- **Left-click** the bag button to open or close the bag, **right-click** to look for new buttons, **drag** to move it.
- Mail, tracking, queue icons, zoom and the clock stay on the minimap.

## Commands

`/mbb` and `/mmbb` do the same thing.

| Command | |
|---|---|
| `/mbb` | open or close the bag |
| `/mbb options` | strata, buttons per row, scale and the lock, and a button that does `/mbb add` |
| `/mbb lock` | lock the bag button so it can't be dragged, or unlock it |
| `/mbb lost` | find the bag button, and bring it back if it's off screen or hidden |
| `/mbb center` | put the bag button in the middle of the screen; drop it on the minimap to attach it again |
| `/mbb reset` | back to the default spot on the minimap |
| `/mbb add` | add the button under the cursor (uses MoveAnythingPlus's frame finder if loaded) |
| `/mbb keep <name>`, `/mbb take <name>` | leave a button on the minimap, or put it back in the bag |
| `/mbb scale <n>` | size of the button and the bag, 0.5 to 2 (1 is normal) |
| `/mbb list`, `/mbb scan`, `/mbb cols <n>`, `/mbb on`, `/mbb off` | list, rescan, buttons per row, collecting on or off |

Opening the bag and adding the hovered button can also be bound to keys in the Key Bindings menu.

## Install

Put the folder in `Interface\AddOns` as `MishiMinimapButtonBag` and restart the game. No other addon is needed.

# VanaList

A compact task list for Ashita v4. Keep errands and timed reminders on screen, with a separate list and HUD layout for each character.

## Install

Extract the release ZIP into the folder containing Ashita-cli.exe. For a manual install, copy the six root Lua files and chime.wav into `addons/vanalist/`. No other addon is required.

Load with `/addon load vanalist`. To load automatically, add that command to your startup script after `/load addons`. Sign in to a character to see the HUD. Use `/todo resetpos` to recover an off-screen list.

## Using the HUD

Click **Info** beside **Options** for timer shorthand, controls and slash commands.

- **Add** — Click the input, type a task and press Enter. Escape cancels an active draft.
- **Quick timer** — End a task with a space and a duration, e.g. `Check for respawns @6m30s`. The list shows only the name and a live countdown. This also works when editing a task and restarts its timer. Use one timer per task.
- **Add a timer** — Click **+** beside the input. Enter a duration such as `45s`, `2h 15m` or `1d12h`. Chat and sound alerts default to off. Enable either for this task or change the defaults under **Options > Timers**. Click Add or press Enter.
- **Complete and delete** — Click a regular task or a full counter to mark it complete with a green check. A divider separates completed tasks when grouped last. Clicking a completed task deletes it immediately. Right-click and choose Restore to make it active again.
- **Edit** — Right-click a task and choose Edit / timer. A blank duration keeps the existing deadline. Enter a new duration to restart it or click Remove and save to clear it.
- **Auto-clear** — New completions clear after 30 seconds by default. The row darkens from left to right. The lighter area shows how much time remains. The countdown continues while the list is hidden. Deadlines survive reloads and time offline counts. Change the delay for future completions in **Options > Display** (1 to 300 seconds). Turning auto-clear off cancels pending deadlines.
- **Keep completed** — Right-click a task during its countdown and choose **Keep completed** to leave it checked indefinitely. Tasks completed before upgrading also stay. Manual deletion and `/todo clear completed` still remove kept tasks.
- **Reorder** — Drag the **::** handle onto another row. Drag past the top or bottom to scroll. With completed tasks grouped last, reorder within each group. Disable grouping to mix active and completed tasks.
- **Move and collapse** — Drag the VanaList title to move the HUD. The header button collapses or expands it. Locking the position leaves tasks interactive.
- **Expansion direction** — Choose **Options > Display > Expand list**. Down keeps the top edge fixed (default). Up keeps the bottom edge fixed until the header reaches the top of the screen. Switching direction preserves task order.
- **Colors** — Under **Options > Colors**, click a swatch to open the picker. **Original** restores the color from when you opened it. **Default** restores just that element to its factory color. Task background, time remaining, time elapsed and divider each have their own color and opacity.
- **Customize** — Click Options or type `/todo`. Adjust the width, visible rows, font scale, padding, opacity, colors and warning threshold. Choose when to hide the HUD and set default alerts for new timers.

Timers use the computer clock and accept whole days, hours, minutes and seconds, up to 365 days. Upcoming deadlines turn amber during the warning period, then red when due. Expiration leaves the task open. Each timer alerts once, even with the list hidden or collapsed. Completed tasks suppress alerts. Restoring an overdue task can trigger its pending alert. Logging out does not pause time. Overdue alerts are delivered the next time you play that character.

## Context and progress

Type shortcuts at the end of a task, separated by spaces, or use **+ > Insert shortcut** to insert an editable example. Current zone and job use the character you are playing. Use **Info** for examples. End a task with a space and `--` to keep the title literal.

| Example | Behavior |
| --- | --- |
| `Buy oils @zone:Jeuno` | Show on the first match for Jeuno anywhere in the zone name, then keep showing it. |
| `Visit NPC @zone:Lower_Jeuno` | Use underscores for spaces or supply a numeric zone ID for an exact match. |
| `Check AF @job:RNG` | Trigger on your main job, including when already playing it. |
| `Restock @zone:Jeuno @job:COR @only` | Show only while both conditions match. |
| `Check AH @daily` | After completion, reopen at the next local midnight, including after logout. |
| `Farm silk 0/12 #Crafting` | Left-click to add 1. Reaching 12/12 leaves the task open. Click again to complete it. Right-click to adjust the count, complete early or delete. Search for #Crafting in History or All tasks. |

For daily tasks, auto-clear and bulk clearing hide the current occurrence. Explicit deletion stops recurrence. Keep completed lasts until the next daily reset. New cycles start with zero progress and a fresh timer. Open tasks carry forward without duplicates.

## Vana'diel scheduling

| Example | Behavior |
| --- | --- |
| `Check NPC @18:00VT` | One-time alarm for the next occurrence. Stays due until completed or rescheduled. |
| `@night` | 18:00-06:00 VT, across midnight |
| `@dusktodawn` | 17:00-07:00 VT, including dusk and dawn |
| `Go fishing @fullmoon` | Follow the full moon window. Also supports `@newmoon`. |
| `Craft @firesday` | Follow an elemental day. All eight Vana'diel weekday names work. |
| `Fish @fullmoon @18:00-06:00VT` | Show the next overlap. An overnight window ends early if the moon phase ends at midnight. |

Both overnight shortcuts follow the [HorizonXI time-of-day table](https://horizonffxi.wiki/Time_of_Day). Combine one time window with a moon phase or weekday, such as Fish @fullmoon @night. Explicit VT ranges still work.

Calendar calculations use Ashita game time with VanaClock's calendar rules and an Earth-time fallback. VanaClock does not need to be installed. Displayed countdowns use Earth time. A window includes its start and excludes its end. When a window closes the next one appears until you complete the task. Missed windows skip ahead. A one-time alarm remains due across logout.

Use one duration or one calendar schedule per task. Replace or remove calendar shortcuts in the title when editing. Job and zone conditions gate alerts. With a timer or calendar condition the alert waits for the deadline or active window. Choose chat and sound under **+**.

## History and recovery

Open **History** in the header, **Options > Display > History / all tasks**, or `/vl history`. The header shortcut appears when there is room. Search by name, tag or condition. **All tasks** includes hidden and waiting entries.

- **Restore** reopens an entry and removes it from history. **Repeat** creates a fresh copy, resets progress and restarts saved timers. Tasks created before v1.2 have no stored duration to repeat.
- **Forget** removes a history entry. **Clear history** asks for confirmation. Neither action changes live tasks.
- History stores the latest 100 completions and open-task deletions per character by default. Change the limit to 1 to 500 and click **Apply limit**. Older entries beyond that limit are discarded.
- Auto-clear keeps the completion record. Use `/vl undo` to recover the latest entry. History begins when you upgrade.

## Commands

Use `/todo`, `/vl` or `/vanalist`. Task IDs from `/todo list` stay the same when you reorder rows.

| Command | Action |
| --- | --- |
| `/todo add Buy silent oils` | Add a task |
| `/todo add Check for respawns @6m30s` | Start a 6 minute 30 second timer |
| `/todo add Check gardening --timer 2h30m` | Add a task with default alerts |
| `/todo history` | Search history and all tasks |
| `/todo undo` | Restore the latest history entry |
| `/todo progress 3 7` | Set task 3's counter to 7 |
| `/todo list` | Print task IDs, status and countdowns |
| `/todo done 3` | Mark task 3 complete |
| `/todo restore 3` | Reopen task 3 |
| `/todo delete 3` | Delete task 3 |
| `/todo clear completed` | Clear completed rows and keep history |
| `/todo show`, `/todo hide` | Show or hide the HUD |
| `/todo collapse`, `/todo expand` | Switch between header and list |
| `/todo lock`, `/todo unlock` | Lock or unlock the HUD position |
| `/todo resetpos` | Move the HUD back near the upper left |
| `/todo settings`, `/todo help` | Toggle settings or print command help |

## Storage and releases

Ashita saves tasks and preferences under `config/addons/vanalist/<character>_<server-id>/settings.lua`. Back up that folder before replacing character data. The addon folder contains no saved tasks.

Run `luajit tests/run.lua` from the project root for offline regression tests. The tests simulate Ashita events and ImGui interactions. In-game checks should include keyboard focus while typing, drag and scroll behavior, zoning, character changes, and the sound and chat reminders.

Pushing a tag such as `v1.2.0` runs the GitHub Actions test and release workflow. The resulting ZIP contains `addons/vanalist/` with the Lua files, README and original notification chime.

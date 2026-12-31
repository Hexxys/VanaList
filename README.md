# VanaList

<p align="center">
  <img src="docs/vanalist.png" alt="VanaList HUD showing task counters, timed reminders and a completed task">
</p>

A compact task list for Ashita v4. Track errands, count kills or crafts, and get reminders on real-world or Vana’diel time. Each character has a separate list, history and HUD layout.

## New in v1.8.0

Restart a one-time countdown directly from its row. With `Starlight @1h @alarm`, click once to silence the alarm. When the row shows **Due**, right-click and choose **Restart timer (01:00:00)**. The full hour starts when you choose Restart. The same task keeps its position, alerts and counter progress. A normal second click still completes Starlight.

This also works for expired silent and single-chime countdowns. Repeating schedules and Vana'diel times keep their own timing.

## New in v1.7.0

VanaList now accepts task suggestions from VanaChat 2.2.0 with VanaBridge v1. You can still use every standalone VanaList feature without an AI connection.

- Ask for a reminder or a batch of up to eight tasks in plain English. Try “Remind me to check respawns in six minutes and thirty seconds.”
- Review tasks inline. **Create Task** saves one, **Add All** saves the remaining validated tasks together, and **Cancel** skips a suggestion. Timers start when saved.
- Use **Edit** to change shorthand in VanaChat, or **More > Open in VanaList** to review a prefilled draft in the full editor. Your existing draft stays intact.
- VanaList checks shortcuts, listener expressions, item names and IDs locally. Expired previews can be refreshed with **Check again**. A failed validation blocks the whole batch from automatic creation.
- To skip confirmation for new requests, enable **Create VanaList tasks without confirmation** in VanaChat’s Assistant settings. It starts off. Existing lists and history stay local.

## New in v1.6.0

Get an alert when someone advertises a group. Paste this into **Add a task...** or use **+ > Listen for messages** to choose a channel and test a sample before saving.

```text
Eco Warrior @yell:"(eco | ecowarrior) & bastok & !full" @alarm
```

This watches incoming Yells for **eco** or **ecowarrior** plus **Bastok**, in any order. It skips messages containing **full**. Ashita expands auto-translate phrases into the client's language. On an English client, try `Eco (Bastok) 3/18` and `Bastok Eco-Warrior full` in **Test**. Only the first should match. The test field checks text locally without sending anything.

### Chat listeners

- Choose one channel per task. Use `@yell`, `@shout`, `@say`, `@tell`, `@party`, `@ls` (both linkshells) or `@listen` (all six). Follow it with a colon and a double-quoted expression. Only the message body is matched. Your own messages, addon output, system and combat messages are excluded.
- Use `!` to exclude, `&` for AND and `|` for OR, in that order of precedence. Parentheses group alternatives. Spaces within a phrase require adjacent words. ASCII punctuation separates words. The default ignores ASCII case and matches whole words, so `eco` skips `second`. Use `@case` for case sensitivity or `@partial` for substring matches. Expressions can use up to 180 bytes.
- Use `@sound` for a single chime or `@alarm` for the repeating alarm. Otherwise the timer audio defaults apply. Add `@chat` for a local notice. The row pulses and shows **Matched** even with audio off.
- **Once** holds the first match until you click to acknowledge and complete. **Repeat** (`@repeat`) rearms on that click. **Continuous chime** (`@continuous`) chimes and stays armed without a click. Use it on its own without `@alarm` or `@repeat`. The cooldown between accepted matches defaults to 10 seconds. Set `@cooldown:30` for 30 seconds or `@cooldown:0` to disable it (maximum 3600 seconds). Alarm tone timing stays under **Options > Timers**.
- Hover or right-click to see the latest match. **Send Tell** prepares a reply to the sender. If prompted, press `/` within 10 seconds. Existing drafts are preserved and you send the message yourself. Right-click also offers **Pause listening**, **Resume listening** and **Test alert**. Pausing clears the pending alert.
- Listening continues with the HUD hidden or collapsed while logged in. No backlog is scanned. The last sender and message stay in memory only. Reloading can restore an unacknowledged alert without its message. Use separate tasks for timers, job or zone conditions and counters.

```text
Find party @yell:"(rng | ranger) & !full" @repeat @alarm
Watch tells @tell:"invite" @sound
Dynamis @listen:"dynamis" @continuous @cooldown:60
```

## New in v1.5.0

Use `Christmas event @midnight @repeat @alarm` to chime at each Vana'diel midnight and keep chiming until you click the task. The first click silences the current alarm. It schedules the next midnight, keeps the task open and preserves counter progress. A later click works as usual.

- Choose **Sound** (`@sound`) for one chime or **Alarm** (`@alarm`) for repeated chimes in the **+** editor. Use one audio mode per task. Add `@chat` for a single chat notice when the alarm starts.
- Under **Options > Timers > Defaults for new timers**, choose **Play chime** for a single sound or **Play alarm** to keep chiming until acknowledged. Selecting either turns the other off. Both start unchecked and can stay off. Chat is independent. Changing these defaults leaves existing tasks alone.
- **Options > Timers > Alarm interval** defaults to 10 seconds. Adjust it from 2 to 60 seconds for this character.
- **Options > Timers > Wait for acknowledgement** is on by default for repeating alarms. With `Break @30m @repeat @alarm`, silencing the alarm at 2:05 starts a fresh 30 minutes, so the next alert is at 2:35. Uncheck it to keep the original cadence. For `@midnight` and other fixed Vana times, acknowledging selects the next matching game time and skips any missed resets. Regular `@sound` reminders are unaffected.
- **Repeat** (`@repeat`) schedules future occurrences. **Alarm** controls how long each alert rings. For a one-time test, enter `Check oven @10s @alarm`.
- Look for **Silence** on the ringing row. Click the row or use **History > All tasks > Silence**. An unacknowledged alarm resumes after reloading. Pausing reminders, completing the task or deleting it stops the alarm.

## New in v1.4.1

**Clear** is now on the main HUD beside **Options**. Find **Info** under **Options > Display**.

## New in v1.4.0

- [Recurring reminders](#recurring-reminders) can chime every Vana’diel midnight or at a fixed interval. Pause and resume them from the right-click menu.
- Add `@sound` or `@chat` to a task without changing your notification defaults.
- [Clear all tasks](#history-and-recovery) from the main HUD. Check the count before confirming, since hidden tasks are included.

[Download the latest release](https://github.com/Hexxys/VanaList/releases/latest)

## Install

Extract the release ZIP into the folder containing Ashita-cli.exe. For a manual install, copy all root Lua files and chime.wav into `addons/vanalist/`. No other addon is required.

Load with `/addon load vanalist`. To load automatically, add that command to your startup script after `/load addons`. Sign in to a character to see the HUD. Use `/todo resetpos` to recover an off-screen list.

## Using the HUD

Open **Options > Display > Info** for timer shorthand, controls and slash commands.

- **Add** — Click the input, type a task and press Enter. Escape cancels an active draft.
- **Quick timer** — End a task with a space and a duration, e.g. `Check for respawns @6m30s`. The list shows only the name and a live countdown. This also works when editing a task and restarts its timer. Use one timer per task.
- **Add a timer** — Click **+** beside the input. Enter a duration such as `45s`, `2h 15m` or `1d12h`. Chat and sound alerts default to off. Enable either for this task or change the defaults under **Options > Timers**. Click Add or press Enter.
- **Complete and delete** — Click a regular task or a full counter to mark it complete with a green check. During auto-clear the row stays in place. With grouping enabled, only completed tasks without a countdown move below the divider. Clicking a completed task deletes it immediately. Right-click and choose Restore to make it active again.
- **Edit** — Right-click a task and choose Edit / timer. A blank duration keeps the existing deadline. Enter a new duration to restart it or click Remove and save to clear it.
- **Auto-clear** — New completions clear after 30 seconds by default. The row darkens from left to right. The lighter area shows how much time remains. The countdown continues while the list is hidden. Deadlines survive reloads and time offline counts. Change the delay for future completions in **Options > Display** (1 to 300 seconds). Turning auto-clear off cancels pending deadlines.
- **Keep completed** — Right-click a task during its countdown and choose **Keep completed** to leave it checked indefinitely. Tasks completed before upgrading also stay. Manual deletion and `/todo clear completed` still remove kept tasks.
- **Reorder** — Drag the **::** handle onto another row. Drag past the top or bottom to scroll. With grouping enabled, rows counting down remain in the main group. Reorder within each group. Disable grouping to mix active and completed tasks.
- **Move and collapse** — Drag the VanaList title to move the HUD. The header button collapses or expands it. Locking the position leaves tasks interactive.
- **Expansion direction** — Choose **Options > Display > Expand list**. Down keeps the top edge fixed (default). Up keeps the bottom edge fixed until the header reaches the top of the screen. Switching direction preserves task order.
- **Colors** — Under **Options > Colors**, click a swatch to open the picker. **Original** restores the color from when you opened it. **Default** restores just that element to its factory color. Task background, time remaining, time elapsed and divider each have their own color and opacity.
- **Customize** — Click Options or type `/todo`. Adjust the width, visible rows, font scale, padding, opacity, colors and warning threshold. Choose when to hide the HUD and set default alerts for new timers.

Timers use the computer clock and accept whole days, hours, minutes and seconds, up to 365 days. Upcoming deadlines turn amber during the warning period, then red when due. Expiration leaves the task open. Timers can alert even with the list hidden or collapsed. Only alarms keep chiming until acknowledged. Completed tasks suppress alerts. Restoring an overdue task can trigger its pending alert. Logging out does not pause time. Overdue one-time alerts are delivered the next time you play that character.

## Recurring reminders

Enter `Christmas event @midnight @repeat @sound` to chime at every Vana'diel midnight. Leave it open. Each reset advances the countdown to the next game day (57 minutes and 36 seconds in real time). You can also choose **+**, insert **Midnight (VT)**, check **Repeat** and **Sound**, then click **Add**.

| Shortcut | Result |
| --- | --- |
| `Check NPC @midnight` | One alarm at 00:00 VT, equivalent to `@00:00VT`. |
| `Fishing @18:00VT @repeat @chat` | Chat reminder at 18:00 every game day. |
| `Break @30m @repeat @sound @chat` | Chime and chat every 30 real minutes, measured from when you started the timer. |

- **Repeat** requires a duration or a single VT time. A weekday or moon phase can narrow the matching days. Windows such as `@night` already recur. Use `@daily` separately to reopen completed tasks at local midnight.
- **@sound** and **@chat** enable the corresponding channel for this task only. Both defaults remain off. Right-click **Edit / timer** to change them later.
- **↻** (or **[R]**) marks an open repeating task. Right-click **Pause reminders** to mute it. **Resume reminders** returns to the original schedule. Progress tracking has its own pause control. Completing or deleting the task stops the alerts. Reminders do not reset counters or create history entries.
- Repeats skip missed occurrences on login. The HUD can be hidden or collapsed. Ashita checks timers on rendered frames, so if minimizing the game stops rendering, a chime can be delayed until frames resume. Try `Test @10s @repeat @sound` while working in another window to check background audio.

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

For daily tasks, auto-clear and `/todo clear completed` hide the current occurrence. Deleting the task or confirming **Clear** stops recurrence. Keep completed lasts until the next daily reset. New cycles start with zero progress and a fresh timer. Open tasks carry forward without duplicates.

## Automatic counters

Open **+ > Counter**, enter your current progress and goal, then check **Auto-increment**. Pick one event per counter. Leave the name blank to match any relevant event. You can also type everything on one line or use `/vl add`.

| Example | What counts |
| --- | --- |
| `Hunting 0/100 @kill` | Defeats credited to you or your pet |
| `Crabs 0/25 @kill:Robber_Crab @credit:party` | Party and party pet defeats of Robber Crabs |
| `Practice 0/50 @synth` | All your resolved synth attempts, including breaks |
| `Cook 0/20 @synth:success` | Normal and high-quality successes |
| `Lucky day 0/5 @synth:hq` | High-quality results only |
| `Breaks 0/5 @synth:failure` | Failed synths |
| `Ingots 0/36 @craft:Iron_Ingot` | Units produced in successful synths |
| `Silk 0/12 @obtain:Silk_Thread @complete` | Units gained, with automatic completion at 12 |
| `Trials 75/300 @wsp:Gun_of_Trials` | Estimated WS points with the specified item, starting from 75 |

Names are case-insensitive exact matches. Use underscores for spaces. Item filters also accept numeric item IDs. VanaList checks names and IDs against the local Ashita item data when you add or edit a task. This confirms the item exists. Trial and recipe eligibility are separate checks left to the player.

In the main input, try typing `Trials 0/300 @wsp:Gun`. Click a match to replace the partial name with its ID, then keep typing or press Enter to save. Suggestions work on the final word for `@craft:`, `@obtain:` and `@wsp:`. Use underscores for spaces in names. A space ends the lookup.

In **+** > **Counter** > **Auto-increment**, select Crafted item, Item obtained or WS points. Type part of a name or the start of an ID to see up to 12 matches. Click a result to use its ID, especially for duplicate names. Leave the filter blank to count any item. The first lookup builds a local index over several frames. If a log name isn't recognized immediately, retry after indexing or use its ID.

For kills, choose `@credit:self`, `@credit:pet` (default), `@credit:party` or `@credit:alliance`. Each scope includes the previous ones. Only observed defeat messages with a recognized actor and monster count. Indirect deaths or pets that disappear immediately can be missed.

**Quantity vs batches.** Craft and obtain count units by default. Add `@count:events` for one increment per synth output or per item type gained in an inventory update batch. Obtain measures positive net changes across loaded bags, including purchases, trades and crafting. Sorting or moving items between bags within a batch does not add progress. A simultaneous gain and consumption can cancel out. Items in the treasure pool count only once received. Login, zoning and changes to available bags establish fresh baselines.

**Timing.** Counters run while the HUD is hidden. Use `@firesday`, `@night` or another calendar window to restrict counting. A single Vana time starts counting once due. Job and zone shortcuts trigger once unless paired with `@only`. An ordinary duration remains a reminder. Multiple matching tasks can advance from the same event.

**Controls.** Right-click to pause, resume, or adjust progress. Left-click still adds one. Counters stop at the goal. Check **Complete at goal** or append `@complete` to finish automatically on the last increment. Repeat starts a fresh counter with its original rule. Adjust fill and flash under **Options > Display** and the fill color under **Options > Colors**.

### Weapon Skill Points

The **~** prefix marks an estimate. VanaList uses the [HorizonXI WSP scoring table](https://horizonffxi.wiki/Weapon_Skill_Points). A landed WS earns 1 point. Closing level 1, 2 or 3 earns **2, 3 or 5 total**. A miss earns zero. A zero-damage hit can count. Multiple hits or targets count once. Only your own observed WS results are scored.

Use **Use main** or **Use range** to bind a task to an equipped item ID. A bare `@wsp` combines all recognized WS results. Equipment is sampled at resolution, so fast swaps or identical item IDs can affect attribution. The addon does not read hidden latent data, recover previous points, or verify XP eligibility. Start with known progress, pause for ineligible targets, and use `/vl progress <id> <count>` for corrections.

Check the [HorizonXI addon list](https://horizonxi.com/addons) before using a build on that server.

## Vana'diel scheduling

| Example | Behavior |
| --- | --- |
| `Event @midnight @repeat @sound` | Chime at 00:00 VT every game day. Omit `@repeat` for a single reset. |
| `Check NPC @18:00VT` | One-time alarm for the next occurrence. Stays due until completed or rescheduled. |
| `@night` | 18:00-06:00 VT, across midnight |
| `@dusktodawn` | 17:00-07:00 VT, including dusk and dawn |
| `Go fishing @fullmoon` | Follow the full moon window. Also supports `@newmoon`. |
| `Craft @firesday` | Follow an elemental day. All eight Vana'diel weekday names work. |
| `Fish @fullmoon @18:00-06:00VT` | Show the next overlap. An overnight window ends early if the moon phase ends at midnight. |

Both overnight shortcuts follow the [HorizonXI time-of-day table](https://horizonffxi.wiki/Time_of_Day). Combine one time window with a moon phase or weekday, such as Fish @fullmoon @night. Explicit VT ranges still work.

Calendar calculations use Ashita game time with VanaClock's calendar rules and an Earth-time fallback. VanaClock does not need to be installed. Displayed countdowns use Earth time. A window includes its start and excludes its end. When a window closes the next one appears until you complete the task. Missed windows skip ahead. A one-time alarm remains due across logout.

Use one duration or one calendar schedule per task. Replace or remove calendar shortcuts in the title when editing. Job and zone conditions gate alerts. With a timer or calendar condition the alert waits for the deadline or active window. Choose alerts under **+** or append `@chat`, `@sound` or `@alarm`.

## History and recovery

Open **History** in the header, **Options > Display > History / all tasks**, or `/vl history`. The header shortcut appears when there is room. Search by name, tag or condition. **All tasks** includes hidden and waiting entries.

- **Restore** reopens an entry and removes it from history. **Repeat** creates a fresh copy, resets progress and restarts saved timers. Tasks created before v1.2 have no stored duration to repeat.
- **Clear** on the main HUD asks for confirmation with a count. It clears every task for this character, including hidden, paused, completed and parked daily rows, regardless of the search filter. Open tasks enter History as deletions. Completed tasks keep their existing history records. The normal history limit applies, so older entries can be lost.
- **Forget** removes a history entry. **Clear history** asks for confirmation. Neither action changes live tasks.
- History stores the latest 100 completions and open-task deletions per character by default. Change the limit to 1 to 500 and click **Apply limit**. Older entries beyond that limit are discarded.
- Auto-clear keeps the completion record. Use `/vl undo` to recover the latest entry. History begins when you upgrade.

## Commands

Use `/todo`, `/vl` or `/vanalist`. Task IDs from `/todo list` stay the same when you reorder rows.

| Command | Action |
| --- | --- |
| `/todo add Buy silent oils` | Add a task |
| `/todo add Check for respawns @6m30s` | Start a 6 minute 30 second timer |
| `/vl add Event @midnight @repeat @sound` | Chime every Vana’diel midnight |
| `/vl add Break @30m @repeat @chat` | Print a local chat reminder every 30 minutes |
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

## Local task proposal API v1

The optional interface uses Ashita plugin events `vanalist.v1.request` and `vanalist.v1.reply`. Each UTF-8 payload contains a correlation ID, a verb and a body separated by two LF characters. The limit is 8192 bytes. IDs are 1–64 ASCII letters, digits, dots, underscores or hyphens. See [vlwire.lua](vlwire.lua) for framing and [vlsyntax.lua](vlsyntax.lua) for the task grammar.

| Request | Body | Reply |
| --- | --- | --- |
| `describe` | Empty | `syntax` with the proposal reference |
| `preview` | One shorthand task, up to 500 bytes | `ready` with ticket, title and details separated by LF |
| `create` | One to eight distinct tickets separated by LF | `created` with the number added |
| `edit` | One ticket | `edited` after opening a draft or `busy` if one is open |
| `discard` | One ticket | `discarded` |

Clients must show the preview and obtain confirmation before sending `create` or `edit`. Tickets expire after ten minutes and are consumed on success. Switching characters or reloading VanaList clears them. The whole batch is checked again before insertion. An `error` includes a reason. On `uncertain` or a lost reply, check the list before retrying.

Ashita events are shared with loaded plugins. Use trusted code only. The interface relies on the calling addon for confirmation and does not authenticate callers. It exposes no list, history, update or delete operation. VanaList never sends proposals to an AI service.

## Storage and releases

Ashita saves tasks and preferences under `config/addons/vanalist/<character>_<server-id>/settings.lua`. Back up that folder before replacing character data. The addon folder contains no saved tasks.

Run `luajit tests/run.lua` from the project root for offline regression tests. The tests simulate Ashita events and ImGui interactions. In-game checks should include keyboard focus while typing, drag and scroll behavior, zoning, character changes, and the sound and chat reminders.

Pushing a tag such as `v1.8.0` runs the GitHub Actions test and release workflow. The resulting ZIP contains `addons/vanalist/` with the Lua files, README and original notification chime.

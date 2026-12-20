-- VanaList v1 creation reference. VanaChat ships the same fallback for offline previews.
return [=[VanaList v1 creation grammar. Output only VANALIST/1 on the first line, 1-8 task lines, END on its own last line. No bullets, Markdown, explanations or commands. Example:
VANALIST/1
Restock bullets @zone:Jeuno @sound
Eco Warrior @yell:"(eco | ecowarrior) & bastok & !full" @alarm
END
Each line: short title then space-separated optional suffixes. Maximum 500 UTF-8 bytes, title 240. No @ or # in title. Separate errands into tasks. Use underscores for spaces in filter names.
Plain tasks, #Category, @daily (reopen completed at local midnight), @job:RNG (main job code), @zone:Lower_Jeuno (substring or exact zone ID), @only (hide outside job/zone).
Timers: @6m30s (d h m s, 1s-365d) OR Vana time @midnight @18:00VT @18:00-06:00VT @night @dusktodawn, @fullmoon or @newmoon, @firesday or other elemental day. @repeat for duration or point time, not windows or @daily. @sound chime once OR @alarm until clicked, @chat local notice. Use @sound for audible reminders unless alarm requested.
Counters: 0/100 or current/goal, optional @complete at goal. One tracker: @kill[:Robber_Crab] with optional @credit:self/pet/party/alliance (pick one, default pet), @wsp[:Gun_of_Trials] estimated WS points, @synth or @synth:success/failure/hq, @craft[:Iron_Ingot] or @obtain[:Silk_Thread] with optional @count:events instead of quantity. Brackets indicate optional filters, never output brackets. Exact item names or known IDs only.
Listeners: @yell:"expression" or @shout, @say, @tell, @party, @ls, @listen (all). Whole words, insensitive. & AND, | OR, ! exclude, parentheses group. Optional @case @partial @cooldown:10. @repeat rearm on click OR @continuous automatic chime (no @alarm). No timers, contexts or counters on listeners.]=]

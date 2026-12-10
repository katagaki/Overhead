---
name: train-commute
description: Follow a train ride in Japan with Overhead, from setting off to getting off. Use when the user is heading somewhere by train or is already on one and asks to start their commute, go home or to work, when they will arrive, whether their train or line is late or stopped, which platform to use, where to change trains, when the next train leaves, or to stop tracking (家に帰る, 会社に行く, 何時に着く, 遅れてる, 何番線, 次の電車). Not for buying tickets, fares, or IC card balances.
---

# Train Commute

Overhead follows rides from the timetable and the phone's location. It has no live
operator feed, and no car or door positions, only platform numbers for some lines.

## Questions during a ride

When Overhead is tracking a journey (its Live Activity is showing), questions such as
"when do I arrive", "am I late", "which platform", "where do I change" or
"何時に着く" are about that journey. Use the Get Journey Status tool first, without
asking which journey.

- Give arrival times as clock times in the user's language, and add the delay only
  when it is above zero.
- When the delay isn't measured by location, say the times follow the timetable,
  and don't claim the train is on time.
- If the user asks about the line being late or suspended rather than about their
  own train, also offer the Open Service Status tool for that line.
- If no platform is known, say so. Don't guess one, and don't invent a car number.

If no journey is being tracked, say so and offer to start one. If the tool says tracking
stopped because Overhead was closed, tell the user the Live Activity they saw has ended
and offer to start the journey again.

When the arrival time is empty, the journey has no timetable and its position isn't
known yet. Say so instead of giving a time.

## Starting a ride

- "Go home", "to work", "通勤", "帰る" or the name of one of the user's favorite
  routes: use the Start Favorite Journey tool. If more than one favorite could fit,
  ask which one.
- Two named stations: use the Start Journey tool. If the user gave only the
  destination and no favorite matches it, ask where they are boarding. Don't assume
  the nearest station.
- Starting a new ride ends the one being tracked in the front tab, and the tool asks
  the user first. Don't stop the old journey yourself beforehand.

## Next trains without a ride

For "next train from A to B", use the Get Next Trains tool with A as the station and
B as the toward station. B doesn't have to be on the same line: when it needs a change
of trains or a through service, the tool returns the first train to board on each route,
so say where that train goes and that a change may follow. These are timetable times,
so describe them as scheduled.

## Ending a ride

Use the End Journey tool only when the user says they got off or asks to stop
tracking. It ends every journey being tracked and asks the user to confirm first.
Arriving at the destination ends tracking on its own.

---
name: train-commute
description: Help with a train ride in Japan, from setting off to getting off. Use when the user is heading somewhere by train or is already on one and asks to start their commute, go home or to work, when they will arrive, whether their train or line is late or stopped, which platform to use, where to change trains, when the next train leaves, or to stop tracking (家に帰る, 会社に行く, 何時に着く, 遅れてる, 何番線, 次の電車). Not for buying tickets, fares, or IC card balances.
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

If no journey is being tracked, say so and offer to start one.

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
B as the toward station. These are timetable times, so describe them as scheduled.

## Ending a ride

Use the End Journey tool only when the user says they got off or asks to stop
tracking. Arriving at the destination ends tracking on its own.

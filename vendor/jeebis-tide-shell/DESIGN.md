# Tide Island design

## Motion across surfaces

The same object should remain recognizable when its state or container
changes. Keep one mark per conversation. During a reversal, sample the
shape on screen and interpolate from there. Use the current sweep,
level or drag position as the starting point. Do not reset to an endpoint.
Distinguish a request from a confirmed outcome. A spinner can become a
check only after the operation reports success.

Use the durations in `qml/common/Motion.js` for feedback and travel.
Keep the user's reading times independent of transition duration. Update
keyboard selection, pointer tracking and hit areas immediately. Under
reduced motion, retain the final shape and its accessible label.

Across panels, move only recognized elements such as cover art, the
weather symbol or today's date. Sample the destination while the capsule
resizes. Do not move snapshots between screen edges or replay clipboard
content after dismissal. Keep login and desktop visuals separate across
the session lock, and animate only the response glyph on a failed attempt.

## Jeebis surfaces

Keep the resting clock compact. Use the six palette colors for activity signals.
Use the theme accent for selection, focus and volume, and the warm theme
color for brightness.

Both corner panels share a 340 px width and a 4 px edge inset at normal
output sizes. Stack the date under the time when the header runs out of room.
Keep the top edge still as the notification history changes. Measure visible
groups, the search result or the empty state at their natural height. Let the
frame follow the content up to 448 px, then scroll the list inside it.
Keep labels legible when background blur is switched off.
Use the corresponding foreground on filled controls. Pair color with a
shape, label or mark so state is recognizable in either light or dark themes.

In the Control Center, circles trigger actions and wide rows show a name,
current state and route to details. Keep all six quick actions visible at
rest. Use two columns of actions beside the volume and brightness meters.
Keep both meters in place when brightness is unavailable. Show a slashed
sun on an empty track, omit the readout and skip it during navigation.
A real 0% reading retains the small unslashed sun and remains adjustable.
Match the horizontal and vertical gaps between the visible
edges of circles, meters and wide buttons. Keep the grid and meters visible
while choosing a duration or screenshot target. Clip the level icon to
the fill and place its
numeric readout at the boundary on hover or keyboard focus. During a drag,
replace the readout with a brighter circular cap. Keep level changes under
the pointer immediate. The meter and compact OSD share a musical note
with a slash at zero or mute and expanding waves as volume rises. Grow
the sun and its eight rays with brightness. Center the whole symbol,
including its waves, on the meter axis.

Bring in the material first, then settle the controls from the top. When
brightness is held, fade the other controls before clearing the material
and compositor blur. Keep the meter in place even if playback changes.
Reverse the sequence on release or cancellation. Volume, wheel and keyboard
adjustments keep the panel visible. Confirm a toggle with a radial fill
and exchange the glyph at its smallest size. Passive updates stay still.

Keep the media row in place as players connect and disconnect. At rest,
show the note and 再生待ち. The title still opens the player. Dim unavailable
transport controls and omit their keyboard hints. Escape unwinds a choice
or confirmation first.
Press feedback and changing readouts respect reduced motion.

## Information at rest

Size a compact capsule from its visible icons, labels, gaps and controls.
Leave equal insets at the two ends. Short labels should contract the
surface, while long titles yield space to status marks and controls.
Keep the clock and any accompanying marks centered together. Reserve
equal slots around a level track so its midpoint stays still as digits roll.
On narrow outputs, keep the time readable and abbreviate the date and
workspace when their full labels no longer fit.

Hovering over the top pixel reveals only the bottom 16 px of the
corresponding panel. Keep the clock in place and notification contents
private until the user clicks or pulls. Track the pointer directly during
a pull. On release, settle to the current content height or retract if
the user has pulled back. A timed-out preview returns even the top pixel
to the window below until the pointer leaves and comes back.

Use a small cloud beside the sun or moon for clear skies and a larger
cloud for partial cover. Keep the brightness symbol an unobstructed sun.
Pause sky motion during shared travel, in forecasts and for reduced motion.

Keep idle controls translucent and reserve solid fills for active states and
levels. Center the Wi-Fi waves and dot on one axis in both the radio switch
and network list. Use the number of strong arcs to indicate reception.
On light themes use a denser panel tint. Honor disabled blur and full opacity.

Reveal exact values and secondary actions on hover or keyboard focus. Keep
accessible names, low battery warnings, notification content, device names,
ambiguous app names and destructive confirmations available at rest.
Labels may disappear only when the remaining shape identifies the action.

## Lock and login

The desktop lock, settings preview and SDDM login share the Tide Island
landscape view. The clock starts at the top left, available information sits
below it, sign-in stays at the bottom center and power actions sit at the
bottom right. On the greeter, the avatar opens the account menu when more
than one account is available. Session selection and the on-screen keyboard
use the same circular controls as the power actions. The greeter shows the
clock, calendar and local weather when weather data is available.

Keep authentication outside the shared view. The session locker owns PAM and
authorized unlock. The greeter delegates sign-in and power actions to SDDM.
Every visible action must be reachable from the keyboard with a visible focus
indicator.

Use the shared rolling digits for primary live readouts, including clocks,
temperatures and gauges. Only changed digits turn. Labels, separators and
units stay still. A view that opens starts at its current value, and assistive
technology reads the complete value.

With a compact palette, give the wallpaper room around the clock. Put the
date, available weather and battery on one line. A focusable disclosure
restores the detailed cards. Keep account selection visible for multiple
accounts and preserve explicitly arranged layouts. The wallpaper, clock and
sign-in controls must render even on a software scene graph.

A phone request uses the existing fingerprint and check on the locked
surface. Keep approval separate from the lock transition. The desktop
remains locked until a verified grant for this lock or a local PAM
success. A remote countdown is independent of idle inhibition.

## Activity state

Keep the resting surface between independent ongoing activities. Put
time, recording and playback on the left and work on the right. Give two
jobs opposite sides, keeping grouped conversations on the right. Keep
positions stable across progress updates. Use the available side near a
screen edge. Measure each additional activity and place it on the shorter
side when possible. Only reserve a count when the buttons cannot all fit.
Keep each visible activity directly accessible through its own button.
Requests for attention and explicit selections retain the center.

Make the entire timer a target and keep the remaining time readable on
the side. Show a disclosure control only when opening details has a
different effect from pressing the body.

Keep the source and its state distinct. Use the same agent icon in the
main capsule and the small chip. Match the sender name since multiple
clients can share a terminal. Keep unrecognized names visible. Expose
the full identity in the hint, accessible name and detail header.

Three dots indicate work of unknown duration. For measured progress,
fill a ring clockwise from twelve o’clock. Keep an empty track at zero
and a small gap until 100%. A full ring waits for a confirmed result.
Show the percentage on hover or focus and keep the wider track in the
detail view. Use a question mark for attention,
a check with six rays for success and an exclamation mark for failure. The shapes
remain legible with motion disabled. Only offer an inline answer when
the sender has provided a reply channel.

Place concurrent agents side by side in one chip. Keep one target per
conversation even when several use the same provider. Share the three
dots for indeterminate work. In capsules, chips and list rows, place
the status first, followed by the icon and label. A group of working
agents shares one leading indicator. Keep progress, questions and
results with the corresponding icon. Reserve space for the count of
hidden activities.

## Terminal authentication

Show the requester and task while sudo is waiting. Keep the fingerprint in
the leading slot as it changes into a check on success. Reserve the moving highlight
for detected finger contact. Show a cross for a failure or cancellation
and shake it only on failure. Use static shapes with reduced motion.

Keep the expanded view read-only. Show the terminal and scope there.
Do not interrupt a reply being edited. An open padlock accompanies the
resting clock while a terminal has a valid timestamp. It never holds open
an auto-hidden Island. Hide authentication details on the lock screen.

Name the phone when the user needs to switch devices. Use a simple
waiting label for local authentication. Keep the same inset from the
leading edge as the capsule resizes around each phase's label.
Turn the inner ridges into an arc around a key while the operation runs.
Keep the key visible beside the result and name the operation in the
label. A passkey approval alone cannot draw the completion check. Keep
the terminal timestamp badge independent of these requests.

## Activity chip motion

Use the compact capsule's top row for activity chips as the detail or list
panel contracts. The chip's outline and contents travel together to its slot
beside the main capsule. Choose its side using the resting width so the chip
stays beside the same edge throughout the collapse.

While auto-hide is enabled, hovering at the top edge and a temporary
keyboard reveal overlay the windows. Only a pinned Island reserves the
clock strip during normal use.

## Control Center focus

Arrow keys follow the visible layout. Retain the column when moving
vertically across a wide row and the row when crossing tall meters. Tab
cycles through available controls. Up raises a vertical meter and Down
lowers it. Left and Right move between columns. Ctrl with an arrow
always navigates, including across the horizontal power profiles.

Wi-Fi, Bluetooth, audio and display outputs, sleep prevention and screen
capture share one panel beside the center. Replace its contents when
switching, keeping the controls visible.
Stack the panel below on narrow portrait outputs. Dismiss the active
detail before the center when Escape is pressed.

On Niri, keep one output-wide pointer input surface while the center, its
details or the weather panel is open. Crossing the gaps to weather or
details must keep focus on the shell. An outside click dismisses the
visible panel without activating the application underneath.

## Notifications

Show a brief title in the island. Keep the source icon and the activity's
identity as it moves to a chip or a history row. Keep running operations above
dismissible groups. Reveal actions on expansion, and keep the selected row and
the reply editor in place as progress changes. A horizontal swipe and Delete
have the same effect. A long press and the visible settings action reach the
same per-app controls. During capture or sharing, hide notification text and
editor contents immediately, including during closing transitions.

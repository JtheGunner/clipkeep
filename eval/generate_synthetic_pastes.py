#!/usr/bin/env python3
"""Generates the synthetic corpus for the next-paste suggestions (fictional data only).

    python3 eval/generate_synthetic_pastes.py

Writes eval/synthetic-pastes.json. The output is deterministic.

The corpus mimics a few working habits over three weeks: routines that paste the same entries
in the same order into the same app, entries that are copied and pasted again soon after, and
one-off pastes nobody could predict. Entries are copied from a source app first and pasted
later, mostly from the palette, so "the most recent copy" is usually the wrong guess.
"""
import json
import random
from pathlib import Path

rng = random.Random(20261128)

TERMINAL = "com.example.terminal"
MAIL = "com.example.mail"
TRACKER = "com.example.tracker"
EDITOR = "com.example.editor"
NOTES = "com.example.notes"
BROWSER = "com.example.browser"

# A routine pastes its steps in order into one app. Texts are fictional and carry no secrets.
ROUTINES = [
    {
        "app": TERMINAL,
        "steps": [
            "kubectl config use-context staging-eu",
            "git pull --rebase origin main",
            "./scripts/deploy.sh staging",
            "kubectl rollout status deployment/web -n shop",
        ],
    },
    {
        "app": TERMINAL,
        "steps": [
            "docker compose down --volumes",
            "docker compose up -d database cache",
            "make migrate seed",
        ],
    },
    {
        "app": MAIL,
        "steps": [
            "Hello and thank you for your message.",
            "Please find the requested figures attached to this mail.",
            "Kind regards, the finance team of Example Trading Ltd",
        ],
    },
    {
        "app": TRACKER,
        "steps": [
            "Steps to reproduce: open the cart, change the quantity, press back.",
            "Expected: the total stays the same. Actual: the total doubles.",
            "Environment: staging, build 4.12, Example Browser 91",
        ],
    },
    {
        "app": EDITOR,
        "steps": [
            "// SPDX-License-Identifier: MIT",
            "import Foundation",
            "#if DEBUG",
        ],
    },
]

# Entries that belong to an app, not to a fixed order: pasted often, in any order.
FAVOURITES = {
    TERMINAL: ["ls -la ~/projects", "tail -f /var/log/example/app.log", "htop"],
    MAIL: ["Best regards, Alex Example", "I will get back to you by Friday."],
    TRACKER: ["Duplicate of the ticket from last sprint.", "Needs more information."],
    EDITOR: ["TODO: remove after the release", "FIXME: handle the empty case"],
}

ONE_OFFS = [
    "meeting room 4.12 on the second floor",
    "order number 00417-A for the green lamps",
    "https://shop.example.org/offers/spring-sale",
    "parcel arrives on Thursday between 9 and 12",
    "the quarterly report is due on the 15th",
    "ask Sam about the printer driver",
    "tomato basil pasta for four people",
    "flight EX 702 departs at 06:45 from gate B7",
]

events = []


def copy(text, minute, app):
    events.append({"kind": "copy", "text": text, "minute": round(minute, 2), "app": app})


def paste(text, minute, app):
    events.append({"kind": "paste", "text": text, "minute": round(minute, 2), "app": app})


def run_routine(routine, start):
    """Copies the steps in a shuffled order first, then pastes them in the routine's order."""
    app = routine["app"]
    minute = start
    steps = routine["steps"]
    # Most steps are copied again before the session; some come from the history only.
    for step in rng.sample(steps, k=len(steps)):
        if rng.random() < 0.6:
            copy(step, minute, NOTES)
            minute += rng.uniform(0.2, 0.6)
    minute += rng.uniform(1, 3)
    for step in steps:
        if rng.random() < 0.1:
            continue  # a skipped step
        paste(step, minute, app)
        minute += rng.uniform(0.3, 1.5)
        if rng.random() < 0.15:
            noise = rng.choice(ONE_OFFS)
            copy(noise, minute, BROWSER)
            minute += rng.uniform(0.2, 0.5)
    return minute


def run_favourites(app, start):
    minute = start
    for text in rng.sample(FAVOURITES[app], k=rng.randint(1, len(FAVOURITES[app]))):
        paste(text, minute, app)
        minute += rng.uniform(0.5, 2)
    return minute


def run_fresh(app, day, start):
    """A fresh entry (a ticket or order number) is copied, then pasted soon after."""
    minute = start
    text = f"ticket EX-{rng.randint(1000, 9999)} for day {day}"
    copy(text, minute, BROWSER)
    minute += rng.uniform(0.3, 1.5)
    paste(text, minute, app)
    return minute


# Before the first judged paste, the favourites exist in the history.
for app, texts in FAVOURITES.items():
    for text in texts:
        copy(text, rng.uniform(0, 30), NOTES)

for day in range(1, 22):
    clock = day * 24 * 60 + 9 * 60
    routines = rng.sample(ROUTINES, k=rng.randint(2, 4))
    for routine in routines:
        clock = run_routine(routine, clock) + rng.uniform(40, 120)
        if rng.random() < 0.5:
            clock = run_favourites(routine["app"], clock) + rng.uniform(40, 90)
        if rng.random() < 0.5:
            clock = run_fresh(routine["app"], day, clock) + rng.uniform(40, 90)
    if rng.random() < 0.6:
        # One-off pastes of things copied a moment before: unpredictable by design.
        text = rng.choice(ONE_OFFS)
        copy(text, clock, BROWSER)
        paste(text, clock + rng.uniform(0.3, 1), rng.choice([MAIL, TRACKER, NOTES]))

events.sort(key=lambda event: event["minute"])
path = Path(__file__).parent / "synthetic-pastes.json"
path.write_text(json.dumps({"events": events}, indent=1, ensure_ascii=False) + "\n")
print(f"{len(events)} events, {sum(e['kind'] == 'paste' for e in events)} pastes -> {path}")

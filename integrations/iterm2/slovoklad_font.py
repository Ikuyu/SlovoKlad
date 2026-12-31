#!/usr/bin/env python3
"""Keep SlovoKlad's ASCII font in sync with F3 in iTerm2.

Install this file in iTerm2's Scripts/AutoLaunch directory and enable the
iTerm2 Python runtime. The non-ASCII font and special Unicode font ranges are
intentionally left untouched.
"""

import asyncio
import re

import iterm2


STATE_VARIABLE = "user.slovokladHandwritten"
ORIGINAL_FONT_VARIABLE = "user.slovokladOriginalNormalFont"
TARGET_FONT_FAMILY = "VictorMono-Regular"
SOURCE_FONT_FAMILY = "JetBrainsMono-Regular"
FONT_PATTERN = re.compile(r"^(.*\\s)(\\d+(?:\\.\\d+)?)(.*)$")


def font_family(font):
    match = FONT_PATTERN.match(font or "")
    return match.group(1).strip() if match else None


def font_size(font):
    match = FONT_PATTERN.match(font or "")
    return match.group(2) if match else None


def with_font_family(font, family):
    match = FONT_PATTERN.match(font or "")
    if not match:
        return None
    return f"{family} {match.group(2)}{match.group(3)}"


def with_font_size(font, size_source):
    match = FONT_PATTERN.match(font or "")
    size_match = FONT_PATTERN.match(size_source or "")
    if not match or not size_match:
        return font
    return f"{match.group(1)}{size_match.group(2)}{match.group(3)}"


async def set_normal_font(session, font):
    change = iterm2.LocalWriteOnlyProfile()
    change.set_normal_font(font)
    await session.async_set_profile_properties(change)


async def apply_handwritten_state(session, enabled):
    profile = await session.async_get_profile()
    current_font = profile.normal_font or ""
    saved_font = await session.async_get_variable(ORIGINAL_FONT_VARIABLE)

    if enabled:
        if saved_font:
            original_font = saved_font
        else:
            # Only alter the SlovoKlad profile's expected ASCII font. This
            # avoids overriding a user's unrelated iTerm2 profile.
            if font_family(current_font) != SOURCE_FONT_FAMILY:
                return
            original_font = current_font
            await session.async_set_variable(ORIGINAL_FONT_VARIABLE, original_font)

        target_font = with_font_family(original_font, TARGET_FONT_FAMILY)
        if target_font and current_font != target_font:
            await set_normal_font(session, target_font)
        return

    if not saved_font:
        return

    # Preserve a size change made while handwritten mode was active.
    restored_font = with_font_size(saved_font, current_font) \
        if font_family(current_font) == TARGET_FONT_FAMILY else saved_font
    if current_font != restored_font:
        await set_normal_font(session, restored_font)
    await session.async_set_variable(ORIGINAL_FONT_VARIABLE, "")


async def watch_session(connection, app, session_id):
    session = app.get_session_by_id(session_id)
    if not session:
        return

    try:
        async with iterm2.VariableMonitor(
            connection,
            iterm2.VariableScopes.SESSION,
            STATE_VARIABLE,
            session_id,
        ) as monitor:
            # Apply the current state too, in case SlovoKlad was already
            # running when iTerm2 loaded this AutoLaunch script.
            current_state = await session.async_get_variable(STATE_VARIABLE)
            await apply_handwritten_state(session, current_state == "1")

            while True:
                new_state = await monitor.async_get()
                await apply_handwritten_state(session, new_state == "1")
    except (iterm2.RPCException, asyncio.CancelledError):
        return


async def main(connection):
    app = await iterm2.async_get_app(connection)
    await iterm2.EachSessionOnceMonitor.async_foreach_session_create_task(
        app,
        lambda session_id: watch_session(connection, app, session_id),
    )


iterm2.run_forever(main)

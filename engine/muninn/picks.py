"""What counts as a pick. Any one mark is enough, and a mark we do not know counts."""

from __future__ import annotations

from .config import Settings
from .model import Meta


def is_rejected(meta: Meta) -> bool:
    return (meta.rating is not None and meta.rating < 0) or (meta.pick is not None and meta.pick < 0)


def pick_reasons(meta: Meta, settings: Settings) -> list[str]:
    """Why this photo is a pick, or an empty list. A rejected photo is never a pick."""
    if is_rejected(meta):
        return []
    rules = settings["picks"]
    reasons: list[str] = []
    stars_min = int(rules.get("stars_min") or 0)
    if stars_min > 0 and meta.rating is not None and meta.rating >= stars_min:
        reasons.append(f"{meta.rating} star" + ("s" if meta.rating != 1 else ""))
    if rules.get("color_labels") and meta.label:
        ignored = {str(x).strip().lower() for x in rules.get("ignored_labels", [])}
        if meta.label.strip().lower() not in ignored:
            reasons.append(f"label {meta.label}")
    if rules.get("lightroom_flag") and meta.pick is not None and meta.pick > 0:
        reasons.append("flagged")
    if rules.get("protected_in_camera") and meta.protected:
        reasons.append("protected in camera")
    return reasons

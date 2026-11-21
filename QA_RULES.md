# Protect the Baby — QA Rules

Project root: `protect_the_baby_step12/protect_the_baby`

## Confirmed game design
1. The game begins in PARENT_ACTIVE. Enemies target the parent, not the baby.
2. While the parent is alive, the baby must not be damaged by enemies.
3. When parent HP reaches zero, parent control is lost and the game transitions to BABY_ACTIVE; the baby becomes the enemy target and player-controlled character.
4. The transition may include a short slow-motion sequence, grace invulnerability and enemy knockback. Check the implementation for consistency with these design choices.
5. GAME_OVER occurs only after the parent and baby have both fallen.
6. Restart must reset run-specific state, target, time scale, counters and stale signals.
7. Keep the gameplay and save system compatible with Godot 4.x and the project's declared version.

## Review standards
- Prioritize reproducible runtime bugs, broken scene/script references, signal lifecycle, collision masks, missing guards, resource paths and performance regressions.
- Check whether a change violates any rule above, with precise file/line references.
- Distinguish **confirmed code evidence** from **potential risks** and **requires playtesting**.
- Review only the provided code. Do not claim the game was playtested.
- Recommend fixes and tests; do not automatically change gameplay or assets.
- Return a concise Korean report: severity, location, evidence, suggested fix, test scenario.

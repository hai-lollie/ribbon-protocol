## The steps

The rules of each step are its step file, the instance's `.ribbon/skills/<id>/SKILL.md`, with its
references. Read only a step file that your seat list below names, and only when its condition
holds. At the step's start and after a compaction, run `sha256sum -c SHA256SUMS` in the
instance's `.ribbon/skills/`, and read the step file only after the check passes.
<!-- ribbon:include parts/core/02-every-step.md -->

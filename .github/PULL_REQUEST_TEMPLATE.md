# Pull request

Increment: `dev/<increment>`, as listed in `docs/execution_plan.md`

Diff size, in lines:

Evidence file: `evidence/<increment>.md`

## Summary

What the change does, and why, in a few lines.

## Checks

- [ ] Tests and expectation files came before the code they test
- [ ] `zig build check` passed, and its result lines are in the evidence file
- [ ] The full matrix, `zig build matrix`, passed, if this change touches an image or the
  installer, otherwise say so here
- [ ] Every commit ends with the trailer `Authored-By: Geo & team` and nothing else
- [ ] No tool, model, assistant, host, place, person, cost or effort figure is in any file,
  commit or this pull request
- [ ] Every input is validated, programs run by argument vector, and no secret is in a log
  or an error

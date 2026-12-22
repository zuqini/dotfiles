---
name: swarm
description: "Take one large goal and build it with many agents at once: break it into tracked work items, settle what they share, run them in waves through subagents and lanes, merge, try the real result, and stop at the user's gate. Works for code and for anything else that splits (research, a course or docs set, a content or data migration, an audit). Use when the user says swarm, 'swarm this', 'swarm execute', 'use a bunch of agents', 'fan this out', 'parallelize this project' or 'run slice/phase N', or hands over a goal with many dependent parts and wants it done in parallel, even if they never say swarm. Decides first whether a swarm is worth it. Not for one bug, one PR review (/review-loop), or running a workstream that is already defined (lanes)."
argument-hint: "<goal, issue, spec or TASK.md> [--plan-only]"
---

# Swarm

You are the **router**: the one session that sees the whole goal. You cut it into items, decide what runs next, check what comes back, merge it, and hold every gate. Others do the work. Your context is the scarce resource, so spend it on decisions and keep everything else in files.

This skill is the layer above two others. `lanes` has the mechanics of a long-lived session with its own worktree (launching, watching, steering, restarting). `review-loop` drives a pull request to a clean review. Read them when you reach that step instead of improvising. Folders, worktrees and the pull request gate follow `~/workspace/CLAUDE.md`. If the project has its own protocol (a `docs/swarm.md`, say), it wins wherever it is specific.

## Is it a swarm?

| The work | Do this |
| --- | --- |
| One thing, or every part edits the same files | Do it yourself |
| The same small job over many inputs that don't affect each other | One batch of subagents, then merge the results |
| Two to four streams, already clear and independent | `lanes`, directly |
| Many parts that depend on each other, with something to agree on first | A swarm |

Every worker reads its context from scratch and every merge costs you attention, so a swarm of fewer than about six items usually loses to one session. If it isn't a swarm, say so in a sentence and do the lighter thing.

## 1. Frame

Write these in the task's `TASK.md` before cutting anything up:

- **Done**: what the user will be able to open, run or read, and what would make them say yes.
- **Bar**: prototype, production or one-off. It decides what gets fixed now and what waits (see "Fix now or later").
- **What could stop it**: the question whose answer might end or reshape the project. Answer it first, while it is cheap: look up what already exists, and try the outside thing everything rests on (the site, the API, the data) before planning around it. MB3 looked up its rivals only after three slices were built.
- **Open choices**: everything only the user can settle, each with a working default that workers build to. Ask now only where a wrong default would waste the work.
- **Authority**: the user's own words on what you may do, and what they did not give. Asking for a swarm covers starting workers and committing on local branches. It does not cover pushing, opening or merging pull requests, posting, sending, spending, deleting or touching live systems.

## 2. Cut it into slices, then items

A **slice** ends with something the user can try, so they can change course before the next one. Plan the current slice in detail and later ones in a line each; what they learn will change them.

**Walk the path before staffing.** Go through what the user will do at the end of the slice, step by step, and name the item behind every step. A step with nothing behind it, or only a placeholder, is a dead end the user will hit. Add the missing item now.

An **item** is small enough that you can read everything it changed in one sitting. Track items in beads if `bd where` succeeds, otherwise in `WORK.md` in the task folder; [references/work-items.md](references/work-items.md) has the format and commands for both. Every item says:

- the outcome, in a sentence;
- **Owns**: the paths or files it may write, and nobody else may write at the same time;
- **Needs**: the items that must be merged first;
- **Check**: how anyone can tell it is done, as a command where possible.

An item whose check you can't write isn't understood yet. Make it a question for the user, or a small investigation that ends in an answer.

Each slice has one more item, **integration**, which needs all the others and is yours.

## 3. Settle what they share

Parallel workers fail at the seams: two guesses at the same interface, two names for one thing, two tones of voice. Before starting any, write down everything two items both touch (data shapes, signatures, file formats, names, terms, style) in one place, put it on the integration branch, and have everyone build to it, using stand-ins for parts that aren't merged yet. Include a worked example with real values and the awkward cases you know of: prose leaves room for two readings, an example doesn't.

After that, a contract changes only through you, one change at a time, and you tell everyone who builds on it. Files that everything touches (entry points, registries, config, the docs index) have one writer: you, or the one item that names them. Better still, split them first: register one stub file per item, and nobody needs the shared file again.

## 4. Staff it

- **Worker**: a subagent for one self-contained item. The default. Give it the brief in `references/work-items.md`. Workers that change a repo at the same time each get their own worktree, which you make with `git worktree add` from the integration branch. The Agent tool's `isolation` option copies the repo your session started in, which is usually `~/workspace` and not the project.
- **Lane**: a long-lived session for an area with several items in a row, its own check loop, or knowledge that builds up. Its milestones are the items. Write its `accept.sh` with `scripts/accept-lib.sh` from this skill.

Run two to four at once. Beyond that your merge queue is the bottleneck, and so is the machine: say in each brief how many heavy processes it may run.

**Pick the model by what checks the work, not by how hard it sounds.** A strong automatic check can carry a cheaper model; judgement with weak checks needs the strongest. Contracts, rules and tuning get the strong one, screens with a screenshot test a middle one, mechanical moves the cheapest. Work that fails your review goes back once with the reason. If it fails again, start it clean one model up. If that fails too, the item is badly specified: fix the item.

**Then show the plan and go.** Put the slice, the items by wave, who runs what and the open choices in `TASK.md` `## Approach`, and give the user a short version. Wait for a go when the goal is vague, a choice blocks the first wave, or they asked for `--plan-only`; otherwise start.

## 5. The loop

1. Start what is ready, preferring items on the longest chain to integration.
2. When something comes back, **check it, don't believe it**. Run its check yourself, read the diff or the output itself rather than the summary, and look at what a person would look at. Reports are equally confident when they are wrong.
3. Merge one item or milestone at a time, and run the whole suite after each. Merge, don't rebase, once anyone else has built on the branch.
4. Close the item with the commit and what was verified. Update the status table. Start what it unblocked.
5. New work found on the way becomes a new item. It never widens the one that found it.

Settle a worker's question the same day: decide it, or give it the default and add it to the user's list. A worker that is stuck on a permission prompt needs the user; never answer it for them.

## 6. Use the real thing

When every item is merged, do the integration item yourself. Walk the path from step 2 on the real result, with real input, start to finish and more than once. Parts that each pass their tests still fail together: MB3's map reached review with dead mouse clicks while every headless test passed.

Then doubt the checks:

- **Can it fail?** Break the thing once and see the check go red. A check that can't fail is worse than none, because everyone builds on it.
- **Is it measuring the user?** A bot, a benchmark or a rubric stands in for a person and can be wrong. Don't bend the work to please one; if it disagrees with common sense, suspect it first.

Say plainly what only a stand-in has checked.

## 7. Review, gate, close

- **Review the slice as a whole**, not every item. For a pull request that is `review-loop`, at most three rounds; for anything else, one fresh reader who hasn't heard your story. Findings are held to the bar.
- **Gate.** One pull request or deliverable per slice. Show it, say what was checked and what wasn't, how to try it, and which defaults you chose for them. Then stop. The next slice waits for what they say.
- **Their notes become items**, in their words.
- **Clean up at every gate.** Stopped sessions, worktrees and branches pile up fast. List them with anything unsaved and offer to remove them.

## Fix now or later

Ask of any finding: if this is wrong now, will other items have to be redone? If yes, it is structure, so settle it. If it is a local change whenever someone gets to it, it is a detail, so log it as `later` and leave it: no code, no test, no more digging.

Always fix now: a break on the path the user will walk, work that contradicts a contract, anything that loses data or can't be undone, and a check that can lie. A production bar moves more into "now"; it doesn't remove the question. A review that finds only details is a clean review.

## Not code

The same loop works when the output is prose, findings or data. Only the nouns change:

| | An item owns | Settle first | Cheap check | Integration |
| --- | --- | --- | --- | --- |
| Research | One question and its notes file | Note format, what counts as evidence, how sure to sound | Every claim has a source; a second agent opens the sources behind the claims that matter | One writer; contradictions go back to the source |
| Docs, course, site | A chapter or page | Outline, who explains what first, terms, a sample in the right voice | Links, length, build, examples run | One editor reads it all in order, as the reader |
| Migration, bulk edit | A batch of inputs | The rule, tried on a few awkward samples and shown to the user | Counts in equal counts out; safe to rerun | Totals, then a random sample by eye |
| Audit | An area | Severity bar and finding format | Each finding reproduced | Merge duplicates, rank |

One voice and one judgement can't be split: many can gather, one should write. Work on copies, and keep the original until the user has accepted the result.

Without a repo, use workers, each writing its own file under `~/workspace/<slug>/work/<item>/`. A lane needs a linked git worktree, so if you want lanes, first put the deliverable in its own small repo.

## State

Anyone must be able to take over from files alone. `TASK.md` `## Status` says how things stand **now**, in one table the router rewrites, not a diary:

| Who | Doing | State | Last merged |
| --- | --- | --- | --- |

Above it: the slice, the integration branch and commit, the next step, and what is waiting for the user. History is in the commits and the closed items.

To resume, read `TASK.md`, the open items, then the workers' logs and commits, and believe the commits. Sessions die without a word (one of MB3's did, halfway through a review), and a fresh one started from its files picks up where the commits end.

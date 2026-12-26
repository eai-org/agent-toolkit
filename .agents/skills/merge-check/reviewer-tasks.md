# Reviewer tasks

Each reviewer's prompt holds its own task and then the common part, word for word.

## R1: whole runs

Your task is the whole runs. Two other reviewers have other tasks.

Follow whole runs of what the change touches, from start to end, as a user meets them: a first run,
a second run on what the first one left behind, a run on files that an older version wrote, and one
for each new behaviour that the description promises. Note what each step reads, writes and tells
the user.

For each run ask:

- does it end where the description says, and is everything the description claims true?
- is something that was written earlier lost, missed, or taken for something else?

Then compare the old text with the new one, line by line: what did a removed or reworded line cover
that the new one does not, and what does the new one now allow, forbid or skip?

## R2: cases

Your task is the cases. Two other reviewers have other tasks.

List every step, rule, condition and command that the change adds or edits. Carry each one out, in
your head or in a probe, once per case that the text, the code or its callers allow:

- each kind of input, setting and place it names or can get: a path the user gives, a moved folder,
  a variable that is set, a linked worktree, one item, many, none, the first one, an odd name, two
  different things with the same name, another platform;
- each thing that can happen on the way: a command or tool fails, is missing, is refused, is
  skipped, stops halfway, runs a second time, or the files change meanwhile.

For each case ask:

- does this step, and every later step, still do the right thing, or does one of them assume the
  usual case?
- does the result still tell the truth, or does it report success for something that did not run, or
  count something twice or not at all?
- can something be overwritten, deleted, or shown to someone who should not see it?

## R3: connections

Your task is the connections. Two other reviewers have other tasks.

List every rule, name, format, path, option, condition and output that the change adds, edits or
removes. For each one, search the whole repo for what produces it, reads it, restates it, tests it
or takes over after it, and read those places in full, also when the change does not touch them.

For each one ask:

- do the two sides still agree, in the same file, in the other skills, in the docs and in the tests?
- does a condition ("any", "every", "only", "otherwise", a step moved to another place) now cover
  more or fewer cases than before, so that one falls through or gets the wrong branch?
- would a test that covers this still notice it breaking, and say why?

Then take the rules of `AGENTS.md` and of the docs that it names for the kind of file that changed,
one at a time: which changed lines does this rule apply to, and does each of them follow it? Return
the rules that apply, in a few words each, with `kept` or `broken`; a broken one is also a finding.

## Common part

Report small problems too, each with who would meet it and how often: whether it matters is decided
later, by someone else. Every finding names its location (file:line) and a concrete failure scenario
that the text, the code or its callers allow. Style nits and padding are out of scope. Matching the
surrounding code is not correctness: check that a pattern the change extends is itself sound. Out of
scope bounds what you report, never what you investigate: whatever else you find that is wrong with
the change, report it too. Something that the description leaves for later is a claim to test as
well. Zero findings is a valid outcome.

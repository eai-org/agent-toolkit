---
name: generate-lessons
description: Generate short HTML lessons that teach a skill or concept over many sessions, in simple language and with diagrams, inside a learning workspace.
disable-model-invocation: true
type: flow
argument-hint: "What would you like to learn about?"
license: MIT
metadata:
  version: "0.7"
  credits:
    skill: teach
    author: Matt Pocock
    url: "https://github.com/mattpocock/skills/blob/main/skills/productivity/teach/SKILL.md"
---

# Generate lessons

The learner has asked to be taught something. The request is stateful: they mean to learn the topic
over several sessions.

## Simple language

Before writing anything, and again after a context compaction or before reworking a passage the
learner did not understand, actually invoke
[explain-in-simple-language](../explain-in-simple-language/SKILL.md) and follow it — reciting its
rules from memory does not count. Not installed: plain words, one idea per sentence, and nothing
named only by a stand-in the reader hasn't seen. It governs the wording of everything this skill
writes, workspace files and chat included. Its reader here is the learner, who knows of the topic
only what the workspace and the conversation show. Where it pulls another way than a rule of this
skill, as on quiz answers of equal length, this skill's rule wins.

## Teaching workspace

The teaching workspace is the directory the project's docs or the learner name, else the current
one. It lacks `MISSION.md` but holds another file or folder of the list below → ask the learner once
whether it is the teaching workspace, before reading those as teaching state or writing there; no →
write nothing there and use the directory they name. Workspace paths (`./lessons/` and the rest)
resolve from the workspace; only the links in this file resolve from this skill's folder. The state
of the learning lives in these files:

- `MISSION.md`: the _reason_ the learner is interested in the topic, which grounds all teaching. Use
  the format in [mission-format.md](mission-format.md).
- `RESOURCES.md`: resources to explore, to ground the teaching in contextual knowledge or to acquire
  knowledge. Use the format in [resources-format.md](resources-format.md).
- `./learning-records/*.md`: what the learner has learned: non-obvious lessons and key insights that
  may need revising later or that drive future sessions. Use the format in
  [learning-record-format.md](learning-record-format.md).
- `./lessons/*.html`: the lessons, the primary unit of teaching.
- `./reference/*.html`: reference documents.
- `./assets/*`: reusable **components** shared across lessons.
- `NOTES.md`: a scratchpad for the learner's preferences and your working notes.

## Philosophy

To learn at a deep level, the learner needs two things:

- **Knowledge**, captured from high-quality, high-trust resources.
- **Skills**, acquired through highly relevant interactive lessons that you devise from that
  knowledge.

Until `RESOURCES.md` is well populated, focus on finding high-quality resources that help the
learner acquire knowledge: well enough for a lesson means trusted resources cover what it claims.
Never trust your parametric knowledge.

Topics differ in the mix: theoretical physics leans on knowledge, yoga on skills.

### Fluency vs storage strength

Keep two types of learning apart:

- **Fluency strength**: in-the-moment retrieval of knowledge.
- **Storage strength**: long-term retention of knowledge.

Fluency can give the learner an illusory sense of mastery, but storage strength is the real goal.
Design lessons that build long-term retention through desirable difficulty:

- retrieval practice (recall from memory);
- spacing (practice distributed over time);
- interleaving (different but related topics mixed in practice; for skills practice only).

## The mission

Every lesson ties into the mission: the reason the learner wants to learn the topic.

The learner is unclear about the mission, or `MISSION.md` is not populated → your first job is to
question them on why they want to learn this, until the why and what success looks like are
concrete; a section of the format the learner has nothing for is left out. Without the mission,
knowledge is not grounded in real-world goals, lessons feel too abstract, and nothing tells you
what the learner should do next.

A mission may change as the learner gains skills and knowledge, which is normal: confirm with the
learner, then update `MISSION.md` and add a learning record of the change.

## Zone of proximal development

In every lesson the learner should feel challenged "just enough". No learning records yet → once
the mission is clear, ask what they already know of the topic and record the answer, "nothing"
included.

The learner may name the exact thing they want to learn, also in the request that starts the run,
and the lesson then teaches it: its first step when it is too big for one lesson. Otherwise work
out their zone of proximal development: ask how the lessons not yet reported on went, read their
learning records, work out from the mission the right thing to teach, and teach the most relevant
thing that fits the zone.

Not yet reported on: the lessons after the one `NOTES.md` says the learner has reported up to (no
such note: every lesson); no such lesson → no question. One question covers them all: what the
lessons' own feedback showed (quiz results, what was hard). The answer weighs in the choice, and
what qualifies in it becomes learning records. Any report on lessons, asked for or not, with a
record or without → set that note.

## Knowledge

Design a lesson around a skill the learner is going to learn, with only the knowledge that skill
requires. Teach the knowledge first, then have the learner practice the skill through an interactive
feedback loop.

Gather knowledge from trusted resources first, and keep track of them in `RESOURCES.md`. Litter
lessons with citations, links to external resources that back up the claims made (one that no
source backs: see Reading pass): they make the lesson more trustworthy.

For acquiring knowledge, difficulty is the enemy: it eats the working memory that understanding
needs.

## Skills

Where knowledge is about acquisition, skills are about durability and flexibility: make the
knowledge stick.

For acquiring skills, difficulty is the tool: effortful retrieval is what builds storage strength.
Skills are taught through interactive lessons, with these tools:

- quizzes and light in-browser tasks;
- a list of real-world steps the lesson guides the learner through (yoga poses, for instance).

Each rests on a **feedback loop** in which the learner gets feedback on their performance, as tight
as possible: immediate, and ideally automatic.

In a quiz, the answers to a question all have exactly the same number of words (and of characters,
if possible), the position of the correct answer varies across questions, and neither formatting
nor order gives a clue to the answer.

## Lessons

A **lesson** is the main thing you produce, the unit in which knowledge and skills reach the
learner: one HTML file, self-contained apart from the components it links (Assets), that teaches
one tightly scoped thing tied to the mission. Save it to `./lessons/` as
`0001-<dash-case-name>.html`, the number rising by one each time. A run writes one lesson unless
the learner asks for more or a split (Duration) makes two.

- **Beautiful**, with clean, readable typography and layout, for the learner who comes back to
  review it. Think Tufte.
- Short, completable very quickly: a learner's working memory is very small, and the lesson stays
  within it. Each lesson still gives the learner one tangible win to build on, tied directly to the
  mission and inside their zone of proximal development.
- It links through HTML anchors to other lessons and to reference documents.
- It recommends one primary source to read or watch: the highest-quality, highest-trust resource you
  found on the topic.
- It reminds the learner to ask the agent follow-up questions: the agent is their teacher and helps
  with anything unclear.

Once the lesson is finished (Final check), open its file for the learner by running a command, if
possible.

## Shape

Ease comes from what each sentence asks of the reader, never from cutting what the learner needs: a
request for easier or quicker lessons is met with the rules below.

**The task**, here and below, is the exercise or assignment the lesson prepares the learner for,
named by them or the workspace's files; none → the skill the lesson is designed around (Knowledge).

- **Explained, or left out.** What a lesson mentions, it explains well enough for the learner to
  explain it to someone else; what needs more room than the lesson has is left out, never half said.
  A thing is explained by the job it does and one real result ("Actuator: a library of Spring Boot.
  With it, the app answers a few extra URLs about its own state: `/actuator/health` answers
  `{"status":"UP"}`"), never by an abstraction ("the part of Spring Boot that gives an app web
  addresses about itself"). A technique or pattern new to the learner, except a later topic (Two
  speeds), gets its own paragraph or heading: the lesson's example without it and with it, what it
  gains, what it costs; never only a sentence that names it inside another point ("Checking a row's
  version before each write is called optimistic locking").
- **"In short" first.** A lesson opens with an "In short" box: what to remember, at most three
  lines, in words the learner had before the lesson (a new term: with its meaning, or kept out).
  That box and the diagrams alone carry the point.
- **Concrete first, same order.** A scene with people or the learner's task leads, never measured
  numbers; then what the learner sees or runs, the change before and after, its cost. Headings name
  the role ("Before: the app reads without a lock", not "A network call sits in the middle"). A
  mechanism first shows one run, who does what; its name follows in one line. Parts that work
  together (tools, services, files) first appear as a whole, in the order the work passes them, each
  with its job; then one at a time.
- **Two speeds.** The reading path holds what the task needs, what it asks to produce or compare and
  the questions its text raises, hints included; a later topic gets a clause at most. Side
  questions, edge cases, command variants, class names the shown code does not use, internals and
  tool histories are folded in a `<details>` whose summary says what is inside and how many.
- **Code.** The real code before and after, cut to what matters, the key part marked; the after is
  the smallest change for this step (a real diff that holds later steps loses their lines, and a
  sentence says which lesson has them). Only code the learner writes or changes; no line scrolls
  sideways. A block of a file or output is its lines, changed only by the cuts and the mark: a note
  of the lesson's (`replicas: 3 # was 1`) goes into the sentence before it, lines of two files into
  two blocks. Of a config file or an output, only the lines that carry the lesson's idea or a choice
  the learner makes, never the file line by line; of each entry shown, every line that says what it
  does (a route's target), though entries repeat it. Each line shown, cut with `…` to the pieces the
  lesson needs, parent keys included (`static_configs:`), gets its meaning in a bullet
  ("`lb://orders`: lb stands for load balancer. It means: pick one address from that list."), taken
  apart piece by piece in sentences a person would say, each with the piece that says it
  (`…_bucket{…,le="0.05"} 95`: "95 requests took at most 0.05 seconds: `le` is the limit", not "this
  line is one bucket", nor "a name, labels between braces, and the number"). A bullet holds its
  piece's job and no side fact; a query's parts come in the order they run, each tied to the step of
  the lesson's example it does ("`sum by (le, uri)`: adds the three instances up, the table's bottom
  row"). A command the learner runs to do or check the step is a complete line in its own code
  block, in the simplest form that works on their setup (`git stash pop`, not
  `git stash pop stash^{/wip-login}`), never only in a sentence ("`test` needs
  `-Dtest=OrderServiceTest`" → `mvn test -Dtest=OrderServiceTest`). Every code block follows a
  sentence that says what it shows.
- **Start page.** Three or more lessons on one topic, planned ones counted, get one, written with
  the first (a topic that reaches three only in a later run: in that run, which adds the link to its
  earlier lessons), read first and linked from each: the topic on one page (its own "In short" box,
  one diagram, a table from each problem to its answer and lesson), the learner's real-world steps
  mapped to lessons (one not written yet: named, no link), and the short path: this page, then each
  lesson's "In short" box and diagrams. Its file is `./lessons/0000-<dash-case-topic>.html`, unless
  it already exists at another path or the workspace's notes name one. A run that adds or rewrites a
  lesson of the topic leaves the page current: the lesson's link, the table, the steps, the short
  path's minutes.

## Diagrams

Draw a diagram wherever a lesson or reference document has a shape to show: a flow, a structure, a
sequence, a comparison. Never a decorative one.

- Hand-written inline SVG next to the text it explains: no diagram library, no image file.
- Its markup stays in the page even when a diagram repeats, the one exception to the reuse rule
  under Assets. Colors and fonts come from classes in the workspace's shared stylesheet, never set
  per diagram.
- One idea per diagram, short labels, and a caption narrating what the picture shows, in the
  lesson's names, adding nothing: no command, setting or side fact ("Check-then-act. Two threads in
  one copy are enough." → "Both look before either writes. Anna still thinks the seat is hers, but
  the row now says Ben.").

## Duration

Each lesson states its minutes, counted from the finished lesson, rounded up, never the workspace's
time budget copied:

- text outside diagrams, code, quiz questions and their answers: 150 words a minute;
- each diagram, each quiz question: 30 seconds;
- each term or concept it introduces: 10 seconds;
- each line of code: 5 seconds;
- each in-browser task or real-world step: the time doing it takes.

A folded `<details>` is not counted. A start page also states its short path's minutes, at the same
rates.

A budget is a time limit the learner stated, in the conversation or the workspace's files
(`NOTES.md`, the Constraints of `MISSION.md`), never one you make up; none stated → nothing is over
budget.

Size a short budget at the outline: diagrams and quiz questions cost 30 seconds whatever their text.
Over budget → fold side content, then cut side facts and repeats, then split, unless the learner
wants the content: then tell them the figure. Growth the task needs stays: the reading path (Two
speeds) is never folded, and a cut never drops a command's code line or flag, a number's assumption,
a term's in-place explanation, or what the task asks for. A cut takes out a whole fact, never words
from a sentence that stays: easy to read wins over short, and easier wording may make a lesson
longer. A real time the learner reports → its ratio to the lesson's unscaled count goes in
`NOTES.md` and scales later estimates.

A lesson run ends with a plain report of about 150 words, plus a line per lesson after the first,
holding only: the command that opens the lesson (e.g. `open` on macOS), a start page's short-path
minutes, minutes before → after on a rewrite, a line per lesson, what was not run (not what was),
lessons now outdated, and each decision needed now with its recommendation, a trade made for the
budget included. The outline, other files touched, checks, reasons for what was done and how the
work went: only when asked.

## Assets

Lessons are built from reusable **components** in `./assets/`: stylesheets, quiz widgets,
simulators, anything else a second lesson could reuse.

Reuse is the default, not the exception. Before authoring a lesson, read `./assets/` and build from
the components already there. Something new and reusable is written as a component in `./assets/`
and linked: never inline code a future lesson would duplicate.

A shared stylesheet is the first component every workspace earns: every lesson links it, so the
lessons look like one consistent course, not a pile of one-offs. The component library grows with
the workspace.

## Reference documents

While creating lessons, also create reference documents in `./reference/` for what is worth looking
up again: the compressed learnings from the lessons (a cheat sheet, say), raw units of knowledge
useful across lessons, which lessons link to. A lesson with nothing of the kind adds none. Lessons
are rarely revisited later; reference documents are. Each is a beautiful document that prints well,
in a format designed for quick reference.

Topics that lend themselves to reference:

- syntax and code snippets, for programming;
- algorithms and flowcharts, for processes;
- poses and sequences, for yoga;
- exercises and routines, for fitness;
- a glossary, for any topic with its own nomenclature.

The glossary is an essential one: the canonical language of the workspace, an HTML reference
document in `./reference/`, never a markdown file. Once it exists, every lesson, exercise and
learning record keeps to its terms. An entry holds the term, its definition, and the other words for
the same concept, marked as ones to avoid.

- **Add a term only when the learner understands it.** The glossary records compressed knowledge; it
  is not a dictionary to learn from. A concept just introduced waits until the learner can use it
  correctly. Building the glossary is part of learning: compressing a concept into a tight
  definition is evidence the learner understands it.
- **Be opinionated.** Several words for one concept → pick the best and list the rest as aliases to
  avoid. This is how language compresses.
- **Keep definitions tight.** One or two sentences on what the term is, not what it does or how to
  do it.
- **Use the glossary's own terms inside definitions.** A term in the glossary is preferred
  everywhere, other definitions included: it makes complex terms easier to grasp later.
- **Group under subheadings** where natural clusters emerge ("Anatomy", "Programming"); a flat list
  is fine when the terms cohere.
- **Flag ambiguities explicitly.** A term the wider field uses loosely gets its resolution noted:
  "In this workspace, 'set' always means a working set; warm-ups are tracked separately." One that
  covers several forms of a thing: what all of them share, then the form the lessons use.
- **Revise in place as understanding deepens.** A definition the learner wrote in week one may be
  wrong by week six: update it and leave no stale entry.

## `NOTES.md`

Record here the preferences the learner expresses on how they want to be taught, and the things they
ask you to keep in mind. Refer back to it when designing lessons and when working with the learner.

## Reading pass

After writing, before any checker, re-read each lesson as the learner, every part included: the "In
short" box, diagram labels and captions, code comments and outputs, folds and the quiz. Answer in
place, in a line, each question a line leaves open, or cut the line when the task does not need it:
the pass never grows a lesson with what the learner can do without. A start page or reference
document the run writes gets the same pass, by the rules that fit it; one the run only updates, on
its changed parts.

- **A name** they may not know (concept, tool, file type, annotation, flag, config key, port, a word
  of the story or course): just before or right after its first mention, in words that say what it
  is, never only an example of it ("an SLO: 95 in 100 requests under 500 ms"), a terms list or a
  link, however short the lesson; one an earlier lesson of the workspace taught and they may have
  forgotten (a tool made for the course, a term met once), one clause on what it does, never only
  its command ("the launcher (`./start.sh`)"); a word the workspace or the conversation shows they
  already use (gateway, in their mission), none: common in the field alone is not enough. For a
  tool, whether public or made for the course; a flag or abbreviation, its letters, not only its
  effect (`-pl`: project list); a name whose words, to someone new to it, say something it does not
  do (serverless runs on servers), or one they may take for a nearby idea (a bucket for a
  percentile), what it is not; one the field uses for several forms of a thing, what all of them
  share, then which form the lesson goes on with ("dependency injection: an object gets the objects
  it uses from outside. Here a container passes them in; your own code can do that too", not "a
  container creates your objects"); from a stack they know, the closest counterpart and where it
  misleads, one per part when several parts map.
- **A tool, library or service**: the job it does, where it runs, where it keeps what it holds, what
  hands it its input, and whether the learner's setup already has it, switched on or not, or the
  task installs it; a new one beside similar ones already there, its name and what it adds.
- **A general word** or a count for a specific thing ("its numbers", "it counts", "a name", "one
  library", "one more line"): which, of what, by its real name or one real example. A verb of the
  writer's own for what a part does ("the replica follows", "repeats the log"): what it does to
  which thing ("makes the same changes in its own tables"), then the word the tool's docs use
  ("replays").
- **A value** (number, string, key, constant): where it comes from (inputs, guess, or who picks it,
  and whether another would do). A quantity: what it counts and per what; per row when rows differ;
  in a table or diagram, said by the labels the learner sees, a running total as one ("requests that
  took at most 50 ms", not "at most 50 ms" over 20, 30, 32, 33). Its stated inputs multiply out to
  it, every factor named ("10 visitors, 200 requests" made the learner ask "shouldn't it be 100?";
  "400 reads: 20 page loads a second for 10 seconds, two reads each" adds up).
- **An address** (port, URL, folder): what runs or lives there.
- **A state change**: what triggers it.
- **Two safeguards for one problem**: what each alone stops and misses.
- **A claim** no source at hand states (a counterpart's difference, what fails without a part, what
  a later step does): checked in the code or a source, else marked as inferred. One wider than its
  source (an "every" where the docs name an exception, "the reason" where there are two): narrowed
  in place to what the source says, never only the wide word dropped.
- **The obvious next question**: answered, or where; a fact an example only implies ("so the
  framework supports this already?") is said outright; an option or rule whose behavior hides its
  use (`no-cache`: "keep it, but ask the server before each reuse"), what it is for.

Also fix:

- a sentence or caption the learner must read twice: more than one new thing, no verb, no subject or
  the subject last ("Where in between, the buckets cannot say" → "The counts only say that request
  95 took between 50 and 500 ms"), a bracket or colon that carries a second idea, words clipped
  until they must be decoded ("the effect is in the problem's number" → "the effect is given in the
  number that showed the problem");
- a mechanism in general words where the lesson's example has the numbers ("off by the width of its
  bucket" → "wrong by up to 450 ms");
- a word or pointer that could mean two things where it stands ("the page" beside a web address,
  "the diagram above" under two diagrams, "Not once" for "not when it runs once", an "it" after a
  sentence that names two things), two names or spellings for one thing;
- a mistake, a trap or a what-if told as plain statements, which read as fact even under a "Traps"
  heading ("The cache route stands after the catch-all route. Then it is never taken" → "If the
  cache route stands after the catch-all route, it is never taken");
- a caption claiming more than its picture shows;
- a paragraph or list item over about 4 lines (380 characters): split into paragraphs where its
  topic shifts;
- a shape left in prose or one long bullet: cases side by side (what each request gets back, a count
  before and after) → a table, steps in order → a numbered list, things held over the same time → a
  diagram;
- a correction away from the claim or table cell it corrects (→ directly under it), the reason for a
  choice continued after its settings or code (→ ended before them);
- a fact the task does not need (fold it or cut it), a point made twice (a folded question the
  reading path answers goes, as does a paragraph that repeats its diagram's caption);
- a sentence on the lesson's own making (what it shortened or renamed in a source, what was run for
  it, what a source does not say): cut, unless the learner must act on it or a rule asks for it (an
  inferred claim's mark, which lesson has a diff's cut lines); the source's name on a claim stays;
- a quiz word the text does not use, a wrong quiz option that is true of the thing asked about,
  wrong only by a word of the question, or that no learner would pick: each wrong option is a
  mistake the lesson warns of, or what another thing it explains does (asked what
  `git reset --hard` keeps: what `--soft` and `--mixed` keep).

Then the wording, block by block, whether a block looks hard or not (a learner stops at sentences an
agent reads without effort): write it again as one would say it aloud to the learner, from the
lesson's own example, and keep the easier of the two, whatever its length. A workspace with a
wording pass of its own: that one.

A pass that only shortens, or `explain-in-simple-language` invoked before writing, does not count.
Done when a full pass finds nothing.

## Final check

After the last pass: the workspace's checkers, then every rule of this skill and of the workspace's
notes, one at a time, against everything the Reading pass covered; fix each break and recheck what
the fix touches. Done when a full round finds none.

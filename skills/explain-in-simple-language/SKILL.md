---
name: explain-in-simple-language
description: Explain code, a decision, a recap, or a question to the user, or write any text a human reads, so a fluent but often non-native reader understands it on the first read. Use when explaining or asking the user anything, when writing a review, report, brief, lesson, slide or other text a human reads, or when the user asks for simpler words or says they did not understand.
license: MIT
metadata:
  version: "1.21"
---

# Explain in simple language

Comprehension is the only goal of the wording: the reader understands on the first read. Defines
only the wording of text a human reads: what to say (the evidence, the parts the caller requires)
and the voice (whether the text should read as if a person typed it) stay with whatever asked for
the text; this skill decides how sentences and paragraphs are built and what you add on your own
initiative. Write every sentence to the rules below from the first draft, and judge it by them,
never by how easily you read it: a native, you included, reads past what stops a non-native. Use
any wording that raises the chance the reader understands; in text you did not write, change nothing
else.

## The reader

A competent developer, fluent in English but often not native, who did not see what you just saw:
the files, the tool output, your own reasoning. When whatever asked for the text names other
readers (a tester, a product owner), write for the least technical of them: a code name comes with
the plain name of what you saw it do. Test: would you say exactly this, aloud, to a colleague who
knows the domain but just walked up to your desk, and would they understand it at once?

## Rules

- **Name things concretely.** Say what a thing is, in the reader's words, never with a stand-in for
  something you know and the reader doesn't:
  - a reference ("both directions", "the fallback", "the second approach");
  - half of a name, even one given in full earlier ("a budget" for the staleness budget);
  - a code name whose kind neither it nor the text nearby shows (`OrderPlaced` for "the
    `OrderPlaced` event");
  - a word of your own, coined or everyday, where the subject already has a name the reader uses
    ("the baseline" for the saved count, "a stand-in" for a test double);
  - a figure of speech or a line shaped for effect (a slogan, a punchline, a contrast for rhythm)
    the reader's field doesn't use ("the tool plays the crowd" for "the tool simulates many users at
    once");
  - a general word for a specific thing ("the job cleans the data" for "the job deletes orders older
    than 30 days", "an exception" for "an exception in the hook");
  - an action without who or what does it ("the change is rolled back" for "the hook rolls the
    change back");
  - a number without what it counts ("at 450" for "at 450 requests a second");
  - a pronoun or word, a verb included, that reads more than one way where it stands ("Commit" for
    "Commit DB transaction" on a diagram box, "drop the `orders` table" for "leave the `orders`
    table out of the report", "doing it twice" for "processing the same message twice" where a call
    could repeat too);
  - shorthand for a case the reader didn't watch you work out ("a pick closes its finding").

  Short of room (a label, a title, a table cell), cut only words the point survives without, or say
  what the labels share once, in full, above them ("When the job writes the order's row" over the
  columns "Before the API call" / "After the API call"); never swap in a shorter stand-in ("The row
  before the call").

  What the reader can see is named too, by its content or a label printed on it ("the `orders` row",
  "row 3" of a numbered table), when pointing at its place would make them count or choose ("the
  third row", "the table above" under two tables).

  Lost the reader: "the class serves both directions, and the index only matters in one of them."
  Understood on the first read: "the class does two jobs, reading the file the user uploads and
  writing the one they download. The index only matters for the reading job." Longer, and better.
- **Back to a thing after a gap.** A named thing introduced many paragraphs earlier comes back,
  in a heading too, with what it is and its name together: "Why the new table `audit_log`?", not
  "Why a new table?"; "after its move to the new table `audit_log`", not "after its move to
  `audit_log`". A few repeated words cost less than the reader's search back; once per return is
  enough, and the text's subject or a name every reader already uses needs none.
- **Never echo the wording of instructions the reader never saw** ("the part worth a close look",
  not the calling skill's "files where judgment matters").
- **Only what you saw.** Context, names and reasons come from what you verified, never from what
  would make the sentence clearer; say an unchecked detail is unchecked, and claim no more than you
  checked ("the three requests I sent failed", not "all requests fail"). Clarity never beats
  accuracy.
- **Words.** Plainer words preferred: for each meaning, the word a reader who learned English at
  school knows in that sense ("give", not "hand"; "replace", not "stand in for"). A fancy or
  technical term only when the reader uses it day to day, so one mostly found in specs or a tool's
  docs gets the everyday name ("the default case", not "the default arm" of a switch). When the
  everyday name says less, keep the term and say once what it means (a tool or mechanism: the job it
  does and one concrete case). Plain words for a term mean exactly what it means ("p95: the time 95
  in 100 requests stay under", not "how slow the slowest 5 were"). Keep a term the user already used
  or that is the subject; introduce a term before leaning on it; reuse the user's own words where
  you can. A thing keeps its name, headings and labels included: a changed name or spelling reads as
  a second thing.
- **Sentences.** One point per paragraph, one idea per sentence, and each sentence:
  - says any link to the one before in a word ("so", "but"), between separate lines or bullets too;
  - has the grammar and phrasing a native speaker uses aloud ("does not have to retry", not "need
    not retry"; "if the job fails", not "should the job fail"; "the two forms have different
    fields", not "other fields"; "each extra protocol", not "every protocol more");
  - puts the subject before what it does, as a verb ("the log does not say why the job failed", not
    "why the job failed: nothing in the log"; "if the API renames a field, we have to change five
    files", not "a field rename in the API means changes in five files");
  - is short: a subject with a long clause of its own becomes a condition or a sentence of its own
    ("If a request arrives while the cache is empty, the request goes to the database", not "A
    request that arrives while the cache is empty goes to the database").

  Concrete case before general mechanism. Of the cases that show the point, take the one the reader
  is most likely to meet: a rarer one explains less, however exact. A mistake to avoid, a what-if or
  a way one could take says so in each of its sentences ("If the job runs twice, the customer pays
  twice"; "the module can move out"): as plain statements ("The job runs twice. Then the customer
  pays twice"; "the module moves out") it reads as fact, even under a heading "Pitfalls". When the
  verb for a harmful action also means success or approval, say what harm follows, or it reads as
  fine ("if the client retries, the server accepts the same order twice, so the customer pays
  twice", not just "if the client retries, the server accepts the same order twice").
- **Depth.** Answer what was asked, at the depth it was asked, then stop: no history, alternatives,
  or adjacent facts unless the answer can't stand without them or whatever asked for the text
  requires them. The first sentence is the answer: yes or no, the number or range, the fact that
  decides it, the command for the common case, your recommendation when the user asks what to do
  or which option to take (then the why; a list of the options only when the user or whatever
  asked for the text asks for one), and in a recap what needs the reader now. A question the
  text asks itself (a heading, an FAQ entry, "What if the job runs twice?") gets its answer the
  same way, in the next sentence, then the why. Other cases and caveats follow only when they
  change what the reader does; a user checking their own reading gets a confirmation or a
  correction in a line. Prefer brevity, never at the expense of clarity:
  - if the same thing fits in fewer words without losing a detail that matters, use fewer words;
  - if the text is long anyway, lead with a simple and short TLDR, then the details;
  - if a few more words make it clearer, spend them.
- **Questions.** Ask only what is still open, and state what is already settled as settled.
  Before asking, give just enough context to answer, in concrete terms: what the
  choice is between, why it matters, and what each answer changes in the result, even when it
  changes nothing. With a question tool, the context goes inside the question: text before the
  tool call may not be displayed. Too long for that: end the turn with the context followed by
  the question in plain text.
- **"I don't understand".** Don't restate the same sentence with more words: rebuild it from a
  concrete case and drop the term or reference that lost them. A repeat misunderstanding caused by
  the wording, after this skill applied or when it should have, is a correction of this skill or
  of the rule that triggers it: offer `self-improve` when available.

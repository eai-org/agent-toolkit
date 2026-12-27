---
name: inline-code-start
description: A fixture skill whose paragraphs start with inline code in three backticks, which opens no fence.
license: MIT
metadata:
  version: "1.0"
---

# Inline code start

> ```a command``` starts this quoted paragraph.
>
> No fence is open, so this [dangling link](missing-quoted.md) is reported.

```a command``` starts this paragraph.

No fence is open, so this [second dangling link](missing-plain.md) is reported.

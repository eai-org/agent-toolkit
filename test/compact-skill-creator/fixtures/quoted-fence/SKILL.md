---
name: quoted-fence
description: A fixture skill whose blockquotes hold fenced blocks, which the check must skip like any fenced code.
license: MIT
metadata:
  version: "1.0"
---

# Quoted fence

> A note that holds a command and a link template:
>
> ```sh
> a command inside the fenced block of a blockquote stays on one line, however far past the limit of 99 characters it runs
> [template](<target>.md)
> ```
>
> > ~~~
> > a tilde fence two quotes deep holds a line that would be far over the limit of 99 characters in prose, and is skipped too
> > ~~~
>
> ~~~markdown
> > ~~~
> a fence line quoted deeper than the open fence is content, so this line stays code however far past the limit of 99 characters it runs
> ~~~
>
> ```markdown
>     ```
> a fence line indented 4 past the opener is content, so this [template](<target>.md) stays code
> ```

```markdown
> ```
a quoted fence line inside a plain fence is content, so this line stays code however far past the limit of 99 characters it runs
```
